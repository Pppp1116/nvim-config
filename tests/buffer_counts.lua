local api = vim.api
local buffers = {}
for i = 1, 4 do
  buffers[i] = api.nvim_create_buf(true, false)
  api.nvim_buf_set_name(buffers[i], vim.fn.tempname())
end
local function press(keys) api.nvim_feedkeys(vim.keycode(keys), 'xt', false) end
api.nvim_set_current_buf(buffers[1])
press('2]b')
assert(api.nvim_get_current_buf() == buffers[3], '2]b did not advance two buffers')
press('2[b')
assert(api.nvim_get_current_buf() == buffers[1], '2[b did not go back two buffers')
press(']b')
assert(api.nvim_get_current_buf() == buffers[2])
press('[b')
assert(api.nvim_get_current_buf() == buffers[1])
print('Native counted and uncounted buffer motions passed')
vim.cmd('qa!')
