local api = vim.api
local root = vim.fn.tempname()
local oil = require('oil')

local function run()
  vim.fn.mkdir(root, 'p')
  for i = 1, 40 do
    vim.fn.writefile({ 'original' }, root .. ('/file-%02d.txt'):format(i))
  end
  oil.open(root)
  local function entry(buf, name)
    for row = 1, api.nvim_buf_line_count(buf) do
      local item = oil.get_entry_on_line(buf, row)
      if item and item.name == name then return row end
    end
  end
  local ow = api.nvim_get_current_win()
  local ob = api.nvim_get_current_buf()
  assert(vim.wait(3000, function() return entry(ob, 'file-40.txt') and vim.bo[ob].modifiable end))
  vim.cmd('belowright new')
  vim.cmd.terminal('sh')
  local tw, tb = api.nvim_get_current_win(), api.nvim_get_current_buf()
  local job = vim.b[tb].terminal_job_id
  local function command(cmd)
    api.nvim_chan_send(job, cmd .. '\n')
  end
  local function wait_entry(name, exists)
    assert(vim.wait(3000, function()
      return (entry(ob, name) ~= nil) == exists and not vim.b[ob].oil_rendering
    end), 'Oil did not reflect external change to ' .. name)
    assert(api.nvim_get_current_win() == tw and api.nvim_win_get_buf(tw) == tb, 'terminal focus or buffer changed')
    assert(api.nvim_win_get_buf(ow) == ob and #api.nvim_tabpage_list_wins(0) == 2, 'Oil window layout changed')
    assert(vim.fn.jobwait({job}, 0)[1] == -1, 'terminal job ended')
  end
  api.nvim_win_set_cursor(ow, {entry(ob, 'file-20.txt'), 0})
  local function view() return api.nvim_win_call(ow, vim.fn.winsaveview) end
  local old_view = view()
  command('touch ' .. vim.fn.shellescape(root .. '/zz-created.txt'))
  wait_entry('zz-created.txt', true)
  assert(api.nvim_win_get_cursor(ow)[1] == old_view.lnum and view().topline == old_view.topline, 'Oil selection/scroll changed')
  command('mv ' .. vim.fn.shellescape(root .. '/zz-created.txt') .. ' ' .. vim.fn.shellescape(root .. '/zz-renamed.txt'))
  wait_entry('zz-created.txt', false)
  wait_entry('zz-renamed.txt', true)
  command('rm ' .. vim.fn.shellescape(root .. '/zz-renamed.txt'))
  wait_entry('zz-renamed.txt', false)

  -- A staged deletion must not be overwritten by filesystem events.
  api.nvim_buf_set_lines(ob, entry(ob, 'file-20.txt') - 1, entry(ob, 'file-20.txt'), false, {})
  assert(vim.bo[ob].modified)
  local staged = api.nvim_buf_get_lines(ob, 0, -1, false)
  command('touch ' .. vim.fn.shellescape(root .. '/zz-while-dirty.txt'))
  assert(vim.wait(2000, function() return vim.uv.fs_stat(root .. '/zz-while-dirty.txt') ~= nil end))
  vim.wait(300, function() return false end)
  assert(vim.bo[ob].modified and vim.deep_equal(api.nvim_buf_get_lines(ob, 0, -1, false), staged), 'staged Oil edits lost')
  assert(vim.uv.fs_stat(root .. '/file-20.txt'), 'staged deletion was applied unexpectedly')
  api.nvim_buf_call(ob, function() vim.cmd.undo() end)
  assert(not vim.bo[ob].modified, 'undo did not clear staged changes')
  command('touch ' .. vim.fn.shellescape(root .. '/zz-after-undo.txt'))
  wait_entry('zz-after-undo.txt', true)
  wait_entry('zz-while-dirty.txt', true)
end

vim.schedule(function()
  local ok, err = xpcall(run, debug.traceback)
  vim.fn.delete(root, 'rf')
  if not ok then api.nvim_err_writeln(err); vim.cmd.cquit() end
  print('Oil external create/rename/delete, split focus, view and staged edits passed')
  vim.cmd('qa!')
end)
