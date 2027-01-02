local api = vim.api
local function press(keys) api.nvim_feedkeys(vim.keycode(keys), 'mx', false) end
local function reset(lines, col)
  vim.cmd.enew({ bang = true })
  local levels = vim.bo.undolevels
  vim.bo.undolevels = -1
  api.nvim_buf_set_lines(0, 0, -1, false, lines)
  vim.bo.undolevels = levels
  api.nvim_win_set_cursor(0, { 1, col or 0 })
  vim.fn.setreg('"', 'internal')
end
local function eq(expected)
  local actual = table.concat(api.nvim_buf_get_lines(0, 0, -1, false), '\n')
  assert(actual == expected, ('expected %q, got %q'):format(expected, actual))
end
local paste = '<C-S-v>'
local copy = '<C-S-c>'
if not vim.g.neovide then
  for _, mode in ipairs({ 'n', 'x', 'i', 's', 'c', 't' }) do
    assert(vim.fn.maparg(paste, mode) == '', 'GUI-only mapping in terminal frontend: ' .. mode)
  end
  assert(vim.g.neovide_scroll_animation_length == nil)
  print('Terminal frontend unchanged')
  vim.cmd('qa!')
  return
end
assert(vim.g.neovide_scroll_animation_length == 0.08)
assert(vim.g.neovide_position_animation_length == 0.06)
assert(vim.g.neovide_cursor_animation_length == 0.05)
assert(vim.g.neovide_cursor_short_animation_length == 0.015)
assert(vim.o.clipboard == '')
for _, mode in ipairs({ 'n', 'x', 'i', 's', 'c', 't' }) do
  local mapping = vim.fn.maparg(paste, mode, false, true)
  assert(mapping.desc == 'Paste from system clipboard', 'missing mapping in ' .. mode)
end
local contents, kind = {'CLIP'}, 'v'
local function read() return {contents, kind} end
local function write(lines, regtype) contents, kind = lines, regtype end
vim.g.clipboard = { name = 'test', copy = { ['+'] = write, ['*'] = write },
  paste = { ['+'] = read, ['*'] = read }, cache_enabled = 0 }
reset({'abc'}, 0)
press(paste); eq('aCLIPbc')
assert(vim.fn.getreg('"') == 'internal')
reset({'abc'}, 1)
press('i' .. paste .. '<Esc>'); eq('aCLIPbc')
assert(vim.fn.getreg('"') == 'internal')
reset({'abc def'}, 0)
press('vll' .. paste); eq('CLIP def')
assert(vim.fn.getreg('"') == 'internal' and vim.fn.getreg('+') == 'CLIP')
reset({'abc def'}, 0)
press('vll<C-g>' .. paste); eq('CLIP def')
assert(vim.fn.getreg('"') == 'internal', 'Select paste clobbered unnamed register')
reset({'abc def'}, 0)
press('vll' .. copy); eq('abc def')
assert(vim.fn.getreg('+') == 'abc')
reset({'aa','bb'}, 0)
press('<C-v>j')
assert(api.nvim_get_mode().mode == '\22', 'Ctrl+V no longer selects a block')
press('<Esc>')
contents, kind = {''}, 'v'
reset({'abc def'}, 0)
press('vll' .. paste); eq('abc def')
assert(api.nvim_get_mode().mode == 'v')
press('<Esc>')
contents, kind = {'one', 'two'}, 'v'
reset({'ab'}, 1)
press('i' .. paste .. '<Esc>'); eq('aone\ntwob')
press('u')
eq('ab')
-- Command-line paste is literal, without executing the command.
contents, kind = {'one|two', 'not a command'}, 'v'
press(':let g:gui_test = "' .. paste .. '"<CR>')
assert(vim.g.gui_test == 'one|two', vim.inspect(vim.g.gui_test))
-- A real snippet must remain active and Tab must advance to its next placeholder.
reset({''})
contents, kind = {'replacement'}, 'v'
local received = ''
local function wait_for(check, reason)
  local deadline = vim.uv.now() + 3000
  while not check() do
    assert(vim.uv.now() < deadline, reason)
    coroutine.yield()
  end
end
local function run()
  api.nvim_input('i<Cmd>lua vim.snippet.expand([[join(${1:path}, ${2:next})$0]])<CR>')
  wait_for(function() return api.nvim_get_mode().mode == 's' and vim.snippet.active() end,
    'snippet did not select its first placeholder')
  api.nvim_input(paste)
  wait_for(function() return api.nvim_get_mode().mode == 'i' and api.nvim_get_current_line() == 'join(replacement, next)' end,
    'snippet paste did not replace the first placeholder')
  assert(vim.snippet.active() and vim.fn.getreg('"') == 'internal')
  api.nvim_input('<Tab>')
  wait_for(function() return api.nvim_get_mode().mode == 's' end, 'Tab did not advance to the next placeholder')
  api.nvim_input('<Esc>')
  wait_for(function() return api.nvim_get_mode().mode == 'n' end, 'could not leave snippet')
  vim.cmd.enew({ bang = true })
  local channel = api.nvim_open_term(0, { on_input = function(_, _, _, data) received = received .. data end })
  contents, kind = {'first', 'second'}, 'V'
  vim.cmd.startinsert()
  wait_for(function() return api.nvim_get_mode().mode == 't' end, 'did not enter Terminal mode')
  api.nvim_input(paste)
  wait_for(function() return #received >= #'first second' end, 'terminal did not receive paste')
  assert(received == 'first second', ('terminal paste expected no newlines, got %q'):format(received))
  assert(api.nvim_get_mode().mode == 't')
  received = ''
  api.nvim_chan_send(channel, '\27[?2004h')
  api.nvim_input(paste)
  local expected = '\27[200~first second\27[201~'
  wait_for(function() return #received >= #expected end, 'terminal did not receive bracketed paste')
  assert(received == expected, vim.inspect(received))
  print('GUI clipboard shortcuts, mode isolation, undo, snippet navigation and safe terminal paste passed')
end
local test = coroutine.create(run)
local function step()
  local ok, err = coroutine.resume(test)
  if not ok then
    api.nvim_err_writeln(debug.traceback(test, err))
    vim.cmd('cquit')
  end
  if coroutine.status(test) == 'dead' then vim.cmd('qa!') else vim.defer_fn(step, 20) end
end
vim.defer_fn(step, 20)
