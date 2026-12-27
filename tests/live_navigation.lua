-- Exercise real language servers through the normal gd and history mappings.
local api = vim.api
local root = vim.fn.tempname()
local cases = {
  { name = 'clangd', file = 'main.cpp', lines = { 'int greet() { return 1; }', 'int main() { return greet(); }' }, row = 2, col = 21 },
  { name = 'basedpyright', file = 'main.py', lines = { 'def greet():', '    return 1', '', 'greet()' }, row = 4, col = 1 },
  { name = 'rust-analyzer', file = 'src/main.rs', lines = { 'fn greet() {}', 'fn main() { greet(); }' }, row = 2, col = 13 },
  { name = 'lua_ls', file = 'main.lua', lines = { 'local function greet() return 1 end', 'greet()' }, row = 2, col = 1 },
}
local ok, err = xpcall(function()
  vim.fn.mkdir(root .. '/.git', 'p')
  vim.fn.mkdir(root .. '/src', 'p')
  vim.fn.writefile({ '[package]', 'name = "navigation-test"', 'version = "0.1.0"', 'edition = "2024"' }, root .. '/Cargo.toml')
  for _, case in ipairs(cases) do
    local path = root .. '/' .. case.file
    vim.fn.writefile(case.lines, path)
    vim.cmd.edit(path)
    local buf = api.nvim_get_current_buf()
    assert(vim.wait(15000, function()
      local client = vim.lsp.get_clients({ bufnr = buf, name = case.name })[1]
      return client and client.initialized
    end), case.name .. ' did not attach')
    api.nvim_win_set_cursor(0, { case.row, case.col })
    local client = vim.lsp.get_clients({ bufnr = buf, name = case.name })[1]
    assert(vim.wait(15000, function()
      local response = client:request_sync('textDocument/definition',
        vim.lsp.util.make_position_params(0, client.offset_encoding), 1000, buf)
      return response and response.result and (response.result.uri or #response.result > 0)
    end, 100), case.name .. ' did not resolve definition')
    api.nvim_feedkeys('gd', 'mx', false)
    assert(vim.wait(5000, function() return api.nvim_win_get_cursor(0)[1] == 1 end), case.name .. ' gd failed')
    api.nvim_feedkeys(vim.keycode('<C-o>'), 'mx', false)
    assert(api.nvim_win_get_cursor(0)[1] == case.row, case.name .. ' history failed')
    if client:supports_method('workspace/symbol', buf) then
      assert(vim.wait(15000, function()
        local response = client:request_sync('workspace/symbol', { query = 'greet' }, 1000, buf)
        return response and response.result and #response.result > 0
      end, 100), case.name .. ' workspace symbols failed')
    end
    print(case.name .. ' attach, definition and history passed')
  end
end, debug.traceback)
for _, client in ipairs(vim.lsp.get_clients()) do client:stop(true) end
vim.fn.delete(root, 'rf')
if not ok then api.nvim_err_writeln(err); vim.cmd.cquit() end
vim.cmd('qa!')
