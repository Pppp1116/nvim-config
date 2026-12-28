local api = vim.api
local root = vim.fn.tempname()
local jobs = {}
local function eq(expected, actual)
  assert(vim.deep_equal(expected, actual),
    ('expected %s, got %s'):format(vim.inspect(expected), vim.inspect(actual)))
end
local function quickfix(buf, line, col, context)
  vim.fn.setqflist({}, ' ', { items = { { bufnr = buf, lnum = line, col = col, text = 'test' } }, context = context or {} })
  vim.cmd.copen()
  -- Exercise the same shortcut as the user, including the quickfix mapping.
  api.nvim_feedkeys('gd', 'mx', false)
end
local function run()
  vim.fn.mkdir(root, 'p')
  vim.g.rustaceanvim = { server = { auto_attach = false } }
  local file = root .. '/source.rs'
  local source = { 'fn main() {', '    let café = foo();', '    let x = 1;', '}' }
  vim.fn.writefile(source, file)
  vim.cmd.edit(file)
  local code_win = api.nvim_get_current_win()
  local code = api.nvim_get_current_buf()
  api.nvim_buf_set_lines(code, 2, 3, false, { '    let x = 2;' })

  quickfix(code, 3, 5, { cwd = root })
  eq(code_win, api.nvim_get_current_win())
  eq({ 3, 4 }, api.nvim_win_get_cursor(0))
  assert(vim.bo[code].modified and api.nvim_buf_get_lines(code, 2, 3, false)[1] == '    let x = 2;')
  eq(source, vim.fn.readfile(file))
  vim.cmd.cclose()

  -- Native quickfix mappings handle numeric counts, unlike plain command maps.
  for key, desc in pairs({ [']q'] = ':cnext', ['[q'] = ':cprevious' }) do
    local mapping = vim.fn.maparg(key, 'n', false, true)
    eq(desc, mapping.desc)
    assert(type(mapping.callback) == 'function')
  end
  vim.fn.setqflist({}, ' ', { items = {
    { bufnr = code, lnum = 1, col = 1, text = 'first' },
    { bufnr = code, lnum = 2, col = 1, text = 'second' },
    { bufnr = code, lnum = 3, col = 1, text = 'third' },
  } })
  vim.cmd.cfirst()
  api.nvim_feedkeys('2]q', 'mx', false)
  eq(3, vim.fn.getqflist({ idx = 0 }).idx)
  eq({ 3, 0 }, api.nvim_win_get_cursor(0))
  api.nvim_feedkeys('2[q', 'mx', false)
  eq(1, vim.fn.getqflist({ idx = 0 }).idx)
  eq({ 1, 0 }, api.nvim_win_get_cursor(0))
  api.nvim_feedkeys(']q', 'mx', false)
  eq(2, vim.fn.getqflist({ idx = 0 }).idx)
  api.nvim_feedkeys('[q', 'mx', false)
  eq(1, vim.fn.getqflist({ idx = 0 }).idx)
  assert(vim.bo[code].modified)

  -- A Rust compiler reports character columns; LSP list entries are already
  -- byte offsets, including when a multibyte character precedes the target.
  local byte = assert(source[2]:find('foo', 1, true))
  local char = vim.str_utfindex(source[2], 'utf-32', byte - 1) + 1
  quickfix(code, 2, char, { cwd = root })
  eq({ 2, byte - 1 }, api.nvim_win_get_cursor(0))
  vim.cmd.cclose()
  quickfix(code, 2, byte, { method = 'textDocument/references', bufnr = code })
  eq({ 2, byte - 1 }, api.nvim_win_get_cursor(0))
  vim.cmd.cclose()

  -- A loclist uses the owner source window and must not reload unsaved content.
  vim.fn.setloclist(0, {}, ' ', { items = { { bufnr = code, lnum = 3, col = 5, text = 'test' } } })
  vim.cmd.lopen()
  api.nvim_feedkeys('gd', 'mx', false)
  eq(code_win, api.nvim_get_current_win())
  eq({ 3, 4 }, api.nvim_win_get_cursor(0))
  assert(vim.bo[code].modified)
  vim.cmd.lclose()

  -- Opening quickfix from a terminal must prefer the existing source window,
  -- leaving the terminal process, scrollback and window untouched.
  vim.cmd.split()
  vim.cmd.enew()
  local terminal_win = api.nvim_get_current_win()
  local job = vim.fn.jobstart({ 'sh', '-c', 'printf "hello\\n"; read x' }, { term = true })
  jobs[#jobs+1] = job
  local terminal = api.nvim_get_current_buf()
  assert(vim.wait(1000, function() return api.nvim_buf_get_lines(terminal, 0, 1, false)[1] == 'hello' end))
  vim.cmd.stopinsert()
  local scrollback = api.nvim_buf_get_lines(terminal, 0, -1, false)
  quickfix(code, 3, 5, { cwd = root })
  eq(code_win, api.nvim_get_current_win())
  eq(terminal, api.nvim_win_get_buf(terminal_win))
  eq(scrollback, api.nvim_buf_get_lines(terminal, 0, -1, false))
  assert(vim.fn.jobwait({job}, 0)[1] == -1 and vim.bo[code].modified)
  vim.cmd.cclose()

  -- A valid LSP entry may name a new source buffer which has never been saved.
  local new = root .. '/new.rs'
  vim.cmd.edit(new)
  local unsaved = api.nvim_get_current_buf()
  api.nvim_buf_set_lines(unsaved, 0, -1, false, { 'fn first() {}', 'fn second() {}' })
  api.nvim_set_current_win(terminal_win)
  assert(vim.fn.filereadable(new) == 0)
  quickfix(unsaved, 2, 4, { method = 'textDocument/references', bufnr = unsaved })
  eq(code_win, api.nvim_get_current_win())
  eq(unsaved, api.nvim_get_current_buf())
  eq({ 2, 3 }, api.nvim_win_get_cursor(0))
  assert(vim.bo[unsaved].modified and vim.fn.filereadable(new) == 0)
  eq(terminal, api.nvim_win_get_buf(terminal_win))
  vim.cmd.cclose()

  -- A compiler location without a match in errorformat becomes an invalid
  -- quickfix item displayed as '|| ...'. Parse the item's original text and
  -- resolve it relative to the build cwd, not the outer Git root.
  local nested = root .. '/nested project'
  vim.fn.mkdir(root .. '/.git', 'p')
  vim.fn.mkdir(root .. '/src', 'p')
  vim.fn.mkdir(nested .. '/src', 'p')
  local right = nested .. '/src/check.rs'
  vim.fn.writefile({ 'fn wrong() {}' }, root .. '/src/check.rs')
  vim.fn.writefile({ 'fn main() {', '    right();', '}' }, right)
  vim.cmd.cd(vim.fn.fnameescape(root))
  for _, row in ipairs({ 1, 2 }) do
    vim.fn.setqflist({}, ' ', { items = {
      { valid = 0, text = 'error: test' },
      { valid = 0, text = ' --> src/check.rs:2:5' },
    }, context = { cwd = nested } })
    vim.cmd.copen()
    api.nvim_win_set_cursor(0, { row, 0 })
    api.nvim_feedkeys('gd', 'mx', false)
    eq(right, api.nvim_buf_get_name(0))
    eq({ 2, 4 }, api.nvim_win_get_cursor(0))
    eq(terminal, api.nvim_win_get_buf(terminal_win))
    vim.cmd.cclose()
  end
end
local ok, err = xpcall(run, debug.traceback)
for _,job in ipairs(jobs) do pcall(vim.fn.jobstop,job) end
vim.fn.delete(root, 'rf')
if not ok then api.nvim_err_writeln(err); vim.cmd.cquit() end
print('Quickfix and location list preserve unsaved code, terminals, and LSP byte offsets')
vim.cmd('qa!')
