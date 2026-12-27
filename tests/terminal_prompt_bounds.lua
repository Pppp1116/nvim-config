local api = vim.api
local job = vim.fn.jobstart({ 'sh', '-c', "printf '\\033]133;A\\007prompt\\n'; read line" }, { term = true })
assert(job > 0, 'terminal fixture did not start')
local terminal = api.nvim_get_current_buf()
assert(vim.wait(1000, function()
  return api.nvim_buf_get_lines(terminal, 0, 1, false)[1] == 'prompt'
end), 'prompt did not arrive')
vim.cmd.stopinsert()
local ns = api.nvim_get_namespaces()['nvim.terminal.prompt']
local function marks()
  return api.nvim_buf_get_extmarks(terminal, ns, 0, -1, {})
end
local function emit(row, sequence)
  api.nvim_exec_autocmds('TermRequest', {
    buffer = terminal, data = { sequence = sequence or '\027]133;A', terminator = '\007', cursor = { row, 0 } },
  })
end
assert(#marks() > 0, 'native prompt navigation did not mark real shell output')
local before = #marks()
vim.v.errmsg = ''
emit(api.nvim_buf_line_count(terminal) + 10)
assert(vim.v.errmsg == '', 'out-of-range prompt raised: ' .. vim.v.errmsg)
assert(#marks() == before, 'out-of-range prompt must not create a bogus mark')
emit(0)
emit(-1)
assert(#marks() == before, 'evicted prompt must not create a mark')
emit(2)
assert(#marks() == before + 1, 'valid prompt did not create an extmark')
api.nvim_win_set_cursor(0, { 1, 0 })
api.nvim_feedkeys(']]', 'mx', false)
assert(api.nvim_win_get_cursor(0)[1] == 2, 'next prompt navigation changed')
api.nvim_feedkeys('[[', 'mx', false)
assert(api.nvim_win_get_cursor(0)[1] == 1, 'previous prompt navigation changed')
emit(2, '\027]133;B')
assert(#marks() == before + 1, 'non-start OSC 133 should not mark a prompt')
local cwd = vim.fn.getcwd()
emit(2, '\027]7;file://localhost' .. vim.uri_encode(cwd, 'rfc2396'))
assert(vim.b[terminal].compiler_terminal_cwd == cwd, 'OSC 7 cwd tracking changed')
vim.cmd.enew()
local source = api.nvim_get_current_buf()
vim.v.errmsg = ''
emit(api.nvim_buf_line_count(terminal) + 10)
assert(vim.v.errmsg == '' and api.nvim_get_current_buf() == source, 'hidden terminal prompt interrupted source')
vim.fn.jobstop(job)
print('Prompt marking handles real, valid, evicted and out-of-range events')
vim.cmd('qa!')
