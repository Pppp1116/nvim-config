local list = require('blink.cmp.completion.list')
local features = require('customcomplete.features')
local path = vim.fn.stdpath('state') .. '/completion.jsonl'
vim.fn.mkdir(vim.fs.dirname(path), 'p', 448)
local api = vim.api
local uv = vim.uv
local seconds, microseconds = uv.gettimeofday()
local session = ('%d-%d-%d'):format(seconds, microseconds, uv.os_getpid())
local counts = {}
local sequence = 0
local pending = {}
local timer
local M = {}
local managed = false

local ffi = require('ffi')
ffi.cdef('int flock(int fd, int operation);')

local function with_log_lock(callback)
  local fd, err = uv.fs_open(path .. '.lock', 'a', 384)
  if not fd then return nil, err end
  -- Refresh takes the same lock only while handing off or cleaning up a batch.
  while ffi.C.flock(fd, 2) ~= 0 do -- LOCK_EX
    if ffi.errno() ~= 4 then -- EINTR
      err = 'could not lock completion log (errno ' .. ffi.errno() .. ')'
      uv.fs_close(fd)
      return nil, err
    end
  end
  local ok, result, callback_err = pcall(callback)
  uv.fs_close(fd)
  if not ok then return nil, result end
  return result, callback_err
end

-- A raw log is a queue of training examples, not disposable debug output.
-- Report its size so it can be imported without discarding any examples.
local warning_bytes = 64 * 1024 * 1024
local size_warned = false
local function log_size()
  local function size(filename)
    local stat = uv.fs_stat(filename)
    return stat and stat.type == 'file' and stat.size or 0
  end
  local active = size(path)
  local pending_bytes, batches = 0, 0
  local directory = vim.fs.dirname(path)
  local prefix = vim.fs.basename(path) .. '.pending.'
  for name in vim.fs.dir(directory) do
    if vim.startswith(name, prefix) then
      pending_bytes = pending_bytes + size(directory .. '/' .. name)
      batches = batches + 1
    end
  end
  return { active = active, pending = pending_bytes, batches = batches }
end

local function warn_if_large(bytes)
  if size_warned or bytes < warning_bytes then return end
  size_warned = true
  vim.schedule(function()
    vim.notify('Completion log exceeds 64 MiB. See :CompletionLogStatus to import without training.',
      vim.log.levels.WARN)
  end)
end

local function count_acceptances(filename)
  local history = io.open(filename, 'r')
  if not history then return end
  for line in history:lines() do
    if line:find('"event":"accept"', 1, true) then
      local ok, entry = pcall(vim.json.decode, line)
      if ok and type(entry) == 'table' and entry.event == 'accept' and type(entry.acceptance_key) == 'string' then
        local key = entry.acceptance_key
        counts[key] = (counts[key] or 0) + 1
      end
    end
  end
  history:close()
end

local loaded, load_err = with_log_lock(function()
  local checkpoint = io.open(path .. '.counts', 'r')
  local counted_batch
  if checkpoint then
    local data = checkpoint:read('*a')
    checkpoint:close()
    local ok, state = pcall(vim.json.decode, data)
    local valid = ok and type(state) == 'table' and type(state.counts) == 'table'
      and (state.batch == nil or state.batch == vim.NIL or type(state.batch) == 'string')
    if valid then
      for key, value in pairs(state.counts) do
        if type(key) ~= 'string' or type(value) ~= 'number' or value < 0 or value % 1 ~= 0 then
          valid = false
          break
        end
      end
    end
    if valid then
      counts, counted_batch = state.counts, state.batch
    else
      -- A damaged checkpoint must not poison the live count table or disable
      -- completion. Leave it untouched; recover what remains in the raw logs.
      vim.schedule(function()
        vim.notify_once('Invalid completion count checkpoint; using available log history', vim.log.levels.WARN)
      end)
    end
  end
  local directory = vim.fs.dirname(path)
  local prefix = vim.fs.basename(path) .. '.pending.'
  for name in vim.fs.dir(directory) do
    if name ~= counted_batch and vim.startswith(name, prefix) then
      count_acceptances(directory .. '/' .. name)
    end
  end
  count_acceptances(path)
  local size = log_size()
  warn_if_large(size.active + size.pending)
  return true
end)
if not loaded then
  vim.notify_once('Could not read completion history: ' .. tostring(load_err), vim.log.levels.WARN)
end

local function flush()
  if #pending == 0 then return end
  local data = table.concat(pending)
  local ok, err = with_log_lock(function()
    local fd, open_err = uv.fs_open(path, 'a', 384)
    if not fd then return nil, open_err end
    local stat, stat_err = uv.fs_fstat(fd)
    if not stat then
      uv.fs_close(fd)
      return nil, stat_err
    end
    local written, write_err = uv.fs_write(fd, data, -1)
    if written and written < #data then
      local restored, truncate_err = uv.fs_ftruncate(fd, stat.size)
      if not restored then
        pending = { data:sub(written + 1) }
        write_err = truncate_err
      end
    end
    uv.fs_close(fd)
    return written == #data and stat.size + written or nil, write_err or 'short write'
  end)
  if ok then
    pending = {}
    warn_if_large(ok)
  else
    vim.notify_once('Could not append to ' .. path .. ': ' .. tostring(err), vim.log.levels.WARN)
  end
end

api.nvim_create_user_command('CompletionLogStatus', function()
  flush()
  local size, err = with_log_lock(log_size)
  if not size then
    vim.notify('Could not inspect completion log: ' .. tostring(err), vim.log.levels.WARN)
    return
  end
  local mib = 1024 * 1024
  vim.notify(('Completion data waiting to import: %.2f MiB (active %.2f MiB, %d pending batches).\n'
    .. 'From the CustomComplete project directory, import without training:\n'
    .. 'uv run python -c "from completition_ranker import load_database; '
    .. [[load_database('database', refresh=True).close()"]]):format(
      (size.active + size.pending) / mib, size.active / mib, size.batches))
end, { desc = 'Inspect unimported completion training data' })

local function log(record)
  local sec, usec = uv.gettimeofday()
  record.timestamp = record.timestamp or (os.date('!%Y-%m-%dT%H:%M:%S', sec) .. ('.%06dZ'):format(usec))
  local ok, line = pcall(vim.json.encode, record)
  if not ok then
    vim.schedule(function() vim.notify_once('Could not encode completion data: ' .. line, vim.log.levels.WARN) end)
    return
  end
  pending[#pending + 1] = line .. '\n'
  if not timer then
    timer = vim.defer_fn(function()
      timer = nil
      flush()
    end, 500)
  end
end

local group = api.nvim_create_augroup('CustomCompleteLogger', { clear = true })
api.nvim_create_autocmd('VimLeavePre', { group = group, callback = function()
  if timer then
    if not timer:is_closing() then timer:close() end
    timer = nil
  end
  flush()
end })

local function identity(item)
  return { label = item.label, source_id = item.source_id, detail = item.detail }
end

-- Original Blink ranks and scores are captured before any reranking.
-- Persist only menus from which a suggestion was actually accepted.
local shown = setmetatable({}, { __mode = 'k' })

function M.capture(context, items)
  if #items == 0 then return end
  local bounds_ok, bounds = pcall(context.get_bounds, 'prefix')
  local candidates
  if bounds_ok and context.mode == 'default' and api.nvim_buf_is_valid(context.bufnr) then
    local query = bounds.line:sub(bounds.start_col, bounds.start_col + bounds.length - 1)
    local cursor = context.get_cursor and context.get_cursor() or context.cursor
    local ok, extracted = pcall(features.extract, items, query, counts, context.bufnr, cursor)
    if ok then candidates = extracted end
  end
  local usable = candidates ~= nil
  candidates = candidates or {}
  sequence = sequence + 1
  local sec, usec = uv.gettimeofday()
  local snapshot = {
    event = 'show', completion_id = session .. '-' .. sequence,
    mode = context.mode, filetype = api.nvim_buf_is_valid(context.bufnr) and vim.bo[context.bufnr].filetype or '',
    candidates = candidates,
    timestamp = os.date('!%Y-%m-%dT%H:%M:%S', sec) .. ('.%06dZ'):format(usec),
  }
  for rank, item in ipairs(items) do
    local key = features.acceptance_key(item)
    -- Other modes and unavailable editor context retain the raw Blink fields.
    local row = candidates[rank] or {
      score = item.score or 0, display_rank = rank, exact = item.exact == true,
      previous_acceptance_count = counts[key] or 0,
    }
    -- Keep identities and data immutable even if Blink later resolves an item.
    candidates[rank] = vim.tbl_extend('force', identity(item), row)
    shown[item] = { snapshot = snapshot, rank = rank, key = key, identity = identity(item) }
  end
  return usable and candidates or nil
end

function M.match(item)
  return shown[item]
end

function M.record_accept(item, match, mode)
  local key = match and match.key or features.acceptance_key(item)
  counts[key] = (counts[key] or 0) + 1
  if not match then
    log({ event = 'accept', mode = mode, acceptance_key = key, accepted_item = identity(item) })
    return
  end
  log(match.snapshot)
  log({
    event = 'accept', completion_id = match.snapshot.completion_id,
    mode = match.snapshot.mode, display_rank = match.rank,
    acceptance_key = key, accepted_item = match.identity,
  })
end

function M.set_managed()
  managed = true
end

local function safely_record(callback, ...)
  local ok, err = pcall(callback, ...)
  if not ok then
    vim.schedule(function()
      vim.notify_once('Completion logging failed: ' .. tostring(err), vim.log.levels.WARN)
    end)
  end
end

list.show_emitter:on(function(event)
  if not managed then safely_record(M.capture, event.context, event.items) end
end)

list.accept_emitter:on(function(event)
  if not managed then
    safely_record(M.record_accept, event.item, shown[event.item], event.context and event.context.mode)
  end
end)

return M
