if vim.fn.executable('fish') == 0 then
  print('Fish not installed; terminal statusline fixture skipped')
  return
end
vim.cmd('Term')
local terminal = vim.api.nvim_get_current_buf()
local function statusline()
  require('lualine').refresh({ place = { 'statusline' }, force = true })
  return vim.api.nvim_eval_statusline(vim.o.statusline, { winid = vim.api.nvim_get_current_win() }).str
end
assert(vim.wait(1000, function() return statusline():find('fish', 1, true) ~= nil end))
assert(not statusline():find("fish'", 1, true), statusline())
assert(vim.b[terminal].user_fish_terminal, 'bare Term did not record its actual shell')
vim.cmd('enew!')
vim.cmd('Term printf hello')
assert(not vim.b.user_fish_terminal, 'explicit command mislabeled as Fish')
print('Fish terminal statusline label passed')
