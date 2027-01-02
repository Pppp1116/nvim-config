local M = {}
local api = vim.api
local history = {}
local forward = {}
local leaving
local replaying = false
local definition_generation = 0

local function is_source(buf)
  return api.nvim_buf_is_valid(buf) and vim.bo[buf].buftype == ''
    and vim.bo[buf].filetype ~= 'oil' and api.nvim_buf_get_name(buf) ~= ''
end

local function is_terminal(buf)
  return api.nvim_buf_is_valid(buf) and api.nvim_buf_is_loaded(buf)
    and vim.bo[buf].buftype == 'terminal'
end

local function is_destination(buf)
  return is_source(buf) or is_terminal(buf)
end

local function is_file(win, buf)
  return is_source(buf) and api.nvim_win_get_config(win).relative == ''
end

local function location()
  local entry = { win = api.nvim_get_current_win(), buf = api.nvim_get_current_buf(), pos = api.nvim_win_get_cursor(0) }
  if is_terminal(entry.buf) then entry.view = vim.fn.winsaveview() end
  return entry
end

local function same_place(left, right)
  return left and right and left.buf == right.buf
    and left.pos[1] == right.pos[1] and left.pos[2] == right.pos[2]
end

local function push(stack, entry)
  if same_place(stack[#stack], entry) then return end
  stack[#stack + 1] = entry
  if #stack > 100 then table.remove(stack, 1) end
end

local function record(from)
  push(history, from)
  forward = {}
end

-- Only explicit source jumps from a terminal add a terminal history stop.
-- Entering a terminal, opening Oil, or changing focus still follows file history.
function M.terminal_origin()
  if is_terminal(api.nvim_get_current_buf()) then return location() end
end

function M.record_terminal_jump(from)
  if from and is_terminal(from.buf) and is_source(api.nvim_get_current_buf()) then record(from) end
end

-- Open through a real editor window. LSP show_document first calls bufload()
-- in a hidden buffer, where Neovim cannot offer its SwapExists choices.
-- :buffer presents the normal dialog; a successful read-only/disk/recover
-- choice may still return E325, so check the actual destination.
local function show_buffer(buf)
  if api.nvim_get_current_buf() == buf and api.nvim_buf_is_loaded(buf) then return true end
  local was_loaded = api.nvim_buf_is_loaded(buf)
  local ok, err = pcall(vim.cmd.buffer, tostring(buf))
  local shown = api.nvim_get_current_buf() == buf and api.nvim_buf_is_loaded(buf)
  if not ok and not tostring(err):find('E325:', 1, true) then
    vim.notify(tostring(err), vim.log.levels.ERROR)
    return false
  end
  if not shown and not was_loaded then
    require('swap_conflict').unload_failed_hidden(buf)
  end
  return shown
end

-- rust-analyzer may briefly return an empty definition while Cargo metadata
-- or the index is being refreshed, even after initialization. Retry only an
-- empty or transiently canceled Rust result while the editor location is current.
function M.request_locations(method, from, is_current, on_list)
  local position = vim.pos.cursor(from.buf, from.pos)
  local title = method == 'textDocument/typeDefinition' and 'Type definition'
    or method == 'textDocument/references' and 'References'
    or method == 'textDocument/implementation' and 'Implementation' or 'Definition'
  local attempt = 0
  local function request()
    if not is_current() then return end
    attempt = attempt + 1
    local clients = vim.lsp.get_clients({ bufnr = from.buf, method = method })
    if #clients == 0 then
      vim.notify('No language server ready for ' .. title:lower(), vim.log.levels.INFO)
      return
    end
    local items, pending, requests = {}, #clients, {}
    local finished, rust, failure = false, false, nil
    local function finish(timed_out)
      if finished then return end
      finished = true
      if timed_out then
        for _, entry in ipairs(requests) do
          if entry.client.requests[entry.id] then entry.client:cancel_request(entry.id) end
        end
      end
      if not is_current() then return end
      if #items > 0 then
        on_list({ title = title, items = items, context = { bufnr = from.buf, method = method } })
      elseif rust and not failure and not timed_out and attempt < 5 then
        vim.defer_fn(request, 200 * attempt)
      else
        local message = timed_out and title .. ' request timed out' or 'No ' .. title:lower() .. ' found'
        if failure then message = message .. ': ' .. failure end
        vim.notify(message, vim.log.levels.INFO)
      end
    end
    local function complete()
      pending = pending - 1
      if pending == 0 then finish(false) end
    end
    for _, client in ipairs(clients) do
      rust = rust or client.name == 'rust-analyzer'
      local sent, id = client:request(method, {
        textDocument = vim.lsp.util.make_text_document_params(from.buf),
        position = position:to_lsp(client.offset_encoding),
        context = method == 'textDocument/references' and { includeDeclaration = true } or nil,
      }, function(err, result)
        if finished then return end
        if err then
          -- Rust's index changes can cancel a request without changing the
          -- source buffer. Real edits are still rejected by is_current().
          local codes = vim.lsp.protocol.ErrorCodes
          local transient = client.name == 'rust-analyzer' and (err.code == codes.ContentModified
            or err.code == codes.RequestCancelled or err.code == codes.ServerCancelled)
          if not transient then failure = err.message or tostring(err.code) end
        elseif result and is_current() then
          local locations = vim.islist(result) and result or { result }
          local ok, converted = pcall(vim.lsp.util.locations_to_items, locations, client.offset_encoding)
          if ok then vim.list_extend(items, converted) else failure = tostring(converted) end
        end
        complete()
      end, from.buf)
      if sent and id then requests[#requests + 1] = { client = client, id = id }
      elseif not sent then failure = client.name .. ' disconnected'; complete() end
    end
    if not finished then vim.defer_fn(function() finish(true) end, 10000) end
  end
  request()
end

function M.definition(request)
  local from = location()
  local changedtick = api.nvim_buf_get_changedtick(from.buf)
  local tagname = vim.fn.expand('<cword>')
  definition_generation = definition_generation + 1
  local generation = definition_generation
  local function is_current()
    return generation == definition_generation and api.nvim_get_current_win() == from.win
      and same_place(from, location()) and api.nvim_buf_get_changedtick(from.buf) == changedtick
  end
  local method = type(request) == 'string' and request or 'textDocument/definition'
  if type(request) ~= 'function' then
    request = function(opts) M.request_locations(method, from, is_current, opts.on_list) end
  end
  request({ on_list = function(result)
    if not is_current() then return end
    local items, seen = {}, {}
    for _, item in ipairs(result.items) do
      local name = item.filename or (item.bufnr and api.nvim_buf_get_name(item.bufnr))
      local key = vim.inspect({ name, item.lnum, item.col })
      if not seen[key] then
        items[#items + 1] = item
        seen[key] = true
      end
    end
    result.items = items
    if #items > 1 then
      record(from)
      vim.fn.setqflist({}, ' ', result)
      vim.cmd('botright copen')
      return
    end
    local target = items[1]
    if not target then return end
    local original = target.user_data or {}
    local uri_api = vim.uri
    local uri = original.uri or original.targetUri
      or (target.bufnr and uri_api.from_buf(target.bufnr) or uri_api.from_fname(target.filename))
    local buf = uri_api.to_buf(uri)
    local pos = { math.max(1, target.lnum), math.max(0, target.col - 1) }
    if same_place(from, { buf = buf, pos = pos }) then return end

    local pending = leaving
    local was_replaying = replaying
    replaying = true
    local ok, shown = pcall(show_buffer, buf)
    replaying = was_replaying
    if not ok then
      leaving = pending
      vim.notify(tostring(shown), vim.log.levels.ERROR)
      return
    end
    if not shown then leaving = pending; return end
    leaving = nil
    vim.bo[buf].buflisted = true
    -- locations_to_items has already converted LSP offsets to bytes.
    local row = math.min(pos[1], api.nvim_buf_line_count(buf))
    local line = api.nvim_buf_get_lines(buf, row - 1, row, false)[1] or ''
    api.nvim_win_set_cursor(0, { row, math.min(pos[2], #line) })
    vim.cmd('normal! zv')
    vim.fn.settagstack(from.win, { items = { {
      tagname = tagname, from = { from.buf, from.pos[1], from.pos[2] + 1, 0 },
    } } }, 't')
    record(from)
  end })
end

-- Use the same guarded, encoding-aware LSP request as definition navigation.
function M.references()
  local from = location()
  local changedtick = api.nvim_buf_get_changedtick(from.buf)
  definition_generation = definition_generation + 1
  local generation = definition_generation
  local function is_current()
    return generation == definition_generation and api.nvim_get_current_win() == from.win
      and same_place(from, location()) and api.nvim_buf_get_changedtick(from.buf) == changedtick
      and api.nvim_get_mode().mode == 'n'
  end
  M.request_locations('textDocument/references', from, is_current, function(result)
    require('references_picker').open(result.items, from)
  end)
end

function M.record_picker_jump(from)
  local to = location()
  if is_source(from.buf) and is_source(to.buf) and not same_place(from, to) then record(from) end
end

-- clangd's upstream command edits a raw filename in whichever window is
-- current when its asynchronous response arrives. Use the same literal,
-- swap-aware buffer opening as definition navigation instead.
function M.switch_source_header()
  local from = location()
  local client = vim.lsp.get_clients({ bufnr = from.buf, name = 'clangd' })[1]
  if not client then return end
  definition_generation = definition_generation + 1
  local generation = definition_generation
  local changedtick = api.nvim_buf_get_changedtick(from.buf)
  client:request('textDocument/switchSourceHeader', vim.lsp.util.make_text_document_params(from.buf),
    function(err, uri)
      if generation ~= definition_generation or api.nvim_get_current_win() ~= from.win
        or api.nvim_get_current_buf() ~= from.buf or api.nvim_get_mode().mode ~= 'n'
        or api.nvim_buf_get_changedtick(from.buf) ~= changedtick then return end
      if err or type(uri) ~= 'string' or not vim.startswith(uri, 'file:') then
        vim.notify(err and (err.message or tostring(err)) or 'Corresponding source/header not found',
          vim.log.levels.INFO)
        return
      end
      local buf = vim.uri.to_buf(uri)
      if buf == from.buf then return end
      local origin = location()
      local pending = leaving
      replaying = true
      local ok, shown = pcall(show_buffer, buf)
      replaying = false
      if not ok or not shown then
        leaving = pending
        if not ok then vim.notify(tostring(shown), vim.log.levels.ERROR) end
        return
      end
      leaving = nil
      vim.bo[buf].buflisted = true
      record(origin)
    end, from.buf)
end

local function restore(target)
  leaving = nil
  if api.nvim_win_is_valid(target.win) and api.nvim_win_get_buf(target.win) == target.buf then
    api.nvim_set_current_win(target.win)
  else
    if not show_buffer(target.buf) then return false end
  end
  local row = math.min(target.pos[1], api.nvim_buf_line_count(target.buf))
  local line = api.nvim_buf_get_lines(target.buf, row - 1, row, false)[1] or ''
  api.nvim_win_set_cursor(0, { row, math.min(target.pos[2], #line) })
  if is_terminal(target.buf) then
    if target.view then vim.fn.winrestview(target.view) end
  else
    vim.cmd('normal! zv')
  end
  return true
end

local function traverse(from, to)
  for _ = 1, vim.v.count1 do
    local current = location()
    local pending = leaving
    local in_oil = vim.bo[current.buf].filetype == 'oil'
    local returning_from_oil = from == history and in_oil
      and pending and is_source(pending.buf)
    local target
    if returning_from_oil then
      target = pending
    else
      repeat
        target = table.remove(from)
        if not target then return end
      until is_destination(target.buf) and not same_place(target, current)
    end

    replaying = true
    local ok, restored = pcall(restore, target)
    replaying = false
    if not ok or not restored then
      leaving = pending
      if not returning_from_oil then push(from, target) end
      if not ok then vim.notify(tostring(restored), vim.log.levels.WARN) end
      return
    end
    if is_destination(current.buf) then
      push(to, current)
    elseif not returning_from_oil and in_oil
        and pending and is_source(pending.buf) and not same_place(pending, target) then
      push(to, pending)
    end
  end
end

function M.setup()
  local group = api.nvim_create_augroup('UserNavigationHistory', { clear = true })
  api.nvim_create_autocmd({ 'BufLeave', 'WinLeave' }, {
    group = group,
    callback = function()
      local from = location()
      if not replaying and is_file(from.win, from.buf) then
        definition_generation = definition_generation + 1
        leaving = from
      end
    end,
  })
  api.nvim_create_autocmd({ 'BufEnter', 'WinEnter' }, {
    group = group,
    callback = function()
      local to = location()
      if replaying or not leaving or not is_file(to.win, to.buf) then return end
      if leaving.buf ~= to.buf then record(leaving) end
      leaving = nil
    end,
  })
  local function back() traverse(history, forward) end
  local function next_location() traverse(forward, history) end
  vim.keymap.set('n', '<C-o>', back, { desc = 'Go back to previous file or definition origin' })
  -- Ctrl+I and Tab are distinct when the frontend supports extended keys.
  vim.keymap.set('n', '<C-i>', next_location, { desc = 'Go forward in file and definition history' })
end

return M
