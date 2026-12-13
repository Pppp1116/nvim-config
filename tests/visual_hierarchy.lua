local api = vim.api
local filename = vim.fn.tempname() .. '.lua'

local function highlights(expect_mocha)
  local function hl(name)
    return api.nvim_get_hl(0, { name = name, link = false })
  end
  if expect_mocha then
    local hints = hl('LspInlayHint')
    assert(hints.fg == 0x6c7087 and hints.bg == 0x2a2b3d, 'inlay hints should use Catppuccin Mocha colors')
  end
  local brackets = hl('MatchParen')
  assert(brackets.fg == 0x1e1e2e and brackets.bg == 0xfab387 and brackets.bold, 'wrong bracket highlight')
  assert(hl('SnacksIndent').fg == 0x45475a, 'wrong indent guide color')
  assert(hl('SnacksIndentScope').fg == 0x89b4fa, 'wrong scope guide color')
  for _, name in ipairs({ 'CurSearch', 'IncSearch' }) do
    local current = hl(name)
    assert(current.fg == 0x1e1e2e and current.bg == 0xf9e2af and current.bold, 'wrong current search highlight')
  end
  local search = hl('Search')
  assert(search.fg == 0xf9e2af and search.bg == 0x45475a and not search.bold, 'wrong other search highlight')
  local trailing = hl('UserTrailingWhitespace')
  assert(trailing.sp == 0xf38ba8 and trailing.underline, 'wrong trailing whitespace indicator')
  assert(hl('WinSeparator').fg == 0x7f849c, 'wrong split separator color')
  assert(vim.wo.signcolumn == 'auto:1-9', 'sign column changed')

  local normal, inactive = hl('Normal'), hl('NormalNC')
  assert(inactive.fg == normal.fg, 'inactive text has a different foreground')
  if normal.bg then
    for _, shift in ipairs({ 0, 8, 16 }) do
      local channel = bit.band(bit.rshift(normal.bg, shift), 255)
      assert(bit.band(bit.rshift(inactive.bg, shift), 255) == math.floor(channel * 0.9 + 0.5),
        'inactive background was not darkened by 10%')
    end
  end
end

vim.defer_fn(function()
  local ok, err = xpcall(function()
    highlights(true)
    vim.cmd.colorscheme('default')
    highlights()
    vim.cmd.colorscheme('catppuccin')
    highlights(true)

    vim.lsp.enable('lua_ls', false)
    vim.fn.writefile({
      'local function demo(x)',
      '    if x then',
      '        print(x)',
      '        print(x + 1)',
      '    end',
      '    return x',
      'end',
    }, filename)
    vim.cmd.edit(filename)
    local buf = api.nvim_get_current_buf()
    local left = api.nvim_get_current_win()
    vim.cmd.vsplit()
    local right = api.nvim_get_current_win()
    for _, win in ipairs({ left, right }) do api.nvim_win_set_cursor(win, { 3, 13 }) end

    local indent = require('snacks').indent
    assert(indent.enabled, 'indent guides did not start')
    assert(vim.g.snacks_animate_indent == false, 'indent guides animate')
    local scopes = {}
    local render_scope = indent.render_scope
    indent.render_scope = function(scope, state)
      scopes[state.win] = true
      return render_scope(scope, state)
    end
    for _, win in ipairs({ right, left }) do
      api.nvim_set_current_win(win)
      api.nvim_exec_autocmds('CursorMoved', { buffer = buf })
      assert(vim.wait(1000, function()
        scopes = {}
        vim.cmd('redraw!')
        return scopes[win]
      end), 'active scope was not rendered')
      assert(vim.tbl_count(scopes) == 1, 'inactive split rendered a scope')
      for _, split in ipairs({ left, right }) do
        local position = vim.fn.screenpos(split, 4, 1)
        assert(vim.fn.screenstring(position.row, position.col) == '│', 'missing indent guide')
      end
    end

    local match = vim.iter(vim.fn.getmatches()):find(function(item) return item.group == 'MatchParen' end)
    assert(match and vim.deep_equal(match.pos1, { 3, 14, 1 }) and vim.deep_equal(match.pos2, { 3, 16, 1 }),
      'matching bracket highlight covered unexpected characters')
    api.nvim_win_set_cursor(0, { 3, 8 })
    api.nvim_exec_autocmds('CursorMoved', { buffer = buf })
    assert(not vim.iter(vim.fn.getmatches()):any(function(item) return item.group == 'MatchParen' end),
      'ordinary brackets use the matching highlight')

    api.nvim_exec_autocmds('LspAttach', { group = 'UserLsp', buffer = buf, data = { client_id = -1 } })
    vim.lsp.inlay_hint.enable(true, { bufnr = buf })
    api.nvim_feedkeys(' uh', 'xt', false)
    assert(not vim.lsp.inlay_hint.is_enabled({ bufnr = buf }), 'inlay hint toggle did not disable hints')
    api.nvim_feedkeys(' uh', 'xt', false)
    assert(vim.lsp.inlay_hint.is_enabled({ bufnr = buf }), 'inlay hint toggle did not enable hints')

    api.nvim_buf_set_lines(buf, -1, -1, false, { 'one  two  ', 'one\t', '\tone' })
    vim.cmd('redraw!')
    for _, win in ipairs({ left, right }) do
      local function attr(row, col)
        local position = vim.fn.screenpos(win, row, col)
        return vim.fn.screenattr(position.row, position.col)
      end
      local trailing = attr(8, 9)
      assert(trailing > 0 and trailing == attr(8, 10) and trailing == attr(9, 4),
        'trailing spaces and tabs should use the same indicator in both splits')
      assert(trailing ~= attr(8, 4) and trailing ~= attr(10, 1),
        'internal spaces and leading tabs should keep their usual appearance')
    end
  end, debug.traceback)
  vim.fn.delete(filename)
  if not ok then
    api.nvim_err_writeln(err)
    vim.cmd.cquit()
  end
  if #api.nvim_list_uis() == 0 then print('visual highlights, active scope and inlay hint toggle passed') end
  vim.cmd('qa!')
end, 20)
