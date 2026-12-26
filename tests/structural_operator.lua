-- A start motion should exclude the endpoint toward the end of the buffer,
-- like native word/sentence/section starts. End motions remain inclusive.
local api = vim.api
local function set(lines, row, col)
  api.nvim_buf_set_lines(0, 0, -1, false, lines)
  api.nvim_win_set_cursor(0, { row, col })
end
local function keys(input) api.nvim_feedkeys(vim.keycode(input), 'mx', false) end
local function eq(expected, actual)
  assert(vim.deep_equal(expected, actual),
    ('expected %s, got %s'):format(vim.inspect(expected), vim.inspect(actual)))
end
local function lines(expected) eq(expected, api.nvim_buf_get_lines(0, 0, -1, false)) end
local source = { 'fn main() {', '    let a = 1;', '    let b = 2;', '    let c = 3;', '}' }
local rest = { source[1], source[3], source[4], source[5] }
local ok, err = xpcall(function()
  vim.g.rustaceanvim = { server = { auto_attach = false } }
  vim.cmd.edit(vim.fn.tempname() .. '.rs')
  set(source, 2, 4)
  keys('d]s')
  lines(rest)
  eq({ 2, 4 }, api.nvim_win_get_cursor(0))
  keys('.')
  lines({ source[1], source[4], source[5] })

  set(source, 3, 4)
  keys('d[s')
  lines(rest)
  set(source, 2, 4)
  keys('d2]s')
  lines({ source[1], source[4], source[5] })

  set({ 'fn first() {}', '', 'fn second() {}' }, 1, 0)
  keys('d]f')
  lines({ 'fn second() {}' })
  set({ 'fn first() {}', '', 'fn second() {}' }, 3, 0)
  keys('d[f')
  lines({ 'fn second() {}' })

  set(source, 2, 4)
  keys('c]sX<Esc>')
  lines({ source[1], '    Xlet b = 2;', source[4], source[5] })
  set({ 'fn main() { f(first, second); }' }, 1, 14)
  keys('d]a')
  lines({ 'fn main() { f(second); }' })
  set({ 'fn main() { f(first, second); }' }, 1, 21)
  keys('d[a')
  lines({ 'fn main() { f(second); }' })

  set(source, 2, 4)
  keys('"zy]s')
  eq('let a = 1;\n    ', vim.fn.getreg('z'))
  lines(source)
  set(source, 2, 4)
  keys('"zy]S')
  eq('let a = 1;', vim.fn.getreg('z'))
  lines(source)

  -- A Visual selection is deliberately inclusive; its highlighted endpoint
  -- must still be included. Normal cursor-only motion must not change either.
  set(source, 2, 4)
  keys('v]s"zy')
  eq('let a = 1;\n    l', vim.fn.getreg('z'))
  set(source, 2, 4)
  keys(']s')
  eq({ 3, 4 }, api.nvim_win_get_cursor(0))
  lines(source)

  -- Missing destinations leave the operator and text untouched.
  set(source, 4, 4)
  keys('d]s')
  lines(source)
  eq('n', api.nvim_get_mode().mode)

  -- Shared structural mappings must also work in supported non-Rust buffers.
  vim.lsp.enable({ 'clangd', 'basedpyright', 'ruff', 'lua_ls' }, false)
  for _, case in ipairs({
    { 'c', { 'void first(void) {}', '', 'void second(void) {}' }, { 'void second(void) {}' } },
    { 'cpp', { 'void first() {}', '', 'void second() {}' }, { 'void second() {}' } },
    { 'lua', { 'function first() end', '', 'function second() end' }, { 'function second() end' } },
    { 'python', { 'def first():', '    pass', '', 'def second():', '    pass' }, { 'def second():', '    pass' } },
  }) do
    vim.bo.filetype = case[1]
    set(case[2], 1, 0)
    keys('d]f')
    lines(case[3])
  end
end, debug.traceback)
if not ok then api.nvim_err_writeln(err); vim.cmd.cquit() end
print('Structural start operators preserve the next item and repeat correctly')
vim.cmd('qa!')
