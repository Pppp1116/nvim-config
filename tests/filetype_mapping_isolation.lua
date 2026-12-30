vim.g.rustaceanvim = { server = { auto_attach = false } }
vim.lsp.enable({ 'clangd', 'basedpyright', 'ruff', 'lua_ls' }, false)
vim.cmd.edit(vim.fn.tempname() .. '.rs')
local function check()
  for _, key in ipairs({ "'", ')', ']', '}' }) do
    assert(vim.fn.maparg(key, 'i') == '', 'delimiter is not literal in ' .. vim.bo.filetype .. ': ' .. key)
  end
end
check()
for _, ft in ipairs({ 'c', 'markdown', 'rust', 'text' }) do
  vim.bo.filetype = ft
  check()
end
vim.bo.filetype = 'llvm'
assert(vim.fn.maparg('<leader>cv', 'n', false, true).buffer == 1 and vim.fn.exists(':LLVMCheck') == 2)
vim.bo.filetype = 'text'
assert(vim.fn.maparg('<leader>cv', 'n', false, true).buffer ~= 1 and vim.fn.exists(':LLVMCheck') == 0,
  'LLVM checker leaked into another filetype')
print('Literal delimiters and LLVM mappings are isolated across filetype changes')
vim.cmd('qa!')
