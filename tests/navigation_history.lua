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
  keys('<C-o>')
  at('first.txt', 2, 4)
  keys('<Tab>')
  at('second.txt', 4, 0)
  keys('<C-o>')
  at('first.txt', 2, 4)
  keys('<Tab>')
  at('second.txt', 4, 0)
  assert(vim.fn.maparg(' O', 'n') == '' and vim.fn.maparg(' I', 'n') == '',
    'capital history bindings should no longer exist')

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
  keys('<C-o>')
  at('second.txt', 2, 3)
  keys('<Tab>')
  at('second.txt', 4, 5)

  definition(first, 1, 2)
  at('first.txt', 1, 2)
  keys('2<C-o>')
  at('second.txt', 2, 3)
  keys('2<Tab>')
  at('first.txt', 1, 2)
  keys('<C-o>')
  edit('third.txt')
  keys('<Tab>')
  at('third.txt', 1, 0)
  keys('<C-o>')
  at('second.txt', 4, 5)

  -- Direct Oil browsing should return to the code just left, not add Oil
  -- to the forward stack or consume an older source history entry.
  require('oil').open(temp)
  assert(vim.wait(1000, function() return vim.bo.filetype == 'oil' end))
  keys('<C-o>')
  at('second.txt', 4, 5)
  keys('<Tab>')
  at('third.txt', 1, 0)

  require('oil').open(temp)
  assert(vim.wait(1000, function() return vim.bo.filetype == 'oil' end))
  edit('first.txt')
  keys('<C-o>')
  at('third.txt', 1, 0)
  keys('<Tab>')
  assert(vim.fn.expand('%:t') == 'first.txt')
  keys('<C-o>')
  at('third.txt', 1, 0)
  require('oil').open(temp)
  assert(vim.wait(1000, function() return vim.bo.filetype == 'oil' end))
  keys('<Tab>')
  assert(vim.fn.expand('%:t') == 'first.txt')
  keys('<C-o>')
  at('third.txt', 1, 0)

  -- A type definition in the same file must be a custom history stop just
  -- like gd, rather than letting Ctrl+O skip to an unrelated older file.
  local target = api.nvim_get_current_buf()
  api.nvim_win_set_cursor(0, { 2, 1 })
  vim.lsp.buf.type_definition = function(opts)
    local uri = vim.uri_from_bufnr(target)
    local start = { line = 3, character = 2 }
    if opts and opts.on_list then
      opts.on_list({ title = 'Type definition', items = { { bufnr = target, lnum = 4, col = 3 } } })
    else
      vim.lsp.util.show_document({ uri = uri, range = { start = start, ['end'] = start } }, 'utf-8')
    end
  end
  api.nvim_exec_autocmds('LspAttach', {
    group = 'UserLsp', buffer = target, data = { client_id = -1 },
  })
  keys('grt')
  at('third.txt', 4, 2)
  keys('<C-o>')
  at('third.txt', 2, 1)
  keys('<Tab>')
  at('third.txt', 4, 2)
end, debug.traceback)
vim.fn.delete(temp, 'rf')
if not ok then
  api.nvim_err_writeln(err)
  vim.cmd.cquit()
end
print('navigation history passed')
