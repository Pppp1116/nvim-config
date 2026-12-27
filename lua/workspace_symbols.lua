local M = {}
local api = vim.api
local method = 'workspace/symbol'

local function normalized(path)
  return vim.uv.fs_realpath(path) or vim.fs.normalize(path)
end

local function contains(root, directory)
  if type(root) ~= 'string' or root == '' then return nil end
  root = normalized(root)
  return (root == directory or vim.fs.relpath(root, directory) ~= nil) and #root or nil
end

-- Neovim 0.13 converts SymbolInformation ranges against the requesting
-- buffer, even when the location belongs to another file. Convert each
-- symbol against its own document so UTF-16 offsets remain correct.
function M.setup()
  if M.installed then return end
  local convert = vim.lsp.util.symbols_to_items
  vim.lsp.util.symbols_to_items = function(symbols, bufnr, encoding)
    local items = {}
    for _, symbol in ipairs(symbols) do
      local location = symbol.location
      if not location or location.range then
        local target = location and vim.uri.to_buf(location.uri) or bufnr
        vim.list_extend(items, convert({ symbol }, target, encoding))
      end
    end
    return items
  end
  M.installed = true
end

function M.search()
  local buf = api.nvim_get_current_buf()
  local picker = require('telescope.builtin').lsp_dynamic_workspace_symbols
  if #vim.lsp.get_clients({ bufnr = buf, method = method }) > 0 then
    picker({ bufnr = buf })
    return
  end

  -- Oil, terminal and unnamed buffers have no LSP attachment. Reuse an
  -- already-attached source from the most specific containing workspace,
  -- never an arbitrary client belonging to another project.
  local directory = require('workflows').current_directory()
  local best_buf, best_length = nil, -1
  if directory then
    directory = normalized(directory)
    for _, client in ipairs(vim.lsp.get_clients()) do
      local length = contains(client.root_dir, directory) or -1
      for _, folder in ipairs(client.workspace_folders or {}) do
        if folder.uri:match('^file:') then
          length = math.max(length, contains(vim.uri.to_fname(folder.uri), directory) or -1)
        end
      end
      if length >= 0 and length >= best_length then
        for candidate in pairs(client.attached_buffers) do
          if api.nvim_buf_is_loaded(candidate) and vim.bo[candidate].buftype == ''
            and client:supports_method(method, candidate)
            and (length > best_length or not best_buf or candidate < best_buf) then
            best_buf, best_length = candidate, length
          end
        end
      end
    end
  end
  if best_buf then
    picker({ bufnr = best_buf })
  else
    vim.notify('No workspace symbol server ready here. Open a source file in this project and wait for LSP to attach.',
      vim.log.levels.WARN)
  end
end

return M
