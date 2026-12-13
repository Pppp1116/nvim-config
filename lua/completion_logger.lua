local list = require('blink.cmp.completion.list')
local kinds = require('blink.cmp.types').CompletionItemKind
local path = vim.fn.stdpath('state') .. '/completion.jsonl'
local uv = vim.uv
local seconds, microseconds = uv.gettimeofday()
local session = ('%d-%d-%d'):format(seconds, microseconds, uv.os_getpid())
local counts = {}
local sequence = 0

local history = io.open(path, 'r')
if history then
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

local function log(record)
  local sec, usec = uv.gettimeofday()
  record.timestamp = os.date('!%Y-%m-%dT%H:%M:%S', sec) .. ('.%06dZ'):format(usec)
  local ok, line = pcall(vim.json.encode, record)
  if not ok then
    -- Providers may attach Lua-only metadata. Drop only fields JSON cannot encode.
    for _, item in ipairs(record.candidates or { record.accepted_item }) do
      for key, value in pairs(item) do
        if type(key) ~= 'string' or not pcall(vim.json.encode, value) then item[key] = nil end
      end
    end
    ok, line = pcall(vim.json.encode, record)
  end
  vim.schedule(function()
    if not ok then
      vim.notify_once('Could not encode completion data: ' .. line, vim.log.levels.WARN)
      return
    end
    local fd, err = uv.fs_open(path, 'a', 384) -- 0600 for newly created logs
    if fd then
      local written
      written, err = uv.fs_write(fd, line .. '\n')
      uv.fs_close(fd)
      if written == #line + 1 then return end
    end
    vim.notify_once('Could not append to ' .. path .. ': ' .. (err or 'short write'), vim.log.levels.WARN)
  end)
end

local function metadata(item)
  local data = vim.tbl_extend('force', {}, item)
  data.kind_name = item.kind_name or kinds[item.kind]
  if type(item.documentation) == 'table' then
    data.documentation = vim.tbl_extend('force', {}, item.documentation)
    data.documentation.draw = nil
  end
  return data
end

local function acceptance_key(item)
  local details = type(item.labelDetails) == 'table' and item.labelDetails or {}
  return vim.json.encode({
    item.source_id or '', item.client_name or '', item.kind or 0, item.label,
    details.description or '', details.detail or '', item.detail or '',
  })
end

-- The Lua listeners receive the actual item objects. The User autocmds omit
-- the item list and copy the accepted item, losing its identity.
local shown = setmetatable({}, { __mode = 'k' })
list.show_emitter:on(function(event)
  local context = event.context

  sequence = sequence + 1
  local match_query = context.get_keyword()
  local query = match_query
  if require('blink.cmp.config').completion.keyword.range == 'full' then
    local bounds = context.get_bounds('prefix')
    query = bounds.line:sub(bounds.start_col, bounds.start_col + bounds.length - 1)
  end
  local filetype = vim.bo[context.bufnr].filetype
  local id = session .. '-' .. sequence
  local candidates = {}
  local snapshot = { id = id, filetype = filetype, query = query }
  local prefix = vim.fn.tolower(query)
  for rank, item in ipairs(event.items) do
    local candidate = metadata(item)
    candidate.display_rank = rank
    local text = type(item.filterText) == 'string' and item.filterText or item.label
    candidate.prefix_match = prefix ~= '' and vim.startswith(vim.fn.tolower(text), prefix)
    candidate.previous_acceptance_count = counts[acceptance_key(item)] or 0
    candidates[rank] = candidate
    shown[item] = { snapshot = snapshot, rank = rank }
  end

  log({
    event = 'show',
    completion_id = id,
    query = query,
    match_query = match_query ~= query and match_query or nil,
    filetype = filetype,
    mode = context.mode,
    trigger = context.trigger,
    candidates = candidates,
  })
end)

list.accept_emitter:on(function(event)
  local item = event.item
  local match = shown[item]
  local snapshot = match and match.snapshot
  local key = acceptance_key(item)
  local previous_count = counts[key] or 0
  counts[key] = previous_count + 1
  log({
    event = 'accept',
    completion_id = snapshot and snapshot.id,
    query = snapshot and snapshot.query,
    filetype = snapshot and snapshot.filetype,
    display_rank = match and match.rank,
    acceptance_key = key,
    previous_acceptance_count = previous_count,
    accepted_item = metadata(item),
  })
end)
