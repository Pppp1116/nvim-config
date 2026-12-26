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
local source = { 'fn first() {}', 'fn second() {}', 'fn third() {}' }
local rest = { source[2], source[3] }
local ok, err = xpcall(function()
  vim.g.rustaceanvim = { server = { auto_attach = false } }
  vim.cmd.edit(vim.fn.tempname() .. '.rs')
  set(source, 1, 0)
  keys('d]f')
  lines(rest)
  eq({ 1, 0 }, api.nvim_win_get_cursor(0))
  keys('.')
  lines({ source[3] })

  set(source, 2, 0)
  keys('d[f')
  lines(rest)
  set(source, 1, 0)
  keys('d2]f')
  lines({ source[3] })

  set({ 'fn first() {}', '', 'fn second() {}' }, 1, 0)
  keys('d]f')
  lines({ 'fn second() {}' })
  set({ 'fn first() {}', '', 'fn second() {}' }, 3, 0)
  keys('d[f')
  lines({ 'fn second() {}' })

  set(source, 1, 0)
  keys('c]fX<Esc>')
  lines({ 'X', source[2], source[3] })
  set({ 'fn main() { f(first, second); }' }, 1, 14)
  keys('d]a')
  lines({ 'fn main() { f(second); }' })
  set({ 'fn main() { f(first, second); }' }, 1, 21)
  keys('d[a')
  lines({ 'fn main() { f(second); }' })

  set(source, 1, 0)
  keys('"zy]f')
  eq('fn first() {}\n', vim.fn.getreg('z'))
  lines(source)
  set(source, 1, 0)
  keys('"zy]F')
  eq('fn first() {}', vim.fn.getreg('z'))
  lines(source)

  -- A Visual selection is deliberately inclusive; its highlighted endpoint
  -- must still be included. Normal cursor-only motion must not change either.
  set(source, 1, 0)
  keys('v]f"zy')
  eq('fn first() {}\nf', vim.fn.getreg('z'))
  set(source, 1, 0)
  keys(']f')
  eq({ 2, 0 }, api.nvim_win_get_cursor(0))
  lines(source)

  -- Missing destinations leave the operator and text untouched.
  set(source, 3, 0)
  keys('d]f')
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
