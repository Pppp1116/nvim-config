local api = vim.api
local function press(keys) api.nvim_feedkeys(vim.keycode(keys), 'mtx', false) end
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
-- Record through the real native q command and replay the recorded edit.
assert(vim.fn.maparg('q', 'n') == '' and vim.fn.maparg('q', 'x') == '',
  'native macro recording is overridden')
press('qa')
assert(vim.fn.reg_recording() == 'a', 'q did not start recording')
press('A recorded<Esc>q')
assert(vim.fn.reg_recording() == '' and vim.fn.getreg('a') ~= '', 'macro was not recorded')
assert(api.nvim_get_current_line() == 'original changed recorded')
press('@a')
assert(api.nvim_get_current_line() == 'original changed recorded recorded', 'recorded macro did not replay')
-- Both native :normal variants are usable over a range.
api.nvim_buf_set_lines(0, 0, -1, false, { 'one', 'two' })
vim.cmd('%normal! A!')
assert(vim.deep_equal(api.nvim_buf_get_lines(0, 0, -1, false), { 'one!', 'two!' }))
vim.cmd('%normal A?')
assert(vim.deep_equal(api.nvim_buf_get_lines(0, 0, -1, false), { 'one!?', 'two!?' }))
-- :normal (without !) honors the user's mappings, as before.
vim.cmd('1normal X')
assert(vim.deep_equal(api.nvim_buf_get_lines(0, 0, -1, false), { 'two!?' }),
  ':normal did not honor the custom X mapping')
for _, mode in ipairs({ 'n', 'i', 'x' }) do
  local binding = vim.fn.maparg('<C-z>', mode, false, true)
  assert(binding.callback == require('save_quit').run and binding.desc == 'Save all and quit',
    'save-quit mapping missing: ' .. mode)
end
vim.fn.delete(file)
print('Native macro recording/replay, :normal ranges, and undo/redo passed')
vim.cmd('qa!')
