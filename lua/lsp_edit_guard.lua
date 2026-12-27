local M = {}
local installed = setmetatable({}, { __mode = 'k' })

-- A text-only workspace edit can touch several files. The native handler
-- applies them one at a time; a swap conflict in a later file must not
-- leave the first few files modified or the failed buffer loaded.
local function preflight(edit)
  if type(edit) ~= 'table' then return true end
  local documents = {}
  if edit.documentChanges then
    for _, change in ipairs(edit.documentChanges) do
      -- Resource operations may rename or create a later text-edit target.
      -- Leave their ordered semantics to Neovim rather than preloading
      -- paths which may not exist yet.
      if change.kind then return true end
      if change.textDocument and #change.edits > 0 then documents[change.textDocument.uri] = true end
    end
  else
    for uri, edits in pairs(edit.changes or {}) do
      if #edits > 0 then documents[uri] = true end
    end
  end
  local uri_api = vim.uri or { to_buf = vim.uri_to_bufnr, to_fname = vim.uri_to_fname }
  for uri in pairs(documents) do
    local buf = uri_api.to_buf(uri)
    local filename = uri_api.to_fname(uri)
    local was_loaded = vim.api.nvim_buf_is_loaded(buf)
    if not was_loaded then
      local ok, err = pcall(vim.fn.bufload, buf)
      if not ok then
        require('swap_conflict').unload_failed_hidden(buf)
        if tostring(err):find('E325:', 1, true) then
          return false, 'Swap conflict in ' .. filename .. '; resolve that file before retrying.'
        end
        return false, 'Could not load ' .. filename .. ': ' .. tostring(err)
      end
    end
    if not vim.api.nvim_buf_is_loaded(buf) or vim.bo[buf].readonly or not vim.bo[buf].modifiable
      or (not was_loaded and vim.bo[buf].modified) then
      return false, 'Cannot safely edit ' .. filename .. '; resolve that buffer before retrying.'
    end
  end
  return true
end

function M.attach(client)
  if installed[client] then return end
  installed[client] = true
  -- Copy the client table: never replace Neovim's global handlers, or mutate
  -- a language-server configuration table shared with future clients.
  local handlers = vim.tbl_extend('force', {}, client.handlers or {})
  local rename = handlers['textDocument/rename'] or vim.lsp.handlers['textDocument/rename']
  local apply = handlers['workspace/applyEdit'] or vim.lsp.handlers['workspace/applyEdit']
  handlers['textDocument/rename'] = function(err, result, ...)
    if not err and result then
      local ok, reason = preflight(result)
      if not ok then vim.notify('Rename canceled: ' .. reason, vim.log.levels.WARN); return end
    end
    return rename(err, result, ...)
  end
  handlers['workspace/applyEdit'] = function(err, params, ...)
    if not err and params then
      local ok, reason = preflight(params.edit)
      if not ok then
        vim.notify('Workspace edit canceled: ' .. reason, vim.log.levels.WARN)
        return { applied = false, failureReason = reason }
      end
    end
    return apply(err, params, ...)
  end
  client.handlers = handlers
end

return M
