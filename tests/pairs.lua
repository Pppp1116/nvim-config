local api = vim.api
local function press(keys) api.nvim_feedkeys(vim.keycode(keys), 'xt', false) end
local function set(line, col)
  api.nvim_buf_set_lines(0, 0, -1, false, { line })
  api.nvim_win_set_cursor(0, { 1, col or 0 })
end
local function eq(expected)
  assert(api.nvim_get_current_line() == expected,
    ('expected %q, got %q'):format(expected, api.nvim_get_current_line()))
end

assert(not require('lazy.core.config').plugins['mini.pairs'], 'automatic pairing plugin still configured')
assert(not require('blink.cmp.config').completion.accept.auto_brackets.enabled, 'Blink guesses delimiters')
vim.g.rustaceanvim = { server = { auto_attach = false } }
for _, ft in ipairs({ 'text', 'rust', 'python', 'c', 'lua' }) do
  vim.cmd.enew({ bang = true })
  vim.bo.filetype = ft
  for _, pair in ipairs({ '()', '[]', '{}', '""', "''", '``', '<>' }) do
    local open, close = pair:sub(1, 1), pair:sub(2)
    local open_key = open == '<' and '<lt>' or open
    set('')
    press('i' .. open_key .. '<Esc>')
    eq(open)
    set('')
    press('i' .. open_key .. 'text' .. close .. '<Esc>')
    eq(open .. 'text' .. close)
    set(close)
    press('i' .. close .. '<Esc>')
    eq(close .. close)
    set('word')
    press('i' .. open_key .. '<Esc>')
    eq(open .. 'word')
    set('word')
    press('A' .. close .. '<Esc>')
    eq('word' .. close)
    set('')
    press('i' .. open_key .. '<BS><Esc>')
    eq('')
  end
end
vim.cmd.enew({ bang = true })
set('')
press('i{<CR><Esc>')
assert(api.nvim_buf_line_count(0) == 2 and vim.fn.getline(1) == '{'
  and not vim.fn.getline(2):find('}', 1, true), 'Enter added a closing brace')
assert(vim.fn.maparg('<BS>', 'i') == '', 'Insert Backspace is not native')
print('Literal delimiters in five filetypes, single-character Backspace and native Enter passed')
vim.cmd('qa!')
