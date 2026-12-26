local api = vim.api
local function eq(expected, actual)
  assert(vim.deep_equal(expected, actual),
    ('expected %s, got %s'):format(vim.inspect(expected), vim.inspect(actual)))
end
local function set(line, word)
  api.nvim_buf_set_lines(0, 0, -1, false, { line })
  api.nvim_win_set_cursor(0, { 1, assert(line:find(word, 1, true)) - 1 })
end
local function keys(input) api.nvim_feedkeys(vim.keycode(input), 'mx', false) end
local function check(line, word, expected, input)
  set(line, word)
  keys(input or 'daa')
  eq(expected, api.nvim_get_current_line())
end
local ok, err = xpcall(function()
  vim.g.rustaceanvim = { server = { auto_attach = false } }
  vim.cmd.edit(vim.fn.tempname() .. '.rs')
  check('fn f(#[cfg(unix)] a: i32, b: i32) {}', 'a:', 'fn f(b: i32) {}')
  check('fn f(#[cfg(unix)] a: i32, b: i32) {}', '#[', 'fn f(b: i32) {}')
  check('fn f(a: i32, #[cfg(unix)] b: i32, c: i32) {}', 'b:', 'fn f(a: i32, c: i32) {}')
  check('fn f(a: i32, #[cfg(unix)] b: i32) {}', 'b:', 'fn f(a: i32) {}')
  check('fn f(#[cfg(unix)] #[allow(unused)] a: i32, b: i32) {}', 'a:', 'fn f(b: i32) {}')
  check('fn f() { foo(#[cfg(unix)] #[allow(unused)] a, b); }', ' a,', 'fn f() { foo(b); }')
  check('fn f(a: i32, #[cfg(unix)] b: i32, c: i32) {}', 'a:', 'fn f(#[cfg(unix)] b: i32, c: i32) {}')
  check('fn f(#[cfg(unix)] a: i32, b: i32) {}', 'a:', 'fn f(#[cfg(unix)] c: u8, b: i32) {}', 'ciac: u8<Esc>')
  check('fn f(#[cfg(unix)] a: i32, /* keep */ b: i32) {}', 'a:', 'fn f( /* keep */ b: i32) {}')
  api.nvim_buf_set_lines(0, 0, -1, false, {
    'fn f(', '    #[cfg(unix)]', '    a: i32,', '    b: i32,', ') {}',
  })
  api.nvim_win_set_cursor(0, { 3, 4 })
  keys('daa')
  eq({ 'fn f(', '    b: i32,', ') {}' }, api.nvim_buf_get_lines(0, 0, -1, false))
  local line = 'fn f(a: i32, #[cfg(unix)] b: i32) {}'
  set(line, 'a:')
  keys(']a')
  eq({ 1, assert(line:find('b:', 1, true)) - 1 }, api.nvim_win_get_cursor(0))
  keys('[a')
  eq({ 1, assert(line:find('a:', 1, true)) - 1 }, api.nvim_win_get_cursor(0))
end, debug.traceback)
if not ok then api.nvim_err_writeln(err); vim.cmd.cquit() end
print('Rust argument motions keep attributes attached to their own argument')
vim.cmd('qa!')
