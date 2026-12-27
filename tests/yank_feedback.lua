local api = vim.api
local function press(keys) api.nvim_feedkeys(vim.keycode(keys), 'xt', false) end
api.nvim_buf_set_lines(0, 0, -1, false, { 'one two three' })
api.nvim_win_set_cursor(0, { 1, 0 })
press('yiw')
local ns = api.nvim_get_namespaces()['nvim.hl.events']
assert(ns, 'Neovim highlight namespace unavailable')
local function marks()
  return api.nvim_buf_get_extmarks(0, ns, 0, -1, { details = true })
end
local yank = marks()
assert(#yank == 1 and yank[1][2] == 0 and yank[1][3] == 0 and yank[1][4].end_col == 3,
  'yank did not highlight the exact copied word')
assert(vim.fn.getreg('"') == 'one')
assert(vim.wait(1000, function() return #marks() == 0 end), 'yank highlight did not clear')
press('dw')
assert(#marks() == 0, 'delete should not flash as a yank')
press('vey')
assert(#marks() > 0, 'visual yank should flash too')
print('Yank feedback highlights copied text, clears, and ignores deletes')
vim.cmd('qa!')
