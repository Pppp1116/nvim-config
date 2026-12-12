local M = {}
local api = vim.api
local selected_highlight = 'SnippetPlaceholderSelection'

local function highlights()
  api.nvim_set_hl(0, 'SnippetTabstop', { underline = true, sp = '#94e2d5' })
  api.nvim_set_hl(0, 'SnippetTabstopActive', { underline = true, sp = '#a6e3a1' })
  api.nvim_set_hl(0, selected_highlight, { fg = '#1e1e2e', bg = '#a6e3a1', bold = true })
end

local function selecting_placeholder()
  return api.nvim_get_mode().mode == 's' and vim.snippet.active()
end

function M.format_mode(mode)
  return mode == 'SELECT' and mode or mode:sub(1, 1)
end

function M.mode_color()
  if selecting_placeholder() then return selected_highlight end
end

function M.setup()
  highlights()
  local group = api.nvim_create_augroup('UserSnippetDisplay', { clear = true })
  api.nvim_create_autocmd('ColorScheme', { group = group, callback = highlights })

  local selected_win, original
  local function restore_selection()
    if selected_win and api.nvim_win_is_valid(selected_win) then
      vim.wo[selected_win].winhighlight = original
    end
    selected_win = nil
  end
  local function update_selection()
    local win = api.nvim_get_current_win()
    local selected = selecting_placeholder()
    if selected and win == selected_win then return end
    restore_selection()
    if not selected then return end

    -- Select mode uses the Visual highlight. Override it only in this window
    -- for the duration of a selected snippet placeholder.
    selected_win, original = win, vim.wo[win].winhighlight
    local mappings = vim.split(original, ',', { plain = true, trimempty = true })
    mappings = vim.tbl_filter(function(mapping) return not vim.startswith(mapping, 'Visual:') end, mappings)
    mappings[#mappings + 1] = 'Visual:' .. selected_highlight
    vim.wo[win].winhighlight = table.concat(mappings, ',')
  end
  api.nvim_create_autocmd({ 'ModeChanged', 'BufEnter', 'WinEnter' }, { group = group, callback = update_selection })
  api.nvim_create_autocmd('WinLeave', { group = group, callback = restore_selection })
  update_selection()

  vim.keymap.set('s', '<BS>', function()
    return selecting_placeholder() and '<C-g>"_c' or '<BS>'
  end, { expr = true, desc = 'Clear snippet placeholder and keep typing' })
  vim.keymap.set('s', 'jk', function()
    return selecting_placeholder() and '<Esc>' or 'jk'
  end, { expr = true, desc = 'Leave a selected snippet placeholder' })

  vim.keymap.set('i', '<Right>', function()
    if not vim.snippet.active({ direction = 1 }) then return '<Right>' end
    -- The public snippet API includes $0 when checking for another stop.
    -- Keep normal cursor movement after the last editable placeholder.
    local session = vim.snippet._session
    if not session or not session.get_dest_index or session:get_dest_index(1) == 0 then return '<Right>' end
    local _, _, end_row, end_col = unpack(session.current_tabstop:get_range())
    local row, col = unpack(api.nvim_win_get_cursor(0))
    if row == end_row + 1 and col == end_col then return '<Cmd>lua vim.snippet.jump(1)<CR>' end
    return '<Right>'
  end, { expr = true, desc = 'Move right or select the next snippet placeholder' })
end

return M
