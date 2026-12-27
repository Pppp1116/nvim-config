local api = vim.api
local state = require('telescope.actions.state')
local root = vim.fn.tempname()
local project = root .. '/project'
local other = root .. '/project-other'
vim.fn.mkdir(project, 'p')
vim.fn.mkdir(other, 'p')
local first, second, unrelated = project .. '/first.txt', project .. '/second.txt', other .. '/other.txt'
for _, file in ipairs({ first, second, unrelated }) do vim.fn.writefile({ 'data' }, file) end
vim.v.oldfiles = { first, unrelated, second, project .. '/missing.txt' }
vim.cmd.cd(project)
local function wait_for(check, reason)
  local deadline = vim.uv.now() + 3000
  while not check() do
    assert(vim.uv.now() < deadline, reason)
    coroutine.yield()
  end
end
local function run()
  api.nvim_input(' fr')
  wait_for(function() return vim.bo.filetype == 'TelescopePrompt' end, 'recent files picker did not open')
  local prompt = api.nvim_get_current_buf()
  local picker = state.get_current_picker(prompt)
  wait_for(function() return picker.manager and picker.manager:num_results() == 2 end,
    'recent files should include precisely the two existing in-project files')
  local found = {}
  for entry in picker.manager:iter() do found[entry.value] = true end
  assert(found[first] and found[second] and not found[unrelated], 'recent files cwd filter was wrong: ' .. vim.inspect(found))
  require('telescope.actions').close(prompt)
  vim.cmd.cd(vim.fn.fnamemodify(root, ':h'))
  vim.fn.delete(root, 'rf')
end
local test = coroutine.create(run)
local function step()
  local ok, err = coroutine.resume(test)
  if not ok then api.nvim_err_writeln(debug.traceback(test, err)); vim.cmd.cquit() end
  if coroutine.status(test) == 'dead' then
    print('Recent files includes existing files inside cwd only')
    vim.cmd('qa!')
  else
    vim.defer_fn(step, 20)
  end
end
vim.defer_fn(step, 20)
