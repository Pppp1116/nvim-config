local temp = vim.fn.tempname()
vim.fn.mkdir(temp, 'p')
local api = vim.api
local calls = {}
vim.lsp.start = function() end
vim.lsp.buf.format = function(opts)
  calls[#calls + 1] = opts
  api.nvim_buf_set_lines(opts.bufnr, 0, -1, false, { 'formatted' })
end
local function press(keys)
  api.nvim_feedkeys(vim.keycode(keys), 'mx', false)
end
local ok, err = xpcall(function()
  vim.cmd('filetype off')
  for _, ft in ipairs({ 'rust', 'c', 'cpp', 'lua', 'python' }) do
    local path = temp .. '/' .. ft .. '.txt'
    vim.fn.writefile({ 'original' }, path)
    vim.cmd.edit(vim.fn.fnameescape(path))
    vim.bo.filetype = ft
    local buf = api.nvim_get_current_buf()
    calls = {}
    press('A changedjk')
    assert(vim.fn.readfile(path)[1] == 'original changed' and not vim.bo.modified, ft .. ': jk did not save')
    assert(#calls == 0, ft .. ': jk formatted the buffer')
    api.nvim_buf_set_lines(buf, 0, -1, false, { 'before Ctrl+S' })
    press('<C-s>')
    assert(vim.fn.readfile(path)[1] == 'before Ctrl+S', ft .. ': Ctrl+S did not save the buffer')
    assert(#calls == 0, ft .. ': Ctrl+S formatted the buffer')
    api.nvim_buf_set_lines(buf, 0, -1, false, { 'before explicit format' })
    press(' cf')
    assert(#calls == 1 and calls[1].bufnr == buf and calls[1].async == false and calls[1].timeout_ms == 1000,
      ft .. ': format and save did not use a bounded synchronous request')
    assert(vim.fn.readfile(path)[1] == 'formatted' and not vim.bo.modified, ft .. ': formatter result was not saved')
  end
  assert(not vim.diagnostic.config().update_in_insert, 'diagnostics should follow the configured insert-mode policy')
end, debug.traceback)
vim.fn.delete(temp, 'rf')
if not ok then
  api.nvim_err_writeln(err)
  vim.cmd.cquit()
end
print('formatting, save paths and diagnostics passed')
vim.cmd('qa!')
