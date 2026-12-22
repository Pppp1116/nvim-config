local api = vim.api
local temp = vim.fn.tempname()
local project = temp .. '/rust project'
local src = project .. '/src'
local cwd = temp .. '/wrong'
vim.fn.mkdir(src, 'p')
vim.fn.mkdir(cwd .. '/src', 'p')
vim.fn.writefile({ '[package]', 'name = "jump_fixture"', 'version = "0.1.0"', 'edition = "2024"' }, project .. '/Cargo.toml')
local first = src .. '/main.rs'
local second = src .. '/lib.rs'
vim.fn.writefile({ 'fn main() {', '    let a = 1;', '}' }, first)
vim.fn.writefile({ 'pub fn test() {', '    let b = 2;', '}' }, second)
vim.fn.writefile({ 'wrong file' }, cwd .. '/src/lib.rs')
local jobs = {}

local function equal(a, b, message)
  assert(vim.deep_equal(a, b), message .. ': ' .. vim.inspect(a) .. ' ~= ' .. vim.inspect(b))
end

local function terminal(command)
  local job = vim.fn.jobstart({ 'sh', '-c', command }, { term = true, cwd = cwd })
  assert(job > 0)
  jobs[#jobs + 1] = job
  local buf = api.nvim_get_current_buf()
  assert(vim.wait(1000, function()
    return api.nvim_buf_get_lines(buf, 0, 1, false)[1] == 'error: test diagnostic'
  end), 'terminal did not print fixture diagnostic')
  vim.cmd.stopinsert()
  return job, buf
end

local function pane_count()
  return #vim.tbl_filter(function(win) return api.nvim_win_get_config(win).relative == '' end,
    api.nvim_tabpage_list_wins(0))
end

local function gd(row)
  api.nvim_win_set_cursor(0, { row, 0 })
  vim.cmd.normal({ args = { 'gd' } })
end

local ok, err = xpcall(function()
  vim.g.rustaceanvim.server.auto_attach = false
  vim.cmd.cd(vim.fn.fnameescape(cwd))
  vim.cmd.edit(vim.fn.fnameescape(first))
  local code_win = api.nvim_get_current_win()
  vim.cmd('belowright new')
  local term_win = api.nvim_get_current_win()
  local diagnostic = [[printf 'error: test diagnostic\n --> src/lib.rs:2:5\n --> src/main.rs:2:5\nhttps://example.com/fixture\n'; read line]]
  local job, buf = terminal('cd ' .. vim.fn.shellescape(project) .. ' && ' .. diagnostic)
  local output = api.nvim_buf_get_lines(buf, 0, -1, false)
  -- A different file, relative to the live shell rather than the editor cwd.
  gd(2)
  equal(api.nvim_get_current_win(), code_win, 'must focus existing code pane')
  equal(api.nvim_buf_get_name(0), second, 'wrong diagnostic file')
  equal(api.nvim_win_get_cursor(0), { 2, 4 }, 'wrong cursor')
  equal(api.nvim_win_get_buf(term_win), buf, 'terminal buffer replaced')
  equal(api.nvim_buf_get_lines(buf, 0, -1, false), output, 'terminal output changed')
  equal(vim.fn.jobwait({ job }, 0)[1], -1, 'terminal process stopped')
  equal(pane_count(), 2, 'unexpected pane count')
  -- A URL still takes the existing link-opening path, without changing panes.
  api.nvim_set_current_win(term_win)
  local opened
  local original_open = vim.ui.open
  vim.ui.open = function(url) opened = url end
  gd(4)
  vim.ui.open = original_open
  equal(opened, 'https://example.com/fixture', 'URL handler not invoked')
  equal(api.nvim_get_current_win(), term_win, 'URL jump switched panes')
  -- The target already visible should be reused, including unsaved edits.
  api.nvim_set_current_win(code_win)
  api.nvim_buf_set_lines(0, 1, 2, false, { '    let b = 99;' })
  local modified = api.nvim_get_current_buf()
  api.nvim_set_current_win(term_win)
  gd(2)
  equal(api.nvim_get_current_win(), code_win, 'visible target not reused')
  equal(api.nvim_win_get_buf(term_win), buf, 'terminal no longer visible')
  equal(api.nvim_get_current_line(), '    let b = 99;', 'jump lost unsaved edit')
  equal(vim.bo[modified].modified, true, 'jump cleared modified flag')
  -- Navigate to the other diagnostic from the same terminal.
  api.nvim_set_current_win(term_win)
  gd(3)
  equal(api.nvim_buf_get_name(0), first, 'second jump wrong file')
  equal(api.nvim_win_get_buf(term_win), buf, 'terminal replaced on second jump')
  equal(pane_count(), 2, 'second jump created pane')

  -- Quickfix and normal editor navigation are otherwise untouched.
  vim.fn.setqflist({ { filename = second, lnum = 2, col = 5, text = 'fixture' } })
  vim.cmd.copen()
  gd(1)
  equal(api.nvim_get_current_win(), code_win, 'quickfix did not return to code')
  equal(api.nvim_buf_get_name(0), second, 'quickfix opened wrong file')
  vim.cmd.cclose()
  equal(pane_count(), 2, 'quickfix changed original layout')

  -- A lone terminal should retain the historical one-window navigation.
  api.nvim_win_close(code_win, true)
  api.nvim_set_current_win(term_win)
  gd(2)
  equal(api.nvim_get_current_win(), term_win, 'single-pane jump switched window')
  equal(pane_count(), 1, 'single-pane jump made a split')
  equal(api.nvim_buf_get_name(0), second, 'single-pane jump wrong file')
  assert(api.nvim_buf_is_valid(buf), 'hidden terminal buffer was lost')
  equal(vim.fn.jobwait({ job }, 0)[1], -1, 'hidden terminal process stopped')
  api.nvim_win_set_buf(term_win, buf)
  equal(api.nvim_buf_get_lines(buf, 0, -1, false), output, 'hidden terminal output changed')
end, debug.traceback)
for _, job in ipairs(jobs) do vim.fn.jobstop(job) end
vim.fn.delete(temp, 'rf')
if not ok then
  api.nvim_err_writeln(err)
  vim.cmd.cquit()
end
print('terminal source jump: two panes reused, one pane never split')
vim.cmd('qa!')
