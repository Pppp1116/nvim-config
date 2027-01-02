#!/usr/bin/env python3
"""Exercise rust-analyzer's exact builtin cfg snippet through real Blink/LSP.

Run with full Neovim config and pinned plugins, Python msgpack installed.
No Rust toolchain required: a fixture LSP peer provides upstream completion items.
"""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

import msgpack

CASES = [
    # Upstream crates/ide-completion/src/completions/attribute.rs: cfg and cfg_attr.
    ("#[cf]", 4, "cfg(…)", "cfg", "cfg(${0:predicate})", 2),
    ("#[cf()]", 4, "cfg(…)", "cfg", "cfg", 2),
    ("#[cfg_at]", 8, "cfg_attr(…)", "cfg_attr", "cfg_attr(${1:predicate}, ${0:attr})", 2),
    ("    item.met;", 12, "method(…)", "method", "method(${1:n})$0", 9),
    ("    cf;", 6, "cfg!(…)", "cfg", "cfg!($0)", 4),
    ("#![cf]", 5, "cfg(…)", "cfg", "cfg(${0:predicate})", 3),
    ("pla", 3, "plain_function", "plain_function", "plain_function", 0),
    ("sni", 3, "snippet_function", "snippet_function", "snippet_function(${1:arg})$0", 0),
]

def server():
    stream = sys.stdin.buffer
    out = sys.stdout.buffer
    line = CASES[0][0]
    while True:
        length = None
        while True:
            header = stream.readline()
            if not header:
                return
            if header in (b"\r\n", b"\n"):
                break
            if header.lower().startswith(b"content-length:"):
                length = int(header.split(b":", 1)[1])
        request = json.loads(stream.read(length))
        method = request.get("method")
        if method == "exit":
            return
        if method == "textDocument/didOpen":
            line = request["params"]["textDocument"]["text"].splitlines()[0]
        if method == "textDocument/didChange":
            line = request["params"]["contentChanges"][-1]["text"].splitlines()[0]
        if "id" not in request:
            continue
        result = None
        if method == "initialize":
            result = {"capabilities": {"textDocumentSync": 1, "completionProvider": {}}}
        elif method == "textDocument/completion":
            result = []
            for source, col, label, lookup, snippet, start in CASES:
                if line == source:
                    result = [{
                        "label": label,
                        "labelDetails": {"description": "crate::fixture", "detail": ""},
                        "filterText": lookup,
                        "kind": 14 if source.startswith("#") else 3,
                        "insertTextFormat": 1 if lookup == "plain_function" else 2,
                        "textEdit": {
                            "range": {"start": {"line": 0, "character": start},
                                      "end": {"line": 0, "character": col}},
                            "newText": snippet,
                        }
                    }]
                    break
        payload = json.dumps({"jsonrpc": "2.0", "id": request["id"], "result": result}).encode()
        out.write(f"Content-Length: {len(payload)}\r\n\r\n".encode() + payload)
        out.flush()


if "--server" in sys.argv:
    server()
    sys.exit(0)

with tempfile.TemporaryDirectory(prefix="nvim-cfg-") as home:
    fixture = Path(home) / "fixture.rs"
    fixture.write_text(CASES[0][0] + "\nfn main() {}\n")
    proc = subprocess.Popen(
        ["nvim", "--headless", "--embed", "-i", "NONE"],
        env=dict(os.environ, XDG_STATE_HOME=home, XDG_CACHE_HOME=home),
        stdin=subprocess.PIPE, stdout=subprocess.PIPE,
    )
    decoder = msgpack.Unpacker(proc.stdout, read_size=1, raw=False)
    serial = 0

    def request(method, *args):
        global serial
        serial += 1
        proc.stdin.write(msgpack.packb([0, serial, method, args], use_bin_type=True))
        proc.stdin.flush()
        for message in decoder:
            if message[0] == 1 and message[1] == serial:
                assert message[2] is None, message[2]
                return message[3]
        raise RuntimeError("Neovim RPC disconnected")

    def lua(code, *args):
        return request("nvim_exec_lua", code, args)

    try:
        request("nvim_ui_attach", 100, 25, {"ext_linegrid": True})
        lua("""
            local path, command = ...
            local opts = vim.g.rustaceanvim
            opts.server.auto_attach = false
            vim.g.rustaceanvim = opts
            vim.cmd.edit(path)
            local id = vim.lsp.start({
              name = 'rust-analyzer', cmd = command,
              capabilities = require('blink.cmp').get_lsp_capabilities(),
              root_dir = vim.fs.dirname(path),
            })
            assert(id)
            assert(vim.wait(3000, function()
              local client = vim.lsp.get_client_by_id(id)
              return client and client.initialized
            end))
        """, str(fixture), [sys.executable, str(Path(__file__).resolve()), "--server"])

        def complete(case):
            line, col, _, lookup, _, _ = case
            lua("""
                local line, col = ...
                vim.snippet.stop()
                vim.api.nvim_buf_set_lines(0,0,1,false,{line})
                vim.api.nvim_win_set_cursor(0,{1,col})
            """, line, col)
            request("nvim_input", "i")
            lua("""
                assert(vim.wait(2000,function() return vim.api.nvim_get_mode().mode == 'i' end))
                require('blink.cmp').show({providers={'lsp'}})
            """)
            lua("""
                local lookup = ...
                local cmp = require('blink.cmp')
                local index
                assert(vim.wait(3000,function()
                  for i,item in ipairs(cmp.get_items()) do
                    if item.filterText == lookup and item.client_name == 'rust-analyzer' then
                      index = i; return true
                    end
                  end
                  return false
                end), 'fixture completion missing: '..lookup)
                local menu = require('blink.cmp.completion.windows.menu')
                assert(vim.wait(3000, function() return menu.win:is_open() end), 'completion menu did not open')
                local lines = table.concat(vim.api.nvim_buf_get_lines(menu.win:get_buf(),0,-1,false), string.char(10))
                assert(lines:find('crate::fixture',1,true) and not lines:find('LSP',1,true), lines)
                local component = require('blink.cmp.config').completion.menu.draw.components.label_description
                assert(component.text({source_id='buffer',source_name='Buffer'}) == 'Buffer')
                assert(component.text({source_id='lsp',source_name='LSP',label_description=''}) == '')
                local accepted = false
                assert(cmp.accept({index=index,callback=function() accepted=true end}))
                assert(vim.wait(3000,function() return accepted end))
            """, lookup)
            return lua("return {line=vim.api.nvim_get_current_line(), cursor=vim.api.nvim_win_get_cursor(0),mode=vim.api.nvim_get_mode().mode}")

        completed = complete(CASES[0])
        assert completed == {"line": "#[cfg()]", "cursor": [1, 6], "mode": "i"}, completed
        request("nvim_input", "test")
        assert lua("return vim.api.nvim_get_current_line()") == "#[cfg(test)]"
        request("nvim_input", "<Esc>")
        completed = complete(CASES[1])
        assert completed["line"] == "#[cfg()]"
        request("nvim_input", "<Esc>")
        completed = complete(CASES[2])
        assert completed["line"] == "#[cfg_attr(predicate, attr)]"
        request("nvim_input", "<Esc>")
        completed = complete(CASES[3])
        assert completed["line"] == "    item.method(n);"
        request("nvim_input", "<Esc>")
        completed = complete(CASES[4])
        assert completed["line"] == "    cfg!();"
        request("nvim_input", "<Esc>")
        completed = complete(CASES[5])
        assert completed == {"line": "#![cfg()]", "cursor": [1, 7], "mode": "i"}, completed
        print("Rust cfg completion and untouched attribute/call snippets passed")
    finally:
        proc.terminate()
        proc.wait(timeout=5)
