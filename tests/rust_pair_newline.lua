local api = vim.api
vim.g.rustaceanvim = { server = { auto_attach = false } }
local file = vim.fn.tempname() .. '.rs'
vim.cmd.edit(file)

local function check(before, col, keys, expected)
  api.nvim_buf_set_lines(0, 0, -1, false, { 'fn main() {', before, '}' })
  api.nvim_win_set_cursor(0, { 2, col })
  api.nvim_feedkeys(vim.keycode('i<CR>' .. keys .. '<Esc>'), 'xt', false)
  local lines = api.nvim_buf_get_lines(0, 1, -2, false)
  assert(vim.deep_equal(lines, expected), vim.inspect(lines))
end

check('    outer();', 10, '42', { '    outer(', '        42', '    );' })
check('    let x = [];', 13, '42', { '    let x = [', '        42', '    ];' })
check('    let x = {};', 13, '42', { '    let x = {', '        42', '    };' })
vim.fn.delete(file)
print('Rust pair newline indentation passed')
