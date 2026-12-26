-- Cancel a real POSIX shell and its child process, then start a new build.
local root = vim.fn.tempname()
local function run()
  vim.fn.mkdir(root, 'p')
  vim.fn.writefile({ 'all:' }, root .. '/Makefile')
  vim.fn.writefile({ 'hello' }, root .. '/source.txt')
  vim.cmd.edit(root .. '/source.txt')
  local started, leaked, nextfile = root .. '/started', root .. '/leaked', root .. '/next'
  local notices = {}
  vim.notify = function(msg) notices[#notices+1] = msg end
  local workflow = require('workflows')
  workflow.build('touch ' .. vim.fn.shellescape(started)
    .. '; (sleep 2; touch ' .. vim.fn.shellescape(leaked) .. ') & wait')
  assert(vim.wait(1000, function() return vim.fn.filereadable(started) == 1 end), 'command never started')
  vim.cmd.BuildStop()
  assert(vim.wait(2000, function()
    return vim.iter(notices):any(function(msg) return msg:find('cancelled', 1, true) ~= nil end)
  end), 'build cancellation did not finish')
  workflow.build('touch ' .. vim.fn.shellescape(nextfile))
  assert(vim.wait(1000, function() return vim.fn.filereadable(nextfile) == 1 end), 'subsequent build not started')
  vim.wait(2200, function() return false end)
  assert(vim.fn.filereadable(leaked) == 0, 'cancelled build leaked a child process')
end
local ok, err = xpcall(run, debug.traceback)
if not ok then pcall(vim.cmd.BuildStop) end
vim.fn.delete(root, 'rf')
if not ok then vim.api.nvim_err_writeln(err); vim.cmd.cquit() end
print('BuildStop cancels the command group and allows a subsequent build')
vim.cmd('qa!')
