#!/usr/bin/env python3
"""Exercise the real swap prompt in two Neovim TUIs (requires pexpect)."""

import os
from pathlib import Path
import tempfile
import time
import pexpect


def pump(child, seconds=0.6):
    deadline = time.monotonic() + seconds
    output = ""
    while time.monotonic() < deadline:
        try:
            output += child.read_nonblocking(65536, 0.05)
        except pexpect.TIMEOUT:
            pass
        except pexpect.EOF:
            break
    return output


def command(child, text, seconds=0.6):
    child.send(":" + text + "\r")
    return pump(child, seconds)


def spawn(*args):
    return pexpect.spawn("nvim", list(args), env=env, encoding="utf-8",
                         timeout=8, dimensions=(35, 120))


def compact(child):
    child.expect("Swap conflict")
    child.expect("clean conflicts this session")


with tempfile.TemporaryDirectory(prefix="nvim-swap-conflict-") as directory:
    root = Path(directory)
    paths = [root / (name + ".txt") for name in ("a", "b", "c", "dirty")]
    for path in paths:
        path.write_text("original\nline two\n")
    env = dict(os.environ, TERM="xterm-256color",
               XDG_STATE_HOME=str(root / "state"), XDG_CACHE_HOME=str(root / "cache"))
    owner = spawn(str(paths[0]))
    guest = None
    try:
        pump(owner, 1)
        command(owner, "preserve")
        for path in paths[1:]:
            command(owner, f"edit {path} | preserve")
        command(owner, "call setline(1,'unsaved') | preserve")

        guest = spawn(str(paths[0]))
        compact(guest)
        guest.send("l")
        pump(guest, 1.3)
        command(guest, f"edit {paths[1]}", 1.3)
        command(guest, f"call writefile([expand('%:p')],'{root}/opened')", 1.3)
        assert (root / "opened").read_text().strip() == str(paths[1])
        guest.send(f":edit {paths[3]}\r")
        guest.expect("Read-Only")
        guest.send("o")
        pump(guest, 1)
        command(guest, "SwapAsk")
        guest.send(f":edit {paths[2]}\r")
        compact(guest)
        guest.send("q")
        pump(guest)
        command(guest, "qa!")
        guest.close()
        guest = None

        # A dirty swap follows the native path, including the E325 raised
        # through vim.cmd.edit. The terminal mapping must handle that safely.
        guest = spawn()
        pump(guest, 1)
        command(guest, "lua vim.fn.jobstart({'sh','-c',[[printf 'error: test\\n --> "
                + str(paths[3]) + ":2:2\\n'; read line]]},{term=true})", 1)
        guest.send("jk")
        pump(guest)
        guest.send("gggd")
        guest.expect("Read-Only")
        guest.send("q")
        assert "E5108" not in pump(guest, 1.3)
        command(guest, f"call writefile([&buftype],'{root}/kind')", 1)
        assert (root / "kind").read_text().strip() == "terminal"
        guest.send("gggd")
        guest.expect("Read-Only")
        guest.send("e")
        assert "E5108" not in pump(guest, 1.3)
        command(guest, f"call writefile([expand('%:p'),line('.'),col('.')],'{root}/jumped')", 1)
        assert (root / "jumped").read_text().splitlines() == [str(paths[3]), "2", "2"]
        assert owner.isalive() and all(path.read_text() == "original\nline two\n" for path in paths)
        print("Swap session choice, dirty prompt, reset and terminal gd passed")
    finally:
        if guest is not None:
            guest.close(force=True)
        owner.send(":qa!\r")
        owner.expect(pexpect.EOF)
        owner.close()
