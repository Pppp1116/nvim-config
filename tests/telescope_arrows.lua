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
  -- Resume via the actual mapping and preserve both query and selected result.
  api.nvim_input('i')
  wait_for(function() return state.get_current_line() == 'i' end, 'query was not typed')
  wait_for(function() return state.get_selected_entry() ~= nil end, 'filtered picker did not populate')
  local before = state.get_selected_entry().value
  api.nvim_input('<Down>')
  wait_for(function() return state.get_selected_entry() and state.get_selected_entry().value ~= before end,
    'filtered picker did not select another result')
  local chosen = state.get_selected_entry().value
  actions.close(buf)
  wait_for(function() return vim.bo.filetype ~= 'TelescopePrompt' end, 'picker did not close')
  api.nvim_input('<Esc> f.')
  wait_for(function() return vim.bo.filetype == 'TelescopePrompt' end, 'resume mapping did not reopen picker')
  wait_for(function()
    return state.get_current_line() == 'i' and state.get_selected_entry()
      and state.get_selected_entry().value == chosen
  end, 'resume did not restore query and selected result')
  actions.close(api.nvim_get_current_buf())
end
local test = coroutine.create(run)
local function step()
  local ok, err = coroutine.resume(test)
  if not ok then api.nvim_err_writeln(debug.traceback(test, err)); vim.cmd.cquit() end
  if coroutine.status(test) == 'dead' then
    print('Telescope arrows and search resume preserve picker navigation')
    vim.cmd('qa!')
  else
    vim.defer_fn(step, 20)
  end
end
vim.defer_fn(step, 20)
