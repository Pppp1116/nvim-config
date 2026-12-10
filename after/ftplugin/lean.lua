if vim.fn.exists(':LeanInfoviewToggle') == 2 then
  vim.keymap.set('n', '<leader>ci', '<cmd>LeanInfoviewToggle<cr>',
    { buffer = true, desc = 'Toggle Lean proof Infoview' })
end
