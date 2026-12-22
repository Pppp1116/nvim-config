local temp = vim.fn.tempname()
local nested = temp .. '/nested project'
vim.fn.mkdir(nested .. '/src', 'p')
vim.fn.mkdir(temp .. '/src', 'p')
vim.fn.mkdir(temp .. '/.git', 'p')
local expected = nested .. '/src/check.c'
vim.fn.writefile({ '/* right */', 'int nested;' }, expected)
vim.fn.writefile({ '/* wrong */', 'int outer;' }, temp .. '/src/check.c')
local live_job
local function jump_from_terminal(heading, row, position)
  assert(vim.wait(1000, function()
    return vim.api.nvim_buf_get_lines(0, 0, 1, false)[1] == heading
  end), 'terminal never displayed the diagnostic')
  vim.cmd.stopinsert()
  vim.api.nvim_win_set_cursor(0, { row, 0 })
  vim.cmd.normal({ args = { 'gd' } })
  assert(vim.api.nvim_buf_get_name(0) == expected,
    'gd opened ' .. vim.api.nvim_buf_get_name(0) .. ' instead of the terminal project file')
  assert(vim.deep_equal(vim.api.nvim_win_get_cursor(0), position), 'wrong diagnostic position')
end
local ok, err = xpcall(function()
  vim.cmd.cd(vim.fn.fnameescape(temp))
  local diagnostic = [[printf 'error: test diagnostic\n --> src/check.c:2:5\n']]
  local job = vim.fn.jobstart({ 'sh', '-c', diagnostic }, { term = true, cwd = nested })
  assert(job > 0, 'could not start compiler terminal fixture')
  assert(vim.fn.jobwait({ job }, 2000)[1] == 0, 'compiler fixture did not finish')
  jump_from_terminal('error: test diagnostic', 1, { 2, 4 })

  -- A live terminal should still prefer its current directory after cd.
  if vim.fn.has('linux') == 1 then
    vim.cmd.enew()
    local command = 'cd ' .. vim.fn.shellescape(nested) .. ' && ' .. diagnostic .. '; read line'
    live_job = vim.fn.jobstart({ 'sh', '-c', command }, { term = true, cwd = temp })
    assert(live_job > 0, 'could not start live terminal fixture')
    jump_from_terminal('error: test diagnostic', 1, { 2, 4 })
  end

  -- Rust panic handlers print a Location: prefix and may omit the column.
  local panic = [[printf 'The application panicked (crashed).\nMessage: test panic\nLocation: src/check.c:2\n\nBacktrace omitted.\ntest backup_dir_update ... FAILED\n']]
  for _, row in ipairs({ 1, 3, 6 }) do
    vim.cmd.enew()
    local panic_job = vim.fn.jobstart({ 'sh', '-c', panic }, { term = true, cwd = nested })
    assert(panic_job > 0, 'could not start panic fixture')
    assert(vim.fn.jobwait({ panic_job }, 2000)[1] == 0, 'panic fixture did not finish')
    jump_from_terminal('The application panicked (crashed).', row, { 2, 0 })
  end
end, debug.traceback)
if live_job and live_job > 0 then vim.fn.jobstop(live_job) end

vim.fn.delete(temp, 'rf')
if not ok then
  vim.api.nvim_err_writeln(err)
  vim.cmd.cquit()
end
print('compiler jump uses exited terminal working directory')
vim.cmd('qa!')

