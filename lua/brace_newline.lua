local M = {}
local api = vim.api

local function literal_at(row, col)
  local ok, captures = pcall(vim.treesitter.get_captures_at_pos, 0, row, col)
  if ok then
    for _, capture in ipairs(captures) do
      if capture.capture:match('^string') or capture.capture:match('^comment') then return true end
    end
  end
  -- Fall back to the native syntax highlighter when Tree-sitter is absent.
  local syntax = vim.fn.synIDattr(vim.fn.synID(row + 1, col + 1, 1), 'name'):lower()
  return syntax:find('string', 1, true) or syntax:find('comment', 1, true)
end

function M.enter()
  if vim.fn.mode() ~= 'i' or vim.bo.buftype ~= '' or not vim.bo.modifiable then return '<CR>' end
  if vim.bo.indentexpr == '' and not vim.bo.cindent and not vim.bo.smartindent then return '<CR>' end
  local row, col = unpack(api.nvim_win_get_cursor(0))
  if api.nvim_get_current_line():sub(col, col + 1) ~= '{}' then return '<CR>' end
  -- Keep ordinary Enter for multicursor edits and snippet placeholders; the
  -- primary cursor need not be in the same context as other cursors.
  local ns = api.nvim_get_namespaces()['nvim.multicursor']
  if vim.v.cascading or (ns and #api.nvim_buf_get_extmarks(0, ns, 0, -1, {}) > 0)
    or vim.snippet.active() or literal_at(row - 1, col - 1) then return '<CR>' end
  -- Use relative Insert-mode motion so dot replay records the whole change.
  -- Both newlines use the buffer's real indentation engine, not a guessed indent.
  return '<CR><Up><End><CR>'
end

return M
