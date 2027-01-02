local M = {}
local expr = "v:lua.require'context_indent'.indentexpr()"

function M.setup_buffer(buf)
  if vim.bo[buf].indentexpr == expr then return end
  -- Preserve the filetype's built-in indentation as a fallback for broken syntax.
  vim.b[buf].user_native_indentexpr = vim.bo[buf].indentexpr
  vim.bo[buf].indentexpr = expr
end

function M.indentexpr()
  local indent = require('nvim-treesitter').indentexpr()
  -- A nonzero Tree-sitter result or a deliberate -1 remains authoritative.
  -- When a missing closer makes the entire block an ERROR node, it may
  -- report zero for a blank line even several levels deep.
  if indent ~= 0 then return indent end
  local line = vim.fn.getline(vim.v.lnum)
  -- A manually typed closer can also be misidentified as top-level in an
  -- incomplete enclosing block. Leave ordinary nonblank lines alone.
  local first = line:find('[^ \t]')
  if first and not line:sub(first, first):match('[})%]]') then return indent end
  local native = vim.b.user_native_indentexpr
  if (not native or native == '') and not vim.bo.cindent then return indent end
  local parser = vim.treesitter.get_parser(0, nil, { error = false })
  if not parser then return indent end
  local incomplete = false
  parser:for_each_tree(function(tree, lang)
    if lang ~= parser then return end
    local root = tree:root()
    if not root:has_error() then return end
    -- Do not override deliberate indentation inside a parsed string/comment.
    local row = vim.v.lnum - 1
    local node = root:descendant_for_range(row, first and first - 1 or 0, row, first and first - 1 or 0)
    while node do
      if node:type():find('string') or node:type():find('comment') then return end
      node = node:parent()
    end
    incomplete = true
  end)
  if not incomplete then return indent end
  if native and native ~= '' then return vim.fn.eval(native) end
  return vim.fn.cindent(vim.v.lnum)
end

return M
