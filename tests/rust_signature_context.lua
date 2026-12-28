local api = vim.api
local signature = require('rust_signature')
local buf = api.nvim_get_current_buf()
vim.bo[buf].filetype = 'rust'
assert(vim.treesitter.get_parser(buf, 'rust'), 'Rust parser required')

local cases = {
  { 'fn f() -> Vec<u8> {}', 'u8>', true },
  { 'fn f() -> Vec<Vec<u8>> {}', 'u8>', false },
  { 'fn f() -> Vec<Vec<u8> {}', 'u8>', false },
  { 'fn f() -> Vec<Vec<u8>> {}', 'u8>>', true },
  { 'fn f() { foo(Vec::<u8>) }', 'u8>', false },
  { 'fn f() { foo(Vec::<u8> }', 'u8>', false },
  { 'fn f() { foo(x > y) }', 'x >', false },
  { 'fn f() { let x = "Vec<u8>"; }', 'u8>', false },
  { 'fn f<T: Copy>() {}', 'Copy>', true },
  { 'fn f() { let _ = Vec::<u8>::new(); }', 'u8>', true },
  { 'fn f() { let x = 1 > 0; }', '1 >', false },
}
for _, case in ipairs(cases) do
  api.nvim_buf_set_lines(buf, 0, -1, false, { case[1] })
  local _, col = assert(case[1]:find(case[2], 1, true))
  vim.treesitter.get_parser(buf, 'rust'):parse()
  assert(signature.should_close(buf, 0, col) == case[3], case[1] .. ' @ ' .. case[2])
end
-- Multiline, outer context remains open.
api.nvim_buf_set_lines(buf, 0, -1, false, { 'fn f() -> Vec<', '    Vec<u8>', '> {}' })
vim.treesitter.get_parser(buf, 'rust'):parse()
assert(not signature.should_close(buf, 1, 11))
assert(signature.should_close(buf, 2, 1))
print('Rust signature context: generic closure, nested/multiline and calls/comparisons passed')
