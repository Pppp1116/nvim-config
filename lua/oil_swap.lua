local M = {}

function M.setup()
  if M.installed then return end
  local mutator = require('oil.mutator')
  local helpers = require('oil.lsp.helpers')
  local workspace = require('oil.lsp.workspace')
  local original = mutator.process_actions
  local original_will = helpers.will_perform_file_operations
  local failure = {}

  -- Oil requests and applies edits before starting its filesystem operations.
  -- Ask the same servers for the same edits, but load every affected document
  -- first: an E325 in a later document must not leave earlier imports changed.
  local function prepare(actions)
    local pending = {}
    local methods = {}
    for _, name in ipairs({ 'will_create_files', 'will_delete_files', 'will_rename_files' }) do
      local request = workspace[name]
      methods[name] = request
      workspace[name] = function(files, options)
        local edits, err = request(files, vim.tbl_extend('force', options or {}, { apply_edits = false }))
        vim.list_extend(pending, edits or {})
        return edits, err
      end
    end
    local ok, completed = pcall(original_will, actions)
    for name, request in pairs(methods) do workspace[name] = request end
    if not ok then error(completed, 0) end

    local seen = {}
    local function load(uri)
      if seen[uri] then return end
      seen[uri] = true
      local buf = (vim.uri and vim.uri.to_buf or vim.uri_to_bufnr)(uri)
      local was_loaded = vim.api.nvim_buf_is_loaded(buf)
      if not was_loaded then
        local loaded, err = pcall(vim.fn.bufload, buf)
        if not loaded then
          if not tostring(err):find('E325:', 1, true) then error(err, 0) end
          -- Failed hidden loads can leave Neovim reporting the buffer as
          -- loaded. Unload only an unmodified, hidden buffer we just tried
          -- to load; otherwise a second attempt could bypass the swap.
          if vim.api.nvim_buf_is_loaded(buf) and not vim.bo[buf].modified
            and #vim.fn.win_findbuf(buf) == 0 then
            vim.api.nvim_buf_delete(buf, { unload = true })
          end
          failure.message = 'Swap conflict in ' .. vim.uri_to_fname(uri) .. '; open that file and resolve it before retrying.'
          error(failure, 0)
        end
      end
      if not vim.api.nvim_buf_is_loaded(buf) or vim.bo[buf].readonly or not vim.bo[buf].modifiable
        or (not was_loaded and vim.bo[buf].modified) then
        failure.message = 'Cannot safely edit ' .. vim.uri_to_fname(uri) .. '; resolve its buffer before retrying.'
        error(failure, 0)
      end
    end

    -- Resource operations may create/rename a path that later text edits
    -- reference. Preloading those paths would change LSP ordering semantics.
    -- Do not attempt a partially applied workspace transaction.
    for _, item in ipairs(pending) do
      for _, change in ipairs(item.edit.documentChanges or {}) do
        if change.kind then
          failure.message = 'LSP returned a resource operation; cannot safely combine it with this Oil operation.'
          error(failure, 0)
        end
      end
    end
    for _, item in ipairs(pending) do
      local edit = item.edit
      if edit.documentChanges then
        for _, change in ipairs(edit.documentChanges) do
          if change.textDocument and #change.edits > 0 then load(change.textDocument.uri) end
        end
      else
        for uri, edits in pairs(edit.changes or {}) do
          if #edits > 0 then load(uri) end
        end
      end
    end
    for _, item in ipairs(pending) do
      vim.lsp.util.apply_workspace_edit(item.edit, item.offset_encoding)
    end
    return completed
  end

  mutator.process_actions = function(actions, cb)
    helpers.will_perform_file_operations = prepare
    local ok, err = pcall(original, actions, cb)
    helpers.will_perform_file_operations = original_will
    if not ok then
      if err ~= failure then error(err, 0) end
      -- Use Oil's normal error callback to unlock and refresh its buffers.
      vim.api.nvim_exec_autocmds('User', {
        pattern = 'OilActionsPost', modeline = false, data = { err = failure.message, actions = actions },
      })
      cb(failure.message)
    end
  end
  M.installed = true
end

return M
