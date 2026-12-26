-- Apostrophes start lifetimes as well as character literals in Rust.
vim.keymap.set('i', "'", "'", { buffer = true, desc = 'Insert literal Rust apostrophe' })
local undo = { vim.b.undo_ftplugin or '', "silent! iunmap <buffer> '" }
for _, close in ipairs({ ')', ']', '}' }) do
  vim.keymap.set('i', close, function() return require('rust_parentheses').close(close) end, {
    buffer = true, expr = true, replace_keycodes = false, desc = 'Close or skip Rust bracket',
  })
  undo[#undo + 1] = 'silent! iunmap <buffer> ' .. close
end
-- A space before a bar is interpreted as part of the unmap key.
vim.b.undo_ftplugin = table.concat(undo, '|'):gsub('^|', '')
