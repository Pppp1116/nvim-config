local M = {}
local installed = setmetatable({}, { __mode = 'k' })

local paths = require('literal_paths')
local api = vim.api

local function path_of(uri)
  assert(vim.startswith(uri, 'file:'), 'Workspace resource operation requires a file URI')
  return paths.normalize(vim.uri.to_fname(uri))
end

local function existing_buffer(path)
  local buf = vim.fn.bufnr(path)
  if buf > 0 and paths.normalize(api.nvim_buf_get_name(buf)) == path then return buf end
end

-- Interpret each path in the filesystem that would exist after the preceding
-- resource operations. A later text edit to a renamed directory's descendant
-- refers to its old document until the actual rename takes place.
local function lookup(path, operations)
  for index = #operations, 1, -1 do
    local op = operations[index]
    if op.kind == 'rename' then
      local relative = paths.relative(op.to, path)
      if relative then
        path = relative == '.' and op.from or op.from .. '/' .. relative
      elseif paths.relative(op.from, path) then
        return nil, nil
      end
    elseif op.kind == 'create' and op.path == path then
      return nil, { type = 'file' }
    elseif op.kind == 'delete' and paths.relative(op.path, path) then
      return nil, nil
    end
  end
  return path, vim.uv.fs_stat(path)
end

-- Reject malformed later edits before any earlier documents are modified.
local function valid_text_edits(edits)
  if not vim.islist(edits) then return false end
  local function position(value)
    return type(value) == 'table' and type(value.line) == 'number' and type(value.character) == 'number'
      and value.line >= 0 and value.character >= 0 and value.line % 1 == 0 and value.character % 1 == 0
  end
  for _, edit in ipairs(edits) do
    if type(edit) ~= 'table' or type(edit.newText) ~= 'string' or type(edit.range) ~= 'table' then return false end
    local first, last = edit.range.start, edit.range['end']
    if not position(first) or not position(last) or first.line > last.line
      or (first.line == last.line and first.character > last.character) then return false end
  end
  return true
end

local function preflight(edit)
  if type(edit) ~= 'table' then return true end
  local documents, operations, plan = {}, {}, {}
  local function add_resource(path, stat)
    if not path then return true end
    local directory = stat and stat.type == 'directory'
    local conflict = require('swap_conflict').foreign_resource_swap(path, directory)
    if conflict then return false, 'Swap conflict in ' .. conflict .. '; resolve that file before retrying.' end
    if directory then
      for _, buf in ipairs(api.nvim_list_bufs()) do
        local name = api.nvim_buf_get_name(buf)
        if api.nvim_buf_is_loaded(buf) and name ~= '' and vim.bo[buf].buftype == '' and paths.relative(path, name) then
          documents[vim.uri.from_buf(buf)] = 'resource'
        end
      end
    else
      local buf = existing_buffer(path)
      if stat or (buf and api.nvim_buf_is_loaded(buf)) then
        documents[vim.uri.from_fname(path)] = 'resource'
      end
    end
    return true
  end
  local function check_version(uri, version)
    if type(version) ~= 'number' then return true end
    local buf = vim.uri.to_buf(uri)
    local current = vim.lsp.util.buf_versions[buf]
    if current and current ~= version then
      return false, 'Stale workspace edit for ' .. vim.uri.to_fname(uri)
    end
    return true
  end
  if edit.documentChanges then
    if not vim.islist(edit.documentChanges) then return false, 'Invalid workspace document changes' end
    for _, change in ipairs(edit.documentChanges) do
      if type(change) ~= 'table' then return false, 'Invalid workspace document change' end
      if change.kind then
        local function file_uri(uri) return type(uri) == 'string' and vim.startswith(uri, 'file:') end
        if change.kind == 'rename' then
          if not file_uri(change.oldUri) or not file_uri(change.newUri) then return false, 'Invalid rename URI' end
        elseif change.kind == 'create' or change.kind == 'delete' then
          if not file_uri(change.uri) then return false, 'Invalid resource URI' end
        end
        if change.options and type(change.options) ~= 'table' then return false, 'Invalid workspace resource options' end
      elseif type(change.textDocument) ~= 'table' or type(change.textDocument.uri) ~= 'string'
        or not valid_text_edits(change.edits) then
        return false, 'Invalid workspace text edit'
      end
      local options = change.options or {}
      if change.kind == 'rename' then
        local from, to = path_of(change.oldUri), path_of(change.newUri)
        local original, stat = lookup(from, operations)
        local destination, dest_stat = lookup(to, operations)
        if not stat then return false, 'Rename source does not exist: ' .. from end
        if from ~= to and not (dest_stat and options.ignoreIfExists and not options.overwrite) then
          if stat.type == 'directory' and paths.relative(from, to) then
            return false, 'Cannot rename a directory into itself: ' .. to
          end
          if dest_stat and not options.overwrite then return false, 'Rename destination exists: ' .. to end
          local dest_buf = existing_buffer(to)
          if not options.overwrite and dest_buf and api.nvim_buf_is_loaded(dest_buf) then
            return false, 'Rename destination buffer exists: ' .. to
          end
          if dest_stat and (dest_stat.type ~= stat.type or (dest_stat.type == 'directory'
              and destination and vim.fs.dir(destination)())) then
            return false, 'Rename destination cannot be replaced: ' .. to
          end
          local ok, reason = add_resource(original, stat)
          if not ok then return false, reason end
          ok, reason = add_resource(destination, dest_stat)
          if not ok then return false, reason end
          operations[#operations + 1] = { kind = 'rename', from = from, to = to }
          local normalized = vim.deepcopy(change)
          if options.overwrite then normalized.options.ignoreIfExists = false end
          plan[#plan + 1] = normalized
        end
      elseif change.kind == 'create' then
        local path = path_of(change.uri)
        local original, stat = lookup(path, operations)
        if not (stat and options.ignoreIfExists and not options.overwrite) then
          if stat and (stat.type == 'directory' or not options.overwrite) then
            return false, 'Create destination exists: ' .. path
          end
          local ok, reason = add_resource(original, stat)
          if not ok then return false, reason end
          operations[#operations + 1] = { kind = 'create', path = path }
          local normalized = vim.deepcopy(change)
          -- Native create skips even absent destinations with this flag.
          -- The existing-file no-op was already handled above.
          if normalized.options then normalized.options.ignoreIfExists = false end
          plan[#plan + 1] = normalized
        end
      elseif change.kind == 'delete' then
        local path = path_of(change.uri)
        local original, stat = lookup(path, operations)
        if not stat and not options.ignoreIfNotExists then return false, 'Delete source does not exist: ' .. path end
        if stat then
          if stat.type == 'directory' and not options.recursive then
            return false, 'Directory delete requires recursive option: ' .. path
          end
          local ok, reason = add_resource(original, stat)
          if not ok then return false, reason end
          operations[#operations + 1] = { kind = 'delete', path = path }
          plan[#plan + 1] = change
        end
      elseif change.kind then
        return false, 'Unsupported workspace resource operation: ' .. tostring(change.kind)
      elseif change.textDocument and #change.edits > 0 then
        local uri = change.textDocument.uri
        local original, stat = uri, nil
        if vim.startswith(uri, 'file:') then
          original, stat = lookup(path_of(uri), operations)
          if original then uri = vim.uri.from_fname(original) end
        end
        if original then
          local ok, reason = check_version(uri, change.textDocument.version)
          if not ok then return false, reason end
          documents[uri] = documents[uri] or 'text'
        elseif not stat then
          return false, 'Workspace edit target was removed: ' .. change.textDocument.uri
        end
        -- All document versions were checked against the initial state.
        -- The native handler otherwise only checks the first document and
        -- can also reject a second ordered change to the same document.
        local normalized = vim.deepcopy(change)
        normalized.textDocument.version = vim.NIL
        plan[#plan + 1] = normalized
      end
    end
  else
    if edit.changes and type(edit.changes) ~= 'table' then return false, 'Invalid workspace changes' end
    for uri, edits in pairs(edit.changes or {}) do
      if type(uri) ~= 'string' or not valid_text_edits(edits) then return false, 'Invalid workspace text edit' end
      if #edits > 0 then documents[uri] = 'text' end
    end
  end
  local loaded = {}
  local function reject(reason)
    for _, buf in ipairs(loaded) do
      require('swap_conflict').unload_failed_hidden(buf)
    end
    return false, reason
  end
  for uri, kind in pairs(documents) do
    local buf = vim.uri.to_buf(uri)
    local filename = vim.uri.to_fname(uri)
    local was_loaded = api.nvim_buf_is_loaded(buf)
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
    if not api.nvim_buf_is_loaded(buf) or vim.bo[buf].readonly or not vim.bo[buf].modifiable
      or ((kind == 'resource' or not was_loaded) and vim.bo[buf].modified) then
      return reject('Cannot safely edit ' .. filename .. '; resolve that buffer before retrying.')
    end
  end
  return true, nil, edit.documentChanges and plan or nil
end

-- Code actions and Rust-specific commands call the utility directly, without
-- passing through the client's rename/applyEdit handlers. Throw on failure
-- so a code action's follow-up command cannot run after a rejected edit.
function M.setup()
  if M.installed then return end
  local apply = vim.lsp.util.apply_workspace_edit
  vim.lsp.util.apply_workspace_edit = function(edit, encoding)
    local ok, reason, plan = preflight(edit)
    if not ok then error(reason, 0) end
    if not plan then return apply(edit, encoding) end
    for _, change in ipairs(plan) do
      apply({ documentChanges = { change }, changeAnnotations = edit.changeAnnotations }, encoding)
      if change.kind == 'rename' then
        if vim.uv.fs_stat(path_of(change.oldUri)) or not vim.uv.fs_stat(path_of(change.newUri)) then
          error('Workspace rename did not complete: ' .. path_of(change.oldUri), 0)
        end
      elseif change.kind == 'create' then
        local path = path_of(change.uri)
        if not vim.uv.fs_stat(path) then error('Workspace create did not complete: ' .. path, 0) end
        local buf = existing_buffer(path)
        if buf and api.nvim_buf_is_loaded(buf) then
          -- A create with overwrite resets the document. Refresh an existing
          -- clean buffer before applying subsequent edits against the new file.
          api.nvim_buf_call(buf, function() vim.cmd.edit({ bang = true }) end)
        end
      end
    end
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
