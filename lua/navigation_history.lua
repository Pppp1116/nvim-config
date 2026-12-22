local M = {}
local api = vim.api
local history = {}
local forward = {}
local leaving
local replaying = false
local definition_list

local function is_file_buffer(buf)
  if not api.nvim_buf_is_valid(buf) or vim.bo[buf].buftype ~= '' then return false end
  local name = api.nvim_buf_get_name(buf)
  return name ~= '' and not name:match('^%a[%w+.-]*://') and vim.fn.isdirectory(name) == 0
end

local function is_file(win, buf)
  return is_file_buffer(buf) and api.nvim_win_get_config(win).relative == ''
    and not vim.wo[win].previewwindow
end

-- Source jumps from output windows stay in the current tab and reuse a
-- normal editing window. Prefer an existing view of the destination buffer.
local function source_window(buf, preferred)
  local function suitable(win)
    return win and win > 0 and api.nvim_win_is_valid(win)
      and api.nvim_win_get_tabpage(win) == api.nvim_get_current_tabpage()
      and api.nvim_win_get_config(win).relative == ''
      and (not vim.wo[win].winfixbuf or api.nvim_win_get_buf(win) == buf)
      and not vim.wo[win].previewwindow
      and vim.bo[api.nvim_win_get_buf(win)].buftype == ''
  end
  local windows = api.nvim_tabpage_list_wins(0)
  for _, win in ipairs(windows) do
    if suitable(win) and api.nvim_win_get_buf(win) == buf then return win end
  end
  if suitable(preferred) then return preferred end
  local alternate = vim.fn.win_getid(vim.fn.winnr('#'))
  if suitable(alternate) then return alternate end
  for _, win in ipairs(windows) do
    if suitable(win) then return win end
  end
end

function M.open_source(buf, preferred)
  vim.bo[buf].buflisted = true
  local win = source_window(buf, preferred)
  if win then
    api.nvim_set_current_win(win)
    if api.nvim_win_get_buf(win) ~= buf then api.nvim_win_set_buf(win, buf) end
  else
    -- Load first so an unreadable file or swap conflict cannot leave an empty split.
    vim.fn.bufload(buf)
    api.nvim_open_win(buf, true, { split = 'above', win = 0 })
  end
end

local function jump_to_position(pos)
  local row = math.max(1, math.min(pos[1], api.nvim_buf_line_count(0)))
  local line = api.nvim_buf_get_lines(0, row - 1, row, false)[1]
  api.nvim_win_set_cursor(0, { row, math.min(pos[2], #line) })
  vim.cmd('normal! zv')
end

-- The native jumplist is window-local. Read the terminal's destination before
-- switching focus so the jump uses the history of the originating window.
function M.terminal_jump(direction)
  local jumps, index = unpack(vim.fn.getjumplist())
  local target
  index = index + 1
  for _ = 1, vim.v.count1 do
    repeat
      index = index + direction
      target = jumps[index]
      if not target then return end
    until is_file_buffer(target.bufnr)
  end
  M.open_source(target.bufnr)
  jump_to_position({ target.lnum, target.col })
end

local function location()
  return { win = api.nvim_get_current_win(), buf = api.nvim_get_current_buf(), pos = api.nvim_win_get_cursor(0) }
end

local function same_place(left, right)
  return left and right and left.buf == right.buf
    and left.pos[1] == right.pos[1] and left.pos[2] == right.pos[2]
end

local function push(stack, entry)
  if not entry or not is_file_buffer(entry.buf) or same_place(stack[#stack], entry) then return end
  stack[#stack + 1] = entry
  if #stack > 100 then table.remove(stack, 1) end
end

local function record(from)
  if not from or not is_file_buffer(from.buf) then return end
  push(history, from)
  forward = {}
end

function M.local_definition()
  local from = location()
  vim.cmd.normal({ args = { vim.v.count1 .. 'gd' }, bang = true })
  if is_file(from.win, from.buf) and not same_place(from, location()) then record(from) end
end

-- A multiple-result definition request is only a jump once a result is
-- selected. File switches are already recorded by the normal enter events;
-- remember the origin for the same-file selection case.
function M.definition_list_jump(id)
  if not definition_list or definition_list.id ~= id then return end
  local current = location()
  if not is_file(current.win, current.buf) then return end
  local from = definition_list.from
  definition_list = nil
  if from.buf == current.buf and not same_place(from, current) then record(from) end
end

-- A definition request on punctuation is server-dependent. Resolve path
-- separators to a neighboring identifier without moving the real cursor
-- (which is also the origin of the history entry).
local function definition_position(from)
  local row, col = unpack(from.pos)
  local line = api.nvim_buf_get_lines(from.buf, row - 1, row, false)[1]
  local first, last, separator
  for _, token in ipairs({ '::', '->', '?.', '.', ':' }) do
    local start = line:find(token, math.max(1, col + 2 - #token), true)
    if start and start <= col + 1 and col + 1 < start + #token then
      first, last, separator = start - 1, start - 1 + #token, token
      break
    end
  end
  if not separator then return end

  -- A parser distinguishes member access from punctuation in literals,
  -- comments, ranges, type annotations, and return-type arrows.
  local lower, upper = 0, #line
  local parser = vim.treesitter.get_parser(from.buf, nil, { error = false })
  if parser then
    parser:parse({ row - 1, row })
    local node = vim.treesitter.get_node({
      bufnr = from.buf, pos = { row - 1, col }, include_anonymous = true, ignore_injections = false,
    })
    local parent = node and node:parent()
    if not parent then return end
    local kind = node:type()
    if kind ~= separator and not (separator == '?.' and kind == 'optional_chain') then return end
    if separator == ':' and parent:type() ~= 'method_index_expression' then return end
    if separator == '->' and parent:type() ~= 'field_expression' then return end
    local start_row, start_col, end_row, end_col = parent:range()
    if start_row == row - 1 then lower = start_col end
    if end_row == row - 1 then upper = end_col end
  elseif separator == ':' or separator == '->' or (separator == '.' and (line:sub(first, first) == '.'
      or line:sub(last + 1, last + 1) == '.' or line:sub(first, last + 1):match('^%d%.%d$'))) then
    return
  end

  -- Use the buffer's keyword rules so identifiers in other languages and
  -- multibyte names work too. Compare character distances, not byte counts.
  local left, right
  local offset = lower
  while offset < upper do
    local _, start, finish = unpack(vim.fn.matchstrpos(line, [[\k\+]], offset))
    if start < 0 or start >= upper then break end
    if finish <= first then
      left = vim.str_utfindex(line, 'utf-32', finish, false) - 1
    elseif start >= last then
      right = vim.str_utfindex(line, 'utf-32', start, false)
      break
    end
    offset = finish
  end
  local cursor = vim.str_utfindex(line, 'utf-32', col, false)
  local closest = right
  if left and (not right or cursor - left < right - cursor) then closest = left end
  if closest then
    return vim.pos.cursor(from.buf, { row, vim.str_byteindex(line, 'utf-32', closest, false) })
  end
end

function M.definition()
  local from = location()
  local file_origin = is_file(from.win, from.buf)
  vim.lsp.buf.definition({ pos = definition_position(from), on_list = function(result)
    if api.nvim_get_current_win() ~= from.win or not same_place(from, location()) then return end
    local items = vim.list.unique(result.items, function(item)
      local filename = item.filename or (item.bufnr and api.nvim_buf_get_name(item.bufnr)) or ''
      return ('%s\0%d\0%d'):format(filename, item.lnum, item.col)
    end)
    if #items > 1 then
      result.items = items
      vim.fn.setqflist({}, ' ', result)
      definition_list = file_origin and { id = vim.fn.getqflist({ id = 0 }).id, from = from } or nil
      vim.cmd('botright copen')
      return
    end
    local target = items[1]
    if not target then return end
    local original = target.user_data or {}
    local uri = original.uri or original.targetUri
      or (target.bufnr and vim.uri_from_bufnr(target.bufnr) or vim.uri_from_fname(target.filename))
    local buf = vim.uri_to_bufnr(uri)
    local pos = { target.lnum, target.col - 1 }
    if same_place(from, { buf = buf, pos = pos }) then return end

    -- The quickfix item columns have already been converted to byte offsets.
    local start = { line = pos[1] - 1, character = pos[2] }
    if vim.lsp.util.show_document({ uri = uri, range = { start = start, ['end'] = start } }, 'utf-8')
      and file_origin and is_file_buffer(buf) and not same_place(from, location()) then
      record(from)
    end
  end })
end

local function restore(target)
  leaving = nil
  if vim.bo.buftype == 'terminal' or vim.bo.buftype == 'quickfix' then
    M.open_source(target.buf, target.win)
  elseif api.nvim_win_is_valid(target.win) and api.nvim_win_get_buf(target.win) == target.buf then
    api.nvim_set_current_win(target.win)
  else
    api.nvim_win_set_buf(0, target.buf)
  end
  jump_to_position(target.pos)
end

local function traverse(from, to)
  for _ = 1, vim.v.count1 do
    local current = location()
    -- Moving through an output or unnamed buffer does not make it a history
    -- stop. Use the last real file position when traversing from such a window.
    if not is_file(current.win, current.buf) then current = leaving end
    local target
    repeat
      target = table.remove(from)
      if not target then return end
    until is_file_buffer(target.buf) and not same_place(target, current)

    replaying = true
    local ok, err = pcall(restore, target)
    replaying = false
    if not ok then
      push(from, target)
      vim.notify(tostring(err), vim.log.levels.WARN)
      return
    end
    push(to, current)
  end
end

function M.setup()
  local group = api.nvim_create_augroup('UserNavigationHistory', { clear = true })
  api.nvim_create_autocmd({ 'BufLeave', 'WinLeave' }, {
    group = group,
    callback = function()
      local from = location()
      if not replaying and is_file(from.win, from.buf) then leaving = from end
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
  vim.keymap.set('n', '<leader>o', '<C-o>', { desc = 'Go backward in the jumplist' })
  vim.keymap.set('n', '<leader>i', '<C-i>', { desc = 'Go forward in the jumplist' })
  -- Neovim needs mappings for both keys to distinguish Tab from Ctrl+I.
  vim.keymap.set('n', '<Tab>', '<C-i>', { desc = 'Go forward in the jumplist' })
  for _, key in ipairs({ '<C-l>', '<C-o>', '<leader>O' }) do
    vim.keymap.set('n', key, function() traverse(history, forward) end,
      { desc = 'Go back to previous file or definition origin' })
  end
  vim.keymap.set('n', '<leader>I', function() traverse(forward, history) end,
    { desc = 'Go forward in file and definition history' })
end

return M
