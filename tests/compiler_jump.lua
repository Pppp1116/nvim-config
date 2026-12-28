local temp = vim.fn.tempname()
local nested = temp .. '/nested project'
vim.fn.mkdir(nested .. '/src', 'p')
vim.fn.mkdir(temp .. '/src', 'p')
vim.fn.mkdir(temp .. '/.git', 'p')
local expected = nested .. '/src/check.c'
vim.fn.writefile({ '/* right */', 'int nested;' }, expected)
vim.fn.writefile({ '/* wrong */', 'int outer;' }, temp .. '/src/check.c')
local live_job
local function jump_from_terminal(heading, column)
  assert(vim.wait(1000, function()
    return vim.api.nvim_buf_get_lines(0, 0, 1, false)[1] == heading
  end), 'terminal never displayed the diagnostic')
  vim.cmd.stopinsert()
  vim.api.nvim_win_set_cursor(0, { 1, 0 })
  vim.cmd.normal({ args = { 'gd' } })
  assert(vim.api.nvim_buf_get_name(0) == expected,
    'gd opened ' .. vim.api.nvim_buf_get_name(0) .. ' instead of the terminal project file')
  assert(vim.deep_equal(vim.api.nvim_win_get_cursor(0), { 2, column or 4 }), 'wrong diagnostic position')
end
local ok, err = xpcall(function()
  vim.cmd.cd(vim.fn.fnameescape(temp))
  local diagnostic = [[printf 'error: test diagnostic\n --> src/check.c:2:5\n']]
  local job = vim.fn.jobstart({ 'sh', '-c', diagnostic }, { term = true, cwd = nested })
  assert(job > 0, 'could not start compiler terminal fixture')
  assert(vim.fn.jobwait({ job }, 2000)[1] == 0, 'compiler fixture did not finish')
  jump_from_terminal('error: test diagnostic')

  -- A nested Sapling project must win over its enclosing Git repository.
  vim.fn.mkdir(nested .. '/.sl', 'p')
  vim.fn.mkdir(nested .. '/build', 'p')
  vim.cmd.enew()
  local sapling_job = vim.fn.jobstart({ 'sh', '-c', diagnostic },
    { term = true, cwd = nested .. '/build' })
  assert(sapling_job > 0 and vim.fn.jobwait({ sapling_job }, 2000)[1] == 0)
  jump_from_terminal('error: test diagnostic')

  -- Modern Rust panic headers include the thread name and optional thread ID.
  for _, prefix in ipairs({ "thread 'main' (15707) panicked at ", "thread 'worker' panicked at " }) do
    vim.cmd.enew()
    local heading = prefix .. 'src/check.c:2:5:'
    local panic_job = vim.fn.jobstart({ 'sh', '-c', 'printf "%s\\n" "$1"', 'sh', heading },
      { term = true, cwd = nested })
    assert(panic_job > 0 and vim.fn.jobwait({ panic_job }, 2000)[1] == 0, 'panic fixture did not finish')
    jump_from_terminal(heading)
  end

  -- Python traceback frames include quoted filenames (including spaces).
  vim.o.columns = math.max(vim.o.columns, 160)
  expected = nested .. '/src/trace back.py'
  vim.fn.writefile({ 'x = 0', 'raise RuntimeError("test")' }, expected)
  for _, name in ipairs({ 'src/trace back.py', expected }) do
    vim.cmd.enew()
    local heading = '  File "' .. name .. '", line 2, in <module>'
    local traceback_job = vim.fn.jobstart({ 'sh', '-c', 'printf "%s\\n" "$1"', 'sh', heading },
      { term = true, cwd = nested })
    assert(traceback_job > 0 and vim.fn.jobwait({ traceback_job }, 2000)[1] == 0)
    jump_from_terminal(heading, 0)
  end

  if vim.fn.executable('python3') == 1 then
    vim.cmd.enew()
    local python_job = vim.fn.jobstart({ 'python3', expected }, { term = true, cwd = nested })
    assert(python_job > 0 and vim.fn.jobwait({ python_job }, 2000)[1] == 1)
    local traceback_row
    local traceback_lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
    for row, text in ipairs(traceback_lines) do
      if text:find('File "' .. expected .. '", line 2', 1, true) then traceback_row = row; break end
    end
    assert(traceback_row, 'Python did not display the expected traceback frame')
    vim.cmd.stopinsert()
    vim.api.nvim_win_set_cursor(0, { traceback_row, 0 })
    vim.cmd.normal({ args = { 'gd' } })
    assert(vim.api.nvim_buf_get_name(0) == expected)
    assert(vim.deep_equal(vim.api.nvim_win_get_cursor(0), { 2, 0 }))
  end

  -- Stack trace prefixes may be at the beginning or after other text.
  expected = nested .. '/src/check.c'
  for _, prefix in ipairs({ 'at ', 'frame 1 at ' }) do
    vim.cmd.enew()
    local heading = prefix .. 'src/check.c:2:5'
    local trace_job = vim.fn.jobstart({ 'sh', '-c', 'printf "%s\\n" "$1"', 'sh', heading },
      { term = true, cwd = nested })
    assert(trace_job > 0 and vim.fn.jobwait({ trace_job }, 2000)[1] == 0)
    jump_from_terminal(heading)
  end

  -- An actual filename containing " at " takes precedence over prefix stripping.
  expected = nested .. '/src/notes at check.c'
  vim.fn.writefile({ '/* right */', 'int nested;' }, expected)
  vim.fn.writefile({ '/* wrong */', 'int decoy;' }, nested .. '/check.c')
  vim.cmd.enew()
  local literal_heading = 'src/notes at check.c:2:5'
  local literal_job = vim.fn.jobstart({ 'sh', '-c', 'printf "%s\\n" "$1"', 'sh', literal_heading },
    { term = true, cwd = nested })
  assert(literal_job > 0 and vim.fn.jobwait({ literal_job }, 2000)[1] == 0)
  jump_from_terminal(literal_heading)
  expected = nested .. '/src/check.c'

  -- A live terminal should still prefer its current directory after cd.
  if vim.fn.has('linux') == 1 then
    vim.cmd.enew()
    local command = 'cd ' .. vim.fn.shellescape(nested) .. ' && ' .. diagnostic .. '; read line'
    live_job = vim.fn.jobstart({ 'sh', '-c', command }, { term = true, cwd = temp })
    assert(live_job > 0, 'could not start live terminal fixture')
    jump_from_terminal('error: test diagnostic')
  end
  -- Compiler diagnostics may contain literal environment-variable syntax,
  -- spaces, and colon-number sequences inside the filename itself.
  vim.cmd.enew()
  local relative = 'src/$HOME colon:3:7.c'
  expected = nested .. '/' .. relative
  vim.fn.writefile({ '/* right */', 'int nested;' }, expected)
  local heading = relative .. ':2:5: error: fixture'
  local special = vim.fn.jobstart({ 'sh', '-c', 'printf "%s\\n" "$1"', 'sh', heading },
    { term = true, cwd = nested })
  assert(special > 0 and vim.fn.jobwait({ special }, 2000)[1] == 0)
  jump_from_terminal(heading)
end, debug.traceback)
if live_job and live_job > 0 then vim.fn.jobstop(live_job) end

vim.fn.delete(temp, 'rf')
if not ok then
  vim.api.nvim_err_writeln(err)
  vim.cmd.cquit()
end
print('compiler jump uses exited terminal working directory')
vim.cmd('qa!')

