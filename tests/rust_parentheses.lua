local api = vim.api
local cmp = require('blink.cmp')
local temp = vim.fn.tempname()
local rust_file = temp .. '/src/main.rs'
local source = {
  'struct Item;',
  'impl Item {',
  '    fn method(&self) -> usize { 42 }',
  '    fn method_arg(&self, n: usize) -> usize { n }',
  '}',
  'fn outer(_: usize) {}',
  'fn main() {',
  '    let item = Item;',
  '    outer(item.met);',
  '}',
}
local source_row = 9

local function wait_for(check, message, timeout)
  local deadline = vim.uv.now() + (timeout or 3000)
  repeat
    local value = check()
    if value then return value end
    coroutine.yield()
  until vim.uv.now() >= deadline
  error(message)
end

local function eq(expected, actual)
  assert(expected == actual, ('expected %q, got %q'):format(expected, actual))
end

local function input(keys)
  api.nvim_input(keys)
end

local function put_cursor_before_close(suffix)
  local line = api.nvim_get_current_line()
  api.nvim_win_set_cursor(0, { source_row, assert(line:find(suffix or ');', 1, true)) - 1 })
end

local function test_completion(client)
  local function complete(label, expected, opts)
    opts = opts or {}
    if not vim.deep_equal(api.nvim_buf_get_lines(0, 0, -1, false), source) then
      api.nvim_buf_set_lines(0, 0, -1, false, source)
    end
    api.nvim_win_set_cursor(0, { source_row, 0 })
    if opts.line then api.nvim_set_current_line(opts.line) end
    put_cursor_before_close(opts.suffix)
    local col = api.nvim_win_get_cursor(0)[2]
    local moved = false
    local request = client.request
    if opts.move or opts.range then
      function client:request(method, params, handler, buf)
        if method == 'completionItem/resolve' then
          local original_handler = handler
          handler = function(err, result, context, config)
            if opts.move then input('<Right>') end
            vim.defer_fn(function()
              moved = api.nvim_win_get_cursor(0)[2] == col + 1
              if opts.range then
                -- Replay a resolved edit that includes text beyond the completion cursor.
                result = result or {}
                result.textEdit = {
                  newText = 'method()$0',
                  range = {
                    start = { line = source_row - 1, character = col + opts.range[1] },
                    ['end'] = { line = source_row - 1, character = col + opts.range[2] },
                  },
                }
              end
              original_handler(err, result, context, config)
            end, 100)
          end
        end
        return request(self, method, params, handler, buf)
      end
    end
    input('i')
    wait_for(function() return vim.fn.mode() == 'i' end, 'did not enter Insert mode')
    assert(cmp.show({ providers = { 'lsp' } }))
    -- rust-analyzer may transiently return an empty response while applying
    -- the preceding test's didChange/check-on-save. A real user can reopen
    -- completion; retry the actual Blink request, not the acceptance logic.
    local retry_at = vim.uv.now() + 500
    local index = wait_for(function()
      for i, item in ipairs(cmp.get_items()) do
        if item.filterText == label and item.client_name == 'rust-analyzer' then return i end
      end
      if #cmp.get_items() == 0 and vim.uv.now() >= retry_at then
        retry_at = vim.uv.now() + 500
        cmp.show({ providers = { 'lsp' } })
      end
    end, 'rust-analyzer completion missing for ' .. label, 10000)
    local accepted = false
    assert(cmp.accept({ index = index, callback = function() accepted = true end }))
    wait_for(function() return accepted end, 'did not accept ' .. label)
    if opts.move then assert(moved, 'cursor did not cross the parenthesis during resolve') end
    client.request = request
    eq(expected, api.nvim_get_current_line())
    input('<Esc>')
    wait_for(function() return vim.fn.mode() == 'n' end, 'did not return to Normal mode')
    vim.snippet.stop()
  end

  complete('method', '    outer(item.method());')
  complete('method', '    outer(item.method());', { move = true })
  complete('method_arg', '    outer(item.method_arg(n));')
  complete('method_arg', '    outer(item.method_arg(42));',
    { line = '    outer(item.method_ar(42));', suffix = '(42)' })
  complete('method', '    outer(item.method());',
    { line = '    outer(item.met());', suffix = '());', range = { -3, 2 } })
  complete('method', '    outer({item.method()});',
    { line = '    outer({item.met});', suffix = '});', range = { -3, 1 } })
  complete('method', source[source_row], { move = true, range = { 1, 1 } })
end

local function test_typing()
  local cases = {
    { 'fn main() { outer(inner(42|); }', ')', 'fn main() { outer(inner(42)); }' },
    { 'fn main() { outer(inner(42|)); }', ')X', 'fn main() { outer(inner(42)X); }' },
    { 'fn main() { outer(inner(42|), next(3); }', ')X', 'fn main() { outer(inner(42)X, next(3); }' },
    { 'fn main() { outer(inner(42|)', ')', 'fn main() { outer(inner(42))' },
    { 'fn main() { outer(\n    inner(42|);\n}', ')', 'fn main() { outer(\n    inner(42));\n}' },
    { 'fn main() { outer(|); }', '(42', 'fn main() { outer((42)); }' },
    { 'fn main() { let x = |; }', '[42', 'fn main() { let x = [42]; }' },
    { 'fn main() { let x = |; }', '{42', 'fn main() { let x = {42}; }' },
    { 'fn main() { let x = [[42|]; }', ']', 'fn main() { let x = [[42]]; }' },
    { 'fn main() { let x = [[42|]]; }', ']X', 'fn main() { let x = [[42]X]; }' },
    { 'fn main() {\n    let x = {\n        {42|}\n    };\n}', '}X',
      'fn main() {\n    let x = {\n        {42}X\n    };\n}' },
    { 'fn main() { if true { |}', '}', 'fn main() { if true { }}' },
    { 'fn main() {\n    outer(|);\n}', '<CR>42', 'fn main() {\n    outer(\n        42\n    );\n}' },
    { 'fn main() {\n    let x = [|];\n}', '<CR>42', 'fn main() {\n    let x = [\n        42\n    ];\n}' },
    { 'fn main() {\n    let x = {|};\n}', '<CR>42', 'fn main() {\n    let x = {\n        42\n    };\n}' },
  }
  for _, case in ipairs(cases) do
    local lines = vim.split(case[1], '\n', { plain = true })
    local cursor
    for row, line in ipairs(lines) do
      local marker = line:find('|', 1, true)
      if marker then
        cursor = { row, marker - 1 }
        lines[row] = line:sub(1, marker - 1) .. line:sub(marker + 1)
      end
    end
    api.nvim_buf_set_lines(0, 0, -1, false, lines)
    api.nvim_win_set_cursor(0, cursor)
    api.nvim_feedkeys(vim.keycode('i' .. case[2] .. '<Esc>'), 'xt', false)
    eq(case[3], table.concat(api.nvim_buf_get_lines(0, 0, -1, false), '\n'))
  end
end

local function run()
  vim.fn.mkdir(temp .. '/src', 'p')
  vim.fn.writefile({ '[package]', 'name = "paren_test"', 'version = "0.1.0"', 'edition = "2021"' }, temp .. '/Cargo.toml')
  vim.fn.writefile(source, rust_file)
  vim.env.CARGO_NET_OFFLINE = 'true'
  vim.cmd.edit(rust_file)
  local client = wait_for(function() return vim.lsp.get_clients({ bufnr = 0, name = 'rust-analyzer' })[1] end,
    'rust-analyzer did not attach', 10000)

  api.nvim_buf_set_lines(0, 0, -1, false, { 'use std::io::{Read};', 'fn main() {}' })
  api.nvim_win_set_cursor(0, { 2, 0 })
  api.nvim_feedkeys(vim.keycode('A <Esc>'), 'xt', false)
  assert(vim.bo.modified, 'leaving Insert mode saved the Rust buffer')
  eq(source[1], vim.fn.readfile(rust_file)[1])
  for _, keys in ipairs({ '<C-s>', 'i<C-s><Esc>', 'v<C-s>' }) do
    api.nvim_buf_set_lines(0, 0, -1, false, { 'use std::io::{Read};', 'fn main() { }' })
    api.nvim_feedkeys(vim.keycode(keys), 'xt', false)
    eq('use std::io::{Read};', vim.fn.readfile(rust_file)[1])
    eq('fn main() { }', vim.fn.readfile(rust_file)[2])
    assert(not vim.bo.modified, 'Ctrl+S did not save the Rust buffer')
    api.nvim_feedkeys(vim.keycode('<Esc>'), 'nx', false)
  end
  api.nvim_buf_set_lines(0, 0, -1, false, source)
  vim.cmd.update()

  -- A newly attached rust-analyzer may return empty results while loading Cargo metadata.
  api.nvim_win_set_cursor(0, { source_row, 0 })
  put_cursor_before_close()
  local params = vim.lsp.util.make_position_params(0, client.offset_encoding)
  wait_for(function()
    local finished, ready
    client:request('textDocument/completion', params, function(_, result)
      ready = vim.iter(result and (result.items or result) or {}):any(function(item)
        return item.filterText == 'method'
      end)
      finished = true
    end, 0)
    wait_for(function() return finished end, 'rust-analyzer did not respond', 10000)
    return ready
  end, 'rust-analyzer did not finish loading the project', 15000)

  test_completion(client)
  test_typing()
end

local test = coroutine.create(run)
local function step()
  local ok, err = coroutine.resume(test)
  if ok and coroutine.status(test) ~= 'dead' then
    vim.defer_fn(step, 20)
    return
  end
  vim.fn.delete(temp, 'rf')
  if not ok then
    api.nvim_err_writeln(debug.traceback(test, err))
    vim.cmd.cquit()
  end
  print('Rust completion and parentheses passed')
  vim.cmd('qa!')
end
vim.defer_fn(step, 20)
