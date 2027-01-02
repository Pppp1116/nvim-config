-- A deterministic navigation-history model with stale and duplicate LSP replies.
local api = vim.api
local navigation = require('navigation_history')
local root = vim.fn.tempname()
local files, back, forward = {}, {}, {}
local function equal(a, b) return a.file == b.file and a.row == b.row and a.col == b.col end
local function push(stack, value)
  if stack[#stack] and equal(stack[#stack], value) then return end
  stack[#stack + 1] = value
  if #stack > 100 then table.remove(stack, 1) end
end
local function current()
  local pos = api.nvim_win_get_cursor(0)
  return { file = api.nvim_buf_get_name(0), row = pos[1], col = pos[2] }
end
local function verify(expected, trial)
  assert(equal(current(), expected), ('navigation step %d: expected %s, got %s'):format(trial, vim.inspect(expected), vim.inspect(current())))
end
local function response(target, duplicate)
  local item = { filename = target.file, lnum = target.row, col = target.col + 1 }
  local items = duplicate and { item, vim.deepcopy(item) } or { item }
  return { title = 'Definition', items = items }
end
local function request()
  local reply
  navigation.definition(function(opts) reply = opts.on_list end)
  return reply
end
local function traverse(from, to, keys, count, origin)
  api.nvim_feedkeys(tostring(count) .. (keys == '<C-i>' and vim.fn.maparg('<C-i>', 'n', false, true).lhsraw or vim.keycode(keys)), 'mx', false)
  for _ = 1, count do
    local target
    repeat target = table.remove(from) until not target or not equal(target, origin)
    if not target then break end
    push(to, origin)
    origin = target
  end
  return origin
end
local function run()
  math.randomseed(20261227)
  vim.fn.mkdir(root, 'p')
  for index, suffix in ipairs({ 'a', 'space b', 'é😀', '$HOME', '%percent' }) do
    local path = root .. '/' .. suffix .. '.txt'
    files[index] = path
    vim.fn.writefile({ 'abcdefghij', 'klmnopqrst', 'uvwxyz0123', '456789abcd' }, path)
  end
  vim.cmd.edit(vim.fn.fnameescape(files[1]))
  for trial = 1, 1200 do
    local origin = current()
    local choice = math.random(1, 10)
    if choice <= 6 then
      local target = { file = files[math.random(#files)], row = math.random(4), col = math.random(0, 9) }
      local stale = request()
      local latest = request()
      -- Deliberately deliver the old response after the newer request.
      stale(response({ file = files[math.random(#files)], row = 1, col = 0 }, false))
      verify(origin, trial)
      latest(response(target, trial % 3 == 0))
      if not equal(origin, target) then push(back, origin); forward = {} end
      verify(target, trial)
    elseif choice <= 8 then
      verify(traverse(back, forward, '<C-o>', math.random(1, 4), origin), trial)
    elseif choice == 9 then
      verify(traverse(forward, back, '<C-i>', math.random(1, 4), origin), trial)
    else
      local stale = request()
      local row = origin.row % 4 + 1
      api.nvim_win_set_cursor(0, { row, origin.col })
      stale(response({ file = files[math.random(#files)], row = 1, col = 0 }, false))
      verify({ file = origin.file, row = row, col = origin.col }, trial)
    end
  end
  for _, file in ipairs(files) do
    assert(vim.deep_equal(vim.fn.readfile(file), { 'abcdefghij', 'klmnopqrst', 'uvwxyz0123', '456789abcd' }))
  end
end
local ok, err = xpcall(run, debug.traceback)
vim.fn.delete(root, 'rf')
if not ok then api.nvim_err_writeln(err); vim.cmd.cquit() end
print('1200 randomized navigation and stale-response actions passed')
vim.cmd('qa!')
