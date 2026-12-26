-- Soft-wrap prose without inserting line breaks or changing source buffers.
if vim.bo.buftype == '' and vim.bo.buflisted and vim.api.nvim_buf_get_name(0) ~= '' then
  vim.opt_local.wrap = true
  vim.opt_local.linebreak = true
  vim.b.undo_ftplugin = (vim.b.undo_ftplugin or '') .. ' | setlocal wrap< linebreak<'
end
