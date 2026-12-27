local api = vim.api
local root = vim.fn.tempname()
vim.fn.mkdir(root, 'p')
local function press() api.nvim_feedkeys(vim.keycode(' bd'), 'mx', false) end
local function create(name)
  local path = root .. '/' .. name
  vim.fn.writefile({ name }, path)
  vim.cmd.edit(path)
  return api.nvim_get_current_buf()
end
local previous = create('previous.txt')
api.nvim_buf_set_lines(previous, 0, -1, false, { 'unsaved in previous' })
local target = create('target.txt')
vim.cmd.split()
local wins = vim.fn.win_findbuf(target)
assert(#wins == 2)
vim.cmd('tab split')
local third = api.nvim_get_current_win()
wins = vim.fn.win_findbuf(target)
assert(#wins == 3)
local windows = #api.nvim_list_wins()
local current_tab = api.nvim_get_current_tabpage()
api.nvim_buf_set_lines(target, 0, -1, false, { 'unsaved target' })
press()
assert(api.nvim_buf_is_valid(target) and vim.bo[target].modified and #api.nvim_list_wins() == windows,
  'modified buffer was closed')
assert(api.nvim_get_current_win() == third)
vim.cmd.write()
press()
assert(not api.nvim_buf_is_valid(target), 'closed file remains present')
assert(#api.nvim_list_wins() == windows and api.nvim_get_current_tabpage() == current_tab
  and api.nvim_get_current_win() == third, 'closing file altered layout/focus')
for _, win in ipairs(wins) do
  assert(api.nvim_win_is_valid(win) and api.nvim_win_get_buf(win) == previous, 'split not reused')
end
assert(vim.bo[previous].modified and api.nvim_buf_get_lines(previous, 0, 1, false)[1] == 'unsaved in previous')
-- With no eligible other buffer, replace the file with an ordinary blank one.
vim.cmd.tabonly()
vim.bo[previous].modified = false -- only disposable fixture data
press()
assert(not api.nvim_buf_is_valid(previous) and vim.bo.buftype == ''
  and api.nvim_buf_get_name(0) == '' and api.nvim_get_current_line() == '',
  'last file did not leave an empty editing buffer')
-- A running terminal and an Oil directory must not be closed by Space bd.
local term = api.nvim_get_current_buf()
local job = vim.fn.jobstart({ 'sh' }, { term = true, cwd = root })
assert(job > 0)
require('workflows').close_file()
assert(api.nvim_buf_is_valid(term) and vim.fn.jobwait({job}, 0)[1] == -1, 'closed a running terminal')
vim.fn.jobstop(job)
require('oil').open(root)
vim.wait(3000, function() return vim.bo.filetype == 'oil' end)
local oil = api.nvim_get_current_buf()
require('workflows').close_file()
assert(api.nvim_buf_is_valid(oil) and vim.bo.filetype == 'oil', 'closed Oil as a file')
vim.fn.delete(root, 'rf')
print('Close file preserves splits, tabs, modified buffers and terminal/Oil panes')
vim.cmd('qa!')
