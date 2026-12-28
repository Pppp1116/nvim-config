#!/usr/bin/env python3
"""Check that size reporting and warnings never discard queued training data."""
import json
import os
from pathlib import Path
import subprocess
import tempfile

with tempfile.TemporaryDirectory(prefix="nvim-completion-size-") as directory:
    root = Path(directory)
    state = root / "nvim"
    state.mkdir()
    path = state / "completion.jsonl"
    batch = state / "completion.jsonl.pending.example"
    mib = 1024 * 1024
    # Valid JSON lines, including a large pending record. Only file size is read
    # for the warning; the acceptance-count scan skips these non-accept events.
    path.write_text('{"event":"show","padding":"' + "x" * mib + '"}\n')
    batch.write_text('{"event":"show","padding":"' + "x" * (64 * mib) + '"}\n')
    original_active, original_pending = path.stat().st_size, batch.stat().st_size
    script = root / "check.lua"
    script.write_text("""
local logger = require('customcomplete.logger')
local function run()
  assert(vim.wait(1000, function()
    for _, message in ipairs(_G.completion_test_notifications) do
      if message:find('Completion log exceeds 64 MiB', 1, true) then return true end
    end
  end))
  local item = { label = 'example', source_id = 'buffer' }
  local context = { mode = 'default', bufnr = 0, cursor = { 1, 0 },
    get_bounds = function() return { line = '', start_col = 1, length = 0 } end }
  logger.capture(context, { item })
  logger.record_accept(item, logger.match(item), context.mode)
  vim.cmd.CompletionLogStatus()
  vim.cmd.CompletionLogStatus()
  local warned, statuses = 0, 0
  for _, message in ipairs(_G.completion_test_notifications) do
    if message:find('Completion log exceeds 64 MiB', 1, true) then warned = warned + 1 end
    if message:find('65.00 MiB (active 1.00 MiB, 1 pending batches)', 1, true)
      and message:find("load_database('database', refresh=True).close()", 1, true) then
      statuses = statuses + 1
    end
  end
  assert(warned == 1 and statuses == 2, vim.inspect(_G.completion_test_notifications))
end
local ok, err = xpcall(run, debug.traceback)
if not ok then
  vim.api.nvim_err_writeln(err)
  vim.cmd('cquit 1')
end
vim.cmd('qa!')
""")
    env = dict(os.environ, XDG_STATE_HOME=directory, XDG_CACHE_HOME=directory)
    capture = "lua _G.completion_test_notifications = {}; vim.notify = function(msg) table.insert(_G.completion_test_notifications, tostring(msg)) end"
    proc = subprocess.run(["nvim", "--headless", "-i", "NONE", "--cmd", capture,
                           "-c", f"luafile {script}"],
                          env=env, capture_output=True, text=True, timeout=30)
    assert proc.returncode == 0, proc.stdout + proc.stderr
    assert path.stat().st_size > original_active
    assert batch.stat().st_size == original_pending
    with path.open() as stream:
        assert len(stream.readline()) == original_active
        events = [json.loads(line) for line in stream]
    assert [x["event"] for x in events] == ["show", "accept"]
    assert events[0]["completion_id"] == events[1]["completion_id"]
print("Completion log reports active and pending sizes, warns once, preserves data and continues recording")
