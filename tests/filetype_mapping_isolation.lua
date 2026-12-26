local api = vim.api
vim.g.rustaceanvim = { server = { auto_attach = false } }
vim.lsp.enable({ 'clangd', 'basedpyright', 'ruff', 'lua_ls' }, false)
vim.cmd.edit(vim.fn.tempname() .. '.rs')
local function check(rust)
  for _, key in ipairs({ "'", ')', ']', '}' }) do
    local map = vim.fn.maparg(key, 'i', false, true)
    if rust then
      assert(map.buffer == 1 and map.desc:find('Rust', 1, true), 'missing Rust mapping ' .. key)
    else
      assert(map.buffer ~= 1, 'Rust mapping leaked into ' .. vim.bo.filetype .. ': ' .. key)
    end
  end
end
check(true)
for _, ft in ipairs({ 'c', 'markdown', 'rust', 'text' }) do
  vim.bo.filetype = ft
  check(ft == 'rust')
end
vim.bo.filetype = 'llvm'
assert(vim.fn.maparg('<leader>cv', 'n', false, true).buffer == 1 and vim.fn.exists(':LLVMCheck') == 2)
vim.bo.filetype = 'text'
assert(vim.fn.maparg('<leader>cv', 'n', false, true).buffer ~= 1 and vim.fn.exists(':LLVMCheck') == 0,
  'LLVM checker leaked into another filetype')
print('Rust and LLVM mappings are isolated across filetype changes')
vim.cmd('qa!')
