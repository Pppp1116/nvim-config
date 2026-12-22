-- Run with nvim --headless -i NONE -c 'luafile tests/terminal_source_navigation.lua'.
-- Set TERMINAL_NAV_CASE to run a single scenario.
local api = vim.api
local temp = vim.fn.tempname()
local source = temp .. '/src/main.rs'
local other = temp .. '/src/lib.rs'
vim.fn.mkdir(temp .. '/src', 'p')
vim.fn.writefile({ '[package]', 'name = "terminal_nav_test"', 'version = "0.1.0"', 'edition = "2021"' }, temp .. '/Cargo.toml')
vim.fn.writefile({ 'fn main() {', '    let value: u32 = "wrong";', '}' }, source)
vim.fn.writefile({ 'pub fn value() {}', '// src/main.rs:2' }, other)
vim.env.CARGO_NET_OFFLINE = 'true'
local job, terminal_buf

local function press(keys)
  api.nvim_feedkeys(vim.keycode(keys), 'mx', false)
end

local function windows()
  return vim.tbl_filter(function(win)
    return api.nvim_win_get_config(win).relative == ''
  end, api.nvim_tabpage_list_wins(0))
end

local function terminal_lines()
  return api.nvim_buf_get_lines(terminal_buf, 0, -1, false)
end

local function wait_for(text)
  return vim.wait(10000, function()
    return vim.iter(terminal_lines()):any(function(line) return line:find(text, 1, true) ~= nil end)
  end)
end

local function run(case, key)
  vim.cmd.tabnew()
  vim.cmd.cd(temp)
  vim.cmd.edit(source)
  local source_win
  if case == 'target_window' then
    source_win = api.nvim_get_current_win()
    vim.cmd.split(other)
  else
    vim.cmd.edit(other)
    source_win = api.nvim_get_current_win()
  end
  local original = api.nvim_get_current_buf()
  if case == 'visible' then
    vim.cmd.edit(source)
    api.nvim_buf_set_lines(0, -1, -1, false, { '// unsaved destination' })
  elseif case == 'gd' then
    api.nvim_buf_set_lines(original, -1, -1, false, { '// unsaved other file' })
  end

  local fallback = case == 'only' or case == 'missing' or case == 'only_quickfix'
  if not fallback then vim.cmd.split() end
  vim.cmd.enew()
  local terminal_win = api.nvim_get_current_win()
  job = vim.fn.jobstart({ 'sh', '-c', [[
    for i in $(seq 1 40); do printf 'scrollback %s\n' "$i"; done
    cargo check --offline --message-format=short
    printf 'missing.rs:1:1\nready\n'
    read line
    printf 'ALIVE:%s\n' "$line"
    read line
  ]] }, { term = true, cwd = temp })
  assert(job > 0, 'terminal failed to start')
  terminal_buf = api.nvim_get_current_buf()
  assert(wait_for('ready'), 'cargo check did not finish in the terminal')
  vim.cmd.stopinsert()

  local row, col
  for i, line in ipairs(terminal_lines()) do
    local match = line:find(case == 'missing' and 'missing.rs:' or 'src/main.rs:', 1, true)
    if match then row, col = i, match - 1; break end
  end
  assert(row, 'actual rustc diagnostic is missing')
  api.nvim_win_set_cursor(terminal_win, { row, col })

  local qf = case == 'qnext' or case == 'qprev' or case == 'qf_gd' or case == 'qf_enter' or case == 'only_quickfix'
  if case == 'loclist' then
    vim.fn.setloclist(terminal_win, {}, ' ', { items = { { filename = source, lnum = 2, col = 9, text = 'diagnostic' } } })
    vim.cmd.lopen()
  elseif qf then
    vim.fn.setqflist({}, ' ', { items = {
      { filename = other, lnum = 1, col = 1, text = 'first' },
      { filename = source, lnum = 2, col = 9, text = 'diagnostic' },
      { filename = other, lnum = 2, col = 1, text = 'last' },
    }, idx = case == 'qprev' and 3 or 1 })
    if case == 'qf_gd' or case == 'qf_enter' or case == 'only_quickfix' then
      vim.cmd.copen()
      api.nvim_win_set_cursor(0, { 2, 0 })
    end
  end
  local initial_windows = #windows()
  local before = terminal_lines()
  press(key)

  assert(api.nvim_win_is_valid(terminal_win) and api.nvim_win_get_buf(terminal_win) == terminal_buf,
    case .. ': navigation replaced the terminal buffer')
  assert(vim.fn.jobwait({ job }, 0)[1] == -1, case .. ': terminal process stopped')
  local destination = api.nvim_get_current_win()
  if case == 'missing' then
    assert(destination == terminal_win and #windows() == initial_windows, 'missing file created a window')
  else
    local expected = case == 'jumplist' and other or source
    assert(api.nvim_buf_get_name(0) == expected, case .. ': opened the wrong source')
    if fallback then
      assert(#windows() == initial_windows + 1 and destination ~= terminal_win, 'expected one new split')
      assert(api.nvim_win_get_position(destination)[2] == api.nvim_win_get_position(terminal_win)[2]
          and api.nvim_win_get_position(destination)[1] ~= api.nvim_win_get_position(terminal_win)[1],
        'fallback was not a horizontal split')
    else
      assert(destination == source_win and #windows() == initial_windows, case .. ': existing source window was not reused')
      assert(vim.deep_equal(terminal_lines(), before), case .. ': terminal output changed')
    end
    if key == 'gd' and case ~= 'qf_gd' and case ~= 'only_quickfix' then
      assert(api.nvim_win_get_cursor(0)[1] == 2, 'compiler line number was lost')
    elseif key == 'gF' or qf or case == 'loclist' then
      assert(api.nvim_win_get_cursor(0)[1] == 2, case .. ': wrong source line')
    end
    if case == 'qnext' or case == 'qprev' or case == 'qf_enter' then
      assert(vim.fn.getqflist({ idx = 0 }).idx == 2, 'quickfix index did not advance')
    end
    if case == 'loclist' then
      assert(vim.fn.getloclist(terminal_win, { idx = 0 }).idx == 1, 'location list index changed incorrectly')
    end
    if case:match('^history') then
      press(' I')
      assert(api.nvim_get_current_win() == source_win and api.nvim_buf_get_name(0) == other,
        'forward history returned to a terminal instead of the last file')
    end
    if case == 'visible' then
      assert(vim.bo.modified and api.nvim_buf_get_lines(0, -2, -1, false)[1] == '// unsaved destination',
        'unsaved destination changes were lost')
    elseif case == 'gd' then
      assert(vim.bo[original].modified and api.nvim_buf_get_lines(original, -2, -1, false)[1] == '// unsaved other file',
        'unsaved changes in previous source buffer were lost')
    end
  end
  -- In the fallback case the terminal must resize, but its scrollback and
  -- output must survive the resize and the same process must still accept input.
  assert(vim.iter(terminal_lines()):any(function(line) return vim.trim(line) == 'scrollback 1' end)
    and wait_for('scrollback 40') and wait_for('ready'), 'scrollback lost')
  api.nvim_chan_send(job, 'ping\n')
  assert(wait_for('ALIVE:ping'), 'existing terminal no longer accepts input')
  print('terminal navigation ' .. case .. ' passed')

  vim.fn.jobstop(job)
  vim.fn.jobwait({ job }, 1000)
  job = nil
  vim.cmd.tabclose({ bang = true })
  pcall(api.nvim_buf_delete, terminal_buf, { force = true })
  terminal_buf = nil
  -- Only the fixture files may have unsaved edits.
  for _, buf in ipairs({ vim.fn.bufnr(source), vim.fn.bufnr(other) }) do
    if buf > 0 and api.nvim_buf_is_valid(buf) then api.nvim_buf_delete(buf, { force = true }) end
  end
end

local ok, err = xpcall(function()
  for _, scenario in ipairs({
    { 'gd', 'gd' }, { 'visible', 'gd' }, { 'target_window', 'gd' }, { 'gf', 'gf' }, { 'gF', 'gF' },
    { 'qnext', ']q' }, { 'qprev', '[q' }, { 'qf_gd', 'gd' }, { 'qf_enter', '<CR>' }, { 'loclist', '<CR>' },
    { 'history', ' O' }, { 'history_ctrl_o', '<C-o>' }, { 'history_ctrl_l', '<C-l>' },
    { 'jumplist', ' o' }, { 'only', 'gd' },
    { 'only_quickfix', 'gd' }, { 'missing', 'gd' },
  }) do
    if not vim.env.TERMINAL_NAV_CASE or vim.env.TERMINAL_NAV_CASE == scenario[1] then
      run(scenario[1], scenario[2])
    end
  end
  if not vim.env.TERMINAL_NAV_CASE then
    vim.cmd.edit(other)
    local win = api.nvim_get_current_win()
    api.nvim_win_set_cursor(0, { 2, 3 })
    press('gF')
    assert(api.nvim_get_current_win() == win and api.nvim_buf_get_name(0) == source
        and api.nvim_win_get_cursor(0)[1] == 2, 'source-window native gF changed')
    vim.fn.setqflist({}, ' ', { items = { { filename = other, lnum = 2, col = 1, text = 'diagnostic' } } })
    vim.cmd.copen()
    press('<CR>')
    assert(api.nvim_get_current_win() == win and api.nvim_buf_get_name(0) == other,
      'source-window quickfix Enter changed')
  end
end, debug.traceback)

if job then vim.fn.jobstop(job) end
vim.fn.delete(temp, 'rf')
if not ok then
  api.nvim_err_writeln(err)
  vim.cmd.cquit()
end
vim.cmd('qa!')
