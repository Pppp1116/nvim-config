-- Use a real LSP client lifecycle with the lightweight fixture protocol peer.
local api = vim.api
local root = vim.fn.tempname()
local fixture = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h') .. '/rust_cfg_completion.py'
local clients = {}
local function mapping(key) return vim.fn.maparg(key, 'n', false, true) end
local function wait(check, reason) assert(vim.wait(3000, check, 20), reason) end
local function start(name)
  local id = vim.lsp.start({ name = name, cmd = { 'python', fixture, '--server' }, root_dir = root,
    capabilities = require('blink.cmp').get_lsp_capabilities() }, { reuse_client = function() return false end })
  assert(id, 'mock client failed to start')
  clients[#clients+1] = id
  wait(function() local client = vim.lsp.get_client_by_id(id); return client and client.initialized end, 'client did not attach')
  return id
end
local function stop(id)
  local client = vim.lsp.get_client_by_id(id)
  if client then client:stop(true) end
  wait(function() return not vim.lsp.get_client_by_id(id) end, 'client did not stop')
  vim.wait(150)
end
local ok, err = xpcall(function()
  vim.fn.mkdir(root, 'p')
  vim.g.rustaceanvim = { server = { auto_attach = false } }
  vim.cmd.edit(root .. '/source.rs')
  api.nvim_buf_set_lines(0, 0, -1, false, { 'fn main() {}' })
  local prior = function() end
  vim.keymap.set('n', 'K', prior, { buffer = true, silent = true, desc = 'Previous local lookup' })
  local rust = start('rust-analyzer')
  assert(mapping('gd').buffer == 1 and mapping('<leader>br').buffer == 1, 'LSP bindings missing')
  local other = start('fixture-other')
  assert(mapping('gd').buffer == 1 and mapping('<leader>br').buffer == 1)

  stop(rust)
  assert(mapping('gd').buffer == 1, 'detaching one client removed shared mappings')
  assert(mapping('<leader>br').buffer ~= 1 and mapping('<leader>tt').buffer ~= 1,
    'Rust-only mapping survived Rust client detach')
  assert(mapping('<leader>ra').buffer == 1 and mapping('<leader>ra').desc == 'Code action',
    'remaining client lost its generic code action')

  local custom = function() end
  vim.keymap.set('n', 'grt', custom, { buffer = true, desc = 'Custom local override' })
  stop(other)
  assert(mapping('gd').buffer == 0, 'detached client shadowed global gd fallback')
  assert(mapping('<leader>rn').buffer ~= 1, 'detached client left rename binding')
  assert(mapping('K').callback == prior and mapping('K').desc == 'Previous local lookup', 'prior local K not restored')
  assert(mapping('grt').callback == custom, 'later buffer-local mapping was removed')
  local restarted = start('rust-analyzer')
  assert(mapping('<leader>br').buffer == 1)
  stop(restarted)
  assert(mapping('gd').buffer == 0 and mapping('<leader>br').buffer ~= 1)
  assert(mapping('grt').callback == custom, 'reattach lost existing local mapping')
end, debug.traceback)
for _,id in ipairs(clients) do local client = vim.lsp.get_client_by_id(id); if client then client:stop(true) end end
vim.fn.delete(root, 'rf')
if not ok then api.nvim_err_writeln(err); vim.cmd.cquit() end
print('LSP detach restores prior mappings and preserves remaining clients')
vim.cmd('qa!')
