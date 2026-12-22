#!/usr/bin/env python3
"""Check actual UI-grid cursor placement with native inlay hint rendering.

Run with Neovim 0.12 on PATH and Python msgpack installed.
Use --full-config with an isolated XDG config/data environment containing pinned plugins.
"""
import os
import sys
from pathlib import Path
import subprocess
import tempfile
import msgpack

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
            local buf = vim.api.nvim_get_current_buf()
            local h = vim.lsp.inlay_hint
            vim.lsp.get_clients = function() return {} end
            vim.lsp.get_client_by_id = function() return {offset_encoding='utf-16'} end
            h.enable(true, {bufnr=buf})
            h.on_inlayhint(nil, {
                {position={line=0,character=4}, label='value:', kind=2, paddingRight=true},
                {position={line=0,character=7}, label={{value='other:'}}, kind=2, paddingRight=true},
                {position={line=1,character=5}, label=': i32', kind=1},
                {position={line=1,character=8}, label=' unknown'},
                {position={line=2,character=4}, label='arg:', kind=2, paddingRight=true},
                {position={line=2,character=4}, label='type:', kind=1, paddingRight=true},
            }, {bufnr=buf, client_id=1, version=vim.lsp.util.buf_versions[buf]})
            vim.api.nvim_win_set_cursor(0, {1,4})
        """)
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
            return vim.api.nvim_buf_get_extmarks(0,
              vim.api.nvim_get_namespaces()['nvim.lsp.inlayhint'], 0, -1, {details=true})
        """)
        assert len(marks) == 6, marks
        assert [mark[3]["right_gravity"] for mark in marks[:4]] == [False, False, True, True], marks
        assert sorted(mark[3]["right_gravity"] for mark in marks[4:]) == [False, True], marks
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
        assert "i32" not in screen_line(), screen_line()
        print("parameter cursor, ordinary edits, type/unknown gravity, and hint toggle passed")
    finally:
        nvim.terminate()
        nvim.communicate(timeout=5)
