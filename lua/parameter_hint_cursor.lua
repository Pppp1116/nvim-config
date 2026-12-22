-- Neovim does not expose per-kind inlay hint gravity as a setting.
-- Keep its native LSP lifecycle and change only how it groups/draws hints.
local M = {}

local function replace_once(source, old, new)
  local first, last = source:find(old, 1, true)
  if not first or source:find(old, last + 1, true) then return nil end
  return source:sub(1, first - 1) .. new .. source:sub(last + 1)
end

function M.patch(source)
  -- 0.13 moved state and namespaces into each LSP client's capability.
  -- These are the only two renderer layouts we know how to patch.
  local args = source:find('api.nvim_buf_set_extmark(self.bufnr, state.namespace, lnum, pos, {', 1, true)
    and 'self.bufnr, state.namespace' or 'bufnr, namespace'
  local edits = {
    {
      'local hint_virtual_texts = {} --- @type table<integer, [string, string?][]>',
      'local hint_virtual_texts = {}\n        local parameter_virtual_texts = {}',
    },
    {
      'local vt = hint_virtual_texts[hint.position.character] or {}',
      'local texts = hint.kind == 2 and parameter_virtual_texts or hint_virtual_texts\n'
        .. '            local vt = texts[hint.position.character] or {}',
    },
    { 'hint_virtual_texts[hint.position.character] = vt', 'texts[hint.position.character] = vt' },
    {
      "vt[#vt + 1] = { text, 'LspInlayHint' }",
      "local group = hint.kind == 2 and 'UserParameterInlayHint'\n"
        .. "              or hint.kind == 1 and 'UserTypeInlayHint' or 'LspInlayHint'\n"
        .. "            vt[#vt + 1] = { text, group }",
    },
    {
      ([[        for pos, vt in pairs(hint_virtual_texts) do
          api.nvim_buf_set_extmark(%s, lnum, pos, {
            virt_text_pos = 'inline',
            ephemeral = false,
            virt_text = vt,
          })
        end]]):format(args),
      ([[        local function draw(texts, right_gravity)
          for pos, vt in pairs(texts) do
            api.nvim_buf_set_extmark(%s, lnum, pos, {
              virt_text_pos = 'inline',
              ephemeral = false,
              virt_text = vt,
              right_gravity = right_gravity,
            })
          end
        end
        draw(parameter_virtual_texts, false)
        draw(hint_virtual_texts, true)]]):format(args),
    },
  }
  for _, edit in ipairs(edits) do
    source = replace_once(source, edit[1], edit[2])
    if not source then return nil end
  end
  return source
end

function M.setup()
  local module = 'vim.lsp.inlay_hint'
  if package.loaded[module] or package.preload[module] then return end
  local path = vim.env.VIMRUNTIME .. '/lua/vim/lsp/inlay_hint.lua'
  local file = io.open(path, 'r')
  if not file then return end
  local original = file:read('*a')
  file:close()
  local patched = M.patch(original)
  local loader = patched and loadstring(patched, '@' .. path)
  if not loader then
    -- Unsupported runtime: leave Neovim's own implementation intact.
    vim.schedule(function()
      vim.notify('Parameter hint cursor: unsupported Neovim renderer; using native hints', vim.log.levels.WARN)
    end)
    return
  end
  package.preload[module] = loader
end

return M
