local api = vim.api
local function press(keys) api.nvim_feedkeys(vim.keycode(keys), 'xt', false) end
if vim.fn.has('nvim-0.12') == 1 then
  vim.cmd.enew({ bang = true })
  local origin = api.nvim_get_current_win()
  local buf = api.nvim_get_current_buf()
  press('ihello<Esc>')
  local first = vim.fn.undotree().seq_cur
  press('A world<Esc>')
  assert(vim.fn.undotree().seq_cur > first, 'did not create separate undo history')
  press(' uu')
  local tree = api.nvim_get_current_win()
  assert(tree ~= origin and vim.b[buf].nvim_undotree == tree, 'undo tree did not open')
  assert(api.nvim_win_get_position(tree)[1] > api.nvim_win_get_position(origin)[1]
    and api.nvim_win_get_position(tree)[2] == api.nvim_win_get_position(origin)[2],
    'undo tree created a vertical split')
  local row
  for i, line in ipairs(api.nvim_buf_get_lines(0, 0, -1, false)) do
    if line:match('%s' .. first .. '%s+%(') then row = i; break end
  end
  assert(row, 'earlier undo state missing from tree')
  api.nvim_win_set_cursor(tree, { row, 0 })
  api.nvim_exec_autocmds('CursorMoved', { buffer = api.nvim_get_current_buf() })
  assert(api.nvim_buf_get_lines(buf, 0, 1, false)[1] == 'hello', 'selecting undo state did not restore text')
  press(' uu')
  assert(not api.nvim_win_is_valid(tree) and api.nvim_get_current_buf() == buf, 'undo tree did not close')
end
print('Native horizontal undo tree passed')
vim.cmd('qa!')
