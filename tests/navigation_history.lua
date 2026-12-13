local api = vim.api
local temp = vim.fn.tempname()
local function keys(input)
  api.nvim_feedkeys(vim.keycode(input), 'xt', false)
end

local function edit(name)
  vim.cmd.edit(temp .. '/' .. name)
end

local function at(name, row, col)
  local actual = { vim.fn.expand('%:t'), unpack(api.nvim_win_get_cursor(0)) }
  local wanted = { name, row, col }
  assert(vim.deep_equal(actual, wanted), ('expected %s, got %s'):format(vim.inspect(wanted), vim.inspect(actual)))
end

local ok, err = xpcall(function()
  vim.fn.mkdir(temp, 'p')
  for _, name in ipairs({ 'first.txt', 'second.txt', 'third.txt' }) do
    vim.fn.writefile({ 'line one', 'line two', 'line three', 'line four' }, temp .. '/' .. name)
  end

  edit('first.txt')
  api.nvim_win_set_cursor(0, { 2, 4 })
  local first = api.nvim_get_current_buf()
  vim.cmd.enew() -- An unnamed intermediary does not add a stop.
  edit('second.txt')
  keys('GggG')
  keys(' o')
  at('second.txt', 1, 0)
  keys(' i')
  at('second.txt', 4, 0)
  keys(' o')
  at('second.txt', 1, 0)
  keys('<Tab>')
  at('second.txt', 4, 0)
  keys(' O')
  at('first.txt', 2, 4)
  keys(' I')
  at('second.txt', 4, 0)

  local second = api.nvim_get_current_buf()
  local function definition(target, row, col)
    vim.lsp.buf.definition = function(opts)
      opts.on_list({ items = { { bufnr = target, lnum = row, col = col + 1 } } })
    end
    api.nvim_exec_autocmds('LspAttach', {
      group = 'UserLsp', buffer = api.nvim_get_current_buf(), data = { client_id = -1 },
    })
    keys('gd')
  end

  api.nvim_win_set_cursor(0, { 2, 3 })
  definition(second, 4, 5)
  at('second.txt', 4, 5)
  keys(' O')
  at('second.txt', 2, 3)
  keys(' I')
  at('second.txt', 4, 5)

  definition(first, 1, 2)
  at('first.txt', 1, 2)
  keys('2 O')
  at('second.txt', 2, 3)
  keys('2 I')
  at('first.txt', 1, 2)
  keys(' O')
  edit('third.txt')
  keys(' I')
  at('third.txt', 1, 0)
  keys(' O')
  at('second.txt', 4, 5)
end, debug.traceback)
vim.fn.delete(temp, 'rf')
if not ok then
  api.nvim_err_writeln(err)
  vim.cmd.cquit()
end
print('navigation history passed')
