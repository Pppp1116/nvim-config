local api = vim.api
local severity = vim.diagnostic.severity
local ns = api.nvim_create_namespace('test_inline_warning_toggle')
local buf = api.nvim_get_current_buf()
api.nvim_buf_set_lines(buf, 0, -1, false, { 'warning', 'error', 'hint' })
vim.diagnostic.set(ns, buf, {
  { lnum = 0, col = 0, end_col = 2, severity = severity.WARN, message = 'warning' },
  { lnum = 1, col = 0, end_col = 2, severity = severity.ERROR, message = 'error' },
  { lnum = 2, col = 0, end_col = 2, severity = severity.HINT, message = 'hint' },
})

local function assert_inline_options()
  local config = vim.diagnostic.config()
  assert(not config.update_in_insert, 'diagnostics should stay stable while typing')
  assert(config.virtual_text.prefix == '│' and config.virtual_text.spacing == 2,
    'clean inline marker and spacing must be preserved')
  assert(not config.virtual_text.current_line and not config.virtual_lines,
    'diagnostic messages should remain visible on every line')
end

assert_inline_options()

local function count(row)
  local n = 0
  for _, mark in ipairs(api.nvim_buf_get_extmarks(buf, -1, { row, 0 }, { row, -1 }, { details = true })) do
    local details = mark[4]
    if details.virt_text or details.sign_text or details.hl_group then n = n + 1 end
  end
  return n
end

local function press(key)
  api.nvim_feedkeys(vim.keycode('<Space>' .. key), 'xt', false)
end

local warnings, errors, hints = count(0), count(1), count(2)
assert(warnings == 3 and errors == 2 and hints == 3, 'expected error text/sign only; other diagnostics also underline')
for _, mark in ipairs(api.nvim_buf_get_extmarks(buf, -1, { 1, 0 }, { 1, -1 }, { details = true })) do
  assert(mark[4].hl_group ~= 'DiagnosticUnderlineError', 'error underline still rendered')
end
press('xw')
assert(count(0) == 0 and count(1) == errors and count(2) == hints, 'expected only warnings hidden')
assert(#vim.diagnostic.get(buf, { severity = severity.WARN }) == 1, 'warning disappeared from diagnostic data')
press('xt')
assert(count(0) + count(1) + count(2) == 0, 'all-diagnostics toggle failed')
press('xt')
assert(count(0) == 0 and count(1) == errors and count(2) == hints, 'warning filter lost after re-enabling diagnostics')
press('xw')
assert(count(0) == warnings and count(1) == errors and count(2) == hints, 'warning display was not restored')
assert_inline_options()
print('inline warning toggle passed')
