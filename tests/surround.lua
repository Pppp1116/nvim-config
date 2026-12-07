local function check(keys, initial, expected)
  vim.api.nvim_set_current_line(initial)
  vim.api.nvim_win_set_cursor(0, { 1, initial:find('word', 1, true) - 1 })
  vim.api.nvim_feedkeys(vim.keycode(keys), 'xt', false)
  local actual = vim.api.nvim_get_current_line()
  assert(actual == expected, ('%s: expected %q, got %q'):format(keys, expected, actual))
end

check('saiw<Down>', 'let word = 1;', 'let word = 1;')
check('viwsa<Left>', 'let word = 1;', 'let word = 1;')
check('sr)<F5>', 'let (word) = 1;', 'let (word) = 1;')
check('saiw)', 'let word = 1;', 'let (word) = 1;')
check('saiw«', 'let word = 1;', 'let «word« = 1;')
print('surround ignores special key codes')
