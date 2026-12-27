local M = {}

-- Filenames from buffers, LSP URIs and directory listings are already literal.
-- Do not expand a real filename containing $HOME or another environment variable.
function M.normalize(path)
  if path == '' then return '' end
  return vim.fs.normalize(vim.fs.abspath(path, { plain = true }), { plain = true })
end

function M.relative(base, path)
  base, path = M.normalize(base), M.normalize(path)
  if base == path then return '.' end
  local prefix = base == '/' and base or base .. '/'
  if vim.startswith(path, prefix) then return path:sub(#prefix + 1) end
end

return M
