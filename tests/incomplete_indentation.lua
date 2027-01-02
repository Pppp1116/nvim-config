local api = vim.api
local function press(keys) api.nvim_feedkeys(vim.keycode(keys), 'xt', false) end
vim.g.rustaceanvim = { server = { auto_attach = false } }
vim.lsp.enable({ 'clangd', 'lua_ls', 'basedpyright', 'ruff' }, false)

local function set(filetype, lines, row)
  vim.cmd.enew({ bang = true })
  vim.bo.filetype = filetype
  api.nvim_buf_set_lines(0, 0, -1, false, lines)
  api.nvim_win_set_cursor(0, { row, 0 })
end
local function expect(row, spaces, context)
  local actual = vim.fn.getline(row)
  assert(actual == string.rep(' ', spaces), context .. ': ' .. vim.inspect(actual))
end

-- Missing closing delimiters must not reset indentation to column zero.
local examples = {
  { 'rust', { 'fn main() {', '' }, 2, 4 },
  { 'rust', { 'fn main() {', '    if true {', '' }, 3, 8 },
  { 'rust', { 'fn main() {', '    match value {', '        Some(x) => {', '' }, 4, 12 },
  { 'rust', { 'fn main() {', '    let items = [', '' }, 3, 8 },
  { 'rust', { 'fn main() {', '    let x = f(', '' }, 3, 8 },
  { 'rust', { 'fn main() {', '    let x = 1;', '' }, 3, 4 },
  { 'rust', { 'fn main() {', '    if true {', '        work();', '    }', '' }, 5, 4 },
  { 'rust', { 'fn main() {', '    // comment', '' }, 3, 4 },
  { 'rust', { 'fn main() {', '    if true {', '', '    }', '}' }, 3, 8 },
  { 'rust', { 'fn main() {', '    if true {', '        work();', '    }', '', '}' }, 5, 4 },
  { 'rust', { 'fn main() {', '    let bad = ;', '}', '' }, 4, 0 },
  { 'rust', { 'fn main() {', '    let bad = ;', '}', '', 'fn other() {}' }, 4, 0 },
  { 'c', { 'int main() {', '    if (1) {', '' }, 3, 8 },
  { 'cpp', { 'int main() {', '    if (true) {', '' }, 3, 8 },
  { 'lua', { 'local function f()', '    if true then', '' }, 3, 8 },
  { 'python', { 'def f():', '    if True:', '' }, 3, 8 },
  { 'text', { '    word', '' }, 2, 4 },
}
for _, case in ipairs(examples) do
  local ft, lines, row, spaces = unpack(case)
  for _, whitespace in ipairs({ '', ' ', '\t    ', '                ' }) do
    for _, mode in ipairs({ 'n', 'i' }) do
      local copy = vim.deepcopy(lines)
      copy[row] = whitespace
      set(ft, copy, row)
      press(mode == 'n' and '<Tab>' or 'i<Tab><Esc>')
      expect(row, spaces, ft .. ' ' .. mode .. ': ' .. table.concat(lines, '|'))
      press('<Tab>')
      expect(row, spaces, 'repeating Tab changed indentation')
      assert(api.nvim_get_mode().mode == 'n')
      for i, line in ipairs(lines) do
        if i ~= row then assert(vim.fn.getline(i) == line, 'Tab edited a different line') end
      end
    end
  end
end

-- A parsed raw string must retain its literal indentation even if another
-- statement in the same file has a syntax error.
set('rust', { 'fn f() {', '    let bad = ;', '    let text = r#"a', '', 'b"#;', '}' }, 4)
press('<Tab>')
expect(4, 0, 'raw string with unrelated syntax error')

-- The same indentation engine is used by Enter and o; keep manual closing.
for _, key in ipairs({ 'A<CR>', 'o' }) do
  set('rust', { 'fn main() {', '    if true {' }, 2)
  press(key .. 'work();<Esc>')
  assert(vim.fn.getline(3) == '        work();', vim.inspect(api.nvim_buf_get_lines(0, 0, -1, false)))
end

-- Type actual closers before the containing function is complete. A wrong
-- dedent here also poisons indentation of the following line.
for _, case in ipairs({
  { 'if true {<CR>return;<CR>}<CR>let x = 1;',
    { '    if true {', '        return;', '    }', '    let x = 1;' } },
  { 'let a = [<CR>1,<CR>2,<CR>];<CR>let x = 1;',
    { '    let a = [', '        1,', '        2,', '    ];', '    let x = 1;' } },
  { 'let a = call(<CR>1,<CR>2,<CR>);<CR>let x = 1;',
    { '    let a = call(', '        1,', '        2,', '    );', '    let x = 1;' } },
  { 'match val {<CR>Some(x) => {<CR>work(x);<CR>}<CR>None => {}<CR>}<CR>let x = 1;',
    { '    match val {', '        Some(x) => {', '            work(x);', '        }',
      '        None => {}', '    }', '    let x = 1;' } },
}) do
  set('rust', { '' }, 1)
  press('ifn main() {<CR>' .. case[1] .. '<Esc>')
  local expected = { 'fn main() {' }
  vim.list_extend(expected, case[2])
  local actual = api.nvim_buf_get_lines(0, 0, -1, false)
  assert(vim.deep_equal(actual, expected), vim.inspect(actual))
end

-- Changing filetype must not retain another language's fallback.
set('rust', { 'fn main() {', '' }, 2)
vim.bo.filetype = 'text'
api.nvim_buf_set_lines(0, 0, -1, false, { '    word', '' })
press('<Tab>')
expect(2, 4, 'text after Rust filetype change')

print('Incomplete syntax indentation, repeated Tab, native fallback and Enter/o passed')
vim.cmd('qa!')
