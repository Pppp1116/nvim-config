local M = {}
local disk_for_session = false

local function clean_live_swap(info)
  local passwd = vim.uv.os_get_passwd()
  return not info.error and info.dirty == 0 and type(info.pid) == 'number' and info.pid > 0
    and passwd and info.user == passwd.username and info.host == vim.uv.os_gethostname()
    and vim.uv.kill(info.pid, 0) == 0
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

      local message = ('Swap conflict: %s\nAnother local Neovim session is running (PID %d).\n'
        .. 'Swap reports no unsaved changes. Opening the disk version keeps the other swap intact.')
        :format(vim.fn.fnamemodify(info.fname, ':~:.'), info.pid)
      local choice = vim.fn.confirm(message,
        '&Open read-only\n&Edit disk version\nEdit a&ll clean conflicts this session\n&Recover\n&Quit\n&Abort\n&Details',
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
