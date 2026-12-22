-- Run with nvim --headless -i NONE -c 'luafile tests/definition_navigation.lua'.
local api = vim.api
local temp = vim.fn.tempname()
local main = temp .. '/src/main.rs'
local outer = temp .. '/src/outer/mod.rs'
local inner = temp .. '/src/outer/inner.rs'
local main_lines = {
  'mod outer;',
  'use crate::outer::inner::action;',
  'use crate::outer::inner::Target;',
  'use crate::outer::inner:: action as alias;',
  'use crate::outer::inner::r#type;',
  'use crate::',
  '    outer::inner::action as multiline;',
  'fn main() {',
  '    let value = crate::outer::inner::Target { field: 0 };',
  '    crate::outer::inner::action();',
  '    value.method();',
  '    crate::outer::inner::Target::build();',
  '    value.field;',
  '    crate::outer::inner::café::hello();',
  '    alias();',
  '}',
  'use crate::outer::inner::{action as grouped, Target as Grouped};',
}
local inner_lines = {
  '// inner module',
  '',
  'pub struct Target { pub field: usize }',
  '',
  '/* é🦀 */ pub fn action() {}',
  'pub fn r#type() {}',
  'impl Target {',
  '    pub fn method(&self) {}',
  '    pub fn build() -> Self { Self { field: 0 } }',
  '}',
  'pub mod café { pub fn hello() {} }',
}
vim.fn.mkdir(temp .. '/src/outer', 'p')
vim.fn.writefile({ '[package]', 'name = "definition_test"', 'version = "0.1.0"', 'edition = "2021"' }, temp .. '/Cargo.toml')
vim.fn.writefile(main_lines, main)
vim.fn.writefile({ '// outer module', 'pub mod inner;' }, outer)
vim.fn.writefile(inner_lines, inner)
vim.env.CARGO_NET_OFFLINE = 'true'

local ready, client
local status = require('rustaceanvim.server_status')
local status_handler = status.handler
status.handler = function(err, result, ctx, config)
  ready = result and result.quiescent
  return status_handler(err, result, ctx, config)
end

local function press(keys)
  api.nvim_feedkeys(vim.keycode(keys), 'mx', false)
end

local function col(line, text)
  return assert(line:find(text, 1, true), text .. ' was not found') - 1
end

local function at(file, row, column)
  local actual = { api.nvim_buf_get_name(0), unpack(api.nvim_win_get_cursor(0)) }
  local expected = { file, row, column }
  assert(vim.deep_equal(actual, expected), ('expected %s, got %s'):format(vim.inspect(expected), vim.inspect(actual)))
end

local function window_count()
  return #vim.tbl_filter(function(win)
    return api.nvim_win_get_config(win).relative == ''
  end, api.nvim_tabpage_list_wins(0))
end

local function run_rust()
  vim.cmd.cd(temp)
  vim.cmd.edit(main)
  local buf = api.nvim_get_current_buf()
  assert(vim.wait(10000, function()
    client = vim.lsp.get_clients({ bufnr = buf, name = 'rust-analyzer' })[1]
    return client ~= nil
  end), 'rust-analyzer did not attach')
  assert(vim.wait(25000, function() return ready end), 'rust-analyzer did not load the project')

  local response, position
  local request = client.request
  client.request = function(self, method, params, handler, bufnr)
    if method == 'textDocument/definition' then
      position = params.position
      local callback = handler
      handler = function(err, result, ctx, config)
        response = { err = err, result = result }
        return callback(err, result, ctx, config)
      end
    end
    return request(self, method, params, handler, bufnr)
  end

  local action_col = col(inner_lines[5], 'action')
  local type_col = col(inner_lines[3], 'Target')
  local method_col = col(inner_lines[8], 'method')
  local build_col = col(inner_lines[9], 'build')
  local field_col = col(inner_lines[3], 'field')
  local raw_col = col(inner_lines[6], 'r#type')
  local hello_col = col(inner_lines[11], 'hello')
  local function check(row, token, offset, expected_request, file, target_row, target_col)
    local column = col(main_lines[row], token) + offset
    api.nvim_win_set_cursor(0, { row, column })
    response, position = nil, nil
    press('gd')
    assert(vim.wait(5000, function() return response ~= nil end), 'no definition response for ' .. token)
    assert(not response.err and response.result, 'definition was not returned for ' .. token)
    local expected_pos = vim.pos.cursor(buf, { row, expected_request }):to_lsp(client.offset_encoding)
    assert(vim.deep_equal(position, expected_pos), ('wrong LSP request for %s: %s vs %s'):format(
      token, vim.inspect(position), vim.inspect(expected_pos)))
    local items = vim.lsp.util.locations_to_items(vim.islist(response.result) and response.result or { response.result },
      client.offset_encoding)
    assert(#items == 1 and items[1].filename == file
      and items[1].lnum == target_row and items[1].col - 1 == target_col, 'server target differs from expected location')
    at(file, target_row, target_col)
    assert(window_count() == 1, 'a single definition opened an unnecessary split')
    press('<C-o>')
    at(main, row, column)
    press(' I')
    at(file, target_row, target_col)
    press('<C-o>')
    at(main, row, column)
    return items
  end

  -- A valid symbol uses the actual cursor, including the middle of a name.
  local action = check(2, 'action', 3, col(main_lines[2], 'action') + 3, inner, 5, action_col)
  check(2, 'outer', 0, col(main_lines[2], 'outer'), outer, 1, 0)
  check(2, 'inner', 2, col(main_lines[2], 'inner') + 2, inner, 1, 0)
  check(3, 'Target', 2, col(main_lines[3], 'Target') + 2, inner, 3, type_col)
  check(4, 'alias', 0, col(main_lines[4], 'alias'), inner, 5, action_col)
  check(5, 'r#type', 2, col(main_lines[5], 'r#type') + 2, inner, 6, raw_col)

  -- The left and right colons of each pair refer to different symbols.
  check(2, 'crate::', 6, col(main_lines[2], 'outer'), outer, 1, 0)
  check(2, 'crate::', 5, col(main_lines[2], 'crate') + 4, main, 1, 0)
  check(2, 'outer::', 5, col(main_lines[2], 'outer') + 4, outer, 1, 0)
  check(2, 'outer::', 6, col(main_lines[2], 'inner'), inner, 1, 0)
  check(2, 'inner::', 5, col(main_lines[2], 'inner') + 4, inner, 1, 0)
  check(2, 'inner::', 6, col(main_lines[2], 'action'), inner, 5, action_col)
  -- A space after :: makes the second colon equidistant from the two
  -- adjacent identifiers. Prefer the symbol on the right.
  check(4, 'inner::', 6, col(main_lines[4], 'action'), inner, 5, action_col)
  -- Never cross a line break to find a candidate.
  check(6, 'crate::', 6, col(main_lines[6], 'crate') + 4, main, 1, 0)
  check(5, 'inner::', 6, col(main_lines[5], 'r#type'), inner, 6, raw_col)

  check(10, 'action', 0, col(main_lines[10], 'action'), inner, 5, action_col)
  check(11, 'value', 2, col(main_lines[11], 'value') + 2, main, 9, col(main_lines[9], 'value'))
  check(11, 'method', 0, col(main_lines[11], 'method'), inner, 8, method_col)
  check(11, '.', 0, col(main_lines[11], 'method'), inner, 8, method_col)
  check(12, 'Target::', 6, col(main_lines[12], 'Target') + 5, inner, 3, type_col)
  check(12, 'Target::', 7, col(main_lines[12], 'build'), inner, 9, build_col)
  check(13, '.', 0, col(main_lines[13], 'field'), inner, 3, field_col)
  check(14, 'café::', #'café', col(main_lines[14], 'é'), inner, 11, col(inner_lines[11], 'café'))
  check(14, 'café::', #'café' + 1, col(main_lines[14], 'hello'), inner, 11, hello_col)
  check(17, 'inner::', 6, col(main_lines[17], 'action'), inner, 5, action_col)

  -- A real LSP result in the quickfix list already uses a byte column.
  -- The Unicode characters before action must not shift gd off its name.
  vim.fn.setqflist({}, ' ', { title = 'Definition', items = action, context = { method = 'textDocument/definition' } })
  vim.cmd.copen()
  api.nvim_win_set_cursor(0, { 1, 0 })
  press('gd')
  at(inner, 5, action_col)
  assert(window_count() == 2, 'quickfix navigation created an extra split')
  vim.cmd.cclose()
  client.request = request
  print('Rust import, qualified path, Unicode target and file history passed')
end

local function run_other_languages()
  local original = vim.lsp.buf.definition
  local requested
  -- Test the request position independent of a particular language server.
  vim.lsp.buf.definition = function(opts) requested = opts.pos end
  for _, case in ipairs({
    { ft = 'cpp', line = 'ns::Thing value;', separator = '::', offset = 1, word = 'Thing' },
    { ft = 'cpp', line = 'ptr->field;', separator = '->', offset = 1, word = 'field' },
    { ft = 'python', line = 'import package.module', separator = '.', offset = 0, word = 'module' },
    { ft = 'lua', line = 'obj:method()', separator = ':', offset = 0, word = 'method' },
    { ft = 'rust', line = 'let x = "a::b";', separator = '::', offset = 1 },
    { ft = 'rust', line = 'let x = 1.2;', separator = '.', offset = 0 },
    { ft = 'rust', line = 'let x = 1..2;', separator = '.', offset = 0 },
    { ft = 'rust', line = 'fn f() -> Type {}', separator = '->', offset = 0 },
    { ft = 'text', line = 'foo::bar', separator = '::', offset = 1, word = 'bar' },
    { ft = 'text', line = 'obj?.method()', separator = '?.', offset = 1, word = 'method' },
  }) do
    vim.cmd.enew()
    vim.bo.filetype = case.ft
    api.nvim_buf_set_lines(0, 0, -1, false, { case.line })
    local cursor = { 1, col(case.line, case.separator) + case.offset }
    api.nvim_win_set_cursor(0, cursor)
    requested = nil
    require('navigation_history').definition()
    if case.word then
      assert(requested and vim.deep_equal(requested:to_lsp('utf-8'), { line = 0, character = col(case.line, case.word) }),
        'wrong separator target in ' .. case.line)
    else
      assert(requested == nil, 'ordinary punctuation changed the native request in ' .. case.line)
    end
    assert(vim.deep_equal(api.nvim_win_get_cursor(0), cursor), 'request moved the originating cursor')
  end
  -- Multiple clients can return the exact same definition; it is one jump.
  vim.cmd.edit(inner)
  local target = api.nvim_get_current_buf()
  vim.cmd.edit(main)
  api.nvim_win_set_cursor(0, { 2, col(main_lines[2], 'action') })
  local entry = { bufnr = target, filename = inner, lnum = 5, col = col(inner_lines[5], 'action') + 1 }
  vim.lsp.buf.definition = function(opts) opts.on_list({ items = { entry, vim.deepcopy(entry) } }) end
  require('navigation_history').definition()
  at(inner, 5, col(inner_lines[5], 'action'))
  assert(window_count() == 1, 'duplicate definitions opened a split')
  press('<C-o>')
  at(main, 2, col(main_lines[2], 'action'))

  -- An asynchronous result must not act on a different cursor or window.
  local delayed
  vim.lsp.buf.definition = function(opts) delayed = opts.on_list end
  require('navigation_history').definition()
  api.nvim_win_set_cursor(0, { 3, 0 })
  delayed({ items = { entry } })
  at(main, 3, 0)
  vim.lsp.buf.definition = original
  print('C++, Python, Lua, generic paths, ordinary punctuation and duplicate results passed')
end

local ok, err = xpcall(function()
  run_rust()
  client:stop(true)
  run_other_languages()
end, debug.traceback)
if client then client:stop(true) end
vim.fn.delete(temp, 'rf')
if not ok then
  api.nvim_err_writeln(err)
  vim.cmd.cquit()
end
vim.cmd('qa!')
