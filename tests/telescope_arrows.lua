local api = vim.api
local function wait_for(check, reason)
  local deadline = vim.uv.now() + 3000
  while not check() do
    assert(vim.uv.now() < deadline, reason)
    coroutine.yield()
  end
end
local function run()
  local actions = require('telescope.actions')
  local state = require('telescope.actions.state')
  require('telescope.pickers').new({}, {
    prompt_title = 'Arrow navigation test',
    finder = require('telescope.finders').new_table({ results = { 'first', 'second', 'third' } }),
    sorter = require('telescope.config').values.generic_sorter({}),
  }):find()
  wait_for(function() return vim.bo.filetype == 'TelescopePrompt' end, 'picker did not open')
  local buf = api.nvim_get_current_buf()
  wait_for(function() return state.get_selected_entry() ~= nil end, 'picker did not populate')
  for _, mode in ipairs({ 'i', 'n' }) do
    for _, key in ipairs({ '<C-j>', '<C-k>' }) do
      assert(vim.fn.maparg(key, mode, false, true).buffer ~= 1, 'Telescope still maps ' .. key)
    end
  end
  local initial = state.get_selected_entry().value
  api.nvim_input('<Down>')
  wait_for(function()
    return state.get_selected_entry() and state.get_selected_entry().value ~= initial
  end, 'Down did not select another item')
  api.nvim_input('<Up>')
  wait_for(function()
    return state.get_selected_entry() and state.get_selected_entry().value == initial
  end, 'Up did not return to the original item')
  actions.close(buf)
end
local test = coroutine.create(run)
local function step()
  local ok, err = coroutine.resume(test)
  if not ok then api.nvim_err_writeln(debug.traceback(test, err)); vim.cmd.cquit() end
  if coroutine.status(test) == 'dead' then
    print('Telescope arrows select results without Ctrl+J/K mappings')
    vim.cmd('qa!')
  else
    vim.defer_fn(step, 20)
  end
end
vim.defer_fn(step, 20)
