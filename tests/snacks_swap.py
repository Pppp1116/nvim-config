#!/usr/bin/env python3
"""Real swap prompts should not produce a scheduled Snacks traceback."""
import os
from pathlib import Path
import tempfile
import time

import pexpect


def pump(child, seconds=0.5):
    until = time.monotonic() + seconds
    output = ""
    while time.monotonic() < until:
        try:
            output += child.read_nonblocking(65536, 0.05)
        except pexpect.TIMEOUT:
            pass
        except pexpect.EOF:
            break
    return output


def command(child, text, seconds=0.5):
    child.send(":" + text + "\r")
    return pump(child, seconds)


def run(dirty):
    with tempfile.TemporaryDirectory(prefix="nvim-snacks-swap-") as directory:
        root = Path(directory)
        source, target = root / "source.txt", root / "target.txt"
        source.write_text("source\n")
        target.write_text("target\n")
        env = dict(os.environ, TERM="xterm-256color",
                   XDG_STATE_HOME=directory, XDG_CACHE_HOME=directory)

        def spawn(path):
            return pexpect.spawn("nvim", ["-i", "NONE", str(path)], env=env,
                                 cwd=directory, encoding="utf-8", timeout=10,
                                 dimensions=(35, 136))

        owner, guest = spawn(target), None
        try:
            pump(owner)
            command(owner, "call setline(1,'unsaved') | preserve" if dirty else "preserve")
            guest = spawn(source)
            pump(guest)
            command(guest, "call cursor(1,3)")
            prompt = "Read-Only" if dirty else r"\(L\)oad all clean"
            result = root / "result"

            def select(keys, choice):
                if keys == "  ":
                    guest.send(keys)
                    pump(guest)
                else:
                    command(guest, "lua require('snacks').picker.files()")
                guest.send("target")
                pump(guest)
                guest.send("\r")
                guest.expect(prompt)
                guest.send(choice)
                output = pump(guest, 1)
                assert "vim.schedule callback:" not in output and "stack traceback:" not in output, output

            for keys in ("  ", "files"):
                select(keys, "q")
                command(guest, f"lua local b=vim.fn.bufnr('{target}'); vim.fn.writefile({{vim.fn.expand('%:p'),tostring(b>0 and vim.api.nvim_buf_is_loaded(b)),tostring(vim.fn.col('.'))}},'{result}')")
                assert result.read_text().splitlines() == [str(source), "false", "3"]
            select("  ", "o")
            command(guest, f"call writefile([expand('%:p'),string(&readonly)],'{result}')")
            assert result.read_text().splitlines() == [str(target), "1"]
            guest.sendcontrol("o")
            pump(guest)
            command(guest, f"call writefile([expand('%:p')],'{result}')")
            assert result.read_text().splitlines() == [str(source)]
            assert owner.isalive() and target.read_text() == "target\n"
        finally:
            if guest is not None:
                guest.close(force=True)
            owner.close(force=True)


if __name__ == "__main__":
    run(True)
    run(False)
    print("Snacks clean/dirty swap prompts, cancellation, read-only and history passed")
