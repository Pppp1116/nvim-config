local api = vim.api
local function press(keys) api.nvim_feedkeys(vim.keycode(keys), 'xt', false) end
local function reset()
  api.nvim_buf_set_lines(0, 0, -1, false, { '' })
  api.nvim_win_set_cursor(0, { 1, 0 })
end
local function eq(expected)
  assert(api.nvim_get_current_line() == expected,
    ('expected %q, got %q'):format(expected, api.nvim_get_current_line()))
end

for _, pair in ipairs({ '()', '[]', '{}', '""', "''", '``' }) do
  local open, close = pair:sub(1, 1), pair:sub(2)
  reset()
  press('i' .. open .. '<Esc>')
  eq(pair)
  reset()
  press('i' .. open .. '<BS><Esc>')
  eq(close)
  reset()
  press('i' .. open .. 'x<BS><Esc>')
  eq(pair)
  reset()
  press('i' .. open .. close .. 'x<Esc>')
  eq(pair .. 'x')
end
for _, pair in ipairs({ '()', '[]', '{}', '""', "''", '``' }) do
  local open = pair:sub(1, 1)
  for _, suffix in ipairs({ 'word', '2', '_name' }) do
    api.nvim_buf_set_lines(0, 0, -1, false, { suffix })
    api.nvim_win_set_cursor(0, { 1, 0 })
    press('i' .. open .. '<Esc>')
    eq(open .. suffix)
  end
  api.nvim_buf_set_lines(0, 0, -1, false, { ' ;' })
  api.nvim_win_set_cursor(0, { 1, 0 })
  press('i' .. open .. '<Esc>')
  eq(pair .. ' ;')
end
-- A manually typed closing double quote should not add another quote.
for _, prefix in ipairs({ 'hello', 'value2', '_name', '42', 'foo_' }) do
  reset()
  api.nvim_buf_set_lines(0, 0, -1, false, { prefix })
  press('A"<Esc>')
  eq(prefix .. '"')
end
-- Opening a string after punctuation or whitespace still adds a pair.
for _, prefix in ipairs({ 'let s = ', 'call(', 'key: ' }) do
  reset()
  api.nvim_buf_set_lines(0, 0, -1, false, { prefix })
  press('A"<Esc>')
  eq(prefix .. '""')
end
-- Closing an already paired string after a word skips the existing quote.
reset()
api.nvim_buf_set_lines(0, 0, -1, false, { '"hello"' })
press('$i"!<Esc>')
eq('"hello"!')
-- A backslash followed by a double quote at EOL is a single escaped quote.
reset()
api.nvim_buf_set_lines(0, 0, -1, false, { 'escape' .. string.char(92) })
press('A"<Esc>')
eq('escape' .. string.char(92) .. '"')

reset()
api.nvim_buf_set_lines(0, 0, -1, false, { "don" })
press("A't<Esc>")
eq("don't")
reset()
press('iabc<BS><Esc>')
eq('ab')
reset()
press('i{<CR><Esc>')
assert(api.nvim_buf_line_count(0) == 3)
assert(vim.fn.getline(1) == '{' and vim.fn.getline(3) == '}', 'paired Enter no longer works')
assert(vim.fn.maparg('<BS>', 'i') == '', 'Insert Backspace is not native')
print('Automatic pairs, single-character Backspace, closing skips and paired Enter passed')
vim.cmd('qa!')
