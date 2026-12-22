#!/usr/bin/env python3
"""Check actual UI-grid cursor placement with native inlay hint rendering.

Run with Neovim 0.12 or 0.13 on PATH and Python msgpack installed.
Use --full-config with an isolated XDG config/data environment containing pinned plugins.
"""
import json
import os
import sys
from pathlib import Path
import subprocess
import tempfile
import msgpack

def serve():
    """Minimal LSP peer; send parameter and type hints through real LSP requests."""
    inp, out = sys.stdin.buffer, sys.stdout.buffer
    lines = ["foo(x, y)", "let a = 1", "bar(z)"]

    def hint(line, column, label, kind=None, padding=False):
        result = {"position": {"line": line, "character": column}, "label": label}
        if kind is not None:
            result["kind"] = kind
        if padding:
            result["paddingRight"] = True
        return result

    while True:
        length = None
        while True:
            header = inp.readline()
            if not header:
                return
            if header in (b"\r\n", b"\n"):
                break
            if header.lower().startswith(b"content-length:"):
                length = int(header.split(b":", 1)[1])
        message = json.loads(inp.read(length))
        method = message.get("method")
        if method == "exit":
            return
        if method == "textDocument/didOpen":
            lines = message["params"]["textDocument"]["text"].splitlines()
        if method == "textDocument/didChange":
            lines = message["params"]["contentChanges"][-1]["text"].splitlines()
        if "id" not in message:
            continue
        result = None
        if method == "initialize":
            result = {"capabilities": {"textDocumentSync": 1, "inlayHintProvider": True}}
        elif method == "textDocument/inlayHint":
            result = [
                hint(0, 4, "value:", 2, True),
                hint(0, lines[0].index("y"), [{"value": "other:"}], 2, True),
                hint(1, 5, ": i32", 1),
                hint(1, 8, " unknown"),
                hint(2, 4, "arg:", 2, True),
                hint(2, 4, "type:", 1, True),
            ]
        payload = json.dumps({"jsonrpc": "2.0", "id": message["id"], "result": result}).encode()
        out.write(f"Content-Length: {len(payload)}\r\n\r\n".encode() + payload)
        out.flush()


if "--server" in sys.argv:
    serve()
    sys.exit(0)


root = Path(__file__).resolve().parents[1]
full_config = "--full-config" in sys.argv
with tempfile.TemporaryDirectory(prefix="nvim-hints-") as home:
    env = dict(os.environ, XDG_STATE_HOME=home, XDG_CACHE_HOME=home)
    if not full_config:
        env.update(HOME=home, XDG_CONFIG_HOME=home, XDG_DATA_HOME=home)
    nvim = subprocess.Popen(
        ["nvim", "--embed", "--headless", "-u", "init.lua" if full_config else "NONE", "-i", "NONE"],
        cwd=root, env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    decoder = msgpack.Unpacker(nvim.stdout, read_size=1, raw=False)
    grid = {}
    cursor = None
    serial = 0

    def request(method, *args):
        global serial, cursor
        serial += 1
        nvim.stdin.write(msgpack.packb([0, serial, method, args], use_bin_type=True))
        nvim.stdin.flush()
        for message in decoder:
            if message[0] == 1 and message[1] == serial:
                assert message[2] is None, message[2]
                return message[3]
            if message[0] == 2 and message[1] == "redraw":
                for event, *calls in message[2]:
                    for call in calls:
                        if event == "grid_cursor_goto":
                            cursor = tuple(call)
                        elif event == "grid_line":
                            number, row, col, cells, *_ = call
                            for cell in cells:
                                for _ in range(cell[2] if len(cell) > 2 else 1):
                                    grid[number, row, col] = cell[0]
                                    col += 1
        raise RuntimeError("Neovim RPC disconnected")

    def lua(code, *args):
        return request("nvim_exec_lua", code, args)

    def redraw():
        request("nvim_command", "redraw!")
        request("nvim_eval", "1")

    def screen_line():
        return "".join(grid.get((cursor[0], cursor[1], i), " ") for i in range(60))

    def assert_cursor(before, after):
        redraw()
        line = screen_line()
        col = cursor[2]
        assert line[:col].endswith(before) and line[col:].startswith(after), (line, cursor)

    try:
        request("nvim_ui_attach", 60, 10, {"ext_linegrid": True})
        lua("""
            vim.opt.rtp:prepend(vim.fn.getcwd())
            require('parameter_hint_cursor').setup()
            vim.api.nvim_buf_set_lines(0, 0, -1, false, {'foo(x, y)', 'let a = 1', 'bar(z)'})
            local command, name = ...
            local buf = vim.api.nvim_get_current_buf()
            vim.api.nvim_buf_set_name(buf, name)
            vim.lsp.inlay_hint.enable(true, {bufnr=buf})
            local id = vim.lsp.start({name='hint-fixture', cmd=command, root_dir=vim.fn.getcwd()}, {bufnr=buf})
            assert(id, 'mock language server failed to start')
            assert(vim.wait(3000, function()
              return #vim.lsp.inlay_hint.get({bufnr=buf}) == 6
            end), 'language server hints did not arrive')
            vim.api.nvim_win_set_cursor(0, {1,4})
        """, [sys.executable, str(Path(__file__).resolve()), "--server"], str(Path(home) / "fixture.rs"))
        assert_cursor("value: ", "x")
        request("nvim_input", "i")
        assert_cursor("value: ", "x")
        request("nvim_input", "ab")
        assert_cursor("value: ab", "x")
        assert lua("return vim.api.nvim_get_current_line()") == "foo(abx, y)"
        request("nvim_input", "<BS><BS><Esc>")
        assert lua("return vim.api.nvim_get_current_line()") == "foo(x, y)"
        # Type and kind-less marks keep native right gravity, parameter hints left.
        marks = lua("""
            local marks = {}
            for name, ns in pairs(vim.api.nvim_get_namespaces()) do
              if name == 'nvim.lsp.inlayhint' or name:match('^nvim%.lsp%.inlay_hint:') then
                vim.list_extend(marks, vim.api.nvim_buf_get_extmarks(0, ns, 0, -1, {details=true}))
              end
            end
            return marks
        """)
        assert len(marks) == 6, marks
        assert [mark[3]["right_gravity"] for mark in marks[:4]] == [False, False, True, True], marks
        assert sorted(mark[3]["right_gravity"] for mark in marks[4:]) == [False, True], marks
        roles = {chunk[0]: chunk[1] for mark in marks for chunk in mark[3]["virt_text"] if len(chunk) > 1}
        assert roles["value:"] == roles["other:"] == roles["arg:"] == "UserParameterInlayHint", roles
        assert roles[": i32"] == roles["type:"] == "UserTypeInlayHint", roles
        assert roles[" unknown"] == "LspInlayHint", roles
        lua("vim.api.nvim_win_set_cursor(0, {2,5})")
        request("nvim_input", "i")
        assert_cursor("let a", ": i32")
        request("nvim_input", "<Esc>")
        lua("vim.api.nvim_win_set_cursor(0, {3,4})")
        request("nvim_input", "i")
        assert_cursor("arg: ", "type: z")
        request("nvim_input", "<Esc>")
        lua("assert(require('parameter_hint_cursor').patch('unsupported runtime') == nil)")
        lua("vim.lsp.inlay_hint.enable(false,{bufnr=vim.api.nvim_get_current_buf()})")
        redraw()
        assert "arg:" not in screen_line(), screen_line()
        lua("""
            local buf = vim.api.nvim_get_current_buf()
            vim.lsp.inlay_hint.enable(true, {bufnr=buf})
            assert(vim.wait(3000, function()
              return #vim.lsp.inlay_hint.get({bufnr=buf}) == 6
            end), 'hints did not return after re-enabling')
            vim.api.nvim_win_set_cursor(0, {1,4})
        """)
        request("nvim_input", "i")
        assert_cursor("value: ", "x")
        request("nvim_input", "<Esc>")
        print("parameter cursor, ordinary edits, type/unknown gravity, and hint toggle passed")
    finally:
        nvim.terminate()
        nvim.communicate(timeout=5)
