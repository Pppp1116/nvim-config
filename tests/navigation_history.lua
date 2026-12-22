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
  for _, name in ipairs({ 'first.txt', 'second.txt', 'third.txt', 'background.txt' }) do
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
  -- Background LSP-style buffer loading and ordinary edits are not visits.
  api.nvim_win_set_cursor(0, { 1, 0 })
  keys('A edited<Esc>')
  api.nvim_win_set_cursor(0, { 4, 0 })
  vim.fn.bufload(vim.fn.bufadd(temp .. '/background.txt'))
  keys('<C-o>')
  at('first.txt', 2, 4)
  keys(' I')
  at('second.txt', 4, 0)
  assert(vim.bo.modified and api.nvim_buf_get_lines(0, 0, 1, false)[1] == 'line one edited', 'history lost an edit')
  keys('ggG')
  keys('<C-l>')
  at('first.txt', 2, 4)
  keys(' I')
  at('second.txt', 4, 0)
  keys(' O')
  at('first.txt', 2, 4)
  keys(' I')
  at('second.txt', 4, 0)

  -- An output/scratch intermediary is never added to forward history.
  vim.cmd.enew()
  keys('<C-o>')
  at('first.txt', 2, 4)
  keys(' I')
  at('second.txt', 4, 0)
  local scratch = api.nvim_create_buf(false, true)
  api.nvim_buf_set_name(scratch, 'history-test://scratch')
  api.nvim_set_current_buf(scratch)
  keys('<C-l>')
  at('first.txt', 2, 4)
  keys(' I')
  at('second.txt', 4, 0)

  local virtual = api.nvim_create_buf(false, false)
  api.nvim_buf_set_name(virtual, 'history-test://virtual-file')
  api.nvim_set_current_buf(virtual)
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
  keys('<C-o>')
  at('second.txt', 2, 3)
  keys(' I')
  at('second.txt', 4, 5)

  definition(first, 1, 2)
  at('first.txt', 1, 2)
  keys('2<C-l>')
  at('second.txt', 2, 3)
  keys('2 I')
  at('first.txt', 1, 2)
  keys(' O')
  edit('third.txt')
  keys(' I')
  at('third.txt', 1, 0)
  keys(' O')
  at('second.txt', 4, 5)

  -- Switching splits showing the same file at different positions is just
  -- ordinary window/cursor movement, whereas Ctrl+L must follow file history.
  vim.cmd.vsplit()
  api.nvim_win_set_cursor(0, { 1, 0 })
  local split = api.nvim_get_current_win()
  vim.cmd.wincmd('h')
  assert(api.nvim_get_current_win() ~= split, 'split fixture failed')
  keys('<C-l>')
  at('second.txt', 2, 3) -- the prior same-file definition origin
  vim.cmd.only()

  -- A definition picker alone does not count as a jump. Selecting a same-file
  -- result later must record the definition origin.
  edit('third.txt')
  api.nvim_win_set_cursor(0, { 1, 0 })
  local third = api.nvim_get_current_buf()
  vim.lsp.buf.definition = function(opts)
    opts.on_list({ items = {
      { bufnr = third, lnum = 3, col = 1 },
      { bufnr = third, lnum = 4, col = 1 },
    } })
  end
  api.nvim_exec_autocmds('LspAttach', {
    group = 'UserLsp', buffer = third, data = { client_id = -1 },
  })
  keys('gd')
  assert(vim.bo.buftype == 'quickfix', 'multiple definitions did not open quickfix')
  vim.cmd.cclose()
  keys('G')
  keys('<C-o>')
  at('second.txt', 2, 3)
  keys(' I')
  at('third.txt', 4, 0)
  api.nvim_win_set_cursor(0, { 1, 0 })
  keys('gd')
  api.nvim_win_set_cursor(0, { 1, 0 })
  keys('<CR>')
  at('third.txt', 3, 0)
  keys('<C-l>')
  at('third.txt', 1, 0)
  keys(' I')
  at('third.txt', 3, 0)

  -- The native gd fallback also records a genuine same-file declaration jump.
  vim.fn.writefile({ 'value = 1', 'line two', 'value' }, temp .. '/local.txt')
  edit('local.txt')
  api.nvim_win_set_cursor(0, { 3, 1 })
  keys('gd')
  at('local.txt', 1, 0)
  keys('<C-o>')
  at('local.txt', 3, 1)
  keys(' I')
  at('local.txt', 1, 0)
end, debug.traceback)
vim.fn.delete(temp, 'rf')
if not ok then
  api.nvim_err_writeln(err)
  vim.cmd.cquit()
end
print('navigation history passed')
