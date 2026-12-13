local api = vim.api
local function eq(expected, actual)
  assert(vim.deep_equal(expected, actual),
    ('expected %s, got %s'):format(vim.inspect(expected), vim.inspect(actual)))
end

local function keys(input)
  api.nvim_feedkeys(vim.keycode(input), 'xt', false)
end

local function set(lines, row, word)
  api.nvim_buf_set_lines(0, 0, -1, false, lines)
  api.nvim_win_set_cursor(0, { row, word and assert(lines[row]:find(word, 1, true)) - 1 or 0 })
end

local function line()
  return api.nvim_get_current_line()
end

local function yank(input)
  keys(input .. '"zy')
  return vim.fn.getreg('z')
end

local function cursor(row, col)
  eq({ row, col }, api.nvim_win_get_cursor(0))
end

local temp = vim.fn.tempname() .. '.rs'
local ok, err = xpcall(function()
  vim.opt.clipboard = ''
  vim.g.rustaceanvim = { server = { auto_attach = false } }
  vim.cmd.edit(temp)
  eq('rust', vim.bo.filetype)
  assert(vim.treesitter.highlighter.active[api.nvim_get_current_buf()], 'Rust Tree-sitter highlighting is inactive')
  eq('catppuccin-mocha', vim.g.colors_name)

  local complex = 'nested: Result<Vec<(u8, u8)>, String>'
  local signature = 'fn demo(first: i32, ' .. complex .. ', last: bool) {}'
  set({ signature }, 1, 'Vec')
  eq(complex .. ', ', yank('vaa'))
  set({ signature }, 1, 'String')
  eq(complex, yank('via'))
  set({ signature }, 1, 'Vec')
  keys('daa')
  eq('fn demo(first: i32, last: bool) {}', line())
  set({ signature }, 1, 'first')
  keys('daa')
  eq('fn demo(' .. complex .. ', last: bool) {}', line())
  set({ signature }, 1, 'last')
  keys('daa')
  eq('fn demo(first: i32, ' .. complex .. ') {}', line())
  set({ signature }, 1, 'Vec')
  keys('ciareplacement: usize<Esc>')
  eq('fn demo(first: i32, replacement: usize, last: bool) {}', line())

  set({ 'fn demo(', '    first: i32,', '    ' .. complex .. ',', '    last: bool,', ') {}' }, 3, 'String')
  keys('daa')
  eq({ 'fn demo(', '    first: i32,', '    last: bool,', ') {}' }, api.nvim_buf_get_lines(0, 0, -1, false))
  set({ 'fn demo(' .. complex .. ',) {}' }, 1, 'Vec')
  keys('daa')
  eq('fn demo() {}', line())
  set({ 'fn demo(' .. complex .. ', /* keep */ last: bool) {}' }, 1, 'Vec')
  keys('daa')
  eq('fn demo( /* keep */ last: bool) {}', line())
  set({ 'fn demo() { call(Factory::<u8, u16>::new(), second); }' }, 1, 'u16')
  keys('daa')
  eq('fn demo() { call(second); }', line())

  local source = {
    'fn first() {}',
    'fn second(x: Result<u8, u16>, y: i32) {',
    '    for item in 0..y { consume(item); }',
    '    if y > 0 { consume(x); }',
    '    if y < 0 { consume(y); }',
    '}',
    'fn third() {}',
  }
  set(source, 1)
  keys(']f')
  eq({ 2, 0 }, api.nvim_win_get_cursor(0))
  keys(']a]a')
  eq({ 2, assert(source[2]:find('y:', 1, true)) - 1 }, api.nvim_win_get_cursor(0))
  keys('[a')
  eq({ 2, assert(source[2]:find('x:', 1, true)) - 1 }, api.nvim_win_get_cursor(0))
  keys(']l]i]i')
  eq({ 5, 4 }, api.nvim_win_get_cursor(0))
  keys('[i')
  eq({ 4, 4 }, api.nvim_win_get_cursor(0))
  keys('[l')
  eq({ 3, 4 }, api.nvim_win_get_cursor(0))
  keys(']F')
  eq({ 6, 0 }, api.nvim_win_get_cursor(0))
  keys('[f')
  eq({ 2, 0 }, api.nvim_win_get_cursor(0))
  keys('[F')
  eq({ 1, #source[1] - 1 }, api.nvim_win_get_cursor(0))

  set(source, 2, 'Result')
  keys(']A')
  eq({ 2, assert(source[2]:find('>', 1, true)) - 1 }, api.nvim_win_get_cursor(0))
  keys(']A')
  eq({ 2, assert(source[2]:find(')', 1, true)) - 2 }, api.nvim_win_get_cursor(0))
  keys('[A')
  eq({ 2, assert(source[2]:find('>', 1, true)) - 1 }, api.nvim_win_get_cursor(0))
  set(source, 3, 'for')
  keys(']L')
  eq({ 3, #source[3] - 1 }, api.nvim_win_get_cursor(0))
  keys('2]I')
  eq({ 5, #source[5] - 1 }, api.nvim_win_get_cursor(0))
  keys('[I')
  eq({ 4, #source[4] - 1 }, api.nvim_win_get_cursor(0))
  keys('[L')
  eq({ 3, #source[3] - 1 }, api.nvim_win_get_cursor(0))

  set(source, 3, 'for')
  eq(vim.trim(source[3]), yank('v]L'))
  set(source, 4, 'if')
  keys('"zy]I')
  eq(vim.trim(source[4]), vim.fn.getreg('z'))
  set(source, 2, 'Result')
  keys('"zy]A')
  eq('Result<u8, u16>', vim.fn.getreg('z'))

  set(source, 3, 'consume')
  eq('consume(item)', yank('vaf'))
  set(source, 3, 'consume')
  eq('item', yank('vif'))
  set(source, 2, 'x:')
  eq('y: i32', yank('vina'))
  set(source, 2, 'y:')
  eq('x: Result<u8, u16>', yank('vila'))
  set(source, 3, 'consume')
  eq(table.concat(vim.list_slice(source, 2, 6), '\n'), yank('vaF'))

  set(source, 1)
  keys(' jthird<CR>')
  eq({ 7, 3 }, api.nvim_win_get_cursor(0))
  set(source, 3, 'item);')
  keys(' J;;;,<CR>')
  eq('consume(item)', yank(''))
  set({ 'fn f() { x + x + x; }' }, 1)
  keys('fx;,')
  eq({ 1, 9 }, api.nvim_win_get_cursor(0))
  assert(vim.fn.maparg('f', 'n', false, true).callback, 'Flash character motions were not loaded')
  eq('', vim.fn.maparg('S', 'x'))

  local rust = {
    '// type and return in a comment',
    'type Number = i32;',
    'struct Counter(Number);',
    'enum Mode { On, Off }',
    'trait Read { fn read(&self) -> Number; }',
    'impl Read for Counter { fn read(&self) -> Number { return self.0; } }',
    'mod internal {}',
    'fn calculate() -> Number {',
    '    let mut result = equality(1 == 2, "=");',
    '    // The following statement updates the value.',
    '    result += 5;',
    '    return result;',
    '}',
  }
  set(rust, 1)
  keys('2]t')
  cursor(3, 0)
  keys('2]t')
  cursor(5, 0)
  keys(']t')
  cursor(6, 0)
  keys(']t')
  cursor(6, 0)
  keys('[t')
  cursor(5, 0)
  keys(']T')
  cursor(5, #rust[5] - 1)
  keys('[T')
  cursor(4, #rust[4] - 1)

  set(rust, 8)
  keys(']s]s')
  cursor(11, 4)
  keys('[s')
  cursor(9, 4)
  keys(']S')
  cursor(9, #rust[9] - 1)
  keys(']S[S')
  cursor(9, #rust[9] - 1)
  keys(']r')
  cursor(12, 4)
  keys(']R')
  cursor(12, #rust[12] - 2)
  keys('[r')
  cursor(12, 4)
  keys('[R')
  cursor(6, assert(rust[6]:find(';', 1, true)) - 2)
  set(rust, 12, 'return')
  keys('"zy]R')
  eq('return result', vim.fn.getreg('z'))

  set(rust, 9, 'result')
  eq('equality(1 == 2, "=")', yank('vi='))
  set(rust, 9, '1 == 2')
  eq(vim.trim(rust[9]), yank('va='))
  set(rust, 11, 'result')
  keys('ci=10<Esc>')
  eq('    result += 10;', line())
  local comparison = 'fn f(x: i32) { assert!(x == 1, "z = 2"); }'
  set({ comparison }, 1, 'x ==')
  keys('da=')
  eq(comparison, line())

  vim.lsp.enable({ 'clangd', 'lua_ls', 'basedpyright', 'ruff' }, false)
  local buf = api.nvim_get_current_buf()
  vim.bo[buf].filetype = 'python'
  local python = {
    '# setup',
    'type Count = int',
    'class Counter:',
    '    def count(self, limit: Count):',
    '        # Count only positive values.',
    '        for number in range(limit):',
    '            if number > 0:',
    '                total: Count = (',
    '                    number + 1',
    '                )',
    '                return total',
    '        return 0',
    '',
    'def end():',
    '    pass',
  }
  set(python, 1)
  keys(']t]t')
  cursor(3, 0)
  keys(']f]a]a')
  cursor(4, assert(python[4]:find('limit', 1, true)) - 1)
  keys(']l]i')
  cursor(7, 12)
  keys(']s')
  cursor(8, 16)
  eq('(\n                    number + 1\n                )', yank('vi='))
  set(python, 9, 'number')
  eq('total: Count = (\n                    number + 1\n                )', yank('va='))
  keys(']r]r[R')
  cursor(11, #python[11] - 1)
  keys(']F')
  cursor(12, #python[12] - 1)
  keys(']f')
  cursor(14, 0)
  set(python, 4)
  keys(']s')
  cursor(4, 4)
  keys(']s')
  cursor(6, 8)
  set({ 'if (result := calculate()):', '    print(result)' }, 1, 'result')
  eq('result := calculate()', yank('va='))

  vim.bo[buf].filetype = 'c'
  local c = { '// setup', 'typedef int Size;', 'struct Pair { Size x, y; };',
    'Size get(void) {', '    Size result = compute(1, 2);', '    return result;', '}' }
  set(c, 1)
  keys(']s')
  cursor(2, 0)
  keys(']t')
  cursor(3, 0)
  keys(']T')
  cursor(3, #c[3] - 2)
  keys(']r]R')
  cursor(6, #c[6] - 1)
  set(c, 5, 'result')
  eq('compute(1, 2)', yank('vi='))
  set(c, 5, 'compute')
  eq(vim.trim(c[5]), yank('va='))
  set({ '// setup', 'struct Pair *pair;', 'struct Forward;', 'union Value { int n; };' }, 1)
  keys(']t')
  cursor(3, 0)
  keys(']t')
  cursor(4, 0)
  set({ 'int f(int value) { return (value = 2); }' }, 1, 'value =')
  eq('value = 2', yank('va='))

  vim.bo[buf].filetype = 'cpp'
  set({ '// setup', 'using Size = int;', 'class Counter { int total; };',
    'void add(int& total) { total += 2; }' }, 1)
  keys(']t]t')
  cursor(3, 0)
  keys(']t')
  cursor(3, 0)
  keys(']s]s')
  cursor(4, 23)
  eq('total += 2;', yank('va='))
  set({ '// setup', 'class Forward;' }, 1)
  keys(']t')
  cursor(2, 0)

  vim.bo[buf].filetype = 'lua'
  set({ 'local a, b = 1, 2 -- keep', 'a = 3' }, 1, 'a,')
  eq('1, 2', yank('vi='))
  set({ 'local a, b = 1, 2 -- keep' }, 1, 'a,')
  eq('local a, b = 1, 2', yank('va='))
  set({ 'a = 3' }, 1)
  eq('a = 3', yank('va='))

  for _, filetype in ipairs({ 'python', 'text' }) do
    vim.bo[buf].filetype = filetype
    vim.wo.spell = true
    vim.bo.spelllang = 'en_us'
    vim.bo.spellcapcheck = ''
    set({ '# good zzzzx good yyyyq good' }, 1)
    vim.cmd('redraw!')
    keys('2]e')
    cursor(1, 18)
    keys('[E')
    cursor(1, 7)
    keys(']E')
    cursor(1, 18)
    keys('[e')
    cursor(1, 7)
    vim.wo.spell = false
  end

  local native_maps = {
    ['[a'] = ':previous', [']a'] = ':next', ['[A'] = ':rewind', [']A'] = ':last',
    ['[l'] = ':lprevious', [']l'] = ':lnext', ['[L'] = ':lrewind', [']L'] = ':llast',
    ['[t'] = ':tprevious', [']t'] = ':tnext', ['[T'] = ':trewind', [']T'] = ':tlast',
  }
  local global_maps = {}
  for _, mode in ipairs({ 'n', 'x', 'o' }) do
    global_maps[mode] = {}
    for _, map in ipairs(api.nvim_get_keymap(mode)) do global_maps[mode][map.lhs] = map end
  end
  for _, filetype in ipairs({ 'rust', 'c', 'cpp', 'lua', 'python', 'text' }) do
    vim.bo[buf].filetype = filetype
    for mode, globals in pairs(global_maps) do
      local motions = '[f ]f [F ]F [i ]i [I ]I [l ]l [L ]L [a ]a [A ]A [t ]t [T ]T [r ]r [R ]R [s ]s [S ]S'
      for key in motions:gmatch('%S+') do
        local global = globals[key]
        assert(not global or (mode == 'n' and native_maps[key] == global.desc),
          ('global mapping conflicts with %s in %s mode'):format(key, mode))
        local map = vim.fn.maparg(key, mode, false, true)
        if filetype == 'text' or (filetype == 'lua' and key:lower():sub(2) == 't') then
          assert(map.buffer ~= 1, ('%s leaked into %s in %s mode'):format(key, filetype, mode))
        else
          assert(map.buffer == 1 and map.callback and map.desc:match('^Go to '),
            ('missing structural mapping for %s in %s %s mode'):format(key, filetype, mode))
        end
      end
      for key in ('[e ]e [E ]E'):gmatch('%S+') do
        local map = vim.fn.maparg(key, mode, false, true)
        eq(key:gsub('e', 's'):gsub('E', 'S'), map.rhs)
        eq(1, map.noremap)
        eq(0, map.buffer)
      end
      for _, key in ipairs({ 'a=', 'i=' }) do
        eq('', vim.fn.maparg(key, mode))
      end
    end
  end
end, debug.traceback)
vim.fn.delete(temp)
if not ok then
  vim.api.nvim_err_writeln(err)
  vim.cmd.cquit()
end
print('structural navigation passed')
vim.cmd('qa!')
