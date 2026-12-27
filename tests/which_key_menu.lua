local api = vim.api
local view = require('which-key.view')
local state = require('which-key.state')

local function wait_for(check, reason)
  local deadline = vim.uv.now() + 2000
  while not check() do
    assert(vim.uv.now() < deadline, reason)
    coroutine.yield()
  end
end

local function popup(keys, prefix)
  api.nvim_input(keys)
  wait_for(function()
    return view.valid() and state.state and state.state.node.keys == prefix
  end, 'missing WhichKey menu after ' .. keys)
  return api.nvim_buf_get_lines(view.view.buf, 0, -1, false)
end

local function contains(lines, expected)
  assert(table.concat(lines, '\n'):find(expected, 1, true), 'missing menu entry: ' .. expected)
end

local function excludes(lines, unexpected)
  assert(not table.concat(lines, '\n'):find(unexpected, 1, true), 'hidden menu entry: ' .. unexpected)
end

local function finish(keys)
  api.nvim_input(keys)
  wait_for(function()
    return not view.valid() and api.nvim_get_mode().mode == 'n'
  end, 'did not finish command: ' .. keys)
end

local function run()
  vim.o.columns = 100
  vim.o.lines = 30
  vim.wo.scrolloff = 0
  api.nvim_buf_set_lines(0, 0, -1, false, vim.fn['repeat']({ 'let word = 1;' }, 28))
  local function reset()
    api.nvim_win_set_cursor(0, { 28, 4 })
    api.nvim_set_current_line('let word = 1;')
  end
  reset()
  vim.cmd('normal! zb')
  local lines = popup('sa', '')
  assert(vim.trim(lines[2]):match('^a%s+'), 'around group should be first')
  assert(vim.trim(lines[3]):match('^i%s+'), 'inside group should be second')
  for _, desc in ipairs({ 'Next word', 'Next end of word', 'Prev word',
    'End of line', 'Start of line', 'Prev empty line', 'Next empty line',
    'Last line', 'Matching (){}[]' }) do
    contains(lines, desc)
  end
  -- Check the filter itself as well as what is actually displayed; hidden
  -- motions must be omitted only from operator-pending menu data.
  local filter = require('which_key_menu').filter
  for _, lhs in ipairs({ 'i', 'a', 'w', 'e', 'b', '$', '^', '{', '}', '%', 'f', 't', 'G', 'gg',
    'iw', 'aW', 'ip', 'a)', 'i]', 'a}', 'i>', 'i"', "a'", 'ia', 'if', 'iF', 'a=' }) do
    assert(filter({ mode = 'o', lhs = lhs }), 'wanted key was filtered: ' .. lhs)
  end
  for _, lhs in ipairs({ 'h', 'j', 'k', 'l', '0', 'F', 'T', '[', ']', ']f', 'is', 'iq', 'in', 'inw', 'alF', 'i(' }) do
    assert(not filter({ mode = 'o', lhs = lhs }), 'unwanted key was visible: ' .. lhs)
    assert(filter({ mode = 'x', lhs = lhs }), 'Visual menu unexpectedly filtered: ' .. lhs)
  end
  for _, key in ipairs({ 'h', 'j', 'k', 'l', '0' }) do
    assert(not table.concat(lines, '\n'):match('%f[%S]' .. key .. '%s+➜'), 'basic motion in menu: ' .. key)
  end
  -- The filtered motion is still a valid surround target.
  finish('l)')
  assert(api.nvim_get_current_line() == 'let (w)ord = 1;', 'hidden motion no longer works')

  reset()
  lines = popup('sai', 'i')
  for _, desc in ipairs({ 'Argument or parameter', 'Function body', 'Assignment right-hand side',
    'Call arguments', 'Word', 'Chunk (user.name)', 'Inside ()', 'Inside []', '<> generics', 'Paragraph' }) do
    contains(lines, desc)
  end
  for _, desc in ipairs({ 'Next word', 'Quote pair', 'Inside next textobject', 'Inside previous textobject', 'Sentence' }) do
    excludes(lines, desc)
  end
  finish('w)')
  assert(api.nvim_get_current_line() == 'let (word) = 1;', 'inside word surrounding failed')

  reset()
  lines = popup('saa', 'a')
  for _, desc in ipairs({ 'Argument or parameter', 'Function definition', 'Assignment', 'Function call', 'Around ()', 'Around []' }) do
    contains(lines, desc)
  end
  finish('w)')
  assert(api.nvim_get_current_line():find('(word', 1, true), 'around word surrounding failed')

  api.nvim_set_current_line('let "first" "second"')
  api.nvim_win_set_cursor(0, { 28, 7 })
  lines = popup('sai', 'i')
  excludes(lines, 'Inside next textobject')
  finish('nq)')
  assert(api.nvim_get_current_line() == 'let "first" "(second)"',
    'hidden next textobject stopped working: ' .. api.nvim_get_current_line())

  api.nvim_set_current_line('let "word" = 1;')
  api.nvim_win_set_cursor(0, { 28, 6 })
  lines = popup('sai', 'i')
  excludes(lines, 'Quote pair')
  finish('q)')
  assert(api.nvim_get_current_line() == 'let "(word)" = 1;', 'hidden quote-pair object stopped working')
  reset()

  lines = popup('d', '')
  assert(vim.trim(lines[2]):match('^a%s+'), 'around group should lead the delete menu')
  assert(vim.trim(lines[3]):match('^i%s+'), 'inside group should lead the delete menu')
  lines = popup('i', 'i')
  contains(lines, 'Assignment right-hand side')
  finish('w')
  assert(api.nvim_get_current_line() == 'let  = 1;', 'delete inside word failed')

  reset()
  lines = popup('va', 'a')
  contains(lines, 'Function definition')
  contains(lines, 'Quote pair')
  contains(lines, 'Around next textobject')
  finish('wy')
  assert(vim.fn.getreg('"'):find('word', 1, true), 'visual text object failed')

  reset()
  api.nvim_set_current_line('call(word, other)')
  api.nvim_win_set_cursor(0, { 28, 5 })
  lines = popup('sai', 'i')
  contains(lines, 'Argument or parameter')
  finish('a)')
  assert(api.nvim_get_current_line() == 'call((word), other)', 'custom argument surrounding failed')

  api.nvim_set_current_line('local value = 42')
  vim.lsp.enable('lua_ls', false)
  vim.bo.filetype = 'lua'
  api.nvim_win_set_cursor(0, { 28, 14 })
  lines = popup('sai', 'i')
  contains(lines, 'Assignment right-hand side')
  finish('=)')
  assert(api.nvim_get_current_line() == 'local value = (42)', 'custom assignment surrounding failed')

  -- The integration also runs during fast input. Check dot repeat and macros
  -- once WhichKey is initialized, as well as ordinary popup selections.
  vim.bo.filetype = ''
  api.nvim_set_current_line('word other')
  api.nvim_win_set_cursor(0, { 28, 0 })
  api.nvim_input('saiw)')
  wait_for(function() return api.nvim_get_current_line() == '(word) other' end, 'fast surround failed')
  api.nvim_win_set_cursor(0, { 28, 7 })
  api.nvim_input('.')
  wait_for(function() return api.nvim_get_current_line() == '(word) (other)' end, 'surround repeat failed')
  api.nvim_set_current_line('word other')
  api.nvim_win_set_cursor(0, { 28, 0 })
  -- Recording is deliberately disabled in the user config. Temporarily
  -- restore the native key in this disposable buffer to cover replay and
  -- WhichKey's recording-mode guard.
  vim.keymap.set('n', 'q', 'q', { buffer = true })
  api.nvim_input('qzsaiw)q')
  wait_for(function()
    return api.nvim_get_current_line() == '(word) other' and vim.fn.reg_recording() == ''
  end, 'surround macro recording failed')
  vim.keymap.del('n', 'q', { buffer = true })
  api.nvim_win_set_cursor(0, { 28, 7 })
  api.nvim_input('@z')
  wait_for(function() return api.nvim_get_current_line() == '(word) (other)' end, 'surround macro replay failed')

  -- A structural motion is also hidden, but must remain usable even
  -- after the operator popup has already opened.
  vim.bo.filetype = 'lua'
  api.nvim_buf_set_lines(0, 0, -1, false, { 'function first() end', 'function second() end' })
  api.nvim_win_set_cursor(0, { 1, 0 })
  lines = popup('d', '')
  excludes(lines, 'Next function')
  finish(']f')
  assert(vim.deep_equal(api.nvim_buf_get_lines(0, 0, -1, false), { 'function second() end' }),
    'hidden structural motion no longer works')
  vim.bo.filetype = ''

  lines = popup('<Space>', '<Space>')
  contains(lines, 'Find')
  assert(not table.concat(lines, '\n'):find('Inside textobject', 1, true), 'text object leaked into leader menu')
  finish('<Esc>')
end

local test = coroutine.create(run)
local function step()
  local ok, err = coroutine.resume(test)
  if not ok then
    api.nvim_err_writeln(debug.traceback(test, err))
    vim.cmd.cquit()
  elseif coroutine.status(test) == 'dead' then
    print('context-aware WhichKey menus passed')
    vim.cmd('qa!')
  else
    vim.defer_fn(step, 20)
  end
end
vim.defer_fn(step, 20)
