#!/usr/bin/env python3
"""Exercise Oil's real save path with a multi-document file-operation edit."""
import os
import sys
import tempfile
import time
from pathlib import Path
import pexpect

def pump(child, seconds=0.6):
    until = time.monotonic() + seconds
    text = ""
    while time.monotonic() < until:
        try: text += child.read_nonblocking(65536, 0.05)
        except pexpect.TIMEOUT: pass
        except pexpect.EOF: break
    return text

def command(child, text, seconds=0.6):
    child.send(":" + text + "\r")
    return pump(child, seconds)

choice = sys.argv[1] if len(sys.argv) > 1 else "dirty"
assert choice in ("dirty", "readonly", "edit", "clean", "stale", "resource")

with tempfile.TemporaryDirectory(prefix="oil-swap-") as directory:
    root = Path(directory)
    for name in ("before.rs", "first.rs", "dirty.rs"):
        (root / name).write_text("original\n")
    env = dict(os.environ, TERM="xterm-256color",
               XDG_STATE_HOME=str(root / "state"), XDG_CACHE_HOME=str(root / "cache"))
    def spawn(*args):
        return pexpect.spawn("nvim", list(args), env=env, encoding="utf-8", timeout=10,
                             dimensions=(35, 120))
    owner = spawn(str(root / "dirty.rs"))
    guest = None
    try:
        pump(owner, 1)
        if choice in ("dirty", "stale"):
            command(owner, "call setline(1,'unsaved') | preserve")
        else:
            command(owner, "preserve")
        if choice == "stale":
            owner.kill(9)
            owner.expect(pexpect.EOF)
        # No real language server required: exercise Oil's actual request, response,
        # apply_workspace_edit and mutator path with a synthetic willRenameFiles reply.
        setup = root / "setup.lua"
        setup.write_text("""
local root = vim.fn.getcwd()
local old_clients = vim.lsp.get_clients
vim.lsp.get_clients = function(opts)
  if not opts or opts.method ~= 'workspace/willRenameFiles' then return old_clients(opts) end
  return {{
    offset_encoding = 'utf-16',
    workspace_folders = {{ uri = vim.uri_from_fname(root) }},
    server_capabilities = { workspace = { fileOperations = { willRename = {
      filters = {{ scheme = 'file', pattern = { glob = '**/*.rs' } }},
    }}}},
    request_sync = function()
      local docs = {}
      for _, name in ipairs({'first.rs', 'dirty.rs'}) do
        table.insert(docs, {
          textDocument = { uri = vim.uri_from_fname(root .. '/' .. name), version = vim.NIL },
          edits = {{ range = { start = {line = 0, character = 0}, ['end'] = {line = 0, character = 8} }, newText = 'updated' }},
        })
      end
      return { result = { documentChanges = docs } }
    end,
  }}
end
_G.stage = function()
  local oil = require('oil')
  for row = 1, vim.api.nvim_buf_line_count(0) do
    local entry = oil.get_entry_on_line(0,row)
    if entry and entry.name == 'before.rs' then
      local line = vim.api.nvim_buf_get_lines(0,row-1,row,false)[1]
      vim.api.nvim_buf_set_lines(0,row-1,row,false,{(line:gsub('before.rs','after.rs'))})
      oil.save({confirm=false}, function(err)
        vim.fn.writefile({err or 'ok'}, root .. '/result')
      end)
      return
    end
  end
  error('entry missing')
end
require('oil').open(root)
""")
        if choice == "resource":
            setup.write_text(setup.read_text().replace("local docs = {}", "local docs = {{ kind = 'create', uri = vim.uri_from_fname(root .. '/resource.rs') }}"))
        guest = spawn()
        pump(guest, 1)
        command(guest, f"cd {root} | luafile {setup}", 1.5)
        guest.send(":lua stage()\r")
        output = pump(guest, 2)
        # Hidden buffer loading reports E325 without offering the interactive
        # choices. Resolve it explicitly in the normal editor if desired.
        if "Read-Only" in output:
            guest.send("q")
            output += pump(guest, 1.5)
        assert "E5108" not in output, output
        assert (root / "result").is_file(), "Oil save failed to call back/unlock"
        if choice == "resource":
            assert "resource operation" in (root / "result").read_text()
            assert not (root / "resource.rs").exists() and (root / "before.rs").exists()
            print("Oil rejected mixed resource/text workspace edit before applying any operation")
            sys.exit(0)
        assert any(err in (root / "result").read_text() for err in ("Swap conflict", "Cannot safely edit"))
        assert (root / "before.rs").exists() and not (root / "after.rs").exists()
        command(guest, "lua local b=vim.fn.bufnr('first.rs'); vim.fn.writefile({tostring(b>0 and vim.bo[b].modified),tostring(vim.bo.modifiable)},'state-result')")
        assert (root / "state-result").read_text().splitlines() == ["false","true"]
        assert (root / "dirty.rs").read_text() == "original\n"
        if choice == "stale":
            print("Oil canceled safely with stale dirty swap")
            sys.exit(0)
        assert owner.isalive()
        if choice in ("clean", "dirty"):
            command(guest, "lua stage()", 2)
            assert any(err in (root / "result").read_text() for err in ("Swap conflict", "Cannot safely edit")), (root / "result").read_text()
            assert (root / "before.rs").exists() and not (root / "after.rs").exists()
        if choice in ("readonly", "edit"):
            # After the failed hidden load, normal open must still present
            # the real swap prompt rather than silently bypassing it.
            guest.send(f":edit {root / 'dirty.rs'}\r")
            guest.expect("Swap conflict")
            guest.send("o" if choice == "readonly" else "e")
            pump(guest, 1)
            command(guest, f"cd {root} | luafile {setup}", 1.5)
            command(guest, "lua stage()", 2)
            if choice == "edit":
                assert (root / "result").read_text().strip() == "ok"
                assert (root / "after.rs").exists() and not (root / "before.rs").exists()
                assert owner.isalive() and (root / "dirty.rs").read_text() == "original\n"
                print("Oil respects explicit edit-disk choice; rename succeeded")
                sys.exit(0)
            assert "Cannot safely edit" in (root / "result").read_text()
            assert (root / "before.rs").exists() and not (root / "after.rs").exists()
            command(guest, "lua local b=vim.fn.bufnr('dirty.rs'); vim.fn.writefile({tostring(vim.bo[b].modified),tostring(vim.bo[b].readonly)},'readonly-result')")
            assert (root / "readonly-result").read_text().splitlines() == ["false","true"]
            command(guest, "lua vim.api.nvim_buf_delete(vim.fn.bufnr('dirty.rs'), {force=true})")
        command(owner, "qa!")
        command(guest, "lua stage()", 2)
        assert (root / "result").read_text().strip() == "ok"
        assert not (root / "before.rs").exists() and (root / "after.rs").exists()
        command(guest, "lua vim.fn.writefile({vim.api.nvim_buf_get_lines(vim.fn.bufnr('first.rs'),0,1,false)[1],vim.api.nvim_buf_get_lines(vim.fn.bufnr('dirty.rs'),0,1,false)[1]},'edit-result')")
        assert (root / "edit-result").read_text().splitlines() == ["updated","updated"]
        assert (root / "first.rs").read_text() == "original\n"
        print("Oil cancellation, intact documents, unlock and successful retry passed")
    finally:
        if guest is not None: guest.close(force=True)
        owner.close(force=True)
