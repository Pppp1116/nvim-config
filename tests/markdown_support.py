#!/usr/bin/env python3
"""Exercise Markdown rendering with the full config and real UI events.

Run with pinned plugins installed, Neovim 0.13 on PATH and Python msgpack.
"""
import os
from pathlib import Path
import subprocess
import tempfile

import msgpack

with tempfile.TemporaryDirectory(prefix="nvim-markdown-") as directory:
    root = Path(directory)
    content = ["# Archive design", "", "- [ ] Verify", "", "| Field | Size |",
               "| --- | --- |", "| ID | 8 |", "", "```rust", "let x = 1;", "```"]
    (root / "notes.md").write_text("\n".join(content) + "\n")
    (root / "source.lua").write_text("return true\n")
    proc = subprocess.Popen(
        ["nvim", "--headless", "--embed", "-i", "NONE", str(root / "source.lua")],
        env=dict(os.environ, XDG_STATE_HOME=directory, XDG_CACHE_HOME=directory),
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
        request("nvim_ui_attach", 90, 24, {"ext_linegrid": True})
        lua("""
            assert(not vim.wo.wrap)
            assert(not package.loaded['render-markdown'], 'renderer loaded in source code')
            _G.docs_state = function()
              local buf = vim.api.nvim_create_buf(false, true)
              require('blink.cmp.lib.window.docs').render_detail_and_documentation({
                bufnr = buf, documentation = {kind = 'markdown', value = '# Docs\\n\\n```rust\\nlet x = 1;\\n```'},
                max_width = 60, use_treesitter_highlighting = true,
              })
              local ns = require('blink.cmp.config').appearance.highlight_ns
              local marks = vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, {details = true})
              vim.api.nvim_buf_delete(buf, {force = true})
              return marks
            end
            _G.before_docs = docs_state()
            assert(#before_docs > 0, 'Blink docs are not highlighted')
        """)
        request("nvim_command", "edit " + str(root / "notes.md"))
        lua("""
            assert(vim.wo.wrap and vim.wo.linebreak, 'Markdown should soft-wrap')
            assert(#require('render-markdown.state').validate() == 0, 'invalid plugin options')
            _G.md = vim.api.nvim_get_current_buf()
            _G.ns = vim.api.nvim_get_namespaces()['render-markdown.nvim']
            _G.marks = function(buf) return vim.api.nvim_buf_get_extmarks(buf or md, ns, 0, -1, {details=true}) end
            vim.api.nvim_win_set_cursor(0, {2, 0})
        """)
        request('nvim_command', 'redraw!')
        lua("""
            assert(vim.wait(2000, function() return #marks() > 5 end))
            assert(vim.wo.conceallevel == 3)
            assert(vim.wait(2000, function()
              local found = {}
              for _, mark in ipairs(marks()) do
                found[mark[2]] = true
              end
              return found[0] and found[2] and found[4] and found[9]
            end), 'Missing heading, checkbox, table or code rendering: ' .. vim.inspect(marks()))
            assert(vim.deep_equal(docs_state(), before_docs), 'Blink docs highlighting changed')
        """)
        request("nvim_input", "i")
        lua("""
            assert(vim.wait(2000, function() return vim.api.nvim_get_mode().mode == 'i' and #marks() == 0 end))
            assert(vim.wo.conceallevel == 0, 'Insert mode did not reveal raw syntax')
        """)
        request("nvim_input", "<Esc>")
        lua("""
            assert(vim.wait(2000, function() return vim.api.nvim_get_mode().mode == 'n' and #marks() > 5 end))
            assert(vim.deep_equal(vim.api.nvim_buf_get_lines(md,0,-1,false), ...), 'rendering modified Markdown')
            assert(not vim.bo.modified)
        """, content)
        request("nvim_command", "normal! v")
        lua("assert(vim.wait(2000,function() return vim.api.nvim_get_mode().mode == 'v' and #marks() == 0 end))")
        request("nvim_input", "<Esc>")
        lua("""
            vim.cmd('RenderMarkdown toggle')
            assert(vim.wait(2000,function() return #marks() == 0 end))
            vim.cmd('RenderMarkdown toggle')
            assert(vim.wait(2000,function() return #marks() > 5 end))
            local hover, win = vim.lsp.util.open_floating_preview({'# Documentation', '', '```rust', 'let x = 1;', '```'}, 'markdown', {})
            vim.wait(200)
            assert(#marks(hover) == 0, 'plugin attached to LSP documentation')
            assert(vim.wo[win].conceallevel == 2, 'native documentation conceal changed')
            vim.api.nvim_win_close(win, true)
        """)
        request("nvim_command", "edit " + str(root / "source.lua"))
        lua("assert(not vim.wo.wrap and vim.wo.conceallevel == 0 and #marks(vim.api.nvim_get_current_buf()) == 0)")
        print("Markdown rendering, raw editing, toggle, source and documentation isolation passed")
    finally:
        proc.terminate()
        proc.wait(timeout=5)
