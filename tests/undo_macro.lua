local api = vim.api
local function press(keys) api.nvim_feedkeys(vim.keycode(keys), 'mx', false) end
local file = vim.fn.tempname() .. '.txt'
vim.fn.writefile({ 'original' }, file)
vim.cmd.edit(file)
press('A changed<Esc>')
assert(api.nvim_get_current_line() == 'original changed')
press('u')
assert(api.nvim_get_current_line() == 'original')
press('U')
assert(api.nvim_get_current_line() == 'original changed', 'U failed to redo')
press('u')
press('<C-r>')
assert(api.nvim_get_current_line() == 'original changed', 'native redo changed')
-- A literal Esc is needed for an executable register, rather than notation.
vim.fn.setreg('z', 'A played' .. vim.keycode('<Esc>'), 'v')
local macro = vim.fn.getreg('z')
press('q')
assert(vim.fn.reg_recording() == '' and api.nvim_get_mode().mode == 'n')
assert(vim.fn.getreg('z') == macro, 'q changed a recorded register')
press('Vq')
assert(vim.fn.reg_recording() == '' and api.nvim_get_current_line() == 'original changed'
  and vim.fn.maparg('q', 'x'):lower() == '<nop>', 'Visual q recorded a macro or changed text')
press('<Esc>')
press('@z')
assert(api.nvim_get_current_line() == 'original changed played', 'existing macro playback broke')
for _, mode in ipairs({ 'n', 'i', 'x' }) do
  local binding = vim.fn.maparg('<C-z>', mode, false, true)
  assert(binding.callback == require('save_quit').run and binding.desc == 'Save all and quit',
    'save-quit mapping missing: ' .. mode)
end
vim.fn.delete(file)
print('Macro recording disabled, existing replay and undo/redo passed')
vim.cmd('qa!')
