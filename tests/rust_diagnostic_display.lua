local api, diagnostic = vim.api, vim.diagnostic
local rust = require('rust_diagnostics')
local buf = api.nvim_get_current_buf()
api.nvim_buf_set_name(buf, vim.fn.tempname() .. '.rs')
vim.bo[buf].filetype = 'rust'
local uri = vim.uri_from_bufnr(buf)
local client = { id = 99999, name = 'rust-analyzer', server_capabilities = { diagnosticProvider = { identifier = 'rust-analyzer' } } }
rust.attach(client)
local push = vim.lsp.diagnostic.get_namespace(client.id, false)
local pull = vim.lsp.diagnostic.get_namespace(client.id, true, 'rust-analyzer')
local ns = api.nvim_get_namespaces()
local display = ns['user.rust_diagnostics']
local openings = ns['user.rust_diagnostic_openers']

local function range(line, col, endcol)
  return { start = { line = line, character = col }, ['end'] = { line = line, character = endcol } }
end
local function make(source, line, col, endcol, message, code, severity, report, related)
  return {
    source = source, lnum = line, col = col, end_lnum = line, end_col = endcol,
    message = message, code = code, severity = severity or 1,
    user_data = { lsp = { range = range(line, col, endcol),
      data = report and { rendered = report } or nil, relatedInformation = related } },
  }
end
local function related(line, col, endcol, message)
  return { { location = { uri = uri, range = range(line, col, endcol) }, message = message } }
end
local function marks(kind)
  local id = diagnostic.get_namespace(display).user_data[kind]
  return id and api.nvim_buf_get_extmarks(buf, id, 0, -1, { details = true }) or {}
end
local function texts()
  local lines = {}
  for _, mark in ipairs(marks('virt_text_ns')) do
    for _, chunk in ipairs(mark[4].virt_text or {}) do lines[#lines + 1] = chunk[1] end
  end
  return table.concat(lines, ' ')
end
local function focus(row)
  api.nvim_win_set_cursor(0, { row + 1, 0 })
  api.nvim_exec_autocmds('CursorHold', { buffer = buf })
end
local function wait_text(expected, row)
  focus(row)
  assert(vim.wait(1000, function() return texts():find(expected, 1, true) ~= nil end), texts())
end
local function opener(row, col)
  local items = api.nvim_buf_get_extmarks(buf, openings, 0, -1, { details = true })
  assert(#items == 1 and items[1][2] == row and items[1][3] == col
    and items[1][4].end_col == col + 1, vim.inspect(items))
end
local function press(key) api.nvim_feedkeys(vim.keycode('<Space>' .. key), 'xt', false) end

-- Real rustc-shaped reports for a missing ')' and an encountered '}'.
api.nvim_buf_set_lines(buf, 0, -1, false, { 'fn main() {', '    f(1;', '}' })
local mismatch = 'mismatched closing delimiter: `}`'
diagnostic.set(push, buf, {
  make('rustc', 1, 5, 6, mismatch .. '\nunclosed delimiter', nil, 1, 'same compiler report'),
  make('rustc', 2, 0, 1, mismatch .. '\nmismatched closing delimiter', nil, 1, 'same compiler report'),
  make('rustc', 0, 10, 11, 'closing delimiter possibly meant for this', nil, 4, nil,
    related(2, 0, 1, 'original diagnostic')),
})
diagnostic.set(pull, buf, { make('rust-analyzer', 1, 7, 7, 'Syntax Error: expected R_PAREN', 'syntax-error') })
wait_text("Unclosed '(' (expected ')')", 1)
assert(#marks('sign_ns') == 1 and rust.counts().error == 1, 'duplicate count/sign')
opener(1, 5)
assert(#diagnostic.get(buf) == 4, 'presentation changed server diagnostics')
assert(not texts():find('mismatched closing delimiter', 1, true), texts())
for _, d in ipairs(diagnostic.get(buf)) do
  assert(not d.opener, 'modified diagnostic store')
end

-- Toggle all diagnostics, then restore without losing original reports.
press('xt')
assert(vim.wait(1000, function() return #marks('sign_ns') == 0 and
  #api.nvim_buf_get_extmarks(buf, openings, 0, -1, {}) == 0 end), 'stale diagnostics')
press('xt')
wait_text("Unclosed '('", 1)
opener(1, 5)

-- A bracket is identified from the actual compiler range, never from the
-- later delimiter it encountered. Unrelated parser errors stay available.
api.nvim_buf_set_lines(buf, 0, -1, false, { 'fn main() {', '    a[1;', '}' })
diagnostic.set(push, buf, {
  make('rustc', 1, 5, 6, mismatch .. '\nunclosed delimiter', nil, 1, 'bracket report'),
  make('rustc', 2, 0, 1, mismatch .. '\nmismatched closing delimiter', nil, 1, 'bracket report'),
})
diagnostic.set(pull, buf, { make('rust-analyzer', 1, 7, 7, 'Syntax Error: expected R_BRACK', 'syntax-error') })
wait_text("Unclosed '[' (expected ']')", 1)
opener(1, 5)

-- EOF brace with a related opener. Real Rust diagnostics use a hint span.
api.nvim_buf_set_lines(buf, 0, -1, false, { 'fn main() {', '    f();', '' })
diagnostic.set(push, buf, {
  make('rustc', 2, 0, 0, 'this file contains an unclosed delimiter', nil, 1, 'EOF report',
    related(0, 10, 11, 'unclosed delimiter')),
  make('rustc', 0, 10, 11, 'unclosed delimiter', nil, 4, nil, related(2, 0, 0, 'original diagnostic')),
})
diagnostic.set(pull, buf, { make('rust-analyzer', 1, 8, 8, 'Syntax Error: expected R_CURLY', 'syntax-error') })
wait_text("Unclosed '{' (expected '}')", 0)
assert(rust.counts().error == 1)
opener(0, 10)

-- Same error code alone is not a deduplication key. Different locations and
-- different expected types must survive. Inline displays one message + count.
api.nvim_buf_set_lines(buf, 0, -1, false, { string.rep('x', 30), string.rep('y', 30) })
diagnostic.set(push, buf, {
  make('rustc', 0, 0, 10, 'mismatched types\nexpected `u32`, found `usize`', 'E0308'),
  make('rustc', 0, 15, 20, 'mismatched types\nexpected `bool`, found `usize`', 'E0308'),
  make('rustc', 1, 0, 10, 'unused variable: `x`', 'unused_variables', 2),
  make('rustc', 0, 0, 1, 'expected due to this', 'E0308', 4, nil, related(0, 0, 10, 'original diagnostic')),
})
diagnostic.set(pull, 0, { make('rust-analyzer', 0, 3, 5, 'expected u32, found usize', 'E0308') })
wait_text('(+1 more)', 0)
assert(not texts():find('unused variable', 1, true), 'off-line warning text leaked')
wait_text('unused variable', 1)
assert(not texts():find('(+1 more)', 1, true) and #marks('sign_ns') == 2, 'signs/text changed incorrectly on cursor move')
wait_text('(+1 more)', 0)
assert(rust.counts().error == 2 and rust.counts().warn == 1, vim.inspect(rust.counts()))
assert(#marks('sign_ns') == 2 and #diagnostic.get(buf) == 5)
assert(#api.nvim_buf_get_extmarks(buf, openings, 0, -1, {}) == 0)
press('xw')
assert(vim.wait(1000, function() return #marks('sign_ns') == 1 end), 'warning sign remains')
assert(rust.counts().warn == 1, 'warning disappeared from status count')
press('xw')
assert(vim.wait(1000, function() return #marks('sign_ns') == 2 end), 'warning sign missing')

-- Non-Rust namespaces retain native signs and virtual text.
local other = api.nvim_create_namespace('unrelated-diagnostics')
diagnostic.set(other, 0, { make('other', 1, 0, 1, 'other diagnostic', 'unrelated') })
assert(diagnostic.get_namespace(other).user_data.sign_ns, 'native handler not used')
assert(rust.counts().error == 3)
press('xw')
assert(vim.wait(1000, function() return #marks('sign_ns') == 1 end), 'unrelated namespace entered compact view')
assert(not texts():find('other diagnostic', 1, true))
press('xw')
assert(vim.wait(1000, function() return #marks('sign_ns') == 2 end))
diagnostic.reset(other, buf)
diagnostic.reset(push, buf)
diagnostic.reset(pull, buf)
assert(vim.wait(1000, function() return #marks('sign_ns') == 0 and texts() == '' end), 'stale display after reset')
assert(#diagnostic.get(buf) == 0 and rust.counts().error == 0)

print('Rust diagnostic presentation: delimiters, duplicate types, raw data, toggles, independent diagnostics and reset passed')
