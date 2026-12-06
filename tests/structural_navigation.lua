local api = vim.api
local function eq(expected, actual)
  assert(vim.deep_equal(expected, actual),
    ('expected %s, got %s'):format(vim.inspect(expected), vim.inspect(actual)))
end

local function keys(input)
  api.nvim_feedkeys(vim.keycode(input), 'xt', false)
end

local function set(lines, row, word)
  api.nvim_buf_set_lines(0, 0, -1, false, lines)
  api.nvim_win_set_cursor(0, { row, word and assert(lines[row]:find(word, 1, true)) - 1 or 0 })
end

local function line()
  return api.nvim_get_current_line()
end

local function yank(input)
  keys(input .. '"zy')
  return vim.fn.getreg('z')
end

local temp = vim.fn.tempname() .. '.rs'
local ok, err = xpcall(function()
  vim.opt.clipboard = ''
  api.nvim_del_augroup_by_name('UserFormatAndSaveOnInsertLeave')
  vim.g.rustaceanvim = { server = { auto_attach = false } }
  vim.cmd.edit(temp)
  eq('rust', vim.bo.filetype)
  eq('rust', vim.bo.syntax)
  eq(nil, vim.treesitter.highlighter.active[api.nvim_get_current_buf()])
  eq('catppuccin-mocha', vim.g.colors_name)

  local complex = 'nested: Result<Vec<(u8, u8)>, String>'
  local signature = 'fn demo(first: i32, ' .. complex .. ', last: bool) {}'
  set({ signature }, 1, 'Vec')
  eq(complex .. ', ', yank('vaa'))
  set({ signature }, 1, 'String')
  eq(complex, yank('via'))
  set({ signature }, 1, 'Vec')
  keys('daa')
  eq('fn demo(first: i32, last: bool) {}', line())
  set({ signature }, 1, 'first')
  keys('daa')
  eq('fn demo(' .. complex .. ', last: bool) {}', line())
  set({ signature }, 1, 'last')
  keys('daa')
  eq('fn demo(first: i32, ' .. complex .. ') {}', line())
  set({ signature }, 1, 'Vec')
  keys('ciareplacement: usize<Esc>')
  eq('fn demo(first: i32, replacement: usize, last: bool) {}', line())

  set({ 'fn demo(', '    first: i32,', '    ' .. complex .. ',', '    last: bool,', ') {}' }, 3, 'String')
  keys('daa')
  eq({ 'fn demo(', '    first: i32,', '    last: bool,', ') {}' }, api.nvim_buf_get_lines(0, 0, -1, false))
  set({ 'fn demo(' .. complex .. ',) {}' }, 1, 'Vec')
  keys('daa')
  eq('fn demo() {}', line())
  set({ 'fn demo(' .. complex .. ', /* keep */ last: bool) {}' }, 1, 'Vec')
  keys('daa')
  eq('fn demo( /* keep */ last: bool) {}', line())
  set({ 'fn demo() { call(Factory::<u8, u16>::new(), second); }' }, 1, 'u16')
  keys('daa')
  eq('fn demo() { call(second); }', line())

  local source = {
    'fn first() {}',
    'fn second(x: Result<u8, u16>, y: i32) {',
    '    for item in 0..y { consume(item); }',
    '    if y > 0 { consume(x); }',
    '    if y < 0 { consume(y); }',
    '}',
    'fn third() {}',
  }
  set(source, 1)
  keys(']m')
  eq({ 2, 0 }, api.nvim_win_get_cursor(0))
  keys(']g]g')
  eq({ 2, assert(source[2]:find('y:', 1, true)) - 1 }, api.nvim_win_get_cursor(0))
  keys('[g')
  eq({ 2, assert(source[2]:find('x:', 1, true)) - 1 }, api.nvim_win_get_cursor(0))
  keys(']o]k]k')
  eq({ 5, 4 }, api.nvim_win_get_cursor(0))
  keys('[k')
  eq({ 4, 4 }, api.nvim_win_get_cursor(0))
  keys('[o')
  eq({ 3, 4 }, api.nvim_win_get_cursor(0))
  keys(']M')
  eq({ 6, 0 }, api.nvim_win_get_cursor(0))
  keys('[m')
  eq({ 2, 0 }, api.nvim_win_get_cursor(0))
  keys('[M')
  eq({ 1, #source[1] - 1 }, api.nvim_win_get_cursor(0))

  set(source, 3, 'consume')
  eq('consume(item)', yank('vaf'))
  set(source, 3, 'consume')
  eq('item', yank('vif'))
  set(source, 2, 'x:')
  eq('y: i32', yank('vina'))
  set(source, 2, 'y:')
  eq('x: Result<u8, u16>', yank('vila'))
  set(source, 3, 'consume')
  eq(table.concat(vim.list_slice(source, 2, 6), '\n'), yank('vaF'))

  set(source, 1)
  keys(' jthird<CR>')
  eq({ 7, 3 }, api.nvim_win_get_cursor(0))
  set(source, 3, 'item);')
  keys(' J;;;,<CR>')
  eq('consume(item)', yank(''))
  set({ 'fn f() { x + x + x; }' }, 1)
  keys('fx;,')
  eq({ 1, 9 }, api.nvim_win_get_cursor(0))
  eq('', vim.fn.maparg('f', 'n'))
  eq('', vim.fn.maparg('S', 'x'))
  eq(nil, vim.treesitter.highlighter.active[api.nvim_get_current_buf()])
end, debug.traceback)
vim.fn.delete(temp)
if not ok then
  vim.api.nvim_err_writeln(err)
  vim.cmd.cquit()
end
print('structural navigation passed')
vim.cmd('qa!')
