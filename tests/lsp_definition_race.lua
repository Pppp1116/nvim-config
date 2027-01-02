local api = vim.api
local navigation = require('navigation_history')
local root = vim.fn.tempname()
vim.fn.mkdir(root, 'p')
local src, dst = root .. '/src.txt', root .. '/dst.txt'
vim.fn.writefile({ 'source', 'second' }, src)
vim.fn.writefile({ 'destination', 'another' }, dst)
vim.cmd.edit(src)
local source_buf = api.nvim_get_current_buf()
local target = vim.fn.bufadd(dst)
assert(not vim.bo[target].buflisted)
local requests = {}
local function request(opts) requests[#requests + 1] = opts.on_list end
local function result(row, col)
  return { items = { { bufnr = target, lnum = row, col = col } } }
end
local function fire(index, row, col) requests[index](result(row, col)) end

-- A definition reply for unchanged coordinates can still be stale if the
-- source buffer was edited while the language server was computing it.
navigation.definition(request)
api.nvim_buf_set_lines(source_buf, 0, 1, false, { 'edited!' })
fire(1, 1, 1)
assert(api.nvim_get_current_buf() == source_buf and vim.bo.modified)
assert(not api.nvim_buf_is_loaded(target))

-- Of two requests issued at the same location, only the newest may jump.
navigation.definition(request)
navigation.definition(request)
fire(2, 1, 1)
assert(api.nvim_get_current_buf() == source_buf)
local duplicate = result(2, 2)
duplicate.items[2] = vim.deepcopy(duplicate.items[1])
requests[3](duplicate)
assert(api.nvim_get_current_buf() == target and vim.bo[target].buflisted)
assert(vim.deep_equal(api.nvim_win_get_cursor(0), { 2, 1 }))
api.nvim_feedkeys(vim.keycode('<C-o>'), 'xt', false)
assert(api.nvim_get_current_buf() == source_buf and vim.bo.modified)
assert(api.nvim_buf_get_lines(0, 0, 1, false)[1] == 'edited!')
api.nvim_feedkeys(vim.fn.maparg('<C-i>', 'n', false, true).lhsraw, 'xt', false)
assert(api.nvim_get_current_buf() == target and vim.bo[target].buflisted)
assert(vim.deep_equal(api.nvim_win_get_cursor(0), { 2, 1 }))
-- Leaving and returning to the same location also invalidates a request.
api.nvim_feedkeys(vim.keycode('<C-o>'), 'xt', false)
navigation.definition(request)
local origin = api.nvim_win_get_cursor(0)
vim.cmd.buffer(tostring(target))
vim.cmd.buffer(tostring(source_buf))
api.nvim_win_set_cursor(0, origin)
fire(4, 2, 2)
assert(api.nvim_get_current_buf() == source_buf, 'response survived leaving its source window')
vim.fn.delete(root, 'rf')
print('Stale definition responses ignored and unsaved source preserved')
vim.cmd('qa!')
