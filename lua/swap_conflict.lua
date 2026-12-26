local M = {}
local disk_for_session = false

local function clean_live_swap(info)
  local passwd = vim.uv.os_get_passwd()
  return not info.error and info.dirty == 0 and type(info.pid) == 'number' and info.pid > 0
    and passwd and info.user == passwd.username and info.host == vim.uv.os_gethostname()
    and vim.uv.kill(info.pid, 0) == 0
end

-- An aborted hidden bufload can leave Neovim reporting the target as loaded.
-- Call only for a buffer that was not loaded before the failed operation.
-- Never unload a modified or displayed buffer, and never force the unload.
function M.unload_failed_hidden(buf)
  local api = vim.api
  if api.nvim_buf_is_valid(buf) and api.nvim_buf_is_loaded(buf) and not vim.bo[buf].modified
    and #vim.fn.win_findbuf(buf) == 0 then
    api.nvim_buf_delete(buf, { unload = true })
    return true
  end
  return false
end

function M.setup()
  local group = vim.api.nvim_create_augroup('UserSwapConflict', { clear = true })
  vim.api.nvim_create_autocmd('SwapExists', {
    group = group,
    callback = function()
      -- A dirty, stale or unrecognized swap retains the full native recovery prompt.
      local ok, info = pcall(vim.fn.swapinfo, vim.v.swapname)
      if not ok or not clean_live_swap(info) then return end
      if disk_for_session then vim.v.swapchoice = 'e'; return end

      local message = ('Swap conflict: %s\nActive local session (PID %d) | No changes recorded in swap.\n'
        .. 'Edit opens disk once; Load all applies to clean conflicts until :SwapAsk or exit.')
        :format(vim.fn.fnamemodify(info.fname, ':~:.'), info.pid)
      local choice = vim.fn.confirm(message,
        '&Open read-only\n&Edit disk\n&Load all clean\n&Recover\n&Quit\n&Abort\n&Details',
        5, 'Warning')
      if choice == 3 then
        disk_for_session = true
        vim.v.swapchoice = 'e'
      else
        vim.v.swapchoice = ({ 'o', 'e', 'e', 'r', 'q', 'a', '' })[choice] or 'q'
      end
    end,
  })
  vim.api.nvim_create_user_command('SwapAsk', function() disk_for_session = false end,
    { desc = 'Ask about each swap conflict again this session' })
end

return M
