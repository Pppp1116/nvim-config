-- Optional real-server test: use the same Rust analyzer/Cargo workflow as the editor.
if vim.fn.executable('rust-analyzer') == 0 or vim.fn.executable('cargo') == 0 then
  print('Rust toolchain unavailable; live diagnostic display test skipped')
  return
end
local api = vim.api
local root = vim.fn.tempname()
vim.fn.mkdir(root .. '/src', 'p')
vim.fn.writefile({ '[package]', 'name = "diagnostic_fixture"', 'version = "0.1.0"', 'edition = "2024"' }, root .. '/Cargo.toml')
local source = { 'fn main() {', '    let s = String::from("a");', '    let a = [1, 2];', '    println!("{} {}", s.len(), a.len());', '}' }
vim.fn.writefile(source, root .. '/src/main.rs')
local function wait_for(check, reason)
  assert(vim.wait(20000, check, 100), reason)
end
local function raw(source_name, message)
  for _, d in ipairs(vim.diagnostic.get(0)) do
    if d.source == source_name and d.message:find(message, 1, true) then return true end
  end
  return false
end
local function screen_text()
  local out = {}
  for _, mark in ipairs(api.nvim_buf_get_extmarks(0, -1, 0, -1, { details = true })) do
    for _, chunk in ipairs(mark[4].virt_text or {}) do out[#out + 1] = chunk[1] end
  end
  return table.concat(out, ' ')
end
local function display(expected, row)
  api.nvim_win_set_cursor(0, { row + 1, 0 })
  api.nvim_exec_autocmds('CursorHold', { buffer = 0 })
  wait_for(function() return screen_text():find(expected, 1, true) ~= nil end,
    'expected ' .. expected .. '; got ' .. screen_text())
end
local function opener(row, col)
  local ns = api.nvim_get_namespaces()['user.rust_diagnostic_openers']
  assert(ns, 'opening delimiter not marked')
  local marks = api.nvim_buf_get_extmarks(0, ns, 0, -1, { details = true })
  assert(#marks == 1 and marks[1][2] == row and marks[1][3] == col, vim.inspect(marks))
end
local function reset()
  api.nvim_buf_set_lines(0, 0, -1, false, source)
  vim.cmd.write()
  wait_for(function() return #vim.diagnostic.get(0, { severity = vim.diagnostic.severity.ERROR }) == 0 end,
    'errors did not clear after edit/save')
end
local function run()
  vim.cmd.cd(root)
  vim.cmd.edit(root .. '/src/main.rs')
  wait_for(function() return #vim.lsp.get_clients({ bufnr = 0, name = 'rust-analyzer' }) > 0 end,
    'rust-analyzer did not attach')
  vim.cmd.normal({ args = { '2G0f)x' }, bang = true })
  vim.cmd.write()
  wait_for(function() return raw('rust-analyzer', 'R_PAREN') and raw('rustc', 'unclosed delimiter') end, 'missing real parser reports')
  display("Unclosed '(' (expected ')')", 1)
  opener(1, assert(source[2]:find('(', 1, true)) - 1)
  assert(require('rust_diagnostics').counts().error == 1, 'duplicated parenthesis error')
  reset()
  vim.cmd.normal({ args = { '3G0f]x' }, bang = true })
  vim.cmd.write()
  wait_for(function() return raw('rustc', 'unclosed delimiter') end, 'missing bracket report')
  display("Unclosed '[' (expected ']')", 2)
  opener(2, assert(source[3]:find('[', 1, true)) - 1)
  reset()
  vim.cmd.normal({ args = { '5G0x' }, bang = true })
  vim.cmd.write()
  wait_for(function() return raw('rustc', 'this file contains an unclosed delimiter') end, 'missing brace report')
  display("Unclosed '{' (expected '}')", 0)
  opener(0, assert(source[1]:find('{', 1, true)) - 1)
  reset()
  api.nvim_buf_set_lines(0, 1, 2, false, { '    let s: u32 = String::from("a");' })
  vim.cmd.write()
  wait_for(function() return raw('rust-analyzer', 'expected u32') and raw('rustc', 'mismatched types') end, 'missing type mismatch')
  display('expected u32, found String', 1)
  -- The later s.len() may also report an independent error. Keep it.
  local first_line_signs = 0
  for _, mark in ipairs(api.nvim_buf_get_extmarks(0, -1, { 1, 0 }, { 1, -1 }, { details = true })) do
    if mark[4].sign_text and mark[4].sign_text:find('E', 1, true) then first_line_signs = first_line_signs + 1 end
  end
  assert(first_line_signs == 1, 'duplicate type mismatch sign')
  reset()
  print('Real Rust diagnostic editing passed')
end
vim.defer_fn(function()
  local ok, err = xpcall(run, debug.traceback)
  for _, client in ipairs(vim.lsp.get_clients({ name = 'rust-analyzer' })) do client:stop(true) end
  vim.cmd.cd(vim.fn.stdpath('config'))
  vim.fn.delete(root, 'rf')
  if not ok then api.nvim_err_writeln(err); vim.cmd.cquit() else vim.cmd('qa!') end
end, 20)
