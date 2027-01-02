local M = {}
local api = vim.api

-- Snacks' jump schedules itself in Insert mode. Catch E325 after that mode
-- transition so a native swap choice is not followed by a Lua stack trace.
function M.confirm(picker, after)
  picker:norm(function()
    if picker.closed then return end
    local item = picker:selected({ fallback = true })[1]
    if not item then picker:close(); return end
    local path = require('snacks').picker.util.path(item)
    local target = item.buf or (path and vim.fn.bufnr(path))
    local was_loaded = target and target > 0 and api.nvim_buf_is_loaded(target)
    local ok, err = pcall(require('snacks.picker.actions').jump, picker, item, { cmd = 'edit' })
    if ok then
      if type(after) == 'function' then after() end
      return
    end
    if not tostring(err):find('E325:', 1, true) then
      vim.notify(tostring(err), vim.log.levels.ERROR)
      return
    end

    target = item.buf or (path and vim.fn.bufnr(path))
    if target and target > 0 and api.nvim_get_current_buf() == target then
      -- Read-only / edit disk / recover can open the target and still
      -- return E325. Preserve the selected buffer's recorded location.
      if item.pos and item.pos[1] > 0 then
        local row = math.min(item.pos[1], api.nvim_buf_line_count(target))
        local line = api.nvim_buf_get_lines(target, row - 1, row, false)[1] or ''
        api.nvim_win_set_cursor(0, { row, math.min(item.pos[2], #line) })
        vim.cmd('normal! zzzv')
      end
      if type(after) == 'function' then after() end
    elseif not was_loaded and target and target > 0 then
      require('swap_conflict').unload_failed_hidden(target)
    end
  end)
end

return M
