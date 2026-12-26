#!/usr/bin/env python3
"""Check real, spaced surround input in a Neovim TUI (requires pexpect).

Use the full config with pinned plugins. Immediate feedkeys cannot reproduce
a mapping timeout between s and a.
"""
import json
from pathlib import Path
import tempfile
import time

import pexpect


def check(directory, name, initial, keys, expected, cursor=None):
    source = directory / (name + ".lua")
    source.write_text("\n".join(initial) + "\n")
    result = directory / (name + ".json")
    editor = pexpect.spawn("nvim", ["-i", "NONE", str(source)],
                           encoding="utf-8", timeout=5, dimensions=(24, 90))

    def press(key, pause=0.30):
        editor.send(key)
        time.sleep(pause)
        try:
            while True:
                editor.read_nonblocking(4096, timeout=0.05)
        except pexpect.TIMEOUT:
            pass

    try:
        # The TUI starts asynchronously; wait for its first buffer to display.
        editor.expect_exact(source.name)
        time.sleep(0.35)
        for key in keys:
            # Pause beyond timeoutlen for the surround prefix itself.
            press(key, pause=0.45 if key == "s" else 0.30)
        # Capture state without writing to the source file.
        press("\x1b")
        press(':lua vim.fn.writefile({vim.json.encode({lines=vim.api.nvim_buf_get_lines(0,0,-1,false),'
              'pos=vim.api.nvim_win_get_cursor(0), timeout=vim.o.timeoutlen})},'
              + json.dumps(str(result)) + ')\r')
        assert result.exists(), f"{name}: editor did not return to Normal mode"
        state = json.loads(result.read_text())
        assert state["timeout"] == 300, f"{name}: global mapping timeout changed"
        assert state["lines"] == expected, (name, state)
        if cursor is not None:
            assert state["pos"] == cursor, (name, state)
    finally:
        editor.close(force=True)


with tempfile.TemporaryDirectory(prefix="nvim-surround-") as root:
    directory = Path(root)
    check(directory, "slow-function", ["hello world"],
          ["s", "a", "i", "w", "f", "foo\r"], ["foo(hello) world"])
    check(directory, "cancel-prefix", ["hello world"], ["s", "\x1b"], ["hello world"])
    check(directory, "cancel-surround", ["hello world"], ["s", "a", "iw", "\x1b"], ["hello world"])
    check(directory, "find-right", ["foo(word)"], ["0llll", "s", "f", ")"], ["foo(word)"], [1, 8])
    check(directory, "find-left", ["foo(word)"], ["0llll", "s", "F", ")"], ["foo(word)"], [1, 3])
    check(directory, "replace", ["foo(word)"], ["0llll", "s", "r", ")", "]"], ["foo[word]"])
    check(directory, "delete", ["foo[word]"], ["0llll", "s", "d", "]"], ["fooword"])
    for name, selection, expected in (
        ("character", "ve", ["(hello) world", "other line"]),
        ("line", "Vj", ["(hello world", "other line)"]),
        ("block", "\x16lj", ["(hello world", "ot)her line"]),
    ):
        check(directory, name, ["hello world", "other line"], [selection, "s", "a", ")"], expected)
print("Timed Normal and Visual surround prefix passed")
