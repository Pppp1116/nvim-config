local temp = vim.fn.tempname()
vim.fn.mkdir(temp, 'p')
local input = temp .. '/input.txt'
local started = temp .. '/started'
vim.fn.writefile({ 'stale' }, input)
vim.fn.writefile({}, temp .. '/Makefile')
local notifications = {}
vim.notify = function(msg, level)
  notifications[#notifications + 1] = { msg = msg, level = level }
end
local command = 'touch ' .. vim.fn.shellescape(started)
local ok, err = xpcall(function()
  vim.cmd.edit(vim.fn.fnameescape(input))
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'fresh' })
  vim.bo.readonly = true
  vim.cmd('Build ' .. command)
  assert(not vim.iter(notifications):any(function(n) return n.msg == 'Build: ' .. command end),
    'build was started with a failed save')
  assert(vim.fn.filereadable(started) == 0, 'build command ran')
  assert(vim.fn.readfile(input)[1] == 'stale' and vim.bo.modified, 'failed write was not preserved')
  assert(vim.iter(notifications):any(function(n)
    return n.level == vim.log.levels.ERROR and n.msg:find('input.txt', 1, true)
  end), 'missing write error')

  vim.bo.readonly = false
  -- A write can return without throwing even though it was declined
  -- (for example, 'n' at Neovim's overwrite confirmation).
  local cancel = vim.api.nvim_create_autocmd('BufWriteCmd', {
    buffer = 0, callback = function() end,
  })
  vim.cmd('Build ' .. command)
  vim.api.nvim_del_autocmd(cancel)
  assert(not vim.iter(notifications):any(function(n) return n.msg == 'Build: ' .. command end),
    'build was started with a canceled save')
  assert(vim.fn.filereadable(started) == 0 and vim.bo.modified,
    'canceled write should preserve the modified buffer without starting the build')

  vim.cmd('Build grep -qx fresh input.txt && ' .. command)
  assert(vim.wait(2500, function() return vim.fn.filereadable(started) == 1 end),
    'build did not see the saved file')
  assert(vim.wait(2500, function()
    return vim.iter(notifications):any(function(n) return n.msg == 'Build succeeded' end)
  end), 'successful build did not finish')
end, debug.traceback)
vim.fn.delete(temp, 'rf')
if not ok then
  vim.api.nvim_err_writeln(err)
  vim.cmd.cquit()
end
print('build requires a successful save')
vim.cmd('qa!')
