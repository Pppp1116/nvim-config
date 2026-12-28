local api = vim.api
local root = vim.fn.tempname() .. '/project'
local oil = require('oil')

local function press(keys)
  api.nvim_feedkeys(vim.keycode(keys), 'mx', false)
end

local function entry(name)
  for row = 1, api.nvim_buf_line_count(0) do
    local item = oil.get_entry_on_line(0, row)
    if item and item.name == name then return row end
  end
end

local function wait_entry(name)
  assert(vim.wait(3000, function()
    return vim.bo.filetype == 'oil' and vim.bo.modifiable
      and not vim.b.oil_rendering and entry(name) ~= nil
  end),
    'Oil entry not available: ' .. name)
end

local function select_entry(name)
  wait_entry(name)
  api.nvim_win_set_cursor(0, { entry(name), 0 })
  press('<CR>')
end

local function bar(win)
  local value = api.nvim_eval_statusline(vim.wo[win].winbar, {
    winid = win, use_winbar = true, maxwidth = api.nvim_win_get_width(win),
  })
  return value.str
end

local function has_style(win)
  return vim.wo[win].winhighlight:find('MiniIconsOrange:UserOilMiniIconsOrange', 1, true) ~= nil
end

local function run()
  vim.fn.mkdir(vim.fs.dirname(root) .. '/.git', 'p')
  vim.fn.mkdir(root .. '/.sl', 'p')
  vim.fn.mkdir(root .. '/src/child%dir', 'p')
  vim.fn.writefile({ 'source' }, root .. '/src/file.txt')
  vim.fn.writefile({ 'other' }, root .. '/src/child%dir/other.txt')

  vim.cmd.edit(vim.fn.fnameescape(root .. '/src/file.txt'))
  local code_win = api.nvim_get_current_win()
  local initial_hl = vim.wo[code_win].winhighlight
  vim.cmd.split()
  local oil_win = api.nvim_get_current_win()
  oil.open(root .. '/src')
  wait_entry('file.txt')
  assert(has_style(oil_win), 'Oil neutral icons not scoped to Oil window')
  for _, group in ipairs({ 'MiniIconsAzure', 'MiniIconsOrange', 'OilDirIcon' }) do
    assert(api.nvim_get_hl(0, { name = 'UserOil' .. group, link = false }).fg == 0x7f849c,
      'icon color is not neutral: ' .. group)
  end
  assert(api.nvim_get_hl(0, { name = 'UserOilOilDir', link = false }).fg == 0x89b4fa)
  assert(not has_style(code_win), 'Oil style leaked into source window')
  assert(vim.wo[oil_win].number and vim.wo[oil_win].relativenumber, 'motion numbers changed')
  assert(bar(oil_win):find('project/src/', 1, true), 'wrong Oil directory header: ' .. bar(oil_win))
  assert(bar(code_win):find('src/file.txt', 1, true), 'code header changed')
  local status = require('lualine').statusline()
  assert(status:find('Files', 1, true) and status:find('NORMAL', 1, true), 'Oil statusline missing')

  wait_entry('file.txt')
  api.nvim_win_set_cursor(0, { entry('file.txt'), 0 })
  press('dd')
  assert(vim.bo.modified and require('lualine').statusline():find('Pending changes', 1, true),
    'staged filesystem edit not indicated')
  press('u')
  assert(not vim.bo.modified, 'undo should clear staged filesystem edit')

  select_entry('child%dir')
  wait_entry('other.txt')
  assert(bar(oil_win):find('project/src/child%dir/', 1, true), 'directory header did not update or percent escaped incorrectly')
  api.nvim_set_current_win(code_win)
  assert(not has_style(code_win) and vim.wo[code_win].winhighlight == initial_hl, 'code window changed')
  assert(bar(oil_win):find('child%dir/', 1, true), 'inactive Oil header changed')
  api.nvim_set_current_win(oil_win)
  vim.cmd.colorscheme('default')
  assert(api.nvim_get_hl(0, { name = 'UserOilMiniIconsOrange' }).link == 'MiniIconsOrange')
  vim.cmd.colorscheme('catppuccin')
  assert(api.nvim_get_hl(0, { name = 'UserOilMiniIconsOrange', link = false }).fg == 0x7f849c)

  -- Narrow enough to force shortening. The header should still show the last directory.
  vim.o.columns = 26
  assert(vim.fn.strdisplaywidth(bar(oil_win)) <= api.nvim_win_get_width(oil_win))
  vim.o.columns = 80

  select_entry('other.txt')
  assert(vim.wait(2000, function() return vim.bo.filetype ~= 'oil' end), 'file did not open')
  assert(not has_style(oil_win), 'Oil style leaked into opened file')
  assert(bar(oil_win):find('other.txt', 1, true), 'source header did not return')
  assert(#vim.tbl_filter(function(win) return api.nvim_win_get_config(win).relative == '' end, api.nvim_tabpage_list_wins(0)) == 2, 'Oil navigation unexpectedly split windows')

  -- Reopen and verify the terminal does not inherit Oil's highlight remaps.
  oil.open(root .. '/src')
  wait_entry('file.txt')
  vim.cmd.enew()
  assert(not has_style(oil_win), 'Oil style leaked into fresh buffer')
  vim.cmd.terminal('sleep 2')
  assert(vim.bo.buftype == 'terminal' and not has_style(oil_win) and vim.wo[oil_win].winbar == '',
    'Oil style or path leaked into terminal')
end

vim.schedule(function()
  local ok, err = xpcall(run, debug.traceback)
  vim.fn.delete(vim.fs.dirname(root), 'rf')
  if not ok then api.nvim_err_writeln(err); vim.cmd.cquit() end
  print('Oil style, path navigation, window isolation passed')
  vim.cmd('qa!')
end)
