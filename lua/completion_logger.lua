local list = require('blink.cmp.completion.list')
local menu = require('blink.cmp.completion.windows.menu')
local kinds = require('blink.cmp.types').CompletionItemKind
local path = vim.fn.stdpath('state') .. '/completion.jsonl'
local api = vim.api
local uv = vim.uv
local seconds, microseconds = uv.gettimeofday()
local session = ('%d-%d-%d'):format(seconds, microseconds, uv.os_getpid())
local counts = {}
local sequence = 0
local pending = {}
local timer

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
    local state = vim.json.decode(data)
    counts, counted_batch = state.counts, state.batch
  end
  local directory = vim.fs.dirname(path)
  local prefix = vim.fs.basename(path) .. '.pending.'
  for name in vim.fs.dir(directory) do
    if name ~= counted_batch and vim.startswith(name, prefix) then
      count_acceptances(directory .. '/' .. name)
    end
  end
  count_acceptances(path)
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
    return written == #data, write_err or 'short write'
  end)
  if ok then
    pending = {}
  else
    vim.notify_once('Could not append to ' .. path .. ': ' .. tostring(err), vim.log.levels.WARN)
  end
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

local group = api.nvim_create_augroup('UserCompletionLogger', { clear = true })
api.nvim_create_autocmd('VimLeavePre', { group = group, callback = function()
  if timer then
    if not timer:is_closing() then timer:close() end
    timer = nil
  end
  flush()
end })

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

local function file_path(buf)
  if vim.bo[buf].buftype ~= '' then return end
  local name = api.nvim_buf_get_name(buf)
  return name ~= '' and name or nil
end

local function outcome(event, snapshot, fields)
  log(vim.tbl_extend('force', {
    event = event,
    completion_id = snapshot and snapshot.id,
    query = snapshot and snapshot.query,
    filetype = snapshot and snapshot.filetype,
    file_path = snapshot and snapshot.file_path,
  }, fields or {}))
end

-- The Lua listeners receive the actual item objects. The User autocmds omit
-- the item list and copy the accepted item, losing its identity.
local shown = setmetatable({}, { __mode = 'k' })
local attempts = setmetatable({}, { __mode = 'k' })
local latest, visible, last_visible, manual
local accepting = false

local function literal_word(item)
  if item.insertTextFormat == vim.lsp.protocol.InsertTextFormat.Snippet then return end
  local text = (type(item.textEdit) == 'table' and item.textEdit.newText) or item.insertText or item.label
  return type(text) == 'string' and text:match('^[a-zA-Z_][a-zA-Z0-9_]*$')
end

list.show_emitter:on(function(event)
  local context = event.context

  sequence = sequence + 1
  local match_query = context.get_keyword()
  local query = match_query
  if require('blink.cmp.config').completion.keyword.range == 'full' then
    local bounds = context.get_bounds('prefix')
    query = bounds.line:sub(bounds.start_col, bounds.start_col + bounds.length - 1)
  end
  local id = session .. '-' .. sequence
  local candidates = {}
  local snapshot = {
    id = id, filetype = vim.bo[context.bufnr].filetype, file_path = file_path(context.bufnr),
    query = query, context = context, shown_at = uv.hrtime(), words = {},
  }
  local prefix = vim.fn.tolower(query)
  for rank, item in ipairs(event.items) do
    local candidate = metadata(item)
    candidate.display_rank = rank
    local text = type(item.filterText) == 'string' and item.filterText or item.label
    candidate.prefix_match = prefix ~= '' and vim.startswith(vim.fn.tolower(text), prefix)
    candidate.previous_acceptance_count = counts[acceptance_key(item)] or 0
    candidates[rank] = candidate
    shown[item] = { snapshot = snapshot, rank = rank }
    local word = literal_word(item)
    if word then snapshot.words[word] = snapshot.words[word] == nil and rank or false end
  end

  latest = snapshot
  if menu.win:is_open() then visible, last_visible = snapshot, snapshot end

  outcome('show', snapshot, {
    match_query = match_query ~= query and match_query or nil,
    mode = context.mode,
    trigger = context.trigger,
    candidates = candidates,
  })
end)

menu.open_emitter:on(function()
  if latest and latest.context == list.context then visible, last_visible = latest, latest end
end)

menu.close_emitter:on(function()
  if visible and not accepting then outcome('dismiss', visible) end
  visible = nil
end)

-- Blink closes the menu synchronously inside accept(), before async resolve
-- and the accept event. Measure the decision time and classify that close here.
local accept = list.accept
list.accept = function(opts)
  local item = list.items[opts and opts.index or list.selected_item_idx]
  if not item then return accept(opts) end
  attempts[item] = { match = shown[item], started_at = uv.hrtime() }
  manual, last_visible = nil, nil
  accepting = true
  local ok, result = pcall(accept, opts)
  accepting = false
  if not ok then error(result, 0) end
  return result
end

list.accept_emitter:on(function(event)
  local item = event.item
  local attempt = attempts[item]
  attempts[item] = nil
  local match = attempt and attempt.match or shown[item]
  local snapshot = match and match.snapshot
  local key = acceptance_key(item)
  local previous_count = counts[key] or 0
  counts[key] = previous_count + 1
  outcome('accept', snapshot, {
    file_path = not snapshot and file_path(api.nvim_get_current_buf()) or nil,
    display_rank = match and match.rank,
    time_to_accept_ms = attempt and snapshot and (attempt.started_at - snapshot.shown_at) / 1e6,
    typed_manually = false,
    acceptance_key = key,
    previous_acceptance_count = previous_count,
    accepted_item = metadata(item),
  })
end)

local function at_cursor(snapshot, row, col, line)
  if api.nvim_get_current_buf() ~= snapshot.context.bufnr then return false end
  local cursor = api.nvim_win_get_cursor(0)
  return cursor[1] == row and cursor[2] == col and api.nvim_get_current_line() == line
end

local function manual_matches()
  return manual and at_cursor(manual.snapshot, manual.row, #manual.left + #manual.word,
    manual.left .. manual.word .. manual.right)
end

local function finish_manual()
  if manual_matches() then
    local rank = manual.snapshot.words[manual.word]
    if rank ~= nil then
      outcome('manual', manual.snapshot, {
        typed_manually = true, typed_text = manual.word, display_rank = rank or nil,
      })
    end
  end
  manual = nil
end

local function start_manual()
  local snapshot = last_visible
  if not snapshot or snapshot.context.mode ~= 'default' then return end
  local context = snapshot.context
  local row, col = unpack(context.cursor)
  if list.preview_undo or not at_cursor(snapshot, row, col, context.line) then return end
  local left = context.line:sub(1, context.bounds.start_col - 1)
  local word = context.line:sub(#left + 1, col)
  local right = context.line:sub(col + 1)
  if (word ~= '' and not word:match('^[a-zA-Z_][a-zA-Z0-9_]*$')) or right:match('^[a-zA-Z0-9_]') then return end
  return { snapshot = snapshot, row = row, left = left, word = word, right = right }
end

local literal_key
local escape, interrupt = vim.keycode('<Esc>'), vim.keycode('<C-c>')
vim.on_key(function(key, typed)
  if not last_visible and not manual then return end
  -- Neovim can report a swallowed Ctrl+E together with the next typed key.
  local is_literal = key:match('^[ -~]$')
  local direct = key == typed or (is_literal and not visible and #typed > 1
    and vim.fn.keytrans(typed) == '<C-E>' .. vim.fn.keytrans(key))
  literal_key = is_literal and direct and key or nil
  if key == escape or key == interrupt then finish_manual() end
  if not literal_key then manual = nil end
end, api.nvim_create_namespace('UserCompletionLogger'))

api.nvim_create_autocmd('InsertCharPre', { group = group, callback = function()
  local char = vim.v.char
  if not literal_key or literal_key ~= char or vim.fn.reg_executing() ~= '' then
    manual = nil
    return
  end
  literal_key = nil
  if not char:match('^[a-zA-Z0-9_]$') then
    finish_manual()
    return
  end
  if not manual_matches() then manual = start_manual() end
  if not manual then return end
  manual.word = manual.word .. char
  for word in pairs(manual.snapshot.words) do
    if vim.startswith(word, manual.word) then return end
  end
  manual = nil
end })

api.nvim_create_autocmd({ 'InsertLeavePre', 'BufLeave', 'WinLeave' }, { group = group, callback = function()
  manual, last_visible, literal_key = nil, nil, nil
end })
