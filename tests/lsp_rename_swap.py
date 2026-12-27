#!/usr/bin/env python3
"""A real LSP rename reply cannot partially modify files on swap conflict."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import pexpect


def server(root):
    while True:
        length = None
        while True:
            header = sys.stdin.buffer.readline()
            if not header:
                return
            if header in (b"\r\n", b"\n"):
                break
            if header.lower().startswith(b"content-length:"):
                length = int(header.split(b":", 1)[1])
        request = json.loads(sys.stdin.buffer.read(length))
        method = request.get("method")
        if method == "exit":
            return
        if "id" not in request:
            continue
        result = None
        if method == "initialize":
            result = {"capabilities": {"textDocumentSync": 1, "renameProvider": True}}
        elif method == "textDocument/rename":
            result = {"documentChanges": [
                {"textDocument": {"uri": (root / name).as_uri(), "version": None},
                 "edits": [{"range": {"start": {"line": 0, "character": 0},
                                      "end": {"line": 0, "character": 8}}, "newText": request["params"]["newName"]}]}
                for name in ("source.txt", "conflict.txt")]}
        payload = json.dumps({"jsonrpc": "2.0", "id": request["id"], "result": result}).encode()
        sys.stdout.buffer.write(f"Content-Length: {len(payload)}\r\n\r\n".encode() + payload)
        sys.stdout.buffer.flush()


if "--server" in sys.argv:
    server(Path(sys.argv[-1]))
    sys.exit(0)

with tempfile.TemporaryDirectory(prefix="nvim-rename-swap-") as directory:
    root = Path(directory)
    source, target = root / "source.txt", root / "conflict.txt"
    source.write_text("original\n")
    target.write_text("original\n")
    nested = root / "dir$HOME" / "nested.txt"
    nested.parent.mkdir()
    nested.write_text("original\n")
    env = dict(os.environ, XDG_STATE_HOME=directory, XDG_CACHE_HOME=directory, TERM="xterm-256color")
    owner = pexpect.spawn("nvim", ["-i", "NONE", str(target)], env=env, encoding="utf-8", timeout=10)
    try:
        # Keep a genuine dirty swap owned by another live process.
        time.sleep(0.7)
        owner.send(":call setline(1,'unsaved') | preserve\r")
        time.sleep(0.5)
        # The owner also holds an unopened-in-guest dirty descendant of a
        # directory that a later workspace resource operation targets.
        owner.send(":hide edit " + str(nested).replace("$", "\\$") + " | call setline(1,'unsaved nested') | preserve\r")
        time.sleep(0.5)
        script = root / "rename.lua"
        script.write_text("""
local root, peer, python = %s, %s, %s
local api = vim.api
vim.cmd.edit(root .. '/source.txt')
local source = api.nvim_get_current_buf()
local id = assert(vim.lsp.start({name='swap-rename-fixture', cmd={python,peer,'--server',root},root_dir=root}))
assert(vim.wait(5000, function() local c=vim.lsp.get_client_by_id(id); return c and c.initialized end))
local client = vim.lsp.get_client_by_id(id)
local notices = {}
vim.notify = function(message) notices[#notices+1] = tostring(message) end
vim.ui.input = function(_, callback) callback('updated') end
local function rename()
  notices = {}
  api.nvim_feedkeys(vim.keycode(' rn'), 'xt', false)
  vim.wait(1500, function() return #notices > 0 or vim.bo[source].modified end)
end
local function conflict_buf()
  return vim.fn.bufnr(root .. '/conflict.txt')
end
local function original_source()
  return api.nvim_buf_get_lines(source,0,1,false)[1] == 'original' and not vim.bo[source].modified
end
for _ = 1, 2 do
  rename()
  local conflict = conflict_buf()
  assert(original_source() and conflict > 0 and not api.nvim_buf_is_loaded(conflict)
    and table.concat(notices,' '):find('Swap conflict',1,true), vim.inspect({
      source=api.nvim_buf_get_lines(source,0,1,false),notices=notices,modified=vim.bo[source].modified,
      conflict=conflict,loaded=conflict>0 and api.nvim_buf_is_loaded(conflict)}))
end

-- The server-initiated handler must also reject the entire text-only edit.
local docs = {}
for _, name in ipairs({'source.txt','conflict.txt'}) do
  docs[#docs+1] = { textDocument={uri=vim.uri.from_fname(root .. '/' .. name),version=vim.NIL},
    edits={{range={start={line=0,character=0},['end']={line=0,character=8}},newText='updated'}} }
end
local result = client.handlers['workspace/applyEdit'](nil, {edit={documentChanges=docs}}, {client_id=id})
assert(result.applied == false and result.failureReason:find('Swap conflict',1,true))
assert(original_source() and not api.nvim_buf_is_loaded(conflict_buf()))

-- Code actions use the utility directly, and must fail before any edits.
local applied, reason = pcall(vim.lsp.util.apply_workspace_edit, {documentChanges=docs}, client.offset_encoding)
assert(not applied and tostring(reason):find('Swap conflict',1,true))
assert(original_source() and not api.nvim_buf_is_loaded(conflict_buf()))

-- A resource operation in the same edit must not bypass text preflight.
local mixed = vim.deepcopy(docs)
local new_path = root .. '/generated.txt'
mixed[#mixed+1] = {kind='create',uri=vim.uri.from_fname(new_path)}
local mixed_ok, mixed_reason = pcall(vim.lsp.util.apply_workspace_edit, {documentChanges=mixed}, client.offset_encoding)
assert(not mixed_ok and tostring(mixed_reason):find('Swap conflict',1,true))
assert(original_source() and vim.fn.filereadable(new_path) == 0)

-- A recursive directory operation has to check swaps even for descendants
-- that this guest has never loaded.
local nested_dir = root .. '/dir$HOME'
local nested_file = nested_dir .. '/nested.txt'
assert(vim.fn.bufnr(nested_file) < 0)
for _, operation in ipairs({
  {kind='delete',uri=vim.uri.from_fname(nested_dir), options={recursive=true}},
  {kind='rename',oldUri=vim.uri.from_fname(nested_dir),newUri=vim.uri.from_fname(root .. '/renamed')},
}) do
  local ok, err = pcall(vim.lsp.util.apply_workspace_edit, {documentChanges={operation}}, client.offset_encoding)
  assert(not ok and tostring(err):find('Swap conflict',1,true), tostring(err))
  assert(vim.fn.readfile(nested_file)[1] == 'original')
end

-- Once the user explicitly chooses disk, retry the same rename successfully.
-- This test-owned swap is dirty; only the disposable guest makes this choice.
api.nvim_create_autocmd('SwapExists',{once=true,callback=function() vim.v.swapchoice='e' end})
pcall(vim.cmd.edit, root .. '/conflict.txt')
assert(api.nvim_get_current_buf() == conflict_buf() and not vim.bo.readonly)
vim.cmd.buffer(tostring(source))
rename()
assert(vim.bo[source].modified and api.nvim_buf_get_lines(source,0,1,false)[1] == 'updated')
assert(vim.bo[conflict_buf()].modified and api.nvim_buf_get_lines(conflict_buf(),0,1,false)[1] == 'updated')
local deleted = pcall(vim.lsp.util.apply_workspace_edit, {documentChanges={{kind='delete',uri=vim.uri.from_fname(root .. '/source.txt')}}}, client.offset_encoding)
assert(not deleted and original_source() == false and vim.fn.filereadable(root .. '/source.txt') == 1)
-- A legitimate create followed by an edit still uses protocol ordering.
local new_uri = vim.uri.from_fname(new_path)
vim.lsp.util.apply_workspace_edit({documentChanges={
  {kind='create',uri=new_uri},
  {textDocument={uri=new_uri,version=vim.NIL},edits={{range={start={line=0,character=0},['end']={line=0,character=0}},newText='created'}}},
}},client.offset_encoding)
assert(api.nvim_buf_get_lines(vim.uri.to_buf(new_uri),0,1,false)[1] == 'created')
vim.cmd('qa!')
""" % (json.dumps(str(root)), json.dumps(str(Path(__file__).resolve())), json.dumps(sys.executable)))
        proc = subprocess.run(["nvim", "--headless", "-i", "NONE", "-c", f"luafile {script}", "-c", "qa!"], env=env,
                              capture_output=True, text=True, timeout=15)
        assert proc.returncode == 0 and "E5113" not in proc.stderr, proc.stdout + proc.stderr
        assert target.read_text() == "original\n" and source.read_text() == "original\n" and owner.isalive()
        print("LSP rename cancels before any partial edit on a real swap conflict")
    finally:
        owner.close(force=True)
