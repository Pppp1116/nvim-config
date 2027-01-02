local api = vim.api
local root = vim.fn.tempname()
local jobs = {}
local function press(keys) api.nvim_feedkeys(keys == '<C-i>' and vim.fn.maparg('<C-i>', 'n', false, true).lhsraw or vim.keycode(keys), 'mx', false) end
local function count_windows()
  return #vim.tbl_filter(function(win) return api.nvim_win_get_config(win).relative == '' end, api.nvim_tabpage_list_wins(0))
end
local function run()
  local project = root .. '/project'
  vim.fn.mkdir(project .. '/src', 'p')
  local file = project .. '/src/main.rs'
  local other = project .. '/src/lib.rs'
  vim.fn.writefile({ 'fn main() {', '    missing();', '}' }, file)
  vim.fn.writefile({ 'pub fn other() {}' }, other)
  vim.cmd.edit(other)
  local source = api.nvim_get_current_win()
  vim.cmd.split()
  vim.cmd.enew()
  local terminal_win = api.nvim_get_current_win()
  local diagnostic = [[printf 'error: missing function\n --> src/main.rs:2:5\n'; seq 1 50; read line]]
  local job = vim.fn.jobstart({ 'sh', '-c', diagnostic }, { cwd = project, term = true })
  jobs[#jobs+1] = job
  local terminal = api.nvim_get_current_buf()
  assert(vim.wait(2000, function()
    return api.nvim_buf_get_lines(terminal, 0, 1, false)[1] == 'error: missing function'
      and api.nvim_buf_line_count(terminal) >= 52
  end), 'terminal output unavailable')
  vim.cmd.stopinsert()
  api.nvim_win_set_cursor(terminal_win, { 1, 0 })
  local before = api.nvim_buf_get_lines(terminal, 0, -1, false)
  local split_view = vim.fn.winsaveview()
  press('gD')
  assert(api.nvim_get_current_win() == source, 'gD did not reuse code window')
  assert(api.nvim_buf_get_name(0) == file and vim.deep_equal(api.nvim_win_get_cursor(0), { 2, 4 }))
  assert(api.nvim_win_get_buf(terminal_win) == terminal)
  assert(count_windows() == 2, 'gD created a split')
  assert(vim.deep_equal(api.nvim_buf_get_lines(terminal, 0, -1, false), before))
  assert(vim.fn.jobwait({job}, 0)[1] == -1, 'terminal job stopped')

  press('<C-o>')
  assert(api.nvim_get_current_win() == terminal_win and api.nvim_get_current_buf() == terminal,
    'gD history did not restore the original terminal pane')
  assert(vim.fn.winsaveview().topline == split_view.topline, 'terminal view was not restored')
  press('<C-i>')
  assert(api.nvim_get_current_win() == source and api.nvim_buf_get_name(0) == file,
    'forward from terminal did not reuse the code pane')

  -- Reuse the already-visible source without discarding unsaved edits.
  api.nvim_buf_set_lines(0, 0, 1, false, { 'fn main() { // unsaved' })
  api.nvim_set_current_win(terminal_win)
  press('gD')
  assert(api.nvim_get_current_win() == source and vim.bo.modified)
  assert(api.nvim_buf_get_lines(0, 0, 1, false)[1]:find('unsaved', 1, true))
  vim.cmd('write')
  api.nvim_set_current_win(terminal_win)
  vim.cmd.only()
  press('gD')
  assert(api.nvim_get_current_win() == terminal_win and api.nvim_get_current_buf() == terminal)
  assert(count_windows() == 1, 'terminal-only gD opened a split')
  assert(vim.fn.jobwait({job}, 0)[1] == -1)
  local terminal_view = vim.fn.winsaveview()
  press('gd')
  assert(api.nvim_get_current_win() == terminal_win and api.nvim_buf_get_name(0) == file,
    'usual gd no longer opens in the current pane')
  assert(count_windows() == 1 and vim.fn.jobwait({job}, 0)[1] == -1)
  local source_buf = api.nvim_get_current_buf()
  api.nvim_buf_set_lines(source_buf, 0, 1, false, { 'fn main() { // second unsaved edit' })
  press('<C-o>')
  assert(api.nvim_get_current_buf() == terminal, 'Ctrl+O did not return to the original terminal')
  assert(vim.deep_equal(api.nvim_win_get_cursor(0), { 1, 0 }), 'terminal cursor changed')
  assert(vim.fn.winsaveview().topline == terminal_view.topline, 'terminal scroll position changed')
  assert(api.nvim_get_mode().mode:sub(1, 1) == 'n', 'history should return to terminal Normal mode')
  assert(vim.deep_equal(api.nvim_buf_get_lines(terminal, 0, -1, false), before),
    'terminal scrollback changed')
  assert(vim.fn.jobwait({job}, 0)[1] == -1 and count_windows() == 1)
  press('<C-i>')
  assert(api.nvim_get_current_buf() == source_buf and vim.bo.modified,
    'forward navigation lost the unsaved source buffer')
  assert(api.nvim_buf_get_lines(0, 0, 1, false)[1]:find('second unsaved edit', 1, true))
  press('<C-o>')
  assert(api.nvim_get_current_buf() == terminal, 'second backward jump failed')
  press('<C-i>')
  assert(api.nvim_get_current_buf() == source_buf, 'second forward jump failed')
  api.nvim_buf_delete(terminal, { force = true })
  press('<C-o>')
  assert(vim.bo.buftype ~= 'terminal', 'history resurrected a deleted terminal')
end
local ok, err = xpcall(run, debug.traceback)
for _, job in ipairs(jobs) do pcall(vim.fn.jobstop, job) end
vim.fn.delete(root, 'rf')
if not ok then api.nvim_err_writeln(err); vim.cmd.cquit() end
print('Terminal gD pane reuse and ordinary gd passed')
vim.cmd('qa!')
