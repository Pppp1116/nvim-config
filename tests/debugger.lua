local function press(keys)
  vim.cmd.normal({ args = {vim.keycode(keys)} })
end
local dap = require('dap')
local calls = {}
for _, name in ipairs({ 'step_over', 'step_into', 'step_out' }) do
  dap[name] = function() calls[#calls + 1] = name end
end
press(' dn')
press(' di')
press(' do')
press('<F10>')
press('<F11>')
press('<F12>')
assert(vim.deep_equal(calls, { 'step_over', 'step_into', 'step_out',
  'step_over', 'step_into', 'step_out' }), 'debugger stepping maps do not dispatch')

-- Use a paused frame fixture while rendering the real nvim-dap widget.
local state = { current_frame = { scopes = {
  { name = 'Locals', variablesReference = 1, variables = {
    { name = 'value', type = 'int', value = '5', variablesReference = 0 },
  } },
} } }
local session = dap.session
dap.session = function() return state end
local win = vim.api.nvim_get_current_win()
local count = #vim.api.nvim_tabpage_list_wins(0)
press(' ds')
assert(#vim.api.nvim_tabpage_list_wins(0) == count + 1, 'variables split did not open')
assert(vim.api.nvim_get_current_win() == win, 'variables split stole focus')
local function shows_value(value)
  for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local buf = vim.api.nvim_win_get_buf(w)
    if vim.api.nvim_buf_get_name(buf):find('dap-scopes-', 1, true) then
      local text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
      if text:find('value: ' .. value, 1, true) then return true end
    end
  end
  return false
end
assert(shows_value('5'), 'variables split did not show a local variable')
state.current_frame.scopes[1].variables[1].value = '10'
for _, listener in pairs(dap.listeners.after.scopes) do listener() end
assert(shows_value('10'), 'variables split did not refresh after scope update')
dap.session = session
press(' ds')
assert(#vim.api.nvim_tabpage_list_wins(0) == count, 'variables split did not close')

assert(vim.fn.maparg(' dd', 'n') == '', 'Rust target picker mapped outside the Rust buffer')
local old_lookup = vim.lsp.get_client_by_id
vim.lsp.get_client_by_id = function()
  return { name = 'rust-analyzer', server_capabilities = {}, supports_method = function() return false end }
end
vim.api.nvim_exec_autocmds('LspAttach', { group = 'UserLsp', buffer = 0, data = { client_id = 1 } })
vim.lsp.get_client_by_id = old_lookup
local command
vim.api.nvim_buf_create_user_command(0, 'RustLsp', function(opts) command = opts.args end, { nargs = '+' })
press(' dd')
assert(command == 'debuggables', 'Rust debug mapping did not invoke the target picker')
print('Debugger maps and variables split passed')
vim.cmd('qa!')

