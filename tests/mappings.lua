local function check(condition, message)
  assert(condition, message)
end

local function mapping(key, buf)
  local maps = buf and vim.api.nvim_buf_get_keymap(buf, 'n') or vim.api.nvim_get_keymap('n')
  for _, item in ipairs(maps) do
    if item.lhs == ' ' .. key then return item end
  end
end

local global = {
  cf = 'Format and save file', xd = 'Show diagnostic', xq = 'List diagnostics',
  xt = 'Toggle all diagnostics',
  v = 'Split vertically', s = 'Split horizontally', q = 'Close current window', ['='] = 'Equalize split sizes',
  o = 'Go back to previous file or definition origin', i = 'Go forward in file and definition history',
}
for key, description in pairs(global) do
  local item = mapping(key)
  check(item and item.desc == description, 'missing or changed Space ' .. key)
end

local obsolete = { 'fS', 'ca', 'f', 'gB', 'hb', 'hs', 'hp', 'hd', 'ug', 'ub',
  'd', 'ud', 're', 'rr', 'rt', 'ih', 'lc', 'fr', 'O', 'I',
  'gg', 'gb', 'gl', 'gc', 'gf', 'gu', 'gi', 'gs', 'gp', 'gh', 'gd',
  'bb', 'bc', 'bs', 'bo', 'br', 'tt', 'tr', 'db', 'dc', 'dt', 'dn', 'di', 'do', 'dr', 'dv', 'dh' }
for _, key in ipairs(obsolete) do
  check(not mapping(key), 'obsolete or reserved global mapping: Space ' .. key)
end

local api = vim.api
local function press(keys)
  api.nvim_feedkeys(vim.keycode(keys), 'mx', false)
end

local ctrl_i = vim.fn.maparg('<C-i>', 'n', false, true).lhsraw
check(ctrl_i and ctrl_i ~= vim.keycode('<Tab>'), 'Ctrl+I and Tab share a mapping')
local left = api.nvim_get_current_win()
press(' v')
local upper_right = api.nvim_get_current_win()
check(upper_right ~= left and api.nvim_win_get_position(upper_right)[2] > api.nvim_win_get_position(left)[2],
  'Space v did not open a split to the right')
press(' s')
local lower_right = api.nvim_get_current_win()
check(lower_right ~= upper_right and api.nvim_win_get_position(lower_right)[1] > api.nvim_win_get_position(upper_right)[1],
  'Space s did not open a split below')
for _, step in ipairs({ { '<C-i>', upper_right }, { '<C-k>', lower_right }, { '<C-i>', upper_right },
  { '<C-j>', left }, { '<C-l>', upper_right } }) do
  -- vim.keycode() folds Ctrl+I into the legacy Tab byte.
  api.nvim_feedkeys(step[1] == '<C-i>' and ctrl_i or vim.keycode(step[1]), 'mx', false)
  check(api.nvim_get_current_win() == step[2], step[1] .. ' focused the wrong split')
end
check(vim.fn.maparg('<C-h>', 'n') == '', 'old Ctrl+H split mapping is still defined')
api.nvim_win_set_height(upper_right, 2)
press(' =')
check(math.abs(api.nvim_win_get_height(upper_right) - api.nvim_win_get_height(lower_right)) <= 1,
  'Space = did not equalize split heights')
press(' q')
check(not api.nvim_win_is_valid(upper_right) and api.nvim_win_is_valid(lower_right),
  'Space q did not close the current window')
vim.cmd.only()

local groups = {
  f = 'Find', r = 'Refactor', c = 'Code', x = 'Diagnostics', u = 'Settings',
}
local spec = require('which-key.config').options.spec
for _, item in ipairs(spec) do
  local key = item[1]:match('^<leader>(.)$')
  check(not vim.tbl_contains({ 'b', 'd', 'g', 't' }, key), 'removed Which-key group remains')
  if key and groups[key] then
    check(item.group == groups[key], 'wrong Which-key group for Space ' .. key)
    groups[key] = nil
  end
end
check(next(groups) == nil, 'missing Which-key group')

local attach = vim.api.nvim_get_autocmds({ group = 'UserLsp', event = 'LspAttach' })[1].callback
local original_client = vim.lsp.get_client_by_id
local function attach_client(name)
  local buf = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_set_current_buf(buf)
  vim.lsp.get_client_by_id = function()
    return { name = name, server_capabilities = {}, supports_method = function() return false end }
  end
  local ok, err = pcall(attach, { buf = buf, data = { client_id = 1 } })
  vim.lsp.get_client_by_id = original_client
  check(ok, err)
  return buf
end

local generic = attach_client('lua_ls')
for key, description in pairs({ fs = 'Find document symbols', fw = 'Find workspace symbols',
  rn = 'Rename symbol', ra = 'Code action', uh = 'Toggle type hints' }) do
  check(mapping(key, generic) and mapping(key, generic).desc == description,
    'missing generic LSP mapping: Space ' .. key)
end

local rust = attach_client('rust-analyzer')
for key, description in pairs({ rm = 'Expand Rust macro', xe = 'Explain Rust error', ra = 'Rust code actions' }) do
  check(mapping(key, rust) and mapping(key, rust).desc == description,
    'missing Rust mapping: Space ' .. key)
end

local clang = attach_client('clangd')
check(mapping('ch', clang) and mapping('ch', clang).desc == 'Switch C/C++ source and header',
  'missing clangd source/header mapping')

local llvm = vim.api.nvim_create_buf(true, false)
vim.api.nvim_set_current_buf(llvm)
vim.bo[llvm].filetype = 'llvm'
check(mapping('cv', llvm) and mapping('cv', llvm).desc == 'Validate LLVM IR',
  'missing LLVM validation mapping')

local function effective(buf)
  local seen, keys = {}, {}
  local function add(maps, scope)
    local in_scope = {}
    for _, item in ipairs(maps) do
      if item.lhs:sub(1, 1) == ' ' and not (item.desc or ''):find('which-key-trigger', 1, true) then
        check(not in_scope[item.lhs], 'duplicate ' .. scope .. ' mapping: ' .. item.lhs)
        in_scope[item.lhs] = true
        seen[item.lhs] = true
      end
    end
  end
  add(vim.api.nvim_get_keymap('n'), 'global')
  add(vim.api.nvim_buf_get_keymap(buf, 'n'), 'buffer')
  for key in pairs(seen) do keys[#keys + 1] = key end
  table.sort(keys)
  for index, key in ipairs(keys) do
    for next_index = index + 1, #keys do
      local other = keys[next_index]
      check(other:sub(1, #key) ~= key, 'leader prefix conflict: ' .. key .. ' and ' .. other)
    end
  end
  return seen
end

for _, buf in ipairs({ generic, rust, clang, llvm }) do
  local keys = effective(buf)
  for _, key in ipairs(obsolete) do
    check(not keys[' ' .. key], 'obsolete or reserved mapping: Space ' .. key)
  end
end

for _, command in ipairs({ 'Build', 'BuildStop', 'Test', 'TestRepeat', 'Git', 'Gitsigns' }) do
  check(vim.fn.exists(':' .. command) == 0, 'removed command remains: ' .. command)
end
for _, plugin in ipairs({ 'gitsigns.nvim', 'vim-fugitive', 'nvim-dap' }) do
  check(not require('lazy.core.config').plugins[plugin], 'removed plugin remains: ' .. plugin)
end
print('leader mappings passed')
