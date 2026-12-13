local api = vim.api
local smear = require('smear_cursor')
local smear_colors = require('smear_cursor.color')
local job

local function wait_mode(mode)
  local deadline = vim.uv.now() + 2000
  while api.nvim_get_mode().mode ~= mode do
    assert(vim.uv.now() < deadline, 'did not enter mode ' .. mode)
    coroutine.yield()
  end
end

local function check_cursor(mode, shape, group, color, smear_bar)
  wait_mode(mode)
  local cursor = mode:sub(1, 1) .. ':' .. shape .. '-' .. group
  assert(vim.o.guicursor:find(cursor, 1, true), 'wrong cursor shape for ' .. mode)
  local expected = tonumber(color:sub(2), 16)
  assert(api.nvim_get_hl(0, { name = group }).bg == expected, 'wrong cursor color for ' .. mode)
  assert(smear.cursor_color == color, 'wrong animation color for ' .. mode)
  assert(smear_bar == smear.vertical_bar_cursor, 'wrong animation shape for ' .. mode)
  local animated = smear_colors.get_hl_group({ inverted = true })
  assert(api.nvim_get_hl(0, { name = animated }).bg == expected, 'stale animation highlight for ' .. mode)
  vim.cmd.redraw()
  coroutine.yield()
end

local function run()
  check_cursor('n', 'block', 'ModeCursornormal', '#89b4fa', false)
  job = vim.fn.jobstart({ 'cat' }, { term = true })
  assert(job > 0, 'could not start a terminal process')
  for _ = 1, 2 do
    vim.cmd.startinsert()
    check_cursor('t', 'ver25', 'TermCursor', '#94e2d5', true)
    api.nvim_input('jk')
    check_cursor('nt', 'block', 'ModeCursornormal', '#89b4fa', false)
  end
  vim.cmd.enew({ bang = true })
  api.nvim_input('i')
  check_cursor('i', 'ver25', 'ModeCursorinsert', '#cdd6f4', false)
  assert(smear.vertical_bar_cursor_insert_mode, 'Insert animation lost its bar shape')
  api.nvim_input('<Esc>')
  check_cursor('n', 'block', 'ModeCursornormal', '#89b4fa', false)
end

local test = coroutine.create(run)
local function step()
  local ok, err = coroutine.resume(test)
  if ok and coroutine.status(test) ~= 'dead' then
    vim.defer_fn(step, 20)
    return
  end
  if job and job > 0 then vim.fn.jobstop(job) end
  if not ok then
    api.nvim_err_writeln(debug.traceback(test, err))
    vim.cmd.cquit()
  end
  print('Terminal, Normal and Insert cursor transitions passed')
  vim.cmd('qa!')
end
vim.defer_fn(step, 20)
