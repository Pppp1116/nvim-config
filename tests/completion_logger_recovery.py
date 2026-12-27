#!/usr/bin/env python3
"""A damaged local acceptance-count checkpoint must not break completion."""
import json
import os
from pathlib import Path
import subprocess
import tempfile

for checkpoint in ("{", "{}", '{"counts":{"bad":"not a number"}}'):
    with tempfile.TemporaryDirectory(prefix="nvim-completion-recovery-") as directory:
        root = Path(directory)
        state = root / "nvim"
        state.mkdir()
        counts = state / "completion.jsonl.counts"
        counts.write_text(checkpoint)
        path = state / "completion.jsonl"
        key = json.dumps(["buffer", "", 0, "example", "", "", ""], separators=(",", ":"))
        path.write_text(json.dumps({"event": "accept", "acceptance_key": key}, separators=(",", ":")) + "\n")
        script = root / "check.lua"
        script.write_text("""
local logger = require('customcomplete.logger')
local item = { label = 'example', source_id = 'buffer' }
local context = { mode = 'default', bufnr = 0, cursor = { 1, 0 },
  get_bounds = function() return { line = '', start_col = 1, length = 0 } end }
-- Capture and accept a real-shaped menu even if the old checkpoint is bad.
local ok, err = pcall(function()
  logger.capture(context, { item })
  logger.record_accept(item, logger.match(item), context.mode)
end)
if not ok then
  vim.api.nvim_err_writeln(tostring(err))
  vim.cmd('cquit 1')
end
vim.cmd('qa!')
""")
        env = dict(os.environ, XDG_STATE_HOME=directory, XDG_CACHE_HOME=directory)
        proc = subprocess.run(["nvim", "--headless", "-i", "NONE", "-c", f"luafile {script}"],
                              env=env, capture_output=True, text=True, timeout=15)
        assert proc.returncode == 0, proc.stdout + proc.stderr
        assert counts.read_text() == checkpoint, "existing checkpoint should not be overwritten"
        events = [json.loads(line) for line in path.read_text().splitlines()]
        assert [x["event"] for x in events] == ["accept", "show", "accept"], events
        assert events[1]["completion_id"] == events[2]["completion_id"]
        assert events[1]["candidates"][0]["previous_acceptance_count"] == 1, events
print("Malformed completion count checkpoints do not prevent recording")
