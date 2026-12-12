local M = {}
local api = vim.api

local function is_popup(win)
  return win and api.nvim_win_is_valid(win)
    and vim.w[win].lsp_floating_bufnr ~= nil
end

local function active_popup()
  local current = api.nvim_get_current_win()
  if is_popup(current) then return current end
  -- Neovim tracks the floating preview on the source buffer, which can be
  -- shared by multiple splits. Route keys only from the popup's own split.
  local preview = vim.b.lsp_floating_preview
  if is_popup(preview) and api.nvim_win_get_config(preview).win == current then return preview end
end

function M.scroll(key)
  local count = vim.v.count > 0 and tostring(vim.v.count) or ''
  local command = count .. vim.keycode(key)
  api.nvim_win_call(active_popup() or api.nvim_get_current_win(), function()
    vim.cmd.normal({ args = { command }, bang = true })
  end)
end

function M.close()
  local win = active_popup()
  if not win then return false end

  local origin = api.nvim_win_get_config(win).win
  local focused = api.nvim_get_current_win() == win
  api.nvim_win_close(win, true)
  if focused and origin and api.nvim_win_is_valid(origin) then
    api.nvim_set_current_win(origin)
  end
  return true
end

return M
