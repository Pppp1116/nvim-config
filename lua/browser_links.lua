local M = {}

function M.open_under_cursor()
  if vim.bo.filetype == 'markdown' then
    local parser = vim.treesitter.get_parser(0, nil, { error = false })
    local row = vim.api.nvim_win_get_cursor(0)[1]
    -- Parse the inline link even if the buffer has yet to redraw.
    if parser then parser:parse({ row - 1, row }) end
  end

  -- Use the same link detection as Neovim's gx, including Markdown link labels.
  local ok, urls = pcall(vim.ui._get_urls)
  if not ok then urls = { vim.fn.expand('<cfile>') } end
  for _, url in ipairs(urls) do
    if url:lower():match('^https?://') then
      local _, err = vim.ui.open(url)
      if err then vim.notify(err, vim.log.levels.ERROR) end
      return true
    end
  end
  return false
end

return M
