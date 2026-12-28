-- Blink does not retrigger signature help on every closing generic. Use
-- Tree-sitter's real Rust type-argument boundaries, not a textual bracket
-- balance: comparisons and still-open enclosing calls must keep their help.
local M = {}

function M.should_close(buf, row, col)
  if col < 1 then return false end
  local line = vim.api.nvim_buf_get_lines(buf, row, row + 1, false)[1] or ''
  if line:sub(col, col) ~= '>' then return false end
  local ok, node = pcall(vim.treesitter.get_node, { bufnr = buf, pos = { row, col - 1 } })
  if not ok then return false end
  local closed = false
  while node do
    local kind = node:type()
    local _, _, last_row, last_col = node:range()
    local contains = last_row > row or (last_row == row and last_col > col)
    local last = node:child(node:child_count() - 1)
    local missing = last and last:missing()
    if kind == 'type_arguments' or kind == 'type_parameters' then
      if contains or missing then return false end
      if last_row == row and last_col == col and last and last:type() == '>' then
        closed = true
      end
    elseif closed and (kind == 'arguments' or kind == 'parameters') and (contains or missing) then
      return false
    end
    node = node:parent()
  end
  return closed
end

function M.setup()
  local group = vim.api.nvim_create_augroup('UserRustSignatureContext', { clear = true })
  vim.api.nvim_create_autocmd({ 'CursorMovedI', 'TextChangedI' }, {
    group = group,
    callback = function()
      if vim.bo.filetype ~= 'rust' or not package.loaded['blink.cmp'] then return end
      local cmp = require('blink.cmp')
      if not cmp.is_signature_visible() then return end
      local row, col = unpack(vim.api.nvim_win_get_cursor(0))
      if M.should_close(vim.api.nvim_get_current_buf(), row - 1, col) then
        cmp.hide_signature()
      end
    end,
  })
end

return M
