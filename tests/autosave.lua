local temp = vim.fn.tempname()
vim.fn.mkdir(temp, 'p')
local blocked = temp .. '/blocked.txt'
local background = temp .. '/background.txt'
local writable = temp .. '/writable.txt'
vim.fn.writefile({ 'original' }, blocked)
vim.fn.writefile({ 'original' }, background)
vim.fn.writefile({ 'original' }, writable)
local notices = {}
vim.notify = function(msg, level)
  notices[#notices + 1] = { msg = msg, level = level }
end
local ok, err = xpcall(function()
  vim.cmd.edit(vim.fn.fnameescape(blocked))
  local blocked_buf = vim.api.nvim_get_current_buf()
  assert(vim.bo.swapfile, 'swap recovery was disabled')
  assert(#vim.api.nvim_get_autocmds({ event = 'SwapExists', group = 'nvim.swapfile' }) == 0,
    'Neovim automatically bypasses live swap conflicts')
  assert(vim.fn.swapname(blocked_buf):find(vim.fn.stdpath('state') .. '/swap/', 1, true) == 1,
    'the swap file is outside the state directory')
  vim.api.nvim_buf_set_lines(blocked_buf, 0, -1, false, { 'unsaved' })
  vim.bo.readonly = true
  vim.cmd('hide edit ' .. vim.fn.fnameescape(background))
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'background edit' })
  vim.cmd('hide edit ' .. vim.fn.fnameescape(writable))
  vim.api.nvim_feedkeys(vim.keycode('A changed<Esc>'), 'nx', false)
  assert(vim.fn.readfile(writable)[1] == 'original' and vim.bo.modified, 'leaving Insert mode saved the file')
  vim.api.nvim_feedkeys(vim.keycode('ajk'), 'mx', false)
  assert(vim.fn.readfile(writable)[1] == vim.api.nvim_get_current_line(), 'disk and buffer differ')
  assert(vim.fn.readfile(background)[1] == 'original', 'jk saved a background buffer')
  vim.api.nvim_feedkeys(vim.keycode(' w'), 'mx', false)
  assert(vim.fn.readfile(background)[1] == 'background edit', 'Space w skipped a modified background buffer')
  assert(vim.fn.readfile(blocked)[1] == 'original', 'read-only file was overwritten')
  assert(vim.bo[blocked_buf].modified, 'failed write discarded changes')
  assert(vim.iter(notices):any(function(n)
    return n.level == vim.log.levels.ERROR and n.msg:find('blocked.txt', 1, true)
  end), 'save did not report the failed filename')
end, debug.traceback)
vim.fn.delete(temp, 'rf')
if not ok then
  vim.api.nvim_err_writeln(err)
  vim.cmd.cquit()
end
print('jk saves the current file and Space w saves modified buffers')
vim.cmd('qa!')
