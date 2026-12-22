local root = assert(vim.env.NVIM_JUMP_TEST_DIR)
local phase = assert(vim.env.NVIM_JUMP_TEST_PHASE)

vim.api.nvim_create_autocmd('VimEnter', {
  once = true,
  nested = true,
  callback = function()
    local ok, err = xpcall(function()
      if phase == 'seed' then
        vim.cmd.edit(root .. '/old.lua')
        assert(#vim.fn.getjumplist()[1] > 0, 'failed to seed jump history')
      else
        assert(#vim.fn.getjumplist()[1] == 0, 'restored jumps survived startup')
        vim.cmd.edit(root .. '/first.lua')
        vim.cmd.edit(root .. '/second.lua')
        local function press(key) vim.api.nvim_feedkeys(vim.keycode(key), 'mx', false) end
        press('<C-o>')
        assert(vim.api.nvim_buf_get_name(0) == root .. '/first.lua', 'Ctrl+O missed current-session file')
        press('<C-l>')
        assert(vim.api.nvim_buf_get_name(0) == root .. '/current.lua', 'Ctrl+L missed session origin')
        press(' O')
        assert(vim.api.nvim_buf_get_name(0) == root .. '/current.lua', 'file history entered old session')
        press(' I')
        press(' I')
        assert(vim.api.nvim_buf_get_name(0) == root .. '/second.lua', 'file history could not go forward')
        vim.cmd.edit(root .. '/first.lua')
        vim.cmd.edit(root .. '/second.lua')
        vim.api.nvim_feedkeys(' o', 'mx', false)
        assert(vim.api.nvim_buf_get_name(0) == root .. '/first.lua', 'Space o missed current-session jump')
        vim.api.nvim_feedkeys(' o', 'mx', false)
        assert(vim.api.nvim_buf_get_name(0) ~= root .. '/old.lua', 'Space o entered old session')
      end
    end, debug.traceback)
    if not ok then vim.api.nvim_err_writeln(err) end
    vim.schedule(function() vim.cmd(ok and 'qa!' or 'cquit 1') end)
  end,
})
