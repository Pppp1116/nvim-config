-- Exercise real popup input, including a hidden command and restoring full menus.
local api = vim.api
local view = require('which-key.view')
local state = require('which-key.state')
local menus = require('which_key_menu')
local function wait_for(check, reason)
  local deadline = vim.uv.now() + 3000
  while not check() do assert(vim.uv.now() < deadline, reason); coroutine.yield() end
end
local function popup(keys, prefix)
  api.nvim_input(keys)
  wait_for(function() return view.valid() and state.state and state.state.node.keys == prefix end,
    'missing menu: ' .. keys)
  return table.concat(api.nvim_buf_get_lines(view.view.buf, 0, -1, false), '\n')
end
local function check(text, present, absent)
  for _, name in ipairs(present) do assert(text:find(name, 1, true), 'missing: ' .. name) end
  for _, name in ipairs(absent) do assert(not text:find(name, 1, true), 'unexpected: ' .. name) end
end
local function finish(keys)
  api.nvim_input(keys)
  wait_for(function() return not view.valid() and api.nvim_get_mode().mode == 'n' end, 'command did not finish: ' .. keys)
end
local function run()
  vim.o.columns = 110; vim.o.lines = 36
  api.nvim_buf_set_lines(0, 0, -1, false, {'function first() end', 'function second() end'})
  vim.lsp.enable('lua_ls', false)
  vim.bo.filetype = 'lua'
  require('which-key.buf').get({ mode = 'n', update = true })
  coroutine.yield()
  local text = popup('<C-w>', '<C-W>')
  check(text, {'Close others', 'Taller', 'Max height'}, {'Show diagnostics', 'Focus', 'Go to the left', 'Split window', 'Equally high and wide'})
  -- Hidden split is native and must still work when the popup is already visible.
  finish('s')
  wait_for(function()
    local splits = vim.tbl_filter(function(w) return api.nvim_win_get_config(w).relative == '' end, api.nvim_tabpage_list_wins(0))
    return #splits == 2
  end, 'hidden native split stopped working')
  vim.cmd.only()
  text = popup('<Space>x', '<Space>x')
  check(text, {'Diagnostic', 'List diagnostics'}, {}); finish('<Esc>')
  text = popup('g', 'g')
  check(text, {'LSP', 'First line'}, {'document_symbol()', 'Cycle backwards through results'}); finish('<Esc>')
  text = popup('gr', 'gr')
  check(text, {'References', 'Implementation'}, {'rename()', 'code_action()'}); finish('<Esc>')
  text = popup(']', ']')
  check(text, {'Next function start', 'Next diagnostic'}, {'Next method start', 'Next misspelled word', 'lnfile'}); finish('<Esc>')
  text = popup('z', 'z')
  check(text, {'Toggle fold', 'Open all folds', 'Center this line'}, {'Delete all folds in file', 'Half screen'}); finish('<Esc>')
  text = popup('s', 's')
  check(text, {'Add', 'Delete', 'Replace', 'Find left', 'Highlight'}, {'Find left surrounding'}); finish('<Esc>')
  text = popup('v', '')
  check(text, {'Next WORD', 'WORD end', 'Surround', 'Add occurrence', 'Home'}, {'Save all and quit', 'Run program'}); finish('<Esc>')
  assert(not menus.filter({ mode = 'x', lhs = '^' }))
  assert(menus.filter({ mode = 'x', lhs = 'gra' }), 'selection code action is not redundant')
  assert(not menus.filter({ mode = 'n', lhs = 'gra' }))
  assert(menus.filter({ mode = 'o', lhs = '<Home>' }))
  text = popup('vi', 'i')
  check(text, {'Argument', 'Assignment RHS', 'Inside ()', 'WORD (user.name)'}, {'Quote pair', 'Prompt for delimiters'}); finish('<Esc>')
  -- Explicit full-menu toggle preserves real bindings and restores cached data.
  vim.cmd.WhichKeyFull(); coroutine.yield()
  assert(menus.filter({ mode = 'n', lhs = '<C-w>h' }))
  text = popup('<C-w>', '<C-W>')
  check(text, {'Go to the left window', 'Split window', 'Show diagnostics under the cursor'}, {}); finish('<Esc>')
  text = popup('vi', 'i')
  check(text, {'Quote pair', 'Prompt for delimiters'}, {}); finish('<Esc>')
  vim.cmd.WhichKeyFull(); coroutine.yield()
  assert(not menus.filter({ mode = 'n', lhs = '<C-w>h' }))
  text = popup('<C-w>', '<C-W>'); check(text, {'Close others'}, {'Go to the left window'}); finish('<Esc>')
  print('All WhichKey menu families, full-menu toggle, and hidden native split passed')
end
local co = coroutine.create(run)
local function step()
  local ok, err = coroutine.resume(co)
  if not ok then api.nvim_err_writeln(debug.traceback(co, err)); vim.cmd('cquit!')
  elseif coroutine.status(co) == 'dead' then vim.cmd('qa!')
  else vim.defer_fn(step, 20) end
end
vim.defer_fn(step, 100)
