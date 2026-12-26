#!/usr/bin/env python3
"""A failed hidden LSP definition load must not bypass a swap on retry."""
import os
import tempfile
import sys
import time
from pathlib import Path

import pexpect


def pump(child, seconds=0.6):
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


def command(child, text, seconds=0.6):
    child.send(":" + text + "\r")
    return pump(child, seconds)


choice = sys.argv[1] if len(sys.argv) > 1 else "dirty"
assert choice in ("dirty", "clean")

with tempfile.TemporaryDirectory(prefix="nvim-lsp-swap-") as directory:
    root = Path(directory)
    target, source = root / "target.txt", root / "source.txt"
    target.write_text("original\nline two\n")
    source.write_text("source\n")
    env = dict(os.environ, TERM="xterm-256color", XDG_STATE_HOME=directory, XDG_CACHE_HOME=directory)

    def spawn(path):
        return pexpect.spawn("nvim", ["-i", "NONE", str(path)], env=env, encoding="utf-8",
                             timeout=10, dimensions=(35, 120))

    owner, guest = spawn(target), None
    try:
        pump(owner, 1)
        command(owner, "call setline(1,'unsaved') | preserve" if choice == "dirty" else "preserve")
        guest = spawn(source)
        pump(guest, 1)
        fixture = root / "setup.lua"
        fixture.write_text("""
local uri = vim.uri_from_fname(%r)
vim.lsp.buf.definition = function(opts)
  local position = {line=1, character=1}
  opts.on_list({ title='Definition', items=vim.lsp.util.locations_to_items({
    { uri=uri, range={start=position, ['end']=position} }
  }, 'utf-16') })
end
vim.api.nvim_exec_autocmds('LspAttach', {
  group='UserLsp', buffer=vim.api.nvim_get_current_buf(), data={client_id=-1}
})
""" % str(target))
        command(guest, "luafile " + str(fixture))
        for attempt in range(2):
            guest.send("gd")
            output = pump(guest, 1.3)
            if "Press ENTER" in output or "ATTENTION" in output:
                guest.send("\r")
                pump(guest)
            assert "E5108" not in output
            result = root / ("attempt-" + str(attempt))
            command(guest, "lua local b=vim.fn.bufnr('" + str(target) + "'); vim.fn.writefile({vim.fn.expand('%:p'),tostring(b>0 and vim.api.nvim_buf_is_loaded(b))},'" + str(result) + "')", 1)
            assert result.read_text().splitlines() == [str(source), "false"], result.read_text()
        assert owner.isalive() and target.read_text() == "original\nline two\n"
        # Explicit editor interaction must still expose the conflict and honor
        # the user's choice. Open read-only, then definition can navigate it.
        guest.send(f":edit {target}\r")
        guest.expect("Read-Only" if choice == "dirty" else r"\(L\)oad all clean")
        guest.send("o")
        pump(guest, 1)
        result = root / "readonly"
        command(guest, f"call writefile([expand('%:p'),string(&readonly)],'{result}')", 1)
        assert result.read_text().splitlines() == [str(target), "1"]
        assert owner.isalive() and target.read_text() == "original\nline two\n"
        print("LSP definition retries preserve the swap and explicit read-only choice")
    finally:
        if guest is not None:
            guest.close(force=True)
        owner.close(force=True)
