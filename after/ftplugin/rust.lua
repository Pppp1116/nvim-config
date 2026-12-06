-- Apostrophes start lifetimes as well as character literals in Rust.
vim.keymap.set('i', "'", "'", { buffer = true, desc = 'Insert literal Rust apostrophe' })
vim.keymap.set('i', ')', require('rust_parentheses').close, {
  buffer = true, expr = true, replace_keycodes = false, desc = 'Close or skip Rust parenthesis',
})
vim.b.undo_ftplugin = (vim.b.undo_ftplugin or '') .. " | silent! iunmap <buffer> ' | silent! iunmap <buffer> )"
