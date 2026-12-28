local M = {}
local literal_paths = require('literal_paths')

local paths = {}
local context_clients = {}
local winbar = "%!v:lua.require'ui'.winbar()"
local oil_groups = {
  'OilDir', 'OilDirIcon', 'OilFile', 'OilHidden', 'OilDirHidden', 'OilFileHidden',
  'OilLink', 'OilLinkTarget', 'OilOrphanLink', 'OilOrphanLinkTarget', 'OilSocket',
  'LineNr', 'CursorLineNr', 'CursorLine',
  'MiniIconsAzure', 'MiniIconsBlue', 'MiniIconsCyan', 'MiniIconsGreen', 'MiniIconsGrey',
  'MiniIconsOrange', 'MiniIconsPurple', 'MiniIconsRed', 'MiniIconsYellow',
}

function M.oil_winhighlight()
  local mappings = {}
  for _, group in ipairs(oil_groups) do
    mappings[#mappings + 1] = group .. ':UserOil' .. group
  end
  return table.concat(mappings, ',')
end

local context_kinds = { [2] = true, [3] = true, [4] = true, [5] = true,
  [6] = true, [9] = true, [10] = true, [11] = true, [12] = true, [23] = true }

local function source_buffer(win)
  if not vim.api.nvim_win_is_valid(win) or vim.api.nvim_win_get_config(win).relative ~= '' then return nil end
  local buf = vim.api.nvim_win_get_buf(win)
  local name = vim.api.nvim_buf_get_name(buf)
  if vim.bo[buf].buftype ~= '' or name == '' or name:find('://', 1, true)
    or vim.bo[buf].filetype == 'oil' then return nil end
  return buf, name
end

local function display_path(win, buf, name)
  local cached = paths[buf]
  if cached and cached.name == name and cached.root then return cached.path end
  local tabnr, winnr = unpack(vim.fn.win_id2tabwin(win))
  local cwd = vim.fn.getcwd(winnr, tabnr)
  if cached and cached.name == name and cached.cwd == cwd then return cached.path end
  -- Cache the repository-root lookup even when no root exists, while allowing each
  -- split's local directory to determine the non-repository relative path.
  local root
  if cached and cached.name == name then root = cached.root end
  if root == nil then root = vim.fs.root(name, { { '.git', '.sl' } }) or false end
  local relative = literal_paths.relative(root or cwd, name)
  local path = relative or vim.fn.fnamemodify(name, ':t')
  paths[buf] = { name = name, path = path, cwd = cwd, root = root }
  return path
end

local function shorten_left(value, limit)
  if limit <= 0 then return '' end
  if vim.fn.strdisplaywidth(value) <= limit then return value end
  if limit == 1 then return '…' end
  while vim.fn.strdisplaywidth(value) > limit - 1 do
    value = vim.fn.strcharpart(value, 1)
  end
  return '…' .. value
end

local function shorten_right(value, limit)
  if limit <= 0 then return '' end
  if vim.fn.strdisplaywidth(value) <= limit then return value end
  if limit == 1 then return '…' end
  while vim.fn.strdisplaywidth(value) > limit - 1 do
    value = vim.fn.strcharpart(value, 0, vim.fn.strchars(value) - 1)
  end
  return value .. '…'
end

function M.attach_context(client, buf)
  local navic = require('nvim-navic')
  local previous = context_clients[buf]
  -- Navic's public is_available reports its old attachment even after the
  -- server stops. Reattach on a new instance of the same symbol provider.
  if not navic.is_available(buf) or (previous and previous.name == client.name
      and (previous.id ~= client.id or not previous.active)) then
    navic.attach(client, buf)
    context_clients[buf] = { id = client.id, name = client.name, active = true }
  end
end

function M.detach_context(buf, client_id)
  local previous = context_clients[buf]
  if previous and previous.id == client_id then previous.active = false end
end

local function context_for(win, buf)
  -- Navic exposes one context per buffer. An inactive split can show a different
  -- cursor in that buffer, so show its path until the window becomes active.
  if win ~= vim.api.nvim_get_current_win() then return '' end
  local client = context_clients[buf]
  if client and not client.active then return '' end
  local navic = require('nvim-navic')
  if not navic.is_available(buf) then return '' end
  local names = {}
  for _, item in ipairs(navic.get_data(buf) or {}) do
    if context_kinds[item.kind] then names[#names + 1] = item.name:gsub('[\r\n]', ' ') end
  end
  return table.concat(names, ' > ')
end

local function fit_context(value, limit)
  if value == '' or limit <= 0 then return '' end
  local parts = vim.split(value, ' > ', { plain = true })
  local result = shorten_right(parts[#parts], limit)
  for index = #parts - 1, 1, -1 do
    local candidate = parts[index] .. ' > ' .. result
    if vim.fn.strdisplaywidth(candidate) > limit then break end
    result = candidate
  end
  return result
end

local function escape(value)
  return value:gsub('%%', '%%%%')
end

local function oil_path(win, buf)
  local name = vim.api.nvim_buf_get_name(buf)
  local tabnr, winnr = unpack(vim.fn.win_id2tabwin(win))
  local cwd = vim.fn.getcwd(winnr, tabnr)
  local cached = paths[buf]
  if cached and cached.name == name and cached.cwd == cwd then return cached.path end
  local dir = require('oil').get_current_dir(buf)
  local path = name
  if dir then
    dir = literal_paths.normalize(dir)
    local base = vim.fs.root(dir, { { '.git', '.sl' } }) or cwd
    local relative = literal_paths.relative(base, dir)
    if relative then
      local root = vim.fn.fnamemodify(base, ':t')
      path = (root ~= '' and root .. '/' or '/') .. (relative == '.' and '' or relative)
    else
      path = vim.fn.fnamemodify(dir, ':~')
    end
    if not vim.endswith(path, '/') then path = path .. '/' end
  end
  -- Cache by directory buffer name, like the source winbar.
  paths[buf] = { name = name, path = path, cwd = cwd }
  return path
end

function M.winbar()
  local win = vim.g.statusline_winid or vim.api.nvim_get_current_win()
  if not vim.api.nvim_win_is_valid(win) then return '' end
  local current_buf = vim.api.nvim_win_get_buf(win)
  if vim.bo[current_buf].filetype == 'oil' then
    local width = vim.api.nvim_win_get_width(win) - 2
    if width <= 0 then return '' end
    return '%#UserWinBarPath# ' .. escape(shorten_left(oil_path(win, current_buf), width)) .. ' '
  end
  local buf, name = source_buffer(win)
  if not buf then return '' end
  local path = display_path(win, buf, name)
  local width = vim.api.nvim_win_get_width(win) - 2
  if width <= 0 then return '' end
  local context = context_for(win, buf)
  local separator = ' > '
  local context_limit = math.min(math.floor(width * 0.5),
    width - math.min(vim.fn.strdisplaywidth(vim.fn.fnamemodify(name, ':t')), width) - #separator)
  context = fit_context(context, context_limit)
  if context == '' then return '%#UserWinBarPath# ' .. escape(shorten_left(path, width)) .. ' ' end
  path = shorten_left(path, width - vim.fn.strdisplaywidth(context) - #separator)
  return '%#UserWinBarPath# ' .. escape(path) .. '%#UserWinBarSeparator# > '
    .. '%#UserWinBarContext#' .. escape(context) .. ' '
end

local function highlights()
  local palette = require('catppuccin.palettes').get_palette('mocha')
  vim.api.nvim_set_hl(0, 'UserWinBarPath', { fg = palette.text, bg = palette.mantle })
  vim.api.nvim_set_hl(0, 'UserWinBarSeparator', { fg = palette.overlay1, bg = palette.mantle })
  vim.api.nvim_set_hl(0, 'UserWinBarContext', { fg = palette.subtext1, bg = palette.mantle })

  -- Use window-local mappings so file icons elsewhere keep their own colors.
  local oil_colors = {
    OilDir = palette.blue, OilDirIcon = palette.overlay1, OilFile = palette.text,
    OilHidden = palette.overlay1, OilDirHidden = palette.overlay2, OilFileHidden = palette.overlay1,
    OilLink = palette.subtext1, OilLinkTarget = palette.overlay1,
    OilOrphanLink = palette.red, OilOrphanLinkTarget = palette.red, OilSocket = palette.teal,
    LineNr = palette.surface2, CursorLineNr = '#9cace7',
  }
  for _, name in ipairs(oil_groups) do
    local value = { fg = oil_colors[name] or palette.overlay1 }
    if name == 'CursorLine' then value = { bg = palette.surface0 } end
    if vim.g.colors_name ~= 'catppuccin-mocha' then value = { link = name } end
    vim.api.nvim_set_hl(0, 'UserOil' .. name, value)
  end

  local mocha = require('catppuccin.palettes.mocha')
  vim.api.nvim_set_hl(0, 'CurSearch', { fg = mocha.base, bg = mocha.yellow, bold = true })
  vim.api.nvim_set_hl(0, 'IncSearch', { link = 'CurSearch' })
  vim.api.nvim_set_hl(0, 'Search', { fg = mocha.yellow, bg = mocha.surface1 })
  vim.api.nvim_set_hl(0, 'UserTrailingWhitespace', { sp = mocha.red, underline = true })
  vim.api.nvim_set_hl(0, 'WinSeparator', { fg = mocha.overlay1 })

  -- Inlay hints are annotations, not highlighted editable text.
  local hint = vim.api.nvim_get_hl(0, { name = 'LspInlayHint', link = false })
  hint.bg = nil
  vim.api.nvim_set_hl(0, 'LspInlayHint', hint)

  if vim.g.colors_name == 'catppuccin-mocha' then
    -- Search matches share the Focus keyword color; directory context is quiet.
    -- Keep symbol and path colors on the selected row. A cool background
    -- and the existing icy caret distinguish selection without bold text.
    vim.api.nvim_set_hl(0, 'TelescopeSelection', { bg = '#30384a' })
    vim.api.nvim_set_hl(0, 'TelescopeSelectionCaret', { fg = '#9cace7', bg = '#30384a' })
    vim.api.nvim_set_hl(0, 'TelescopePromptPrefix', { fg = '#9cace7' })
    vim.api.nvim_set_hl(0, 'TelescopeMatching', { fg = '#9cace7' })
    vim.api.nvim_set_hl(0, 'TelescopeResultsComment', { fg = palette.overlay1 })

    -- Keep diagnostic messages visible without tinted blocks or italics.
    -- A single marked delimiter, never an underline or tinted inline message.
    vim.api.nvim_set_hl(0, 'UserUnclosedDelimiter', { fg = palette.red, bg = '#56323d' })
    local diagnostic_colors = { Error = palette.red, Warn = '#d4b68a',
      Info = palette.sky, Hint = palette.overlay1 }
    for kind, color in pairs(diagnostic_colors) do
      vim.api.nvim_set_hl(0, 'DiagnosticVirtualText' .. kind, { fg = color })
      vim.api.nvim_set_hl(0, 'DiagnosticVirtualLines' .. kind, { fg = color })
      vim.api.nvim_set_hl(0, 'DiagnosticSign' .. kind, { fg = color })
      local underline = vim.api.nvim_get_hl(0, { name = 'DiagnosticUnderline' .. kind, link = false })
      underline.sp = color
      vim.api.nvim_set_hl(0, 'DiagnosticUnderline' .. kind, underline)
    end

    -- Focus palette: use color for roles, not every individual token.
    local focus = {
      ['@keyword'] = '#9cace7',
      ['@type'] = palette.subtext1,
      ['@module'] = palette.overlay2,
      ['@variable'] = palette.text,
      ['@constant'] = palette.peach,
      ['@function'] = palette.blue,
      ['@punctuation'] = palette.overlay1,
      ['@operator'] = palette.overlay2,
    }
    -- Apply to Catppuccin's explicit subgroups (including Rust-specific
    -- captures), rather than leaving a more colorful child group in place.
    for group in pairs(vim.api.nvim_get_hl(0, {})) do
      local color = focus[group:match('^(@[^%.]+)')]
      if color then vim.api.nvim_set_hl(0, group, { fg = color }) end
    end
    for group, color in pairs(focus) do
      vim.api.nvim_set_hl(0, group, { fg = color })
    end
    vim.api.nvim_set_hl(0, '@comment', { fg = palette.overlay1, italic = true })
    vim.api.nvim_set_hl(0, '@lsp.type.parameter', { link = '@variable.parameter' })
    vim.api.nvim_set_hl(0, '@lsp.type.property', { link = '@variable.member' })
    vim.api.nvim_set_hl(0, 'UserParameterInlayHint', { fg = palette.overlay0 })
    vim.api.nvim_set_hl(0, 'UserTypeInlayHint', { fg = palette.overlay1 })
  else
    vim.api.nvim_set_hl(0, 'UserParameterInlayHint', { link = 'LspInlayHint' })
    vim.api.nvim_set_hl(0, 'UserTypeInlayHint', { link = 'LspInlayHint' })
  end

  local normal = vim.api.nvim_get_hl(0, { name = 'Normal', link = false })
  if normal.bg then
    -- NormalNC shades background cells only and leaves syntax colors intact.
    local background = ('#%06x'):format(normal.bg)
    normal.bg = require('catppuccin.utils.colors').blend(background, '#000000', 0.9)
    vim.api.nvim_set_hl(0, 'NormalNC', normal)
  end
end

function M.setup()
  highlights()
  local group = vim.api.nvim_create_augroup('UserWinbar', { clear = true })
  vim.api.nvim_create_autocmd('ColorScheme', { group = group, callback = highlights })
  local function update_window()
    local win = vim.api.nvim_get_current_win()
    local is_oil = vim.bo.filetype == 'oil' and vim.api.nvim_win_get_config(win).relative == ''
    local desired = (is_oil or source_buffer(win)) and winbar or ''
    if vim.wo[win].winbar ~= desired then vim.wo[win].winbar = desired end
    local trailing = vim.w[win].trailing_whitespace_match
    if vim.bo.buftype == '' and vim.bo.filetype ~= 'oil' then
      if not trailing then
        vim.w[win].trailing_whitespace_match = vim.fn.matchadd('UserTrailingWhitespace', [[\S\zs\s\+$]], -1)
      end
    elseif trailing then
      pcall(vim.fn.matchdelete, trailing)
      vim.w[win].trailing_whitespace_match = nil
    end
  end
  vim.api.nvim_create_autocmd({ 'BufWinEnter', 'WinEnter', 'FileType', 'TermOpen' }, {
    group = group, callback = update_window,
  })
  vim.api.nvim_create_autocmd('BufDelete', {
    group = group, callback = function(event) paths[event.buf] = nil end,
  })
  vim.api.nvim_create_autocmd('BufWipeout', {
    group = group, callback = function(event) context_clients[event.buf] = nil end,
  })
  vim.api.nvim_create_autocmd('DirChanged', {
    group = group, callback = function() paths = {} end,
  })
  update_window()
end

return M
