local api = vim.api
local received = ''

local function wait_for(check, reason)
  local deadline = vim.uv.now() + 2000
  while not check() do
    assert(vim.uv.now() < deadline, reason)
    coroutine.yield()
  end
end

local function expect_input(keys, expected)
  received = ''
  api.nvim_input(keys)
  wait_for(function() return #received >= #expected end, 'terminal did not receive paste')
  assert(received == expected, ('expected %q, got %q'):format(expected, received))
  assert(api.nvim_get_mode().mode == 't', 'paste left Terminal mode')
end

local function run()
  local reads = 0
  local function clipboard()
    reads = reads + 1
    return { { 'system clipboard' }, 'v' }
  end
  vim.g.clipboard = { name = 'test', copy = { ['+'] = function() end, ['*'] = function() end },
    paste = { ['+'] = clipboard, ['*'] = clipboard } }
  vim.fn.setreg('a', 'named register')
  vim.fn.setreg('"', { 'first line', 'second line' }, 'V')

  local chan = api.nvim_open_term(0, { on_input = function(_, _, _, data) received = received .. data end })
  vim.cmd.startinsert()
  wait_for(function() return api.nvim_get_mode().mode == 't' end, 'did not enter Terminal mode')

  -- An app without bracketed paste must receive neither internal nor trailing newlines.
  expect_input('<C-\\>r"', 'first line second line')
  expect_input('<C-\\>ra', 'named register')
  assert(reads == 0 and vim.o.clipboard == '', 'internal register paste used the clipboard')
  expect_input('<C-\\>r+', 'system clipboard')
  assert(reads == 1, 'explicit clipboard paste did not use the clipboard provider')
  expect_input('<C-r>a', '\18a')
  expect_input('<C-r>', '\18')

  -- An ordinary UI paste still uses the application's bracketed paste mode.
  local start, finish = '\27[200~', '\27[201~'
  api.nvim_chan_send(chan, '\27[?2004h')
  expect_input('<C-\\>ra', start .. 'named register' .. finish)
  received = ''
  api.nvim_paste('line one\nline two', false, -1)
  assert(received == start .. 'line one\nline two' .. finish, 'ordinary terminal paste changed')
  assert(vim.fn.getreg('"') == 'first line\nsecond line\n', 'paste changed the unnamed register')
  assert(vim.o.timeoutlen == 300, 'mapping timeout is not 300 ms')
  local jj = vim.fn.maparg('jj', 't', false, true)
  assert(jj.rhs == 'jj' and jj.noremap == 1, 'terminal jj must be a nonrecursive literal mapping')
  -- A lone j must still reach the terminal after its mapping timeout.
  expect_input('j', 'j')
  expect_input('jj', 'jj')
  api.nvim_input('<C-\\><C-n>')
  wait_for(function() return api.nvim_get_mode().mode == 'nt' end, 'native terminal escape failed')
  vim.cmd.startinsert()
  wait_for(function() return api.nvim_get_mode().mode == 't' end, 'did not re-enter Terminal mode')
  api.nvim_input('jk')
  wait_for(function() return api.nvim_get_mode().mode == 'nt' end, 'could not leave Terminal mode')
  assert(received == 'jj', 'jk sent characters to the terminal')
end

local test = coroutine.create(run)
local function step()
  local ok, err = coroutine.resume(test)
  if not ok then
    api.nvim_err_writeln(debug.traceback(test, err))
    vim.cmd.cquit()
  end
  if coroutine.status(test) == 'dead' then
    if #api.nvim_list_uis() == 0 then print('terminal register paste, clipboard separation and normal paste passed') end
    vim.cmd('qa!')
  else
    vim.defer_fn(step, 20)
  end
end
vim.defer_fn(step, 20)
