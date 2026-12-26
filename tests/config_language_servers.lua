-- Verify native LSP configuration for the five additional language families.
-- Set NVIM_TEST_LIVE_CONFIG_LANGUAGES=1 with the tools on PATH to exercise actual servers.
local cases = {
  { 'bashls', 'script.sh', 'sh', { '#!/bin/bash', 'echo "$HOME"' }, 'bash-language-server' },
  { 'fish_lsp', 'config.fish', 'fish', { 'set -l value hello', 'echo $value' }, 'fish-lsp' },
  { 'jsonls', 'config.json', 'json', { '{"enabled": true}' }, 'vscode-json-language-server' },
  { 'jsonls', 'config.jsonc', 'jsonc', { '// comment', '{"enabled": true}' }, 'vscode-json-language-server' },
  { 'taplo', 'config.toml', 'toml', { '[section]', 'enabled = true' }, 'taplo' },
  { 'yamlls', 'config.yaml', 'yaml', { 'section:', '  enabled: true' }, 'yaml-language-server' },
}
local invalid = { json = '{"enabled": }', toml = 'enabled =', yaml = 'section: [' }
local root = vim.fn.tempname()
local live = vim.env.NVIM_TEST_LIVE_CONFIG_LANGUAGES == '1'
local ok, err = xpcall(function()
  vim.fn.mkdir(root .. '/.git', 'p')
  for _, case in ipairs(cases) do
    local name, filename, ft, lines, executable = unpack(case)
    local config = vim.lsp.config[name]
    assert(vim.lsp.is_enabled(name), name .. ' not enabled')
    assert(vim.tbl_contains(config.filetypes, ft), name .. ' missing ' .. ft)
    assert(config.capabilities.textDocument.completion.completionItem.snippetSupport,
      name .. ' does not receive Blink snippet capabilities')
    if live then
      assert(vim.fn.executable(executable) == 1, executable .. ' not on PATH')
      local path = root .. '/' .. filename
      vim.fn.writefile(lines, path)
      vim.cmd.edit(vim.fn.fnameescape(path))
      local buf = vim.api.nvim_get_current_buf()
      assert(vim.bo[buf].filetype == ft, filename .. ' detected as ' .. vim.bo[buf].filetype)
      assert(vim.wait(15000, function()
        local client = vim.lsp.get_clients({ bufnr = buf, name = name })[1]
        return client and client.initialized
      end), name .. ' did not attach to ' .. filename)
      local client = vim.lsp.get_clients({ bufnr = buf, name = name })[1]
      assert(client.server_capabilities.completionProvider, name .. ' lacks completion')
      assert(vim.fn.maparg('gd', 'n', false, true).buffer == 1, name .. ' lacks shared navigation')
      local lang = vim.treesitter.language.get_lang(ft)
      if lang and #vim.api.nvim_get_runtime_file('parser/' .. lang .. '.so', false) > 0 then
        assert(vim.treesitter.highlighter.active[buf], filename .. ' missing Tree-sitter highlighting')
      end
      if invalid[ft] then
        vim.api.nvim_buf_set_lines(buf, 0, -1, false, { invalid[ft] })
        assert(vim.wait(10000, function()
          return #vim.diagnostic.get(buf, { severity = vim.diagnostic.severity.ERROR }) > 0
        end), name .. ' did not report invalid syntax')
        vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
        assert(vim.wait(10000, function()
          return #vim.diagnostic.get(buf, { severity = vim.diagnostic.severity.ERROR }) == 0
        end), name .. ' did not clear the syntax error')
        vim.bo[buf].modified = false
      end
      print(name .. ' attached: ' .. filename)
    end
  end
end, debug.traceback)
for _, client in ipairs(vim.lsp.get_clients()) do client:stop(true) end
vim.fn.delete(root, 'rf')
if not ok then vim.api.nvim_err_writeln(err); vim.cmd.cquit() end
print('Configuration language support passed')
vim.cmd('qa!')
