local api = vim.api
local marked_selection = 'Visual:SnippetPlaceholderSelection'
local normal_highlights = 'Normal:Normal,Visual:Visual'

local function mocha_green(group)
  local hl = api.nvim_get_hl(0, { name = group, link = false })
  return hl.bg == 0xa6e3a1 and hl.fg == 0x1e1e2e and hl.bold == true
end

local function status_select_is_green()
  local status = api.nvim_eval_statusline(vim.o.statusline, { highlights = true })
  local start = status.str:find('SELECT', 1, true)
  if not start then return false end
  local group
  for _, segment in ipairs(status.highlights) do
    if segment.start > start - 1 then break end
    group = segment.group
  end
  return group and mocha_green(group)
end

local function wait_for(check, reason)
  local deadline = vim.uv.now() + 2000
  repeat
    if check() then return end
    coroutine.yield()
  until vim.uv.now() >= deadline
  error(reason)
end

local function mode_is(mode)
  return api.nvim_get_mode().mode == mode
end

local function run()
  vim.wo.winhighlight = normal_highlights
  assert(mocha_green('SnippetPlaceholderSelection'), 'wrong selected placeholder colors')
  assert(not mocha_green('Visual') and not mocha_green('SnippetTabstop') and not mocha_green('SnippetTabstopActive'),
    'solid snippet colors leaked to another highlight')
  assert(require('snippet_display').format_mode('SELECT') == 'SELECT')
  assert(require('snippet_display').format_mode('VISUAL') == 'V')

  api.nvim_input('i<Cmd>lua vim.snippet.expand([[join(${1:path}, ${2:next})$0]])<CR>')
  wait_for(function() return mode_is('s') and vim.snippet.active() end, 'snippet did not select its first placeholder')
  assert(api.nvim_get_current_line() == 'join(path, next)')
  assert(vim.wo.winhighlight == 'Normal:Normal,' .. marked_selection)
  assert(api.nvim_get_hl(0, { name = 'ModeCursorSelection' }).bg == 0xa6e3a1, 'Select cursor is not Mocha green')
  assert(require('smear_cursor').cursor_color == '#a6e3a1', 'cursor animation did not pick up Select green')
  wait_for(status_select_is_green, 'statusline does not display SELECT in the placeholder colors')

  api.nvim_input('<BS>')
  wait_for(function() return mode_is('i') and api.nvim_get_current_line() == 'join(, next)' end,
    'Backspace did not clear the placeholder in Insert mode')
  assert(vim.snippet.active(), 'Backspace stopped the snippet')
  assert(vim.wo.winhighlight == normal_highlights, 'original Visual highlight was not restored')
  assert(require('smear_cursor').cursor_color == '#cdd6f4', 'cursor animation retained Select green after Insert')

  api.nvim_input('first<Tab>')
  wait_for(function() return mode_is('s') and api.nvim_get_current_line() == 'join(first, next)' end,
    'Tab did not select the next placeholder')
  api.nvim_input('<S-Tab>')
  wait_for(function() return mode_is('s') and api.nvim_win_get_cursor(0)[2] == 5 end,
    'Shift+Tab did not return to the previous placeholder')
  api.nvim_input('one<Tab>')
  wait_for(function() return mode_is('s') and api.nvim_get_current_line() == 'join(one, next)' end,
    'Tab did not select the second placeholder again')
  api.nvim_input('two<Tab>')
  wait_for(function() return mode_is('i') and not vim.snippet.active() end, 'Tab did not finish the snippet')
  assert(api.nvim_get_current_line() == 'join(one, two)')

  api.nvim_input('<Esc>0v2l<C-g>')
  wait_for(function() return mode_is('s') end, 'ordinary selection did not enter Select mode')
  assert(vim.wo.winhighlight == normal_highlights, 'ordinary selection was styled like a snippet')
  wait_for(status_select_is_green, 'ordinary Select mode does not match the Select cursor color')
  api.nvim_input('<BS>')
  wait_for(function() return mode_is('n') end, 'ordinary Select mode Backspace changed behavior')
  assert(api.nvim_get_current_line() == 'n(one, two)')

  api.nvim_input('A<Cmd>lua vim.snippet.expand([[ join(${1:path})$0]])<CR>')
  wait_for(function() return mode_is('s') and vim.snippet.active() end,
    'second snippet did not select its placeholder')
  api.nvim_input('jk')
  wait_for(function() return mode_is('n') and not vim.snippet.active() end,
    'jk did not return from the snippet placeholder to Normal mode')
  assert(api.nvim_get_current_line() == 'n(one, two) join(path)', 'unexpected text: ' .. api.nvim_get_current_line())

  api.nvim_input('0v2l<C-g>')
  wait_for(function() return mode_is('s') end, 'ordinary selection did not enter Select mode')
  api.nvim_input('jk')
  wait_for(function() return mode_is('i') end, 'ordinary Select mode did not insert jk')
  assert(api.nvim_get_current_line() == 'jkne, two) join(path)')

  api.nvim_input('<Esc>o<Cmd>lua vim.snippet.expand([[call(${1:left}, ${2:right})$0]])<CR>')
  wait_for(function() return mode_is('s') and vim.snippet.active() end, 'snippet did not select left')
  api.nvim_input('value<Left><Right>')
  wait_for(function() return mode_is('i') and vim.snippet.active() and api.nvim_win_get_cursor(0)[2] == 10 end,
    'Right inside a placeholder did not move the cursor')
  api.nvim_input('<Right>')
  wait_for(function() return mode_is('i') and api.nvim_win_get_cursor(0)[2] == 11 end,
    'Right at the edge of a placeholder did not move one column')
  assert(api.nvim_get_current_line() == 'call(value, right)')

  api.nvim_input('<Esc>o{<CR>')
  wait_for(function() return mode_is('i') and api.nvim_buf_line_count(0) == 5 end, 'Enter did not expand paired braces')
  assert(api.nvim_win_get_cursor(0)[1] == 4 and vim.trim(api.nvim_get_current_line()) == '',
    'Enter did not leave the cursor inside the expanded pair')
  assert(api.nvim_buf_get_lines(0, 4, 5, false)[1] == '}', 'Enter did not move the closing brace onto its own line')
end

local test = coroutine.create(run)
local function step()
  local ok, err = coroutine.resume(test)
  if not ok then
    api.nvim_err_writeln(debug.traceback(test, err))
    vim.cmd.cquit()
  end
  if coroutine.status(test) == 'dead' then
    print('snippet placeholder display, Backspace, Tab and jk passed')
    vim.cmd('qa!')
  else
    vim.defer_fn(step, 20)
  end
end
vim.defer_fn(step, 20)
