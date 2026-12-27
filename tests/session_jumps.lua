local root = assert(vim.env.NVIM_JUMP_TEST_DIR)
local phase = assert(vim.env.NVIM_JUMP_TEST_PHASE)

vim.api.nvim_create_autocmd('VimEnter', {
  once = true,
  nested = true, -- Exercise real BufLeave/BufEnter events during the simulated edits.
  callback = function()
    local ok, err = xpcall(function()
      if phase == 'seed' then
        vim.cmd.edit(root .. '/old.lua')
        assert(#vim.fn.getjumplist()[1] > 0, 'failed to seed jump history')
      else
        assert(#vim.fn.getjumplist()[1] == 0, 'restored jumps survived startup')
        vim.cmd.edit(root .. '/first.lua')
        vim.cmd.edit(root .. '/second.lua')
        vim.api.nvim_feedkeys(vim.keycode('<C-o>'), 'mx', false)
        assert(vim.api.nvim_buf_get_name(0) == root .. '/first.lua', 'Ctrl+O missed current-session jump')
        vim.api.nvim_feedkeys(vim.keycode('<C-o>'), 'mx', false)
        assert(vim.api.nvim_buf_get_name(0) ~= root .. '/old.lua', 'Ctrl+O entered old session')
      end
    end, debug.traceback)
    if not ok then vim.api.nvim_err_writeln(err) end
    vim.schedule(function() vim.cmd(ok and 'qa!' or 'cquit 1') end)
  end,
})
