local M = {}
local api = vim.api
local history = {}
local forward = {}
local leaving
local replaying = false

local function is_file(win, buf)
  return vim.bo[buf].buftype == '' and api.nvim_buf_get_name(buf) ~= ''
    and api.nvim_win_get_config(win).relative == ''
end

local function location()
  return { win = api.nvim_get_current_win(), buf = api.nvim_get_current_buf(), pos = api.nvim_win_get_cursor(0) }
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

function M.definition()
  local from = location()
  local tag = vim.fn.expand('<cword>')
  vim.lsp.buf.definition({ on_list = function(result)
    if api.nvim_get_current_win() ~= from.win or not same_place(from, location()) then return end
    local items = result.items
    if #items > 1 then
      record(from)
      vim.fn.setqflist({}, ' ', result)
      vim.cmd('botright copen')
      return
    end
    local target = items[1]
    if not target then return end
    local buf = target.bufnr or vim.fn.bufadd(target.filename)
    local pos = { target.lnum, target.col - 1 }
    if same_place(from, { buf = buf, pos = pos }) then return end

    record(from)
    vim.cmd("normal! m'")
    vim.fn.settagstack(from.win, { items = { {
      tagname = tag, from = { from.buf, from.pos[1], from.pos[2] + 1, 0 },
    } } }, 't')
    vim.bo[buf].buflisted = true
    api.nvim_win_set_buf(from.win, buf)
    api.nvim_win_set_cursor(from.win, pos)
    vim.cmd('normal! zv')
  end })
end

local function restore(target)
  leaving = nil
  if api.nvim_win_is_valid(target.win) and api.nvim_win_get_buf(target.win) == target.buf then
    api.nvim_set_current_win(target.win)
  else
    api.nvim_win_set_buf(0, target.buf)
  end
  local row = math.min(target.pos[1], api.nvim_buf_line_count(target.buf))
  api.nvim_win_set_cursor(0, { row, target.pos[2] })
  vim.cmd('normal! zv')
end

local function traverse(from, to)
  for _ = 1, vim.v.count1 do
    local current = location()
    local target
    repeat
      target = table.remove(from)
      if not target then return end
    until api.nvim_buf_is_valid(target.buf) and not same_place(target, current)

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
  vim.keymap.set('n', '<leader>o', function() traverse(history, forward) end,
    { desc = 'Go back to previous file or definition origin' })
  vim.keymap.set('n', '<leader>i', function() traverse(forward, history) end,
    { desc = 'Go forward in file and definition history' })
end

return M
