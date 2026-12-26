-- Exercise cancellation through :Build and :BuildStop, including a real
-- same-group child which ignores TERM and closes inherited output streams.
local root = vim.fn.tempname()
local function run()
  vim.fn.mkdir(root, 'p')
  vim.fn.writefile({ 'all:' }, root .. '/Makefile')
  vim.fn.writefile({ 'hello' }, root .. '/source.txt')
  vim.cmd.edit(root .. '/source.txt')
  local function marker(name) return root .. '/' .. name end
  local function q(path) return vim.fn.shellescape(path) end
  local notices = {}
  vim.notify = function(msg) notices[#notices+1] = msg end
  local function noticed(message, timeout)
    return vim.wait(timeout or 3000, function()
      return vim.iter(notices):any(function(msg) return msg == message end)
    end)
  end
  local function exists(path, timeout)
    return vim.wait(timeout or 1500, function() return vim.fn.filereadable(path) == 1 end)
  end
  local function child(started, leaked, resistant)
    local trap = resistant and 'trap "" TERM; ' or ''
    return "sh -c '" .. trap .. 'touch "$1"; sleep 3; touch "$2"\' sh '
      .. q(started) .. ' ' .. q(leaked) .. ' </dev/null >/dev/null 2>&1 & wait'
  end
  local control_started, control_done = marker('control_started'), marker('control_done')
  vim.cmd.Build(child(control_started, control_done, true))
  assert(exists(control_started), 'uncancelled control never started')
  assert(exists(control_done, 5000) and noticed('Build succeeded'), 'uncancelled control did not finish')

  for _, resistant in ipairs({ false, true }) do
    local suffix = resistant and '-resistant' or '-ordinary'
    local started, leaked, nextfile = marker('started' .. suffix), marker('leaked' .. suffix), marker('next' .. suffix)
    notices = {}
    vim.cmd.Build(child(started, leaked, resistant))
    assert(exists(started), 'child never started' .. suffix)
    vim.cmd.BuildStop()
    -- Refuse a new build while cancellation is still in progress.
    local premature = marker('premature' .. suffix)
    vim.cmd.Build('touch ' .. q(premature))
    assert(vim.iter(notices):any(function(msg) return msg == 'Command already running; :BuildStop cancels it' end),
      'new build was accepted during cancellation' .. suffix)
    assert(noticed('Build cancelled'), 'build cancellation did not finish' .. suffix)
    notices = {}
    vim.cmd.Build('touch ' .. q(nextfile))
    assert(exists(nextfile) and noticed('Build succeeded'), 'subsequent build not completed' .. suffix)
    assert(not exists(leaked, 3200), 'cancelled build leaked a child process' .. suffix)
    assert(vim.fn.filereadable(premature) == 0, 'premature build ran' .. suffix)
  end

  -- A shell may exit normally while a child still holds the output pipes.
  -- BuildStop must still send the initial TERM to that group.
  notices = {}
  local started, leaked = marker('background-started'), marker('background-leaked')
  vim.cmd.Build([[sh -c 'touch "$1"; sleep 3; touch "$2"' sh ]]
    .. q(started) .. ' ' .. q(leaked) .. ' &')
  assert(exists(started), 'background child never started')
  vim.wait(200, function() return false end)
  vim.cmd.BuildStop()
  assert(noticed('Build cancelled'), 'background child cancellation did not finish')
  assert(not exists(leaked, 3200), 'background child survived initial TERM')

  -- Normal exit status and diagnostic output must survive the supervisor.
  notices = {}
  vim.cmd.Build([[printf 'source.txt:1:1: example diagnostic\n' >&2; exit 7]])
  assert(noticed('Build failed; see quickfix'), 'failure status lost')
  local list = vim.fn.getqflist({ items = 1, context = 1 })
  assert(list.context.exit_code == 7 and list.items[1].text:find('example diagnostic', 1, true),
    'exit status or stderr diagnostic lost')
end
local ok, err = xpcall(run, debug.traceback)
if not ok then pcall(vim.cmd.BuildStop) end
vim.fn.delete(root, 'rf')
if not ok then vim.api.nvim_err_writeln(err); vim.cmd.cquit() end
print('BuildStop cancels ordinary and TERM-resistant children and preserves subsequent builds')
vim.cmd('qa!')
