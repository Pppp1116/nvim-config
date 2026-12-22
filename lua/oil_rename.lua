local M = {}
local api = vim.api

-- Only discard buffers created to apply a workspace edit, and only if there
-- are no unsaved changes or windows using them.
local function release_buffer(buf, previous)
  if api.nvim_buf_is_valid(buf) and not vim.bo[buf].modified
      and #vim.fn.win_findbuf(buf) == 0 then
    if not previous then
      pcall(api.nvim_buf_delete, buf, {})
    elseif not previous.loaded then
      pcall(api.nvim_buf_delete, buf, { unload = true })
    end
  end
end

function M.setup()
  local mutator = require('oil.mutator')
  local workspace = require('oil.lsp.workspace')
  local util = require('oil.util')
  local process_actions = mutator.process_actions
  local will_rename_files = workspace.will_rename_files
  local rename_buffer = util.rename_buffer
  local pending

  workspace.will_rename_files = function(moves, opts)
    if not pending or (opts and opts.apply_edits == false) then
      return will_rename_files(moves, opts)
    end
    local edits, err = will_rename_files(moves, vim.tbl_extend('force', opts or {}, { apply_edits = false }))
    if err then error('LSP file rename: ' .. vim.inspect(err), 0) end
    if not edits then return edits, err end

    local before = {}
    for _, buf in ipairs(api.nvim_list_bufs()) do
      before[buf] = { loaded = api.nvim_buf_is_loaded(buf) }
    end
    local function prepare(uri)
      if not vim.startswith(uri, 'file://') then return end
      local path = vim.uri.to_fname(uri)
      if not vim.uv.fs_stat(path) then return end
      local buf = vim.uri.to_buf(uri)
      if pending[buf] then return end
      local dest = moves[path] or path
      for old, new in pairs(moves) do
        if vim.startswith(path, old .. '/') then
          dest = new .. path:sub(#old + 1)
          break
        end
      end
      pending[buf] = { previous = before[buf], path = dest }
      -- A swap conflict can throw E325. Load every existing edit target before
      -- applying any edits so an aborted load cannot leave a partial rename.
      local ok, load_err = pcall(vim.fn.bufload, buf)
      if not ok then error(path .. ': ' .. tostring(load_err), 0) end
      pending[buf].was_modified = vim.bo[buf].modified
    end
    for _, edit in ipairs(edits) do
      for uri in pairs(edit.edit.changes or {}) do prepare(uri) end
      for _, change in ipairs(edit.edit.documentChanges or {}) do
        if change.textDocument then prepare(change.textDocument.uri) end
      end
    end
    for _, edit in ipairs(edits) do
      vim.lsp.util.apply_workspace_edit(edit.edit, edit.offset_encoding)
    end
    return edits, err
  end

  -- Oil's file move replaces loaded file buffers. Transfer dirty contents
  -- before it schedules deletion of the old buffer, which otherwise fails E89.
  util.rename_buffer = function(src, dest)
    local buf = type(src) == 'number' and src or vim.fn.bufnr(src)
    if buf > 0 and api.nvim_buf_is_loaded(buf) and vim.bo[buf].modified
        and vim.bo[buf].buftype == '' and vim.uv.fs_stat(dest) then
      local ok, err = pcall(function()
        local target = vim.fn.bufadd(dest)
        vim.fn.bufload(target)
        assert(not vim.bo[target].modified, 'destination buffer has unsaved changes')
        api.nvim_buf_set_lines(target, 0, -1, false, api.nvim_buf_get_lines(buf, 0, -1, false))
        for _, option in ipairs({ 'endofline', 'fileformat', 'bomb' }) do
          vim.bo[target][option] = vim.bo[buf][option]
        end
        vim.bo[target].modified = true
        vim.bo[buf].modified = false
      end)
      if not ok then
        vim.notify('Could not transfer unsaved changes to ' .. dest .. ': ' .. tostring(err), vim.log.levels.ERROR)
        return false
      end
    end
    return rename_buffer(src, dest)
  end

  mutator.process_actions = function(actions, callback)
    local targets = {}
    pending = targets
    local ok, err = pcall(process_actions, actions, function(action_err)
      callback(action_err)
      if action_err then return end
      -- Oil replaces buffers asynchronously. Save the edited files only once
      -- their final paths and buffers are in place, using the normal save path.
      vim.schedule(function()
        for _, entry in pairs(targets) do
          local buf = vim.fn.bufnr(entry.path)
          if buf > 0 and api.nvim_buf_is_loaded(buf) and vim.uv.fs_stat(entry.path) then
            if not entry.was_modified and vim.bo[buf].modified then
              local saved, write_err = pcall(api.nvim_buf_call, buf, function() vim.cmd.update() end)
              if not saved then
                vim.notify('Could not save ' .. entry.path .. ': ' .. tostring(write_err), vim.log.levels.ERROR)
              end
            end
            release_buffer(buf, entry.previous)
          end
        end
      end)
    end)
    pending = nil
    if not ok then
      for buf, entry in pairs(targets) do release_buffer(buf, entry.previous) end
      -- Oil's own error callback unlocks the listing and clears is_mutating().
      callback(tostring(err))
    end
  end
end

return M
