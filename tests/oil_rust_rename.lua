-- Run with nvim --headless -i NONE -c 'luafile tests/oil_rust_rename.lua'.
-- Set OIL_RENAME_CASE to clean, dirty, or swap (default: clean).
local api = vim.api
local case = vim.env.OIL_RENAME_CASE or 'clean'
local temp = vim.fn.tempname()
local dir = temp .. '/src/inner'
local source = dir .. '/old.rs'
local dest = dir .. '/new.rs'
local parent = dir .. '/mod.rs'
local imports = temp .. '/src/lib.rs'
local notes = temp .. '/notes.txt'
local swapdir = temp .. '/swap'
vim.fn.mkdir(dir, 'p')
vim.fn.mkdir(swapdir, 'p')
vim.opt.directory = { swapdir .. '//' }
vim.env.CARGO_NET_OFFLINE = 'true'
vim.fn.writefile({ '[package]', 'name = "oil_rename_test"', 'version = "0.1.0"', 'edition = "2021"' }, temp .. '/Cargo.toml')
vim.fn.writefile({ 'pub fn value() -> u32 { 42 }', 'pub fn reference() -> u32 { crate::inner::old::value() }' }, source)
vim.fn.writefile({ 'pub mod old;' }, parent)
vim.fn.writefile({ 'pub mod inner;', 'pub use inner::old::value;' }, imports)
vim.fn.writefile({ 'original' }, notes)

local ready, client, blocker
local notices = {}
vim.notify = function(msg, level) notices[#notices + 1] = { msg = msg, level = level } end
local status = require('rustaceanvim.server_status')
local status_handler = status.handler
status.handler = function(err, result, ctx, config)
  ready = result and result.quiescent
  return status_handler(err, result, ctx, config)
end

local function buffer_lines(buf)
  return api.nvim_buf_get_lines(buf, 0, -1, false)
end

local function disk_has(path, text)
  return vim.fn.filereadable(path) == 1 and table.concat(vim.fn.readfile(path), '\n'):find(text, 1, true) ~= nil
end

local function has_notice(text)
  return vim.iter(notices):any(function(n) return n.msg:find(text, 1, true) ~= nil end)
end

local function stage_and_save(old_name, new_name, keys)
  local line = vim.fn.search(old_name, 'nw')
  assert(line > 0, 'file was not in Oil listing: ' .. old_name)
  api.nvim_win_set_cursor(0, { line, 0 })
  vim.ui.input = function(_, callback) callback(new_name) end
  api.nvim_feedkeys(vim.keycode(' rn'), 'mx', false)
  assert(vim.fn.search(new_name, 'nw') > 0, 'rename was not staged')
  if keys == ':write' then
    vim.cmd.write()
  else
    api.nvim_feedkeys(vim.keycode(keys), 'mx', false)
  end
  assert(vim.wait(1000, function() return api.nvim_win_get_config(0).relative ~= '' end), 'no Oil confirmation')
  -- The baseline can throw out of Oil's confirmation callback. Continue to
  -- inspect the mutation flag even if Neovim reports that error.
  pcall(api.nvim_feedkeys, 'y', 'mx', false)
end

local function editor_windows()
  -- Cursor animations use tiny floating windows. Count editing splits.
  return vim.tbl_filter(function(win) return api.nvim_win_get_config(win).relative == '' end, api.nvim_list_wins())
end

local function settled(oil)
  return vim.wait(5000, function()
    return not require('oil.mutator').is_mutating() and vim.bo[oil].modifiable and not vim.bo[oil].modified
  end)
end

local function stop_blocker()
  if blocker then
    vim.fn.jobstop(blocker)
    vim.fn.jobwait({ blocker }, 3000)
    blocker = nil
  end
end

local ok, err = xpcall(function()
  vim.cmd.cd(temp)
  vim.cmd.edit(source)
  local original = api.nvim_get_current_buf()
  local editor = api.nvim_get_current_win()
  assert(vim.wait(10000, function()
    client = vim.lsp.get_clients({ bufnr = original, name = 'rust-analyzer' })[1]
    return client ~= nil
  end), 'rust-analyzer did not attach')
  assert(vim.wait(25000, function() return ready end), 'rust-analyzer did not load the project')

  local parent_buf
  if case == 'swap' then
    -- A second real Neovim owns a modified swap for an unopened edit target.
    local marker = temp .. '/swap-ready'
    blocker = vim.fn.jobstart({ vim.v.progpath, '--headless', '-u', 'NONE', '-i', 'NONE',
      '-c', 'set directory=' .. swapdir .. '//',
      '-c', 'edit ' .. vim.fn.fnameescape(parent),
      '-c', 'call append(1, "// other editor") | preserve',
      '-c', 'call writefile([swapname(bufnr())], ' .. vim.fn.string(marker) .. ')',
      '-c', 'sleep 60' })
    assert(blocker > 0 and vim.wait(5000, function() return vim.fn.filereadable(marker) == 1 end), 'swap owner did not start')
    local swap = vim.fn.readfile(marker)[1]
    assert(vim.fn.filereadable(swap) == 1, 'swap file was not created')
    api.nvim_create_autocmd('SwapExists', { callback = function() vim.v.swapchoice = 'a' end })
  else
    vim.cmd.vsplit(parent)
    parent_buf = api.nvim_get_current_buf()
  end
  local notes_buf = vim.fn.bufadd(notes)
  vim.fn.bufload(notes_buf)
  api.nvim_buf_set_lines(notes_buf, 0, -1, false, { 'unsaved notes' })
  if case == 'dirty' then
    api.nvim_buf_set_lines(original, 0, 0, false, { '// unsaved source' })
    api.nvim_buf_set_lines(parent_buf, 0, 0, false, { '// unsaved parent' })
  end
  vim.cmd.split()
  require('oil').open(dir)
  assert(vim.wait(3000, function() return vim.fn.search('old.rs', 'nw') > 0 end), 'Oil did not load')
  local oil = api.nvim_get_current_buf()
  local oil_win = api.nvim_get_current_win()
  local windows = editor_windows()
  local nested_write = false
  api.nvim_create_autocmd('BufWritePre', { pattern = '*.rs', callback = function()
    nested_write = nested_write or require('oil.mutator').is_mutating()
  end })
  -- Let pending didChange notifications reach rust-analyzer before the rename.
  if case == 'dirty' then vim.wait(300, function() return false end) end

  stage_and_save('old.rs', 'new.rs', case == 'dirty' and 'jk' or ':write')
  if case == 'swap' then
    local unlocked = settled(oil)
    print('swap conflict: mutation flag = ' .. tostring(require('oil.mutator').is_mutating()))
    if not unlocked then
      vim.cmd.write()
      print('retry reports ongoing mutation: ' .. tostring(has_notice('Cannot perform mutation when already in progress')))
    end
    assert(unlocked, 'swap conflict left the Oil mutation locked')
    assert(has_notice('E325'), 'swap conflict was not reported')
    assert(not has_notice('Cannot perform mutation when already in progress'), 'nested Oil write')
    assert(vim.fn.filereadable(source) == 1 and vim.fn.filereadable(dest) == 0, 'failed rename moved files')
    assert(disk_has(parent, 'mod old') and disk_has(imports, 'inner::old::'), 'failed rename changed files on disk')
    assert(not vim.bo[original].modified and buffer_lines(original)[2]:find('inner::old::', 1, true),
      'failed rename partially edited source')
    local import_buf = vim.fn.bufnr(imports)
    assert(import_buf < 0 or not api.nvim_buf_is_loaded(import_buf), 'failed rename left an import buffer loaded')
    assert(vim.deep_equal(editor_windows(), windows) and api.nvim_get_current_win() == oil_win, 'failed rename changed windows')
    stop_blocker()
    -- This swap belongs to the test's own temporary project only.
    vim.fn.delete(vim.fn.readfile(temp .. '/swap-ready')[1])
    stage_and_save('old.rs', 'new.rs', '<C-s>')
  end

  assert(settled(oil), 'Oil did not finish the rename')
  assert(vim.wait(3000, function() return disk_has(imports, 'inner::new::') end), 'unopened import was not saved')
  assert(vim.fn.filereadable(source) == 0 and vim.fn.filereadable(dest) == 1, 'rename left the old file on disk')
  local renamed = api.nvim_win_get_buf(editor)
  assert(api.nvim_buf_get_name(renamed) == dest, 'original window did not follow renamed file')
  assert(table.concat(buffer_lines(renamed), '\n'):find('inner::new::', 1, true), 'reference inside renamed file is stale')
  assert(vim.fn.bufnr(source) < 0 or not vim.bo[vim.fn.bufnr(source)].buflisted, 'old filename has a listed buffer')
  local import_buf = vim.fn.bufnr(imports)
  assert(import_buf < 0 or not api.nvim_buf_is_loaded(import_buf), 'unopened import was left loaded')
  assert(vim.deep_equal(editor_windows(), windows) and api.nvim_get_current_win() == oil_win, 'rename changed windows')
  assert(not nested_write, 'Rust files were saved during an Oil mutation')
  assert(vim.bo[notes_buf].modified and disk_has(notes, 'original'), 'unrelated changes were saved')

  if case == 'dirty' then
    assert(vim.bo[renamed].modified and buffer_lines(renamed)[1] == '// unsaved source', 'source edits lost or saved')
    assert(vim.bo[parent_buf].modified and vim.deep_equal(buffer_lines(parent_buf), { '// unsaved parent', 'pub mod new;' }),
      'parent edits lost or declaration stale')
    assert(not disk_has(dest, '// unsaved source') and disk_has(parent, 'mod old'), 'dirty files were autosaved')
    api.nvim_buf_call(renamed, function() vim.cmd.update() end)
    api.nvim_buf_call(parent_buf, function() vim.cmd.update() end)
  end
  assert(disk_has(parent, 'mod new;') and disk_has(dest, 'inner::new::'), 'module declaration or internal reference stale')
  local build = vim.system({ 'cargo', 'check', '--offline', '--quiet' }, { cwd = temp, text = true }):wait()
  assert(build.code == 0, build.stderr)

  -- Another file operation in the same listing must still be possible.
  api.nvim_buf_set_lines(oil, -1, -1, false, { 'another.txt' })
  require('oil').save({ confirm = false })
  assert(settled(oil) and vim.fn.filereadable(dir .. '/another.txt') == 1, 'next Oil mutation failed')
  assert(not has_notice('Cannot perform mutation when already in progress'), 'Oil reported an overlapping mutation')
  print('Oil Rust rename ' .. case .. ' passed')
end, debug.traceback)

stop_blocker()
for _, buf in ipairs(api.nvim_list_bufs()) do
  if api.nvim_buf_get_name(buf):find(temp, 1, true) then pcall(api.nvim_buf_delete, buf, { force = true }) end
end
if client then client:stop(true) end
vim.fn.delete(temp, 'rf')
if not ok then
  api.nvim_err_writeln(err)
  vim.cmd.cquit()
end
vim.cmd('qa!')
