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
            if opts.move then input(type(opts.move) == 'string' and opts.move or '<Right>') end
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
    local index = wait_for(function()
      for i, item in ipairs(cmp.get_items()) do
        if item.filterText == label and item.client_name == 'rust-analyzer' then return i end
      end
    end, 'rust-analyzer completion missing for ' .. label)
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
  complete('method', '    outer(item.method());', { move = ')' })
  complete('method_arg', '    outer(item.method_arg(n));')
  complete('method_arg', '    outer(item.method_arg(42));',
    { line = '    outer(item.method_ar(42));', suffix = '(42)' })
  complete('method', '    outer(item.method());',
    { line = '    outer(item.met());', suffix = '());', range = { -3, 2 } })
  complete('method', '    outer({item.method()});',
    { line = '    outer({item.met});', suffix = '});', range = { -3, 1 } })
  complete('method', source[source_row], { move = true, range = { 1, 1 } })
end

-- Replay the cached-item race through the real completion menu. The item
-- comes from rust-analyzer at the original cursor, but the menu receives it
-- once the cursor has crossed the enclosing delimiter. Use actual typing
-- and acceptance keys, with only the asynchronous delivery controlled here.
local function test_cached_completion()
  local list = require('blink.cmp.completion.list')
  local trigger = require('blink.cmp.completion.trigger')
  local context = require('blink.cmp.completion.trigger.context')
  local sources = require('blink.cmp.sources.lib')

  for _, case in ipairs({
    { line = '    outer(item);', suffix = ');', close = ')', accept = '<Tab>' },
    { line = '    let _ = [item];', suffix = '];', close = ']', accept = '<CR>' },
    { line = '    outer({item});', suffix = '});', close = '}', accept = '<Tab>' },
    { line = '    outer([item]);', suffix = ']);', close = '])', accept = '<CR>' },
    { line = '    outer(item);', suffix = ');', close = ')', accept = '<CR>', cached_prefix = true },
  }) do
    api.nvim_buf_set_lines(0, 0, -1, false, source)
    api.nvim_buf_set_lines(0, source_row - 1, source_row, false, { case.line })
    api.nvim_win_set_cursor(0, { source_row, 0 })
    put_cursor_before_close(case.suffix)
    input('i' .. (case.cached_prefix and '.m' or '.met'))
    wait_for(function()
      return vim.fn.mode() == 'i' and api.nvim_get_current_line():find(case.cached_prefix and 'item.m' or 'item.met', 1, true)
    end, 'did not type the completion prefix')
    assert(cmp.show({ providers = { 'lsp' } }))
    local item = wait_for(function()
      for _, candidate in ipairs(cmp.get_items()) do
        if candidate.filterText == 'method' and candidate.client_name == 'rust-analyzer' then
          return vim.deepcopy(candidate)
        end
      end
    end, 'rust-analyzer did not provide the cached method')
    local old_context = list.context
    if case.cached_prefix then
      input('et')
      wait_for(function() return api.nvim_get_current_line():find('item.met', 1, true) end, 'did not finish typing the prefix')
    end

    local before = api.nvim_get_current_line()
    local col = api.nvim_win_get_cursor(0)[2]
    input(case.close)
    wait_for(function() return api.nvim_win_get_cursor(0)[2] == col + #case.close end,
      'typing the existing closer did not skip it')
    eq(before, api.nvim_get_current_line())

    -- Blink may update the trigger context on an ignored cursor move and
    -- subsequently present cached items fetched for the previous cursor.
    local refreshed = context.new({
      id = old_context.id, providers = old_context.providers,
      initial_trigger_kind = old_context.trigger.initial_kind, trigger_kind = 'keyword',
    })
    trigger.context = refreshed
    sources.emit_completions(refreshed, { lsp = { item } })
    wait_for(function()
      return cmp.is_visible() and list.context == refreshed and #cmp.get_items() == 1
    end, 'cached completion did not reach the refreshed menu')
    if case.accept == '<CR>' then
      input('<C-j>')
      wait_for(function() return cmp.get_selected_item() ~= nil end, 'method was not selected')
    end
    input(case.accept)
    wait_for(function() return api.nvim_get_current_line():find('item.method()', 1, true) end,
      'cached method was not accepted')
    local expected = case.line:gsub('item', 'item.method()')
    eq(expected, api.nvim_get_current_line())

    -- The inserted call is complete, and the original enclosing closers
    -- still belong to their outer expressions and can be skipped normally.
    local after = api.nvim_win_get_cursor(0)[2]
    input(case.close)
    wait_for(function() return api.nvim_win_get_cursor(0)[2] == after + #case.close end,
      'completion left the cursor outside its original enclosing brackets')
    eq(expected, api.nvim_get_current_line())
    input('<Esc>')
    wait_for(function() return vim.fn.mode() == 'n' end, 'did not leave Insert mode')
    vim.snippet.stop()
  end
end

local function test_typing()
  local cases = {
    { 'fn main() { outer(value|); }', '.method()X', 'fn main() { outer(value.method()X); }' },
    { 'fn main() { outer(inner(value|)); }', '.method()X', 'fn main() { outer(inner(value.method()X)); }' },
    { 'fn main() { let x = [value|]; }', '[0]X', 'fn main() { let x = [value[0]X]; }' },
    { 'fn main() { outer({|}); }', '{42}X', 'fn main() { outer({{42}X}); }' },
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
  test_cached_completion()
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
