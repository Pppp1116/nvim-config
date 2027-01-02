local api = vim.api
local function press(keys) api.nvim_feedkeys(vim.keycode(keys), 'mx', false) end
local function reset(lines, col)
  api.nvim_buf_set_lines(0, 0, -1, false, lines)
  api.nvim_win_set_cursor(0, { 1, col or 0 })
  vim.fn.setreg('"', 'copied', 'v')
end
local function eq(expected)
  assert(table.concat(api.nvim_buf_get_lines(0, 0, -1, false), '\n') == expected,
    ('expected %q, got %q'):format(expected, table.concat(api.nvim_buf_get_lines(0, 0, -1, false), '\n')))
end
local function preserved()
  assert(vim.fn.getreg('"') == 'copied', 'editing clobbered the copied text')
end
reset({ 'alpha beta gamma' })
press('dw.')
eq('gamma')
preserved()
reset({ 'alpha beta gamma' })
press('2dw')
eq('gamma')
preserved()
reset({ 'alpha beta' }, 6)
press('D')
eq('alpha ')
preserved()
reset({ 'alpha beta' })
press('cwnew<Esc>')
eq('new beta')
preserved()
reset({ 'alpha beta' }, 6)
press('Cnew<Esc>')
eq('alpha new')
preserved()
reset({ 'abc' })
press('x')
eq('bc')
preserved()
reset({ 'alpha beta' })
press('ved')
eq(' beta')
preserved()
reset({ 'alpha beta' })
press('vecnew<Esc>')
eq('new beta')
preserved()
reset({ 'alpha beta' })
press('"adw')
eq('beta')
assert(vim.fn.getreg('a') == 'alpha ', 'explicit register was not honored')
reset({ 'alpha', 'beta', 'gamma' })
press('2X')
eq('gamma')
assert(vim.fn.getreg('"') == 'alpha\nbeta\n' and vim.fn.getregtype('"') == 'V', 'X did not cut lines')
reset({ 'alpha beta' })
press('veX')
eq(' beta')
assert(vim.fn.getreg('"') == 'alpha', 'visual X did not cut selection')
reset({ 'abc def' })
press('vllp')
eq('copied def')
preserved()
reset({ 'alpha beta' })
press('"aX')
assert(vim.fn.getreg('a') == 'alpha beta\n', 'X lost explicit register')
reset({ 'alpha', 'beta' })
press('Vj>')
assert(api.nvim_get_mode().mode == 'V', 'indent lost the Visual selection')
eq('    alpha\n    beta')
press('<')
assert(api.nvim_get_mode().mode == 'V', 'outdent lost the Visual selection')
eq('alpha\nbeta')
press('<Esc>')
-- Both clipboard paste aliases preserve internal copies in Visual mode,
-- and an empty clipboard must not delete the selection.
local clipboard, regtype = { 'external' }, 'v'
local function copy_clip(lines, kind) clipboard, regtype = lines, kind end
local function read_clip() return { clipboard, regtype } end
vim.g.clipboard = { name = 'test', cache_enabled = 0,
  copy = { ['+'] = copy_clip, ['*'] = copy_clip },
  paste = { ['+'] = read_clip, ['*'] = read_clip } }
local paste_keys = { ' p', ' P' }
if vim.g.neovide then
  for _, mode in ipairs({ 'n', 'x' }) do
    assert(vim.fn.maparg(' p', mode) == '' and vim.fn.maparg(' P', mode) == '', 'duplicate GUI clipboard aliases remain')
  end
  paste_keys = { '<C-S-v>' }
end
for _, key in ipairs(paste_keys) do
  clipboard, regtype = { 'external' }, 'v'
  reset({ 'abc def' })
  press('vll' .. key)
  eq('external def')
  preserved()
  assert(vim.fn.getreg('+') == 'external')
  clipboard, regtype = { '' }, 'v'
  reset({ 'abc def' })
  press('vll' .. key)
  eq('abc def')
  assert(api.nvim_get_mode().mode == 'v')
  preserved()
  press('<Esc>')
end
clipboard, regtype = { 'xyz' }, 'v'
reset({ 'abc' })
press(vim.g.neovide and '<C-S-v>' or ' p')
eq('axyzbc')
preserved()
reset({ 'abc' })
if vim.g.neovide then
  press('"+P') -- Native register paste-before remains available.
else
  press(' P')
end
eq('xyzabc')
preserved()

-- Test actual filetype comment behavior, not only formatoptions flags.
vim.lsp.enable({ 'lua_ls', 'clangd', 'basedpyright', 'bashls' }, false)
for _, case in ipairs({ { 'lua', '-- ' }, { 'c', '// ' }, { 'python', '# ' }, { 'sh', '# ' } }) do
  vim.cmd.enew({ bang = true })
  vim.bo.filetype = case[1]
  assert(vim.bo.formatoptions:find('r', 1, true) and not vim.bo.formatoptions:find('o', 1, true), case[1])
  reset({ case[2] .. 'comment' })
  press('A<CR>next<Esc>')
  eq(case[2] .. 'comment\n' .. case[2] .. 'next')
  reset({ case[2] .. 'comment' })
  press('onext<Esc>')
  eq(case[2] .. 'comment\nnext')
  reset({ case[2] .. 'comment' })
  press('Onext<Esc>')
  eq('next\n' .. case[2] .. 'comment')
end
print('Editing registers, cut, Visual paste, dot-repeat and comment continuation passed')
vim.cmd('qa!')
