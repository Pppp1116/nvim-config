local api = vim.api
local function press(keys) api.nvim_feedkeys(vim.keycode(keys), 'xt', false) end
local function set(lines, row, col)
  api.nvim_buf_set_lines(0, 0, -1, false, lines)
  api.nvim_win_set_cursor(0, { row, col })
end
local function eq(expected)
  local actual = api.nvim_buf_get_lines(0, 0, -1, false)
  assert(vim.deep_equal(actual, expected), vim.inspect({ expected = expected, actual = actual }))
end
vim.g.rustaceanvim = { server = { auto_attach = false } }
vim.lsp.enable({ 'clangd', 'lua_ls', 'basedpyright', 'ruff', 'asm_lsp' }, false)
local cases = {
  { 'rust', 'fn main() {', '    for x in xs {}', '        break;' },
  { 'c', 'int main(void) {', '    while (1) {}', '        break;' },
  { 'lua', 'local function demo()', '    local tbl = {}', '        item = 1,' },
}
for _, c in ipairs(cases) do
  local ft, declaration, block, body = unpack(c)
  vim.cmd.enew({ bang = true }); vim.bo.filetype = ft
  local endline = ft == 'lua' and 'end' or '}'
  local start = { declaration, block, endline }
  set(start, 2, #block - 2)
  press('a<CR>' .. vim.trim(body) .. '<Esc>')
  local expanded = { declaration, block:sub(1, -2), body, '    }', endline }
  eq(expanded)
  assert(api.nvim_win_get_cursor(0)[1] == 3, 'cursor did not stay inside block')
  press('u'); eq(start)
  press('U'); eq(expanded)
end
-- Exact user sequence and the no-typing case: no additional brace is inserted.
vim.cmd.enew({ bang = true }); vim.bo.filetype = 'rust'
local lines = { 'fn main() {', '    for x in xs {}', '}' }
set(lines, 2, #lines[2] - 2)
press('a<CR><Cmd>lua vim.g.brace_test_cursor = vim.api.nvim_win_get_cursor(0); vim.g.brace_test_mode = vim.fn.mode()<CR><Esc>')
assert(vim.g.brace_test_mode == 'i' and vim.g.brace_test_cursor[1] == 3, 'did not enter the body')
assert(vim.g.brace_test_cursor[2] == 8, 'body was not indented correctly')
vim.g.brace_test_cursor, vim.g.brace_test_mode = nil, nil
assert(api.nvim_buf_line_count(0) == 5 and vim.fn.getline(4) == '    }')
press('u'); eq(lines)
-- Unmatched braces, existing content, strings and comments still use one Enter.
for _, sample in ipairs({
  { '    for x in xs {', '    for x in xs {' },
  { '    let s = "{}";', '    let s = "{' },
  { '    // {}', '    // {' },
  { '    let x = {value};', '    let x = {' },
  { '    let x = ();', '    let x = (' },
}) do
  local source, before = unpack(sample)
  set({ 'fn main() {', source, '}' }, 2, #before - 1)
  press('a<CR><Esc>')
  assert(api.nvim_buf_line_count(0) == 4, 'normal Enter expanded ' .. source)
end
-- A closing delimiter with trailing code stays intact.
set({ 'fn main() {', '    let value = {};', '}' }, 2, #'    let value = ')
press('a<CR>42<Esc>')
eq({ 'fn main() {', '    let value = {', '        42', '    };', '}' })
-- Dot repeat and macro replay re-execute the relative Insert-mode movement.
local two = { 'fn main() {', '    for x in xs {}', '    for y in ys {}', '}' }
local twice = { 'fn main() {', '    for x in xs {', '        break;', '    }', '    for y in ys {', '        break;', '    }', '}' }
set(two, 2, #two[2] - 2)
press('a<CR>break;<Esc>')
api.nvim_win_set_cursor(0, { 5, #two[3] - 2 }); press('.'); eq(twice)
set(two, 2, #two[2] - 2)
press('qaa<CR>break;<Esc>q')
api.nvim_win_set_cursor(0, { 5, #two[3] - 2 }); press('@a'); eq(twice)
if vim.fn.has('nvim-0.13') == 1 then
  set(two, 2, #two[2] - 2)
  press('<C-Down>')
  assert(#api.nvim_buf_get_extmarks(0, api.nvim_create_namespace('nvim.multicursor'), 0, -1, {}) == 1)
  press('a<CR><Esc><Esc>')
  eq({ 'fn main() {', '    for x in xs {', '    }', '    for y in ys {', '    }', '}' })
end
-- No filetype/indent engine: preserve ordinary text editing.
vim.cmd.enew({ bang = true }); vim.bo.filetype = 'text'
set({ '{}' }, 1, 0); press('a<CR><Esc>'); eq({'{', '}'})
print('Empty brace Enter, indentation, cursor, native undo/redo, dot/macro replay, multicursors and ordinary newline passed')
vim.cmd('qa!')
