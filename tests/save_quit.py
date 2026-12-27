#!/usr/bin/env python3
"""Exercise Ctrl+Z through Neovim's actual terminal input, including a failed save."""
import os
from pathlib import Path
import tempfile
import time

import pexpect


def pump(child, seconds=0.3):
    until = time.monotonic() + seconds
    text = ""
    while time.monotonic() < until:
        try:
            text += child.read_nonblocking(65536, 0.05)
        except pexpect.TIMEOUT:
            pass
        except pexpect.EOF:
            break
    return text


def command(child, text, delay=0.4):
    child.send(":" + text + "\r")
    return pump(child, delay)


with tempfile.TemporaryDirectory(prefix="nvim-save-quit-") as directory:
    root = Path(directory)
    for mode in ("normal", "insert", "visual", "blocked"):
        run = root / mode
        run.mkdir()
        first, second = run / "first.txt", run / "second.txt"
        first.write_text("original\n")
        second.write_text("original\n")
        env = dict(os.environ, TERM="xterm-256color",
                   XDG_STATE_HOME=str(run / "state"), XDG_CACHE_HOME=str(run / "cache"))
        child = pexpect.spawn("nvim", ["-i", "NONE", str(first)], env=env,
                              encoding="utf-8", timeout=10, dimensions=(35, 120))
        try:
            pump(child, 0.7)
            command(child, "call setline(1, 'first edited')")
            command(child, "edit " + str(second))
            command(child, "call setline(1, 'second edited')")
            if mode == "insert":
                child.send("A in insert")
            elif mode == "visual":
                child.send("V")
            elif mode == "blocked":
                command(child, "enew | call setline(1, 'unnamed unsaved')")
            pump(child, 0.3)
            child.sendcontrol("z")
            if mode == "blocked":
                child.expect("No file name")
                assert child.isalive(), "save-and-quit exited despite the unnamed modified buffer"
                # Confirm the text survives the failed save, not just the process.
                child.send("\r")
                command(child, "call writefile([getline(1), string(&modified)], '" + str(run / "survived") + "')")
                assert (run / "survived").read_text().splitlines() == ["unnamed unsaved", "1"]
                child.send(":qa!\r")
                child.expect(pexpect.EOF)
            else:
                child.expect(pexpect.EOF)
                child.close()
                assert child.exitstatus == 0, (mode, child.exitstatus)
                assert first.read_text() == "first edited\n", mode
                expected = "second edited in insert\n" if mode == "insert" else "second edited\n"
                assert second.read_text() == expected, (mode, second.read_text())
        finally:
            if child.isalive():
                child.close(force=True)
        print(f"Ctrl+Z {mode} passed")
