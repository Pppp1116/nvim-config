local api = vim.api
local modes = { 'n', 'i', 'x', 's', 'c', 't' }
local keys = { '<C-=>', '<C-+>', '<C-S-=>', '<C-->', '<C-0>', '<F11>' }
if not vim.g.neovide then
  for _, mode in ipairs(modes) do
    for _, key in ipairs(keys) do
      assert(vim.fn.maparg(key, mode) == '', key .. ' mapped in terminal frontend')
    end
  end
  assert(vim.g.neovide_hide_mouse_when_typing == nil)
  print('Terminal frontend unchanged')
  vim.cmd('qa!')
  return
end
assert(vim.g.neovide_hide_mouse_when_typing == true)
local font = vim.o.guifont
local function press(k) api.nvim_feedkeys(vim.keycode(k), 'xt', false) end
local function scale(expected)
  assert(math.abs(vim.g.neovide_scale_factor - expected) < 0.0001,
    ('expected %.2f got %s'):format(expected, vim.inspect(vim.g.neovide_scale_factor)))
  assert(vim.o.guifont == font)
end
for _, mode in ipairs(modes) do
  for _, key in ipairs(keys) do
    assert(vim.fn.maparg(key, mode, false, true).desc:find('Neovide'), key .. ' missing in ' .. mode)
  end
end
assert(vim.keycode('<C-0>') ~= vim.keycode('<C-Space>'))
api.nvim_buf_set_lines(0, 0, -1, false, { 'one two', 'three' })
api.nvim_win_set_cursor(0, { 1, 2 })
vim.g.neovide_scale_factor = 1.0
press('<C-=>'); scale(1.1)
press('<C-+>'); scale(1.2)
press('<C-S-=>'); scale(1.3)
press('<C-->'); scale(1.2)
press('<C-0>'); scale(1.0)
for _ = 1, 30 do press('<C-->') end
scale(0.6)
for _ = 1, 30 do press('<C-=>') end
scale(2.0)
press('<C-0>'); scale(1.0)
assert(vim.deep_equal(api.nvim_win_get_cursor(0), { 1, 2 }))
assert(api.nvim_get_current_line() == 'one two')
vim.g.neovide_fullscreen = false
press('<F11>'); assert(vim.g.neovide_fullscreen == true)
press('<F11>'); assert(vim.g.neovide_fullscreen == false)

local function wait_for(check, reason)
  local deadline = vim.uv.now() + 2000
  while not check() do assert(vim.uv.now() < deadline, reason); coroutine.yield() end
end
local received = ''
local function run()
  -- Use real editor input in each active mode, not just maparg().
  for _, mode in ipairs({ { 'i','i' }, { 'v','v' }, { 'v<C-g>','s' } }) do
    api.nvim_input(mode[1])
    wait_for(function() return api.nvim_get_mode().mode == mode[2] end, 'could not enter ' .. mode[2])
    api.nvim_input('<C-=>')
    wait_for(function() return vim.g.neovide_scale_factor == 1.1 end, 'zoom failed in ' .. mode[2])
    assert(api.nvim_get_mode().mode == mode[2])
    api.nvim_input('<C-0>')
    wait_for(function() return vim.g.neovide_scale_factor == 1 end, 'reset failed in ' .. mode[2])
    api.nvim_input('<F11>')
    wait_for(function() return vim.g.neovide_fullscreen == true end, 'fullscreen failed in ' .. mode[2])
    assert(api.nvim_get_mode().mode == mode[2])
    api.nvim_input('<F11><Esc>')
    wait_for(function() return api.nvim_get_mode().mode == 'n' and not vim.g.neovide_fullscreen end, 'could not leave ' .. mode[2])
  end
  assert(vim.deep_equal(api.nvim_buf_get_lines(0, 0, -1, false), { 'one two', 'three' }))
  api.nvim_input(':echo 123')
  wait_for(function() return vim.fn.getcmdline() == 'echo 123' end, 'command line did not open')
  api.nvim_input('<C-=>')
  wait_for(function() return vim.g.neovide_scale_factor == 1.1 end, 'command line zoom failed')
  assert(vim.fn.getcmdline() == 'echo 123')
  api.nvim_input('<C-0><F11>')
  wait_for(function() return vim.g.neovide_scale_factor == 1 and vim.g.neovide_fullscreen end, 'command line reset/fullscreen failed')
  assert(vim.fn.getcmdline() == 'echo 123')
  api.nvim_input('<F11><Esc>')
  wait_for(function() return api.nvim_get_mode().mode == 'n' and not vim.g.neovide_fullscreen end, 'could not leave command line')
  vim.cmd.enew({ bang = true })
  api.nvim_open_term(0, { on_input = function(_, _, _, data) received = received .. data end })
  vim.cmd.startinsert()
  wait_for(function() return api.nvim_get_mode().mode == 't' end, 'could not enter terminal')
  api.nvim_input('<C-=>')
  wait_for(function() return vim.g.neovide_scale_factor == 1.1 end, 'terminal zoom failed')
  api.nvim_input('<C-0><F11>')
  wait_for(function() return vim.g.neovide_scale_factor == 1 and vim.g.neovide_fullscreen end, 'terminal reset/fullscreen failed')
  assert(api.nvim_get_mode().mode == 't' and received == '')
  print('Neovide zoom bounds, font preservation, fullscreen, and all-mode input passed')
end
local co = coroutine.create(run)
local function step()
  local ok, err = coroutine.resume(co)
  if not ok then api.nvim_err_writeln(debug.traceback(co, err)); vim.cmd('cquit') end
  if coroutine.status(co) == 'dead' then vim.cmd('qa!') else vim.defer_fn(step, 20) end
end
vim.defer_fn(step, 20)
