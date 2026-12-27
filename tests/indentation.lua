local api = vim.api
local cmp = require('blink.cmp')

local function eq(expected, actual)
  assert(expected == actual, ('%s: expected %q, got %q'):format(vim.bo.filetype, expected, actual))
end

local function set(lines, row, col)
  api.nvim_buf_set_lines(0, 0, -1, false, lines)
  api.nvim_win_set_cursor(0, { row, col or 0 })
end

local function press(keys)
  api.nvim_feedkeys(vim.keycode(keys), 'xt', false)
end

local function wait_for(check, message)
  local deadline = vim.uv.now() + 2000
  while not check() do
    assert(vim.uv.now() < deadline, message)
    coroutine.yield()
  end
end

local function run()
  vim.g.rustaceanvim = { server = { auto_attach = false } }
  vim.lsp.enable({ 'clangd', 'lua_ls', 'basedpyright', 'ruff', 'asm_lsp' }, false)
  local examples = {
    { 'rust', 'fn main() {', 'let x = 1;', '}' },
    { 'c', 'int main(void) {', 'return 0;', '}' },
    { 'cpp', 'int main() {', 'return 0;', '}' },
    { 'lua', 'local function demo()', 'return 0', 'end' },
    { 'python', 'def demo():', 'return 0', '' },
    { 'asm', '    nop', 'nop', '' },
    { 'nasm', '    nop', 'nop', '' },
    { 'llvm', '    %entry = add i32 1, 2', 'ret i32 0', '}' },
  }
  for _, example in ipairs(examples) do
    local filetype, previous, body, following = unpack(example)
    vim.cmd.enew({ bang = true })
    vim.bo.filetype = filetype
    set({ previous, following }, 1)
    press('A<CR>' .. body .. '<Esc>')
    eq('    ' .. body, api.nvim_get_current_line())
    for _, whitespace in ipairs({ '', ' ', '\t    ' }) do
      set({ previous, whitespace, following }, 2)
      press('i<Tab>' .. body .. '<Esc>')
      eq('    ' .. body, api.nvim_get_current_line())
    end
  end

  vim.cmd.enew({ bang = true })
  vim.bo.filetype = 'c'
  vim.bo.indentexpr = ''
  vim.bo.cinkeys = 'o,O'
  set({ 'int main(void) {', '', '}' }, 2)
  press('i<Tab><C-t>return 0;<Esc>')
  eq('        return 0;', api.nvim_get_current_line())
  eq('int main(void) {', vim.fn.getline(1))
  eq('o,O', vim.bo.cinkeys)

  vim.cmd.enew({ bang = true })
  vim.bo.filetype = 'text'
  set({ '\t  value' }, 1, 1)
  press('i<Tab>X<Esc>')
  eq('\t  Xvalue', api.nvim_get_current_line())
  set({ '    value' }, 1, 4)
  press('i<Tab>X<Esc>')
  eq('        Xvalue', api.nvim_get_current_line())
  set({ 'wordtail' }, 1, 4)
  press('i<Tab><Esc>')
  eq('word    tail', api.nvim_get_current_line())

  for _, key in ipairs({ '<Tab>', '<CR>' }) do
    set({ 'alphabet', 'alph' }, 2)
    api.nvim_input('A')
    wait_for(function() return vim.fn.mode() == 'i' end, 'did not enter Insert mode')
    assert(cmp.show({ providers = { 'buffer' } }))
    wait_for(cmp.is_visible, 'completion did not open')
    wait_for(function() return cmp.get_selected_item_idx() == 1 end, 'first completion was not preselected')
    eq('alph', api.nvim_get_current_line())
    api.nvim_input(key)
    if key == '<CR>' then
      wait_for(function() return api.nvim_buf_line_count(0) == 3 end, 'Enter did not insert a newline')
      eq('alph', api.nvim_buf_get_lines(0, 1, 2, false)[1])
    else
      wait_for(function() return api.nvim_get_current_line() == 'alphabet' end, 'Tab did not accept completion')
    end
    api.nvim_input('<Esc>')
    wait_for(function() return vim.fn.mode() == 'n' end, 'did not return to Normal mode')
  end

  -- Arrows select a different item without previewing it, and Tab accepts that item.
  set({ 'alphabet', 'alphanumeric', '' }, 3)
  api.nvim_input('ialph')
  wait_for(function() return vim.fn.mode() == 'i' and api.nvim_get_current_line() == 'alph' end,
    'did not type the completion prefix')
  wait_for(function() return cmp.is_visible() and #cmp.get_items() >= 2 and cmp.get_selected_item_idx() == 1 end,
    'first of multiple completions was not preselected')
  eq('alph', api.nvim_get_current_line())
  api.nvim_input('<Down>')
  wait_for(function() return cmp.get_selected_item_idx() == 2 end, 'Down did not select the second item')
  eq('alph', api.nvim_get_current_line())
  local second = cmp.get_selected_item().label
  api.nvim_input('<Tab>')
  wait_for(function() return api.nvim_get_current_line() == second end, 'Tab did not accept the second item')
  api.nvim_input('<Esc>')
  wait_for(function() return vim.fn.mode() == 'n' end, 'did not return to Normal mode')

  -- The command-line menu should also highlight what Tab accepts, without
  -- changing the command until it is explicitly accepted.
  vim.api.nvim_create_user_command('PreselectAlpha', function() end, {})
  vim.api.nvim_create_user_command('PreselectBeta', function() end, {})
  api.nvim_input(':Preselect')
  wait_for(function() return cmp.is_visible() and #cmp.get_items() >= 2 and cmp.get_selected_item_idx() == 1 end,
    'command-line completion was not preselected')
  eq('Preselect', vim.fn.getcmdline())
  local command = cmp.get_selected_item().label
  api.nvim_input('<Tab>')
  wait_for(function() return vim.fn.getcmdline() == command end, 'command-line Tab did not accept the selected item')
  api.nvim_input('<Esc>')
  wait_for(function() return vim.fn.mode() == 'n' end, 'did not leave the command line')

  -- Alt+Up/Down must bypass completion selection without modifying text.
  for _, motion in ipairs({ { '<A-Up>', 1 }, { '<A-Down>', 3 } }) do
    set({ 'alphabet', 'alph', 'below' }, 2)
    api.nvim_input('A')
    wait_for(function() return vim.fn.mode() == 'i' end, 'did not enter Insert mode')
    assert(cmp.show({ providers = { 'buffer' } }))
    wait_for(cmp.is_visible, 'completion did not open')
    wait_for(function() return cmp.get_selected_item_idx() == 1 end, 'first completion was not preselected')
    api.nvim_input(motion[1])
    wait_for(function() return api.nvim_win_get_cursor(0)[1] == motion[2] and not cmp.is_visible() end,
      motion[1] .. ' did not close completion and move the cursor')
    eq('alph', api.nvim_buf_get_lines(0, 1, 2, false)[1])
    api.nvim_input('<Esc>')
    wait_for(function() return vim.fn.mode() == 'n' end, 'did not return to Normal mode')
  end

  set({ 'first', 'middle', 'last' }, 2)
  api.nvim_input('i')
  wait_for(function() return vim.fn.mode() == 'i' end, 'did not enter Insert mode')
  api.nvim_input('<A-Up>')
  wait_for(function() return api.nvim_win_get_cursor(0)[1] == 1 end, 'Alt+Up did not move without a menu')
  api.nvim_input('<A-Down>')
  wait_for(function() return api.nvim_win_get_cursor(0)[1] == 2 end, 'Alt+Down did not move without a menu')
  api.nvim_input('<Esc>')
  wait_for(function() return vim.fn.mode() == 'n' end, 'did not return to Normal mode')

  -- Keep snippet traversal ahead of automatic completion in active tabstops.
  for _, prefix in ipairs({ '', 'alph' }) do
    set({ 'alphabet', '' }, 2)
    api.nvim_input('i<Cmd>lua vim.snippet.expand("${1:placeholder}\\n${2:next}$0")<CR>')
    wait_for(function() return vim.fn.mode() == 's' end, 'snippet did not select its first placeholder')
    api.nvim_input('<BS>')
    wait_for(function() return vim.fn.mode() == 'i' and api.nvim_get_current_line() == '' end,
      'did not clear the first placeholder')
    if prefix ~= '' then
      api.nvim_input(prefix)
      wait_for(function() return api.nvim_get_current_line() == prefix end, 'did not type prefix in the placeholder')
      if not cmp.is_visible() then cmp.show({ providers = { 'buffer' } }) end
      wait_for(cmp.is_visible, 'completion did not open inside snippet')
      assert(cmp.get_selected_item_idx() == nil, 'completion was preselected inside active snippet')
      eq(prefix, api.nvim_get_current_line())
    end
    api.nvim_input('<Tab>')
    wait_for(function() return vim.fn.mode() == 's' and api.nvim_get_current_line() == 'next' end,
      'Tab did not advance to the next snippet placeholder')
    api.nvim_input('<Esc>')
    wait_for(function() return vim.fn.mode() == 'n' end, 'did not leave the snippet')
  end
end

local test = coroutine.create(run)
local function step()
  local ok, err = coroutine.resume(test)
  if not ok then
    api.nvim_err_writeln(debug.traceback(test, err))
    vim.cmd.cquit()
  end
  if coroutine.status(test) == 'dead' then
    print('context-aware indentation and completion priority passed')
    vim.cmd('qa!')
  else
    vim.defer_fn(step, 20)
  end
end
vim.defer_fn(step, 20)
