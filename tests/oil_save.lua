local api = vim.api
local directory = vim.fn.tempname()

local function press(keys)
  api.nvim_feedkeys(vim.keycode(keys), 'mx', false)
end

local function confirmation_open()
  return api.nvim_win_get_config(0).relative ~= ''
end

local function run()
  vim.opt.clipboard = ''
  vim.fn.mkdir(directory, 'p')
  local pending = directory .. '/pending.txt'
  local source = directory .. '/source.txt'
  vim.fn.writefile({ 'pending' }, pending)
  vim.fn.writefile({ 'original' }, source)

  vim.cmd.Oil(vim.fn.fnameescape(directory))
  assert(vim.wait(1000, function() return vim.fn.search('pending.txt', 'nw') > 0 end), 'Oil did not load')
  local oil = api.nvim_get_current_buf()
  api.nvim_win_set_cursor(0, { vim.fn.search('pending.txt', 'nw'), 0 })
  press('ddjkjk')
  assert(vim.bo.modified and not confirmation_open(), 'leaving the listing in Normal mode opened confirmation')

  vim.cmd.edit(vim.fn.fnameescape(source))
  press('A changedjk<Space>w')
  assert(vim.fn.readfile(source)[1] == 'original changed', 'Space w skipped the source file')
  assert(vim.bo[oil].modified and not confirmation_open(), 'saving source files applied or prompted for Oil edits')

  api.nvim_win_set_buf(0, oil)
  press('<C-s>')
  assert(vim.wait(1000, confirmation_open), 'Ctrl+S did not open the Oil confirmation')
  press('n')
  assert(vim.wait(1000, function() return not confirmation_open() end), 'Oil confirmation did not cancel')
  assert(vim.fn.filereadable(pending) == 1, 'canceling confirmation did not preserve the file')
end

vim.schedule(function()
  local ok, err = xpcall(run, debug.traceback)
  if not ok then
    api.nvim_err_writeln(err)
    vim.cmd.cquit()
  end
  print('Oil save confirmation and source save isolation passed')
  vim.cmd('qa!')
end)
