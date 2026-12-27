local M = {}
local installed = setmetatable({}, { __mode = 'k' })

-- A workspace edit can touch several files. The native handler
-- applies them one at a time; a swap conflict in a later file must not
-- leave the first few files modified or the failed buffer loaded.
local function preflight(edit)
  if type(edit) ~= 'table' then return true end
  local documents, introduced = {}, {}
  local function add_resource(uri)
    if introduced[uri] then return end
    local filename = vim.uri.to_fname(uri)
    local stat = vim.uv.fs_stat(filename)
    if stat and stat.type == 'directory' then
      -- Directory operations can also affect open descendant files.
      for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        local name = vim.api.nvim_buf_get_name(buf)
        if name ~= '' and vim.fs.relpath(filename, name) then
          documents[vim.uri.from_buf(buf)] = 'resource'
        end
      end
    elseif stat or vim.fn.bufnr(filename) > 0 then
      documents[uri] = 'resource'
    end
  end
  if edit.documentChanges then
    for _, change in ipairs(edit.documentChanges) do
      -- Check existing resources and text targets before mutation. Files
      -- introduced by an earlier operation must be loaded in protocol order.
      if change.kind == 'rename' then
        add_resource(change.oldUri)
        add_resource(change.newUri)
        introduced[change.newUri] = true
      elseif change.kind == 'create' then
        add_resource(change.uri)
        introduced[change.uri] = true
      elseif change.kind == 'delete' then
        add_resource(change.uri)
      elseif change.kind then
        return false, 'Unsupported workspace resource operation: ' .. tostring(change.kind)
      elseif change.textDocument and #change.edits > 0 then
        local uri = change.textDocument.uri
        if not introduced[uri] then documents[uri] = documents[uri] or 'text' end
      end
    end
  else
    for uri, edits in pairs(edit.changes or {}) do
      if #edits > 0 then documents[uri] = 'text' end
    end
  end
  local uri_api = vim.uri
  local loaded = {}
  local function reject(reason)
    for _, buf in ipairs(loaded) do
      require('swap_conflict').unload_failed_hidden(buf)
    end
    return false, reason
  end
  for uri, kind in pairs(documents) do
    local buf = uri_api.to_buf(uri)
    local filename = uri_api.to_fname(uri)
    local was_loaded = vim.api.nvim_buf_is_loaded(buf)
    if not was_loaded then
      loaded[#loaded + 1] = buf
      local ok, err = pcall(vim.fn.bufload, buf)
      if not ok then
        if tostring(err):find('E325:', 1, true) then
          return reject('Swap conflict in ' .. filename .. '; resolve that file before retrying.')
        end
        return reject('Could not load ' .. filename .. ': ' .. tostring(err))
      end
    end
    if not vim.api.nvim_buf_is_loaded(buf) or vim.bo[buf].readonly or not vim.bo[buf].modifiable
      or ((kind == 'resource' or not was_loaded) and vim.bo[buf].modified) then
      return reject('Cannot safely edit ' .. filename .. '; resolve that buffer before retrying.')
    end
  end
  return true
end

-- Code actions and Rust-specific commands call the utility directly, without
-- passing through the client's rename/applyEdit handlers. Throw on failure
-- so a code action's follow-up command cannot run after a rejected edit.
function M.setup()
  if M.installed then return end
  local apply = vim.lsp.util.apply_workspace_edit
  vim.lsp.util.apply_workspace_edit = function(edit, encoding)
    local ok, reason = preflight(edit)
    if not ok then error(reason, 0) end
    return apply(edit, encoding)
  end
  M.installed = true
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
