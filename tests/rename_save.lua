local api = vim.api
local temp = vim.fn.tempname()
local source = temp .. '/src/lib.rs'
local reference = temp .. '/tests/rename.rs'
local unrelated = temp .. '/notes.txt'
vim.fn.mkdir(temp .. '/src', 'p')
vim.fn.mkdir(temp .. '/tests', 'p')
vim.fn.writefile({ '[package]', 'name = "rename_test"', 'version = "0.1.0"', 'edition = "2021"' }, temp .. '/Cargo.toml')
vim.fn.writefile({ 'pub fn old_name() -> usize { 42 }' }, source)
vim.fn.writefile({ '#[test]', 'fn check() { assert_eq!(rename_test::old_name(), 42); }' }, reference)
vim.fn.writefile({ 'original' }, unrelated)
vim.env.CARGO_NET_OFFLINE = 'true'

local client, job
local ready = false
local status = require('rustaceanvim.server_status')
local status_handler = status.handler
status.handler = function(err, result, ctx, config)
  ready = result and result.quiescent
  return status_handler(err, result, ctx, config)
end
local ok, err = xpcall(function()
  vim.cmd.edit(vim.fn.fnameescape(source))
  local buf = api.nvim_get_current_buf()
  local editor = api.nvim_get_current_win()
  api.nvim_win_set_cursor(editor, { 1, 7 })
  assert(vim.wait(10000, function()
    client = vim.lsp.get_clients({ bufnr = buf, name = 'rust-analyzer' })[1]
    return client ~= nil
  end), 'rust-analyzer did not attach')

  assert(vim.wait(20000, function() return ready end), 'rust-analyzer did not finish loading the project')

  -- Keep an unrelated unsaved edit and an existing terminal split.
  local notes = vim.fn.bufadd(unrelated)
  vim.fn.bufload(notes)
  api.nvim_buf_set_lines(notes, 0, -1, false, { 'unsaved' })
  vim.cmd.vsplit()
  vim.cmd.enew()
  local terminal = api.nvim_get_current_win()
  job = vim.fn.jobstart({ 'sh', '-c', 'read line; cargo test --offline --quiet' }, { term = true, cwd = temp })
  assert(job > 0, 'could not start test terminal')
  vim.cmd.stopinsert()
  api.nvim_set_current_win(editor)

  vim.ui.input = function(_, callback) callback('new_name') end
  api.nvim_feedkeys(vim.keycode(' rn'), 'mx', false)
  api.nvim_set_current_win(terminal)
  assert(vim.wait(10000, function()
    return api.nvim_buf_get_lines(buf, 0, 1, false)[1]:find('new_name', 1, true) ~= nil
  end), 'rename did not update the source buffer')
  assert(vim.fn.readfile(source)[1]:find('new_name', 1, true), 'rename left stale source on disk')
  assert(vim.fn.readfile(reference)[2]:find('new_name', 1, true), 'rename left stale references on disk')
  assert(vim.fn.readfile(unrelated)[1] == 'original' and vim.bo[notes].modified, 'rename saved unrelated edits')

  vim.api.nvim_chan_send(job, '\n')
  assert(vim.fn.jobwait({ job }, 20000)[1] == 0, 'terminal tests did not see the renamed files')
end, debug.traceback)
if job and job > 0 then pcall(vim.fn.jobstop, job) end
for _, buf in ipairs(api.nvim_list_bufs()) do
  if api.nvim_buf_get_name(buf):find(temp .. '/', 1, true) == 1 then
    api.nvim_buf_delete(buf, { force = true })
  end
end
if client then
  client:stop(true)
  vim.wait(2000, function() return client:is_stopped() end)
end
vim.fn.delete(temp, 'rf')
if not ok then
  api.nvim_err_writeln(err)
  vim.cmd.cquit()
end
print('Rust rename saves source and references before terminal tests')
vim.cmd('qa!')
