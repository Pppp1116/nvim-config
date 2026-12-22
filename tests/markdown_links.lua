local api = vim.api
local temp = vim.fn.tempname()
local project = temp .. '/project'
local readme = project .. '/README.md'
local source = project .. '/src/main.rs'

local function jump(row, col)
  vim.cmd.edit(vim.fn.fnameescape(readme))
  api.nvim_win_set_cursor(0, { row, col })
  api.nvim_feedkeys('gd', 'xt', false)
end

local function at(filename, row)
  assert(api.nvim_buf_get_name(0) == filename, 'gd opened the wrong file')
  assert(api.nvim_win_get_cursor(0)[1] == row, 'gd jumped to the wrong line')
end

local open = vim.ui.open
local ok, err = xpcall(function()
  vim.fn.mkdir(project .. '/src', 'p')
  vim.fn.writefile(vim.fn.range(1, 40), source)
  vim.fn.writefile({ 'one', 'two' }, project .. '/src/with space.txt')
  vim.fn.writefile({
    'To check commands list look at the [Command](src/main.rs#L20-L32) enum.',
    '[Single line](src/main.rs#L32)',
    '[Plain file](src/main.rs)',
    '[Encoded path](src/with%20space.txt#L2)',
    '[Web link](https://example.com)',
    '[Missing file](missing.rs#L1)',
    '[Same file](#L3)',
  }, readme)
  vim.cmd.cd(vim.fn.fnameescape(temp))

  jump(1, 38)
  at(source, 20)
  api.nvim_feedkeys(vim.keycode('<C-o>'), 'xt', false)
  at(readme, 1)
  jump(1, 51)
  at(source, 20)
  jump(2, 2)
  at(source, 32)
  jump(3, 2)
  assert(api.nvim_buf_get_name(0) == source, 'plain Markdown file link did not open')
  jump(4, 2)
  at(project .. '/src/with space.txt', 2)

  local opened
  vim.ui.open = function(url) opened = url end
  jump(5, 2)
  at(readme, 5)
  assert(opened == 'https://example.com', 'web link did not open')
  jump(6, 2)
  at(readme, 6)
  jump(7, 2)
  at(readme, 3)
  -- A same-file Markdown anchor is a native jump, not a file-history stop.
  api.nvim_feedkeys(' o', 'xt', false)
  at(readme, 7)

  -- The LSP-local gd mapping must follow links before requesting definitions.
  api.nvim_exec_autocmds('LspAttach', {
    group = 'UserLsp', buffer = api.nvim_get_current_buf(), data = { client_id = -1 },
  })
  jump(1, 38)
  at(source, 20)
end, debug.traceback)

vim.ui.open = open
vim.fn.delete(temp, 'rf')
if not ok then
  api.nvim_err_writeln(err)
  vim.cmd.cquit()
end
print('Markdown link navigation passed')
vim.cmd('qa!')
