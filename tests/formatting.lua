local temp = vim.fn.tempname()
vim.fn.mkdir(temp, 'p')
local api = vim.api
local get_clients = vim.lsp.get_clients
local active
local calls = {}
vim.lsp.get_clients = function(opts)
  if opts and opts.bufnr == active and opts.method == 'textDocument/formatting' then
    return { {} }
  end
  return get_clients(opts)
end
vim.lsp.buf.format = function(opts)
  calls[#calls + 1] = opts
  local buf = opts.bufnr or api.nvim_get_current_buf()
  api.nvim_buf_set_lines(buf, 0, -1, false, { 'formatted' })
end
local function press(keys)
  api.nvim_feedkeys(vim.keycode(keys), 'mx', false)
end
local ok, err = xpcall(function()
  vim.cmd('filetype off')
  for _, case in ipairs({
    { ft = 'rust', on_leave = false, on_save = false },
    { ft = 'c', on_leave = false, on_save = true },
    { ft = 'cpp', on_leave = false, on_save = true },
    { ft = 'lua', on_leave = true, on_save = true },
  }) do
    local path = temp .. '/' .. case.ft .. '.txt'
    vim.fn.writefile({ 'original' }, path)
    vim.cmd.edit(vim.fn.fnameescape(path))
    active = api.nvim_get_current_buf()
    vim.bo.filetype = case.ft
    calls = {}
    api.nvim_feedkeys(vim.keycode('A changed<Esc>'), 'nx', false)
    local expected = case.on_leave and 'formatted' or 'original changed'
    assert(vim.wait(1000, function() return vim.fn.readfile(path)[1] == expected end),
      case.ft .. ': wrong InsertLeave contents: ' .. vim.fn.readfile(path)[1])
    assert(#calls == (case.on_leave and 1 or 0), case.ft .. ': wrong InsertLeave formatting count')
    calls = {}
    api.nvim_buf_set_lines(active, 0, -1, false, { 'manual' })
    press('<C-s>')
    assert(vim.fn.readfile(path)[1] == (case.on_save and 'formatted' or 'manual'),
      case.ft .. ': changed Ctrl+S behavior')
    assert(#calls == (case.on_save and 1 or 0), case.ft .. ': wrong Ctrl+S formatting count')
    calls = {}
    api.nvim_buf_set_lines(active, 0, -1, false, { 'on disk' })
    press('<Space>w')
    api.nvim_buf_set_lines(active, 0, -1, false, { 'before explicit format' })
    press('<Space>cf')
    assert(#calls == 1 and calls[1].async == false and calls[1].timeout_ms == 1000,
      case.ft .. ': explicit formatting did not use a bounded synchronous request')
    assert(api.nvim_get_current_line() == 'formatted', case.ft .. ': formatter did not edit the buffer')
    assert(vim.fn.readfile(path)[1] == 'on disk', case.ft .. ': explicit formatting unexpectedly saved')
    press('<Space>w')
    assert(vim.fn.readfile(path)[1] == 'formatted', case.ft .. ': save did not write formatted text')
  end
  assert(vim.diagnostic.config().update_in_insert == false, 'diagnostics still update in insert mode')
end, debug.traceback)
vim.fn.delete(temp, 'rf')
if not ok then
  api.nvim_err_writeln(err)
  vim.cmd.cquit()
end
print('formatting, save paths and diagnostics passed')
vim.cmd('qa!')
