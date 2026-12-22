local M = {}
local last = {}
local listing = {}
local terminal = {}
local api = vim.api

local function root()
  local name = api.nvim_buf_get_name(0)
  local dir = require('workflows').build_root()
  if vim.fn.filereadable(dir .. '/Cargo.toml') == 1 then return dir end
  return vim.fs.root(name ~= '' and name or vim.fn.getcwd(), 'Cargo.toml')
end

local function notify(message, level)
  vim.notify(message, level or vim.log.levels.INFO, { title = 'Rust tests' })
end

local function escape_filter(text)
  local escapes = { ['\\'] = '\\\\', [')'] = '\\)', [','] = '\\,', ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t' }
  return (text:gsub('[\\),\n\r\t]', escapes))
end

function M.command(test, debugger, tracer)
  local args = { 'nextest', 'run', '--ignore-default-filter', '--filterset', 'binary_id(=' .. escape_filter(test.binary_id) .. ')' }
  if test.ignored then vim.list_extend(args, { '--run-ignored', 'only' }) end
  if debugger then vim.list_extend(args, { '--debugger', debugger }) end
  if tracer then vim.list_extend(args, { '--tracer', tracer }) end
  vim.list_extend(args, { '--', '--exact', test.name })
  return args
end

function M.parse_list(json)
  local tests = {}
  for id, suite in pairs(json['rust-suites'] or {}) do
    if suite.status == 'listed' then
      for name, info in pairs(suite.testcases or {}) do
        tests[#tests + 1] = { binary_id = id, name = name, program = suite['binary-path'], cwd = suite.cwd, ignored = info.ignored == true }
      end
    end
  end
  table.sort(tests, function(a, b)
    if a.binary_id == b.binary_id then return a.name < b.name end
    return a.binary_id < b.binary_id
  end)
  return tests
end

local function debug_env()
  local env = {}
  for _, profile in ipairs({ 'DEV', 'TEST', 'RELEASE' }) do
    local key = 'CARGO_PROFILE_' .. profile .. '_DEBUG'
    if vim.env[key] == nil then env[key] = '2' end
  end
  return env
end

local function discover(dir, callback, debugging)
  if listing[dir] then notify('Already discovering tests in this project'); return end
  if not require('workflows').save_all(function(buf)
    local name = api.nvim_buf_get_name(buf)
    return vim.startswith(name, dir .. '/')
  end) then return end
  listing[dir] = true
  notify('Discovering Nextest tests…')
  vim.system({ 'cargo', 'nextest', 'list', '--message-format', 'json', '--ignore-default-filter' },
    { cwd = dir, text = true, env = debugging and debug_env() or nil }, function(result)
      vim.schedule(function()
        listing[dir] = nil
        if result.code ~= 0 then
          notify('Nextest discovery failed:\n' .. (result.stderr or ''), vim.log.levels.ERROR)
          return
        end
        local ok, data = pcall(vim.json.decode, result.stdout or '')
        if not ok then notify('Could not decode Nextest test list: ' .. tostring(data), vim.log.levels.ERROR); return end
        callback(M.parse_list(data))
      end)
    end)
end

local function open_terminal(argv, dir, on_exit, env)
  if terminal.job and vim.fn.jobwait({ terminal.job }, 0)[1] == -1 then
    if terminal.win and api.nvim_win_is_valid(terminal.win) then api.nvim_set_current_win(terminal.win) end
    notify('A Rust test terminal is still running; finish it or interrupt it with Ctrl+C.', vim.log.levels.WARN)
    return false
  end
  if terminal.win and api.nvim_win_is_valid(terminal.win)
    and api.nvim_win_get_buf(terminal.win) == terminal.buf then
    api.nvim_set_current_win(terminal.win)
    vim.cmd.enew()
  else
    vim.cmd('botright 12new')
  end
  terminal.win, terminal.buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
  local job = vim.fn.jobstart(argv, {
    cwd = dir, term = true, env = env,
    on_exit = function(_, code)
      vim.schedule(function()
        if on_exit then on_exit(code) end
        notify('Test command exited with status ' .. code, code == 0 and vim.log.levels.INFO or vim.log.levels.WARN)
      end)
    end,
  })
  if job <= 0 then notify('Could not start ' .. argv[1], vim.log.levels.ERROR); return false end
  terminal.job = job
  vim.cmd.startinsert()
  return true
end

local function trace_state()
  local path = vim.fn.stdpath('state') .. '/rust-test-traces'
  vim.fn.mkdir(path, 'p')
  return path
end

local function trace_path(test)
  local base = vim.env._RR_TRACE_DIR
  if not base or base == '' then
    base = (vim.env.XDG_DATA_HOME or vim.fn.expand('~/.local/share')) .. '/rr'
  end
  base = vim.fn.fnamemodify(base, ':p'):gsub('/$', '')
  vim.fn.mkdir(base, 'p')
  local label = (test.binary_id .. '-' .. test.name):gsub('[^%w_.-]', '_'):sub(1, 120)
  return base .. '/nvim-test-' .. label .. '-' .. tostring(vim.uv.hrtime())
end

local function record_trace(dir, test, path)
  if vim.fn.filereadable(path .. '/version') ~= 1 then
    notify('rr did not produce a complete trace at ' .. path, vim.log.levels.WARN)
    return
  end
  local record = { root = dir, name = test.name, binary_id = test.binary_id, trace = path, time = os.time() }
  vim.fn.writefile({ vim.json.encode(record) }, trace_state() .. '/' .. vim.fn.fnamemodify(path, ':t') .. '.json')
  notify('Recorded ' .. test.name .. ' — :RustTestReplay to inspect')
end

function M.setup_adapter(dap)
  dap.adapters.rust_nextest = function(callback, config)
    local cargo = vim.fn.exepath('cargo')
    if cargo == '' then notify('Cargo is missing from PATH', vim.log.levels.ERROR); return end
    local args = {}
    for key, value in pairs(debug_env()) do args[#args + 1] = key .. '=' .. value end
    args[#args + 1] = cargo
    vim.list_extend(args, M.command(config.nextest_test, 'rust-gdb -q --interpreter=dap --args'))
    callback({ type = 'executable', command = 'env', args = args, options = { cwd = config.nextest_root } })
  end
end

local function debug_test(dir, test)
  local args = { '--exact', test.name, '--nocapture' }
  if test.ignored then args[#args + 1] = '--ignored' end
  require('dap').run({ type = 'rust_nextest', request = 'launch', name = 'Nextest: ' .. test.binary_id .. ' / ' .. test.name,
    program = test.program, args = args, cwd = test.cwd, stopOnEntry = false,
    nextest_root = dir, nextest_test = test }, { filetype = 'rust' })
  return true
end

local function execute(dir, action, test)
  local started
  if action == 'debug' then
    started = debug_test(dir, test)
  elseif action == 'record' then
    local path = trace_path(test)
    started = open_terminal({ 'cargo', unpack(M.command(test, nil, 'rr record -o ' .. vim.fn.shellescape(path))) },
      dir, function() record_trace(dir, test, path) end, debug_env())
  elseif action == 'gdb' then
    started = open_terminal({ 'cargo', unpack(M.command(test, 'rust-gdb -q --args')) }, dir, nil, debug_env())
  elseif action == 'strace' then
    started = open_terminal({ 'cargo', unpack(M.command(test, nil, 'strace -f -qq -e status=failed -e trace=%file,%network')) }, dir)
  else
    started = open_terminal({ 'cargo', unpack(M.command(test)) }, dir)
  end
  if started then last[dir] = { action = action, binary_id = test.binary_id, name = test.name } end
end

local function pick(dir, action, filter, previous)
  discover(dir, function(tests)
    if previous then
      for _, test in ipairs(tests) do
        if test.binary_id == previous.binary_id and test.name == previous.name then execute(dir, action, test); return end
      end
      notify('Previous test no longer exists; choose it again.', vim.log.levels.WARN)
      return
    end
    local matches, exact = {}, {}
    for _, test in ipairs(tests) do
      if not filter or filter == '' or test.name:find(filter, 1, true) or test.binary_id:find(filter, 1, true) then
        matches[#matches + 1] = test
        if test.name == filter then exact[#exact + 1] = test end
      end
    end
    if #exact == 1 then execute(dir, action, exact[1]); return end
    if #exact > 1 then matches = exact end
    if #matches == 0 then notify('No matching tests', vim.log.levels.WARN); return end
    vim.ui.select(matches, { prompt = 'Nextest ' .. action .. ':', format_item = function(test)
      return test.binary_id .. ' / ' .. test.name .. (test.ignored and ' [ignored]' or '')
    end }, function(test) if test then execute(dir, action, test) end end)
  end, action == 'debug' or action == 'record' or action == 'gdb')
end

function M.select(action, filter)
  local dir = root()
  if not dir then notify('No Cargo project found', vim.log.levels.WARN); return end
  pick(dir, action, filter)
end

function M.repeat_last()
  local dir = root()
  if not dir or not last[dir] then notify('No previous Rust test in this project', vim.log.levels.WARN); return end
  pick(dir, last[dir].action, nil, last[dir])
end

function M.replay(path)
  if path and path ~= '' then
    path = vim.fn.fnamemodify(path, ':p')
    if vim.fn.filereadable(path .. '/version') ~= 1 then notify('Not an rr trace: ' .. path, vim.log.levels.ERROR); return end
    open_terminal({ 'rr', 'replay', '--debugger=rust-gdb', '--debugger-option=-q', path }, root() or vim.fn.getcwd())
    return
  end
  local dir, matches, all = root(), {}, {}
  for _, file in ipairs(vim.fn.glob(trace_state() .. '/*.json', false, true)) do
    local ok, record = pcall(function() return vim.json.decode(table.concat(vim.fn.readfile(file), '\n')) end)
    if ok and type(record) == 'table' and record.trace and vim.fn.filereadable(record.trace .. '/version') == 1 then
      all[#all + 1] = record
      if record.root == dir then matches[#matches + 1] = record end
    end
  end
  local records = #matches > 0 and matches or all
  if #records == 0 then notify('No recorded tests yet', vim.log.levels.WARN); return end
  table.sort(records, function(a, b) return a.time > b.time end)
  vim.ui.select(records, { prompt = 'Replay recorded test:', format_item = function(record)
    return os.date('%Y-%m-%d %H:%M', record.time) .. '  ' .. record.binary_id .. ' / ' .. record.name
  end }, function(record)
    if record then open_terminal({ 'rr', 'replay', '--debugger=rust-gdb', '--debugger-option=-q', record.trace }, record.root) end
  end)
end

function M.setup()
  for command, action in pairs({ RustTest = 'run', RustTestDebug = 'debug', RustTestGdb = 'gdb',
    RustTestRecord = 'record', RustTestStrace = 'strace' }) do
    api.nvim_create_user_command(command, function(opts) M.select(action, opts.args) end, { nargs = '*', force = true })
  end
  api.nvim_create_user_command('RustTestRepeat', M.repeat_last, { force = true })
  api.nvim_create_user_command('RustTestReplay', function(opts) M.replay(opts.args) end,
    { nargs = '?', complete = 'dir', force = true })
end

return M
