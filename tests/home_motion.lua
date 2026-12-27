local api = vim.api
local function press(keys) api.nvim_feedkeys(vim.keycode(keys), 'xt', false) end
local function set(line)
  api.nvim_buf_set_lines(0, 0, -1, false, { line })
  api.nvim_win_set_cursor(0, { 1, #line - 1 })
end
for _, line in ipairs({ '    alphabet', '\t  alphabet', 'alphabet' }) do
  local first = assert(line:find('%S')) - 1
  set(line)
  press('<Home>')
  assert(api.nvim_win_get_cursor(0)[2] == first, 'Normal Home did not reach first text')
  set(line)
  press('A<Home>X<Esc>')
  assert(api.nvim_get_current_line() == line:sub(1, first) .. 'X' .. line:sub(first+1),
    'Insert Home did not insert at first text')
  set(line)
  press('v<Home>y')
  assert(vim.fn.getreg('"') == line:sub(first+1), 'Visual Home did not retain selection')
  set(line)
  press('d<Home>')
  assert(api.nvim_get_current_line() == line:sub(1, first) .. line:sub(-1), 'Operator Home should use ^')
end
-- Prompt and terminal mappings remain native.
assert(vim.fn.maparg('<Home>', 'c') == '' and vim.fn.maparg('<Home>', 't') == '')
print('Home moves to first non-whitespace in Normal, Insert, Visual and operator modes')
vim.cmd('qa!')
