#!/usr/bin/env python3
"""Definition jumps must expose real swap choices without disrupting navigation."""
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
    live = os.environ.get("NVIM_TEST_REAL_RUST") == "1"
    if live:
        (root / "src").mkdir()
        (root / "Cargo.toml").write_text('[package]\nname = "swap-jump"\nversion = "0.1.0"\nedition = "2024"\n')
        target, source = root / "src" / "target.rs", root / "src" / "main.rs"
        target_text = "// original\npub fn greet() {}\n"
        source.write_text("mod target;\nuse target::greet;\nfn main() { greet(); }\n")
    else:
        target, source = root / "target.txt", root / "source.txt"
        target_text = "original\nline two\n"
        source.write_text("source\n")
    target.write_text(target_text)
    env = dict(os.environ, TERM="xterm-256color", XDG_STATE_HOME=directory, XDG_CACHE_HOME=directory)

    def spawn(path):
        return pexpect.spawn("nvim", ["-i", "NONE", str(path)], env=env, encoding="utf-8",
                             timeout=20, cwd=str(root), dimensions=(35, 120))

    owner, guest = spawn(target), None
    try:
        pump(owner, 1)
        command(owner, "call setline(1,'// unsaved') | preserve" if choice == "dirty" else "preserve")
        guest = spawn(source)
        pump(guest, 1)
        fixture = root / "setup.lua"
        fixture.write_text("""
local uri = vim.uri_from_fname(%r)
require('navigation_history').request_locations = function(_, _, _, on_list)
  local position = {line=1, character=1}
  local result = { title='Definition', items=vim.lsp.util.locations_to_items({
    { uri=uri, range={start=position, ['end']=position} }
  }, 'utf-16') }
  vim.schedule(function() on_list(result) end)
end
vim.api.nvim_exec_autocmds('LspAttach', {
  group='UserLsp', buffer=vim.api.nvim_get_current_buf(), data={client_id=-1}
})
""" % str(target))
        if live:
            # Wait for the real server to resolve the function before testing
            # the editor interaction; initial indexing is asynchronous.
            ready = root / "ready"
            guest.send(f":lua vim.api.nvim_win_set_cursor(0,{{3,12}}); local ready=vim.wait(30000,function() local c=vim.lsp.get_clients({{bufnr=0,name='rust-analyzer'}})[1]; if not c or not c.initialized then return false end; local r=c:request_sync('textDocument/definition',vim.lsp.util.make_position_params(0,c.offset_encoding),1000,0); return r and r.result and #r.result>0 end,200); vim.fn.writefile({{tostring(ready)}},'{ready}')\r")
            until = time.monotonic() + 40
            while not ready.exists() and time.monotonic() < until:
                pump(guest, 0.3)
            assert ready.exists() and ready.read_text().strip() == "true", "rust-analyzer did not resolve greet"
        else:
            command(guest, "luafile " + str(fixture))
        if not live:
            # Search previews and rejected selections must not load a dirty
            # target or move the cursor in the source file.
            command(guest, "call cursor(1,3)")
            guest.send(" fg")
            pump(guest, 0.5)
            guest.send("line two")
            pump(guest, 0.8)
            guest.send("\r")
            guest.expect("Read-Only" if choice == "dirty" else r"\(L\)oad all clean")
            guest.send("q")
            pump(guest, 0.8)
            result = root / "search-cancel"
            command(guest, f"lua local b=vim.fn.bufnr('{target}'); vim.fn.writefile({{vim.fn.expand('%:p'),tostring(b>0 and vim.api.nvim_buf_is_loaded(b)),tostring(vim.fn.col('.'))}},'{result}')", 1)
            assert result.read_text().splitlines() == [str(source), "false", "3"], result.read_text()
        for attempt in range(2):
            guest.send("gd")
            guest.expect("Read-Only" if choice == "dirty" else r"\(L\)oad all clean")
            guest.send("q")
            output = pump(guest, 1)
            assert "E5108" not in output and "Open " + str(target) not in output
            result = root / ("attempt-" + str(attempt))
            command(guest, "lua local b=vim.fn.bufnr('" + str(target) + "'); vim.fn.writefile({vim.fn.expand('%:p'),tostring(b>0 and vim.api.nvim_buf_is_loaded(b))},'" + str(result) + "')", 1)
            assert result.read_text().splitlines() == [str(source), "false"], result.read_text()
        assert owner.isalive() and target.read_text() == target_text
        # The third gd should itself allow a read-only jump.
        guest.send("gd")
        guest.expect("Read-Only" if choice == "dirty" else r"\(L\)oad all clean")
        guest.send("o")
        pump(guest, 1)
        result = root / "readonly"
        command(guest, f"call writefile([expand('%:p'),string(&readonly),string(line('.')),string(col('.'))],'{result}')", 1)
        assert result.read_text().splitlines() == [str(target), "1", "2", "8" if live else "2"]
        assert owner.isalive() and target.read_text() == target_text
        guest.sendcontrol("o")
        pump(guest)
        command(guest, f"call writefile([expand('%:p')],'{result}')")
        assert result.read_text().splitlines() == [str(source)]
        guest.send("\x1b[105;5u")  # extended Ctrl-I, distinct from Tab
        pump(guest)
        command(guest, f"call writefile([expand('%:p'),string(&readonly)],'{result}')")
        assert result.read_text().splitlines() == [str(target), "1"]
        print("LSP swap prompts, cancellation, read-only jump, back/forward passed")
    finally:
        if guest is not None:
            guest.close(force=True)
        owner.close(force=True)
