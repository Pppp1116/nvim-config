-- Test the configured command resolver without requiring a toolchain or an LSP server.
local cmd = vim.g.rustaceanvim.server.cmd
local root = vim.fn.tempname()
vim.fn.mkdir(root, 'p')
vim.cmd.edit(vim.fn.fnameescape(root .. '/source.txt'))

local executable, system, notify = vim.fn.executable, vim.system, vim.notify
local has_rustup, has_component, warned, launches = false, false, false, 0
local component = root .. '/rust-analyzer'
vim.fn.executable = function(path)
  if path == 'rustup' then return has_rustup and 1 or 0 end
  if path == component then return has_component and 1 or 0 end
  return executable(path)
end
vim.system = function(args, opts)
  assert(has_rustup, 'must not spawn missing rustup')
  assert(vim.deep_equal(args, { 'rustup', 'which', 'rust-analyzer' }))
  assert(opts.cwd == root, 'toolchain lookup must use the source directory')
  launches = launches + 1
  return {
    wait = function()
      return { code = has_component and 0 or 1, stdout = has_component and (component .. '\n') or '' }
    end,
  }
end
vim.notify = function(message) warned = message:find('rustup component add rust-analyzer', 1, true) ~= nil end

local ok, err = xpcall(function()
  assert(vim.deep_equal(cmd(), { 'rust-analyzer' }))
  assert(launches == 0 and not warned)
  has_rustup, has_component = true, true
  assert(vim.deep_equal(cmd(), { component }))
  assert(launches == 1 and not warned)
  has_component = false
  assert(vim.deep_equal(cmd(), { 'rust-analyzer' }))
  assert(launches == 2 and warned)
end, debug.traceback)
vim.fn.executable, vim.system, vim.notify = executable, system, notify
vim.fn.delete(root, 'rf')
if not ok then
  vim.api.nvim_err_writeln(err)
  vim.cmd.cquit()
end
print('Rust Analyzer command selection passed')
vim.cmd('qa!')
