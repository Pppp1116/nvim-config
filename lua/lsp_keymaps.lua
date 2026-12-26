local M = {}
local api = vim.api
local buffers = {}

local function local_mapping(buf, key)
  local raw = vim.keycode(key)
  for _, mapping in ipairs(api.nvim_buf_get_keymap(buf, 'n')) do
    if mapping.lhsraw == raw then return mapping end
  end
end

local function same_mapping(left, right)
  return left and right and left.callback == right.callback and left.rhs == right.rhs
    and left.desc == right.desc and left.expr == right.expr
end

local function restore(buf, mapping)
  if not mapping then return end
  -- Restore the previous buffer-local map without loading a hidden file.
  local opts = { callback = mapping.callback, desc = mapping.desc, noremap = mapping.noremap == 1,
    silent = mapping.silent == 1, nowait = mapping.nowait == 1, expr = mapping.expr == 1,
    script = mapping.script == 1 }
  if mapping.replace_keycodes ~= nil then opts.replace_keycodes = mapping.replace_keycodes == 1 end
  api.nvim_buf_set_keymap(buf, 'n', mapping.lhs, mapping.rhs or '', opts)
end

function M.bind(buf, key, action, desc, owner, fallback)
  local entries = buffers[buf] or {}
  buffers[buf] = entries
  local entry = entries[key]
  local current = local_mapping(buf, key)
  if not entry or not same_mapping(current, entry.installed) then
    entry = { previous = current }
    entries[key] = entry
  end
  vim.keymap.set('n', key, action, { buffer = buf, desc = desc })
  entry.installed = local_mapping(buf, key)
  entry.owner, entry.fallback = owner, fallback
end

function M.detach(buf, client_id)
  -- LspDetach can fire before the client is removed from the buffer.
  vim.schedule(function()
    if not api.nvim_buf_is_valid(buf) then buffers[buf] = nil; return end
    local entries = buffers[buf]
    if not entries then return end
    local names, count = {}, 0
    for _, client in ipairs(vim.lsp.get_clients({ bufnr = buf })) do
      if client.id ~= client_id then names[client.name] = true; count = count + 1 end
    end
    local remove = {}
    for key, entry in pairs(entries) do
      if count == 0 or (entry.owner and not names[entry.owner]) then remove[#remove+1] = key end
    end
    for _, key in ipairs(remove) do
      local entry = entries[key]
      entries[key] = nil
      -- A later user/plugin mapping is not ours to delete.
      if same_mapping(local_mapping(buf, key), entry.installed) then
        vim.keymap.del('n', key, { buffer = buf })
        restore(buf, entry.previous)
        if count > 0 and entry.fallback then
          M.bind(buf, key, entry.fallback[1], entry.fallback[2])
        end
      end
    end
    if not next(entries) then buffers[buf] = nil end
  end)
end

function M.forget(buf) buffers[buf] = nil end

return M
