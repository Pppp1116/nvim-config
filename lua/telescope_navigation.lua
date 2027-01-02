local M = {}
local api = vim.api

local function restore_cursor(win, buf, pos)
  local function apply()
    if api.nvim_win_is_valid(win) and api.nvim_win_get_buf(win) == buf then
      api.nvim_win_set_cursor(win, pos)
    end
  end
  apply()
  -- Closing an Insert-mode prompt can move the editor cursor one byte left
  -- after the action returns. Reapply once the mode transition is complete.
  vim.schedule(apply)
end

function M.setup()
  if M.installed then return end
  local action = require('telescope.actions.set').edit
  -- This is the action implementation in the locked Telescope revision.
  -- If an update changes its representation, keep the picker usable.
  local edit = type(action) == 'table' and action._func and action._func.edit
  if type(edit) ~= 'function' then
    vim.notify_once('Telescope navigation compatibility fix needs updating', vim.log.levels.WARN)
    return
  end
  local state = require('telescope.actions.state')
  local global_state = require('telescope.state')
  -- The upstream selection is global and can outlive a closed picker.
  -- A new prompt must never open the previous picker's result.
  api.nvim_create_autocmd('User', {
    group = api.nvim_create_augroup('UserTelescopeNavigation', { clear = true }),
    pattern = 'TelescopeFindPre',
    callback = function() global_state.set_global_key('selected_entry', nil) end,
  })
  -- Keep Telescope's selection, history, split and tag-stack behavior. Its
  -- file edit currently treats quickfix-style byte columns as zero-based,
  -- and may move the origin cursor even when opening the selection fails.
  action._func.edit = function(prompt, command)
    local picker = state.get_current_picker(prompt)
    if not picker then return end
    local entry = state.get_selected_entry()
    if not entry or not picker.manager or not picker.manager:find_entry(entry) then return end
    local win = picker.original_win_id
    if not api.nvim_win_is_valid(win) then return edit(prompt, command) end
    local origin = api.nvim_win_get_buf(win)
    local position = api.nvim_win_get_cursor(win)
    local filename = entry.path or entry.filename
    local target = entry.bufnr
    if type(filename) == 'string' then
      filename = vim.fs.abspath(filename)
      filename = vim.uv.fs_realpath(filename) or filename
    else
      filename = nil
    end
    local candidate = target or (filename and vim.fn.bufnr(filename))
    local was_loaded = candidate and candidate > 0 and api.nvim_buf_is_loaded(candidate)
    local ok, err = pcall(edit, prompt, command)
    local current = api.nvim_get_current_buf()
    local name = api.nvim_buf_get_name(current)
    local selected = (target and current == target)
      or (filename and (vim.uv.fs_realpath(name) or name) == filename)
    if selected then
      local title = picker.prompt_title or ''
      local col = tonumber(entry.col)
      local row = tonumber(entry.lnum or entry.row)
      if col and row and (entry.symbol_name or title == 'Live Grep'
        or title:match('^Find Word') or title:match('^LSP ') or title == 'Quickfix' or title == 'Loclist') then
        row = math.max(1, math.min(row, api.nvim_buf_line_count(current)))
        local line = api.nvim_buf_get_lines(current, row - 1, row, false)[1] or ''
        restore_cursor(api.nvim_get_current_win(), current, { row, math.max(0, math.min(col - 1, #line)) })
        -- Cross-file changes already record an origin via BufLeave.
        -- Location pickers also need a history stop within the same file.
        if origin == current or title == 'LSP References' then
          require('navigation_history').record_picker_jump({ win = win, buf = origin, pos = position })
        end
      end
    else
      candidate = target or (filename and vim.fn.bufnr(filename))
      if not was_loaded and candidate and candidate > 0 then
        require('swap_conflict').unload_failed_hidden(candidate)
      end
      if api.nvim_win_is_valid(win) and api.nvim_win_get_buf(win) == origin then
        restore_cursor(win, origin, position)
      end
    end
    if not ok and not tostring(err):find('E325:', 1, true) then
      vim.notify(tostring(err), vim.log.levels.ERROR)
    end
  end
  M.installed = true
end

return M
