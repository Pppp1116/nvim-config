local api = vim.api
local function press(keys) api.nvim_feedkeys(vim.keycode(keys), 'xt', false) end
local function line(text, row, col)
  assert(api.nvim_get_current_line() == text, vim.inspect(api.nvim_get_current_line()))
  assert(vim.deep_equal(api.nvim_win_get_cursor(0), {row, col}), vim.inspect(api.nvim_win_get_cursor(0)))
  assert(api.nvim_get_mode().mode == 'n')
end
vim.g.rustaceanvim = { server = { auto_attach = false } }
vim.bo.filetype = 'rust'
vim.bo.shiftwidth = 4; vim.bo.tabstop = 4; vim.bo.expandtab = true
api.nvim_buf_set_lines(0, 0, -1, false, {'fn main() {', '', '}', '    hello', 'foo'})
api.nvim_win_set_cursor(0, {2, 0}); press('<Tab>'); line('    ', 2, 3)
api.nvim_win_set_cursor(0, {4, 0}); press('<Tab>'); line('    hello', 4, 4)
api.nvim_win_set_cursor(0, {4, 5}); press('<Tab>'); line('    h   ello', 4, 7)
press('u'); assert(api.nvim_get_current_line() == '    hello')
api.nvim_win_set_cursor(0, {5, 0}); press('<Tab>'); line('    foo', 5, 3)
local ctrl_i = vim.fn.maparg('<C-i>', 'n', false, true)
local tab = vim.fn.maparg('<Tab>', 'n', false, true)
assert(ctrl_i.lhsraw ~= tab.lhsraw and ctrl_i.desc:find('forward',1,true) and tab.desc:find('indentation',1,true))
local root = vim.fn.tempname(); vim.fn.mkdir(root, 'p')
local a,b = root..'/a.txt',root..'/b.txt'
vim.fn.writefile({'one'}, a); vim.fn.writefile({'two'}, b)
vim.cmd.edit(a); vim.cmd.edit(b); press('<C-o>')
assert(api.nvim_buf_get_name(0) == a)
press('<Tab>'); assert(api.nvim_buf_get_name(0) == a and vim.trim(api.nvim_get_current_line()) == 'one')
api.nvim_feedkeys(ctrl_i.lhsraw, 'xt', false); assert(api.nvim_buf_get_name(0) == b)
vim.fn.delete(root, 'rf')
print('Distinct Ctrl+I history and Normal-mode Tab indentation passed')
vim.cmd('qa!')
