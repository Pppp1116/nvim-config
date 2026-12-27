local api = vim.api
local signature = require('blink.cmp.signature.window')

vim.o.lines = 26
vim.o.columns = 100
vim.wo.scrolloff = 0
local origin = api.nvim_get_current_win()
api.nvim_buf_set_lines(0, 0, -1, false, vim.fn['repeat']({ 'call(' }, 80))
local help = { signatures = { { label = 'call(value: number)' } }, activeSignature = 0 }

local function check(row, edge, expected)
  signature.close()
  api.nvim_win_set_cursor(origin, { row, 4 })
  vim.cmd('normal! ' .. edge)
  vim.cmd.redraw()
  signature.open_with_signature_help({}, help)
  assert(signature.win:is_open(), 'signature help did not open')
  vim.cmd.redraw()
  local win = signature.win:get_win()
  local cursor_row = vim.fn.screenpos(origin, row, 5).row
  local float_row = api.nvim_win_get_position(win)[1] + 1
  assert((float_row > cursor_row and 's' or 'n') == expected,
    ('expected %s, cursor row %d, signature row %d'):format(expected, cursor_row, float_row))
end

check(20, 'zz', 's')
check(40, 'zb', 'n')
signature.close()
print('Signature prefers below and falls back above at the bottom of the window')
vim.cmd('qa!')
