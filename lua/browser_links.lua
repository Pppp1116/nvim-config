local M = {}

local function markdown_destination()
  local node = vim.treesitter.get_node({ ignore_injections = false })
  while node and node:type() ~= 'inline_link' do node = node:parent() end
  if not node then return end

  for child in node:iter_children() do
    if child:type() == 'link_destination' then
      return (vim.treesitter.get_node_text(child, 0):gsub('^<(.*)>$', '%1'))
    end
  end
end

local function open_markdown_file(destination)
  if not destination or destination:match('^%a[%w+.-]*:') then return false end

  local path, fragment = destination:match('^([^#]*)#(.*)$')
  local line
  if fragment then
    line = tonumber(fragment:match('^L(%d+)$') or fragment:match('^L(%d+)%-L%d+$'))
    if not line then return false end
  else
    path = destination
  end

  local current = vim.api.nvim_buf_get_name(0)
  local filename = path == '' and current
    or vim.fs.abspath(vim.uri.decode(path), { cwd = vim.fn.expand('%:p:h') })
  if filename == current then
    if line then vim.cmd("normal! m'") end
  elseif vim.fn.filereadable(filename) == 0 then
    vim.notify('Linked file not found: ' .. filename, vim.log.levels.WARN)
    return true
  else
    vim.cmd.edit(vim.fn.fnameescape(filename))
  end

  if line then
    vim.api.nvim_win_set_cursor(0, { math.max(1, math.min(line, vim.api.nvim_buf_line_count(0))), 0 })
    vim.cmd('normal! zv')
  end
  return true
end

function M.open_under_cursor()
  if vim.bo.filetype == 'markdown' then
    local parser = vim.treesitter.get_parser(0, nil, { error = false })
    local row = vim.api.nvim_win_get_cursor(0)[1]
    -- Parse the inline link even if the buffer has yet to redraw.
    if parser then
      parser:parse({ row - 1, row })
      if open_markdown_file(markdown_destination()) then return true end
    end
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
