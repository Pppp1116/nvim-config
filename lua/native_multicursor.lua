-- Use Neovim 0.13's atomic multicursor undo, not a second undo stack.
local M = {}
local api, fn = vim.api, vim.fn
local ns = api.nvim_create_namespace('nvim.multicursor')
local visual_ns = api.nvim_create_namespace('nvim.multicursor.visual')
local sessions = {}
local pending

local function marks(buf, namespace)
  return api.nvim_buf_get_extmarks(buf, namespace, 0, -1, {})
end

local function restore_search(buf)
  local session = sessions[buf]
  if not session then return end
  if session.pattern and fn.getreg('/') == session.pattern then
    fn.setreg('/', session.search)
    vim.v.hlsearch = session.highlight
  end
  sessions[buf] = nil
end

function M.clear(buf)
  buf = buf or api.nvim_get_current_buf()
  local active = #marks(buf, ns) > 0
  if active then api.nvim_buf_clear_namespace(buf, ns, 0, -1) end
  restore_search(buf)
  return active
end

local function selection()
  local mode = fn.mode()
  local opts = { type = mode, eol = true }
  local anchor, cursor = fn.getpos('v'), fn.getpos('.')
  local positions = fn.getregionpos(anchor, cursor, opts)
  if #positions == 0 then return end
  local first, last = positions[1][1], positions[#positions][2]
  if first[3] < 1 or last[3] < 1 or first[4] ~= 0 or last[4] ~= 0 then return end
  local text = table.concat(fn.getregion(anchor, cursor, { type = mode }), '\n')
  if text ~= '' then return first, last, text end
end

local function next_position(pattern, first, last, selected)
  -- searchpos('n') does not change the search register or leave the cursor moved.
  local original = api.nvim_win_get_cursor(0)
  api.nvim_win_set_cursor(0, { last[2], last[3] - 1 })
  local row, col = unpack(fn.searchpos(pattern, 'n'))
  api.nvim_win_set_cursor(0, original)
  if row == 0 or (row == first[2] and col == first[3]) then return end
  for _, mark in ipairs(selected) do
    if row == mark[2] + 1 and col == mark[3] + 1 then return end
  end
  return row, col-1
end

function M.next_match()
  if vim.v.cascading or vim.bo.buftype ~= '' or not vim.bo.modifiable then return end
  local buf = api.nvim_get_current_buf()
  if fn.mode() == 'n' then
    restore_search(buf)
    local word = fn.expand('<cword>')
    sessions[buf] = { word = word ~= '' and word or nil }
    api.nvim_feedkeys('viw', 'ni', false)
    return
  end
  -- Native blockwise Q places a cursor at each selected line.
  local mode = fn.mode()
  if mode == vim.keycode('<C-v>') then api.nvim_feedkeys('Q', 'ni', false); return end
  if mode ~= 'v' and mode ~= 'V' then return end
  local first, last, text = selection()
  if not first then return end
  local session = sessions[buf] or {}
  sessions[buf] = session
  local literal = fn.escape(text, '\\'):gsub('\n', '\\n')
  local pattern = session.word == text and ('\\C\\<\\V' .. literal .. '\\m\\>')
    or ('\\C\\V' .. literal)
  if mode == 'V' then pattern = '\\C^\\V' .. literal .. '\\m$' end
  local selected = api.nvim_buf_get_extmarks(buf, visual_ns, 0, -1, { details = true })
  -- Do not rebuild a selection whose other cursors are not fully represented.
  if #selected ~= #marks(buf, ns) then return end
  for _, mark in ipairs(selected) do
    local details = mark[4]
    if not details.end_row or not details.end_col then return end
    local value = table.concat(api.nvim_buf_get_text(buf, mark[2], mark[3], details.end_row, details.end_col, {}), '\n')
    if mode == 'V' then value = value:gsub('\n$', '') end
    if value ~= text then return end
  end
  local row, col = next_position(pattern, first, last, selected)
  if not row then return end
  pending = { buf = buf, win = api.nvim_get_current_win(), tick = api.nvim_buf_get_changedtick(buf),
    first = first, row = row, col = col, selected = selected, pattern = pattern, mode = mode }
  -- Let the native Visual exit and gn be separate top-level command atoms.
  api.nvim_feedkeys(vim.keycode([[<Esc><Cmd>lua require("native_multicursor").advance()<CR>]]), 'ni', false)
end

function M.advance()
  local p = pending
  pending = nil
  if not p or api.nvim_get_current_buf() ~= p.buf or api.nvim_get_current_win() ~= p.win
    or api.nvim_buf_get_changedtick(p.buf) ~= p.tick or fn.mode() ~= 'n' then return end
  vim.cmd('normal! 2q=')
  -- Visual exit moves secondary cursors to their selection ends. Recreate
  -- them at the verified starts before selecting the next exact match.
  api.nvim_buf_clear_namespace(0, ns, 0, -1)
  for _, mark in ipairs(p.selected) do api.nvim_buf_set_extmark(0, ns, mark[2], mark[3], {}) end
  api.nvim_buf_set_extmark(0, ns, p.first[2]-1, p.first[3]-1, {})
  api.nvim_win_set_cursor(0, {p.row, p.col})
  vim.cmd('normal! 1q=')
  local session = sessions[p.buf] or {}
  sessions[p.buf] = session
  if not session.pattern or fn.getreg('/') ~= session.pattern then
    session.search, session.highlight = fn.getreg('/'), vim.v.hlsearch
  end
  session.pattern = p.pattern
  fn.setreg('/', p.pattern)
  api.nvim_feedkeys(p.mode == 'V' and 'gnV' or 'gn', 'ni', false)
end

function M.adjacent(direction)
  if vim.v.cascading or vim.bo.buftype ~= '' or not vim.bo.modifiable then return end
  local row, col = unpack(api.nvim_win_get_cursor(0))
  local vcol = fn.virtcol('.')
  local next_row = row + direction
  while next_row >= 1 and next_row <= api.nvim_buf_line_count(0) do
    local line = api.nvim_buf_get_lines(0, next_row-1, next_row, false)[1]
    if (line == '' and vcol == 1) or fn.strdisplaywidth(line) >= vcol then
      local next_col = math.max(0, fn.virtcol2col(0, next_row, vcol)-1)
      vim.cmd('normal! 2q=')
      api.nvim_buf_set_extmark(0, ns, row-1, col, {})
      api.nvim_win_set_cursor(0, {next_row, next_col})
      vim.cmd('normal! 1q=')
      return
    end
    next_row = next_row + direction
  end
end

function M.setup()
  vim.keymap.set({'n','x'}, '<C-n>', M.next_match, { desc = 'Select word or add next occurrence' })
  vim.keymap.set('n', '<C-Up>', function() M.adjacent(-1) end, { desc = 'Add cursor above' })
  vim.keymap.set('n', '<C-Down>', function() M.adjacent(1) end, { desc = 'Add cursor below' })
  vim.keymap.set('x', '<Esc>', function()
    M.clear()
    api.nvim_feedkeys(vim.keycode('<Esc>'), 'ni', false)
  end, { desc = 'Leave selection and clear multicursors' })
  local group = api.nvim_create_augroup('UserNativeMulticursor', { clear = true })
  api.nvim_create_autocmd('BufLeave', { group = group, callback = function(event)
    if sessions[event.buf] or #marks(event.buf, ns) > 0 then M.clear(event.buf) end
  end })
end
return M
