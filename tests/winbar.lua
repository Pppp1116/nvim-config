vim.opt.rtp:append(vim.fn.getcwd())
package.loaded['nvim-navic'] = {
  is_available = function() return true end,
  get_data = function()
    return { { kind = 12, name = 'current_function' } }
  end,
}
package.preload['nvim-navic.lib'] = function() error('private Navic API was used') end

vim.cmd.edit('init.lua')
local active = vim.api.nvim_get_current_win()
assert(require('ui').winbar():find('current_function', 1, true), 'active window lost breadcrumb')
vim.cmd.split()
vim.g.statusline_winid = active
local inactive_bar = require('ui').winbar()
assert(inactive_bar:find('init.lua', 1, true), 'inactive window lost path')
assert(not inactive_bar:find('current_function', 1, true), 'inactive window showed another cursor context')
vim.g.statusline_winid = nil

-- Force the no-Git path: the test machine may have a /tmp/.git marker.
local original_root = vim.fs.root
vim.fs.root = function() return nil end
local root = vim.fn.tempname()
vim.fn.mkdir(root .. '/sub', 'p')
vim.fn.writefile({ 'example' }, root .. '/sub/file.txt')
vim.cmd.edit(vim.fn.fnameescape(root .. '/sub/file.txt'))
vim.cmd.cd(vim.fn.fnameescape(root))
assert(require('ui').winbar():find('sub/file.txt', 1, true), 'path was not relative to working directory')
vim.cmd.cd(vim.fn.fnameescape(root .. '/sub'))
local updated_bar = require('ui').winbar()
assert(updated_bar:find('file.txt', 1, true) and not updated_bar:find('sub/file.txt', 1, true),
  'winbar path stayed cached after changing directory')
-- The same buffer can appear in windows with different local directories.
vim.cmd.lcd(vim.fn.fnameescape(root))
local root_window = vim.api.nvim_get_current_win()
vim.cmd.split()
vim.cmd.lcd(vim.fn.fnameescape(root .. '/sub'))
local sub_window = vim.api.nvim_get_current_win()
vim.g.statusline_winid = root_window
assert(require('ui').winbar():find('sub/file.txt', 1, true), 'inactive split used current window cwd')
vim.g.statusline_winid = sub_window
local sub_bar = require('ui').winbar()
assert(sub_bar:find('file.txt', 1, true) and not sub_bar:find('sub/file.txt', 1, true), 'split path cache shared the wrong cwd')
vim.g.statusline_winid = root_window
assert(require('ui').winbar():find('sub/file.txt', 1, true), 'second split overwrote first split path')
vim.g.statusline_winid = nil
vim.fs.root = original_root
vim.fn.delete(root, 'rf')
print('winbar public API passed')
