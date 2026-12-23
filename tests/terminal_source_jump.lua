local api = vim.api
local root = vim.fn.tempname()
local jobs = {}
local function press(keys) api.nvim_feedkeys(vim.keycode(keys), 'mx', false) end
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
  local diagnostic = [[printf 'error: missing function\n --> src/main.rs:2:5\n'; read line]]
  local job = vim.fn.jobstart({ 'sh', '-c', diagnostic }, { cwd = project, term = true })
  jobs[#jobs+1] = job
  local terminal = api.nvim_get_current_buf()
  assert(vim.wait(2000, function()
    return api.nvim_buf_get_lines(terminal, 0, 1, false)[1] == 'error: missing function'
  end), 'terminal output unavailable')
  vim.cmd.stopinsert()
  api.nvim_win_set_cursor(terminal_win, { 1, 0 })
  local before = api.nvim_buf_get_lines(terminal, 0, -1, false)
  press('gD')
  assert(api.nvim_get_current_win() == source, 'gD did not reuse code window')
  assert(api.nvim_buf_get_name(0) == file and vim.deep_equal(api.nvim_win_get_cursor(0), { 2, 4 }))
  assert(api.nvim_win_get_buf(terminal_win) == terminal)
  assert(count_windows() == 2, 'gD created a split')
  assert(vim.deep_equal(api.nvim_buf_get_lines(terminal, 0, -1, false), before))
  assert(vim.fn.jobwait({job}, 0)[1] == -1, 'terminal job stopped')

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
  press('gd')
  assert(api.nvim_get_current_win() == terminal_win and api.nvim_buf_get_name(0) == file,
    'usual gd no longer opens in the current pane')
  assert(count_windows() == 1 and vim.fn.jobwait({job}, 0)[1] == -1)
end
local ok, err = xpcall(run, debug.traceback)
for _, job in ipairs(jobs) do vim.fn.jobstop(job) end
vim.fn.delete(root, 'rf')
if not ok then api.nvim_err_writeln(err); vim.cmd.cquit() end
print('Terminal gD pane reuse and ordinary gd passed')
vim.cmd('qa!')
