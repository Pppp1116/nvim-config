local M = {}
local api = vim.api
-- Use the exact Mocha values even when Catppuccin adjusts the palette for Kitty.
local colors = {
  normal = '#89b4fa',
  insert = '#cdd6f4',
  visual = '#fab387',
  select = '#a6e3a1',
  terminal = '#94e2d5',
  replace = '#f38ba8',
  command = '#f9e2af',
}
local base = '#1e1e2e'
local modes = {
  i = 'insert', v = 'visual', V = 'visual', ['\22'] = 'visual',
  s = 'select', S = 'select', ['\19'] = 'select',
  t = 'terminal', R = 'replace', r = 'replace', c = 'command',
}

local function mode()
  return modes[api.nvim_get_mode().mode:sub(1, 1)] or 'normal'
end

local function selection_color()
  return mode() == 'select' and colors.select or colors.visual
end

function M.statusline_theme()
  local theme = vim.deepcopy(require('lualine.themes.catppuccin-mocha'))
  for name, color in pairs(colors) do
    if name ~= 'select' then
      theme[name].a.bg = color
      theme[name].b.fg = color
    end
  end

  -- Lualine uses the Visual theme for Select mode as well.
  local surface = theme.visual.b.bg
  theme.visual.a = function() return { bg = selection_color(), fg = base, gui = 'bold' } end
  theme.visual.b = function() return { bg = surface, fg = selection_color() } end
  return theme
end

function M.setup()
  vim.opt.guicursor = {
    'a:blinkon0', 'n:block-ModeCursornormal', 'o:hor20-ModeCursornormal',
    'i:ver25-ModeCursorinsert', 'sm:block-ModeCursorinsert',
    'v:block-ModeCursorSelection', 've:ver25-ModeCursorSelection',
    'r:hor20-ModeCursorreplace', 't:ver25-TermCursor',
    'c:block-ModeCursorcommand', 'ci:ver25-ModeCursorcommand', 'cr:hor20-ModeCursorcommand',
  }

  local previous_selection_color
  local smear_normal_bar
  local function update_mode()
    local selection = selection_color()
    -- guicursor shares the Visual cursor with Select mode.
    if selection ~= previous_selection_color then
      api.nvim_set_hl(0, 'ModeCursorSelection', { fg = base, bg = selection })
      previous_selection_color = selection
    end

    local smear = package.loaded.smear_cursor
    if smear then
      local current = mode()
      if smear_normal_bar == nil then smear_normal_bar = smear.vertical_bar_cursor end
      smear.vertical_bar_cursor = current == 'terminal' or smear_normal_bar
      local color = colors[current]
      if smear.cursor_color ~= color then smear.cursor_color = color end
    end
  end

  local function highlights()
    for name, color in pairs(colors) do
      if name ~= 'select' and name ~= 'visual' then
        local group = name == 'terminal' and 'TermCursor' or 'ModeCursor' .. name
        api.nvim_set_hl(0, group, { fg = base, bg = color })
      end
    end
    previous_selection_color = nil
    update_mode()
  end

  local group = api.nvim_create_augroup('UserModeColors', { clear = true })
  api.nvim_create_autocmd('ColorScheme', { group = group, callback = highlights })
  api.nvim_create_autocmd('ModeChanged', { group = group, callback = update_mode })
  highlights()
end

return M
