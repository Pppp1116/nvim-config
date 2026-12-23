local api = vim.api
local filename = vim.fn.tempname() .. '.lua'

local function highlights(expect_mocha)
  local function hl(name)
    return api.nvim_get_hl(0, { name = name, link = false })
  end
  if expect_mocha then
    local mocha = require('catppuccin.palettes').get_palette('mocha')
    local colors = require('catppuccin.utils.colors')
    assert(mocha.base == '#1b1d25', 'wrong charcoal background palette')
    assert(hl('Normal').bg == 0x1b1d25, 'wrong editor background')
    local function rgb(hex)
      return tonumber(hex:sub(2), 16)
    end
    for kind, color in pairs({ Error = mocha.red, Warn = '#d4b68a',
      Info = mocha.sky, Hint = mocha.overlay1 }) do
      local virtual = hl('DiagnosticVirtualText' .. kind)
      assert(virtual.fg == rgb(color) and not virtual.bg and not virtual.italic,
        'diagnostic message color or style: ' .. kind)
      assert(hl('DiagnosticSign' .. kind).fg == rgb(color), 'diagnostic sign: ' .. kind)
      local under = hl('DiagnosticUnderline' .. kind)
      assert(under.sp == rgb(color) and (under.underline or under.undercurl),
        'diagnostic underline: ' .. kind)
    end
    local hints = hl('LspInlayHint')
    assert(hints.fg == rgb(mocha.overlay0) and hints.bg == nil,
      'inlay hints should use the muted Mocha foreground without a background')
    assert(hl('UserParameterInlayHint').fg == rgb(mocha.overlay0), 'parameter hint color')
    assert(hl('UserTypeInlayHint').fg == rgb(mocha.overlay1), 'type hint color')
    assert(hl('@variable.parameter').fg == rgb(mocha.text), 'parameter name color')
    assert(hl('@lsp.type.parameter').fg == rgb(mocha.text), 'semantic parameter name color')
    assert(hl('@variable.member').fg == rgb(mocha.text), 'member name color')
    assert(hl('@lsp.type.property').fg == rgb(mocha.text), 'semantic member name color')
    assert(hl('@punctuation.bracket').fg == rgb(mocha.overlay1), 'bracket color')
    assert(hl('@comment').fg == rgb(mocha.overlay1) and hl('@comment').italic, 'comment style')
    assert(hl('@operator').fg == rgb(mocha.overlay2), 'operator color')
    for _, name in ipairs({ '@keyword', '@keyword.function', '@keyword.conditional', '@keyword.modifier' }) do
      local keyword = hl(name)
      assert(keyword.fg == 0x9cace7 and not keyword.bold, 'keyword color or weight: ' .. name)
    end
    for group, color in pairs({
      ['@type'] = mocha.subtext1, ['@module'] = mocha.overlay2,
      ['@function'] = mocha.blue, ['@constant'] = mocha.peach,
    }) do
      assert(hl(group).fg == rgb(color), 'focus color: ' .. group)
    end
    local brackets = hl('MatchParen')
    assert(brackets.fg == rgb(mocha.peach) and brackets.bg == rgb(colors.darken(mocha.surface1, 0.70, mocha.base))
      and brackets.bold, 'matching brackets should use Catppuccin Mocha colors')
  end
  for _, name in ipairs({ 'LspInlayHint', 'UserParameterInlayHint', 'UserTypeInlayHint' }) do
    assert(hl(name).bg == nil, 'inlay hints must inherit the background after colorscheme changes')
  end
  for _, name in ipairs({ 'CurSearch', 'IncSearch' }) do
    local current = hl(name)
    assert(current.fg == 0x1e1e2e and current.bg == 0xf9e2af and current.bold, 'wrong current search highlight')
  end
  local search = hl('Search')
  assert(search.fg == 0xf9e2af and search.bg == 0x45475a and not search.bold, 'wrong other search highlight')
  local trailing = hl('UserTrailingWhitespace')
  assert(trailing.sp == 0xf38ba8 and trailing.underline, 'wrong trailing whitespace indicator')
  assert(hl('WinSeparator').fg == 0x7f849c, 'wrong split separator color')
  assert(vim.wo.signcolumn == 'yes:2', 'sign column should reserve two slots')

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
    api.nvim_win_set_cursor(right, { 3, 13 })
    api.nvim_exec_autocmds('CursorMoved', { buffer = buf })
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

    api.nvim_buf_set_lines(buf, -1, -1, false, { 'one  two  ', 'one\t', '\tone', '    ', '\t' })
    vim.cmd('redraw!')
    for _, win in ipairs({ left, right }) do
      local indent = vim.fn.screenpos(win, 4, 1)
      assert(vim.fn.screenstring(indent.row, indent.col) == ' ', 'leading whitespace should render as a space')
      local function attr(row, col)
        local position = vim.fn.screenpos(win, row, col)
        return vim.fn.screenattr(position.row, position.col)
      end
      local trailing = attr(8, 9)
      assert(trailing > 0 and trailing == attr(8, 10) and trailing == attr(9, 4),
        'trailing spaces and tabs should use the same indicator in both splits')
      assert(trailing ~= attr(8, 4) and trailing ~= attr(10, 1),
        'internal spaces and leading tabs should keep their usual appearance')
      assert(trailing ~= attr(11, 1) and trailing ~= attr(11, 4) and trailing ~= attr(12, 1),
        'indentation-only lines should keep their usual appearance')
    end
  end, debug.traceback)
  vim.fn.delete(filename)
  if not ok then
    api.nvim_err_writeln(err)
    vim.cmd.cquit()
  end
  if #api.nvim_list_uis() == 0 then print('visual highlights and inlay hint toggle passed') end
  vim.cmd('qa!')
end, 20)
