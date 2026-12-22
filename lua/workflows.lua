local M = {}
local build_job
local last_commands = {}
local last_tests = {}
local terminal_cwd

local function current_list()
  if vim.bo.buftype ~= 'quickfix' then return nil end
  local is_loclist = vim.fn.getwininfo(vim.api.nvim_get_current_win())[1].loclist == 1
  if is_loclist then
    return vim.fn.getloclist(0, { items = 1, context = 1, filewinid = 1 }), true
  end
  return vim.fn.getqflist({ items = 1, context = 1, id = 0 }), false
end

local function stop_build(force)
  local job = build_job
  if not job or (job.cancelled and not force) then return end
  job.cancelled = true
  -- Each build owns a process group, including compiler subprocesses.
  vim.uv.kill(-job.process.pid, force and 9 or 15)
  if not force then
    vim.defer_fn(function()
      if build_job == job then vim.uv.kill(-job.process.pid, 9) end
    end, 1000)
  end
end

local function current_path()
  if vim.bo.buftype == 'terminal' then
    local cwd = terminal_cwd()
    if cwd then return cwd end
  end
  local name = vim.api.nvim_buf_get_name(0)
  if name:match('^oil://') then
    local cwd = require('oil').get_current_dir()
    if cwd then return cwd end
  end
  local list = current_list()
  if list then
    local context = list.context
    if type(context) == 'table' and type(context.cwd) == 'string'
        and vim.fn.isdirectory(context.cwd) == 1 then
      return context.cwd
    end
    local item = list.items[vim.fn.line('.')]
    if not item or item.valid ~= 1 then
      for _, candidate in ipairs(list.items) do
        if candidate.valid == 1 then item = candidate; break end
      end
    end
    if item and item.bufnr > 0 then
      local filename = vim.api.nvim_buf_get_name(item.bufnr)
      if filename ~= '' then
        return vim.fs.dirname(filename)
      end
    end
  end
  return name ~= '' and vim.fs.dirname(name) or vim.fn.getcwd()
end

function M.project_root()
  local start = current_path()
  return vim.fs.root(start, '.git') or M.build_root(start)
end

function M.build_root(start)
  start = start or current_path()
  local git_root = vim.fs.root(start, '.git')
  local markers = { 'Cargo.toml', 'CMakeLists.txt', 'Makefile' }
  -- A repository-level build or configured build directory wins over nested CMakeLists.txt files.
  if git_root then
    if vim.fn.filereadable(vim.fs.joinpath(git_root, 'build/CMakeCache.txt')) == 1
        or vim.fn.filereadable(vim.fs.joinpath(git_root, 'llvm/CMakeLists.txt')) == 1 then
      return git_root
    end
    for _, marker in ipairs(markers) do
      if vim.fn.filereadable(vim.fs.joinpath(git_root, marker)) == 1 then return git_root end
    end
  end
  local dir = start
  while dir do
    for _, marker in ipairs(markers) do
      if vim.fn.filereadable(vim.fs.joinpath(dir, marker)) == 1 then return dir end
    end
    if dir == git_root then break end
    local parent = vim.fs.dirname(dir)
    if not parent or parent == dir then break end
    dir = parent
  end
  return git_root or start
end

function M.save_current_file()
  if vim.bo.filetype == 'oil' then
    require('oil').save()
  elseif vim.bo.buftype == '' and vim.api.nvim_buf_get_name(0) ~= '' then
    vim.cmd.update()
  end
end

function M.rename_oil_entry()
  local api = vim.api
  local buf = api.nvim_get_current_buf()
  if not vim.bo[buf].modifiable then return end

  local row = api.nvim_win_get_cursor(0)[1] - 1
  local line = api.nvim_get_current_line()
  local adapter = require('oil.util').get_adapter(buf)
  if not adapter then return end
  local columns = require('oil.columns').get_supported_columns(adapter)
  local entry = require('oil.mutator.parser').parse_line(adapter, line, columns)
  if not entry or not entry.entry or entry.data.id == 0 then return end

  -- Keep Oil's entry ID, metadata columns, and any directory or symlink suffix.
  local old_name = entry.data.name
  local start_col = entry.ranges.name[1]
  if not old_name or old_name == '' then return end
  local end_col = start_col + #old_name
  if line:sub(start_col + 1, end_col) ~= old_name then return end
  local changedtick = api.nvim_buf_get_changedtick(buf)
  vim.ui.input({ prompt = 'Rename to: ', default = old_name }, function(name)
    if not name or name == '' or name == old_name then return end
    if name ~= vim.trim(name) or name == '.' or name == '..' or name:find('[/%z\r\n]')
      or (entry.data.link_target and name:find(' -> ', 1, true)) then
      vim.notify('Enter a valid filename', vim.log.levels.WARN)
      return
    end
    if not api.nvim_buf_is_loaded(buf) or not vim.bo[buf].modifiable
      or api.nvim_buf_get_changedtick(buf) ~= changedtick then
      vim.notify('Oil listing changed during rename', vim.log.levels.WARN)
      return
    end
    api.nvim_buf_set_text(buf, row, start_col, row, end_col, { name })
  end)
end

function M.save_all(filter)
  local failures = {}
  for _, info in ipairs(vim.fn.getbufinfo({ bufloaded = 1, bufmodified = 1 })) do
    local bufnr = info.bufnr
    if vim.api.nvim_buf_is_loaded(bufnr) and (not filter or filter(bufnr)) then
      local buftype = vim.bo[bufnr].buftype
      local name = vim.api.nvim_buf_get_name(bufnr)
      if name ~= '' and (buftype == '' or buftype == 'acwrite') and vim.bo[bufnr].filetype ~= 'oil' then
        local ok, err = pcall(vim.api.nvim_buf_call, bufnr, function() vim.cmd.write() end)
        if not ok then failures[#failures + 1] = name .. ': ' .. tostring(err) end
      end
    end
  end
  if #failures > 0 then
    vim.notify('Could not save:\n' .. table.concat(failures, '\n'), vim.log.levels.ERROR)
    return false
  end
  return true
end

local rename_handler = vim.lsp.handlers['textDocument/rename']
local function rename_and_save(err, result, ctx, config)
  if err or not result then return rename_handler(err, result, ctx, config) end

  -- The rename response may edit buffers that were never opened in a window.
  local ticks = {}
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    ticks[buf] = vim.api.nvim_buf_get_changedtick(buf)
  end
  rename_handler(err, result, ctx, config)
  M.save_all(function(buf) return ticks[buf] ~= vim.api.nvim_buf_get_changedtick(buf) end)
end

local function source_location(text)
  -- Keep spaces inside filenames; only trim diagnostic prefixes and outer padding.
  text = text:gsub('\27%[[%d;]*m', '')
  text = text:gsub('^%s*%-%->%s*', ''):gsub('^%s*:::%s*', '')
  text = text:gsub('^%s*Location:%s+', '')
  text = vim.trim(text)
  local path, line, column = text:match('^(.-)|(%d+)%s+col%s+(%d+)|')
  if not path then path, line, column = text:match('^(.-)|(%d+)|%s*(%d+)') end
  if not path then path, line, column = text:match('^(.-):(%d+):(%d+)') end
  if not path then path, line = text:match('^(.-)|(%d+)|') end
  if not path then path, line = text:match('^(.-):(%d+)') end
  if not path then return end
  path = vim.trim(path)
  if (path:sub(1, 1) == '"' and path:sub(-1) == '"')
      or (path:sub(1, 1) == "'" and path:sub(-1) == "'") then
    path = path:sub(2, -2)
  end
  line, column = tonumber(line), tonumber(column) or 1
  if path ~= '' and line > 0 and column > 0 then return path, line, column end
end

local function diagnostic_heading(text)
  return text:match('^%s*error') or text:match('^%s*warning')
end

terminal_cwd = function()
  if vim.bo.buftype ~= 'terminal' then return nil end
  local job = vim.b.terminal_job_id
  if job then
    local ok, pid = pcall(vim.fn.jobpid, job)
    if ok and pid > 0 then
      local cwd = vim.fn.resolve('/proc/' .. pid .. '/cwd')
      if vim.fn.isdirectory(cwd) == 1 then
        vim.b.compiler_terminal_cwd = cwd
        return cwd
      end
    end
  end
  return vim.b.compiler_terminal_cwd
end

local function resolve_source_file(path)
  local root = M.project_root()
  local filename = path
  if not path:match('^/') then
    local cwd = terminal_cwd()
    local candidates = {}
    if cwd then
      table.insert(candidates, cwd)
      local project = vim.fs.root(cwd, '.git') or M.build_root(cwd)
      if project then table.insert(candidates, project) end
    end
    table.insert(candidates, root)
    table.insert(candidates, vim.fn.getcwd())
    for _, dir in ipairs(candidates) do
      local candidate = vim.fs.joinpath(dir, path)
      if vim.fn.filereadable(candidate) == 1 then filename = candidate; break end
    end
  end
  if vim.fn.filereadable(filename) == 1 then return vim.fs.abspath(filename) end
end

-- Jump from a quickfix entry or a rustc output line to its source location.
function M.jump_to_compiler_location()
  local row = vim.fn.line('.')
  local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
  local path, line, column = source_location(lines[row] or '')
  local list, is_loclist = current_list()
  local lsp_column = false
  if list then
    local items = list.items
    local function select_item(index)
      local item = items[index]
      if item and item.valid == 1 and item.bufnr > 0 then
        local filename = vim.api.nvim_buf_get_name(item.bufnr)
        if vim.fn.filereadable(filename) == 1 then
          path, line, column = filename, item.lnum, item.col
          -- Neovim has already converted LSP locations to byte columns.
          local method = type(list.context) == 'table' and list.context.method
          local data = item.user_data
          lsp_column = (type(method) == 'string' and (vim.startswith(method, 'textDocument/') or vim.startswith(method, 'workspace/')))
            or (type(data) == 'table' and (type(data.uri) == 'string' and type(data.range) == 'table'
              or type(data.targetUri) == 'string' and type(data.targetSelectionRange) == 'table'))
          return true
        end
        local parsed_path, parsed_line, parsed_column = source_location(lines[index] or '')
        if parsed_path then
          path, line, column = parsed_path, parsed_line, parsed_column
          return true
        end
      end
    end
    if select_item(row) then goto open_location end
    if not diagnostic_heading(lines[row] or '') then
      for index = row - 1, math.max(1, row - 12), -1 do
        if diagnostic_heading(lines[index]) then break end
        if select_item(index) then goto open_location end
      end
    end
    for index = row + 1, math.min(#items, row + 12) do
      if diagnostic_heading(lines[index]) then break end
      if select_item(index) then goto open_location end
    end
  end

  if not path then
    if not diagnostic_heading(lines[row] or '') then
      for index = row - 1, math.max(1, row - 12), -1 do
        if diagnostic_heading(lines[index]) then break end
        path, line, column = source_location(lines[index])
        if path then break end
      end
    end
    if not path then
      for index = row + 1, math.min(#lines, row + 12) do
        if diagnostic_heading(lines[index]) then break end
        path, line, column = source_location(lines[index])
        if path then break end
      end
    end
  end
  if not path then
    vim.notify('No source location near this diagnostic', vim.log.levels.WARN)
    return
  end

  ::open_location::
  local filename = resolve_source_file(path)
  if not filename then
    vim.notify('Source file not found: ' .. path, vim.log.levels.WARN)
    return
  end
  if list or vim.bo.buftype == 'terminal' then
    local preferred = is_loclist and list.filewinid or nil
    require('navigation_history').open_source(vim.fn.bufadd(filename), preferred)
  else
    vim.cmd.edit(vim.fn.fnameescape(filename))
  end
  local target = math.max(1, math.min(line or 1, vim.api.nvim_buf_line_count(0)))
  local text = vim.api.nvim_buf_get_lines(0, target - 1, target, false)[1]
  local byte_col = math.max(0, (column or 1) - 1)
  local char_col = lsp_column and byte_col or vim.str_byteindex(text, 'utf-32', byte_col, false)
  if char_col ~= byte_col then
    if vim.bo.filetype == 'rust' then
      byte_col = char_col
    else
      -- GCC counts characters; Clang counts bytes. Prefer the candidate at a token start.
      local function word_start(offset)
        return text:sub(offset + 1, offset + 1):match('[%w_]')
          and not text:sub(offset, offset):match('[%w_]')
      end
      if word_start(char_col) and not word_start(byte_col) then byte_col = char_col end
    end
  end
  vim.api.nvim_win_set_cursor(0, { target, math.min(byte_col, #text) })
  vim.cmd('normal! zz')
  if list and not is_loclist then require('navigation_history').definition_list_jump(list.id) end
end

local function run_command(command, root, label)
  if build_job then
    vim.notify('Command already running; :BuildStop cancels it', vim.log.levels.WARN)
    return
  end
  if not M.save_all() then return false end
  local efm = '%f:%l:%c: %m,%f:%l: %m,' .. vim.o.errorformat
  vim.notify(label .. ': ' .. command)
  local job = { cancelled = false }
  local started, process = pcall(vim.system, { vim.o.shell, '-c', command },
      { cwd = root, text = true, detach = true }, function(result)
    vim.schedule(function()
      if build_job == job then build_job = nil end
      if job.cancelled then
        vim.notify(label .. ' cancelled', vim.log.levels.INFO)
        return
      end
      local succeeded = result.code == 0 and (result.signal or 0) == 0
      local stdout, stderr = result.stdout or '', result.stderr or ''
      local output = stdout .. (stdout ~= '' and stderr ~= '' and not stdout:match('\n$') and '\n' or '') .. stderr
      if not succeeded and output == '' then
        local reason = (result.signal or 0) ~= 0 and ('signal ' .. result.signal)
          or ('status ' .. tostring(result.code or 'unknown'))
        output = label .. ' ended with ' .. reason .. ' and produced no output'
      end
      local cwd = vim.fn.getcwd()
      vim.fn.chdir(root)
      local parsed_ok, parsed_err = pcall(vim.fn.setqflist, {}, ' ', {
        title = command, lines = output == '' and {} or vim.split(output, '\n', { trimempty = true }), efm = efm,
        context = { cwd = root, exit_code = result.code },
      })
      vim.fn.chdir(cwd)
      if not parsed_ok then vim.notify(tostring(parsed_err), vim.log.levels.ERROR); return end
      if not succeeded or #vim.tbl_filter(function(item) return item.valid == 1 end, vim.fn.getqflist()) > 0 then
        vim.cmd.copen()
      else
        vim.cmd.cclose()
      end
      vim.notify(succeeded and (label .. ' succeeded') or (label .. ' failed; see quickfix'),
        succeeded and vim.log.levels.INFO or vim.log.levels.WARN)
    end)
  end)
  if not started then
    vim.notify('Could not start ' .. label:lower() .. ': ' .. tostring(process), vim.log.levels.ERROR)
    return false
  end
  job.process = process
  build_job = job
  return true
end

function M.build(command)
  local root = M.build_root()
  if not command or command == '' then
    command = last_commands[root]
    if not command then
      if vim.fn.filereadable(root .. '/Cargo.toml') == 1 then
        command = 'cargo build --message-format=short'
      elseif vim.fn.filereadable(root .. '/build/CMakeCache.txt') == 1 then
        command = 'cmake --build build'
      elseif vim.fn.filereadable(root .. '/Makefile') == 1 then
        command = 'make'
      else
        vim.ui.input({ prompt = 'Build command: ' }, function(input)
          if input and input ~= '' then M.build(input) end
        end)
        return
      end
    end
  end
  if run_command(command, root, 'Build') then last_commands[root] = command end
end

function M.test(path)
  local root = M.project_root()
  if not path or path == '' then path = vim.api.nvim_buf_get_name(0) end
  if path == '' then vim.notify('Choose a lit test with :Test path', vim.log.levels.WARN); return end
  local target = path:match('^/') and path or vim.fs.joinpath(root, path)
  if vim.fn.filereadable(target) == 0 and vim.fn.isdirectory(target) == 0 then
    vim.notify('Test path not found: ' .. target, vim.log.levels.ERROR)
    return
  end
  local lit = vim.fs.joinpath(root, 'build/bin/llvm-lit')
  if vim.fn.executable(lit) ~= 1 then lit = vim.fn.exepath('llvm-lit') end
  if lit == '' then vim.notify('llvm-lit is not available in build/bin or PATH', vim.log.levels.ERROR); return end
  local command = vim.fn.shellescape(lit) .. ' ' .. vim.fn.shellescape(target)
  if run_command(command, root, 'Test') then last_tests[root] = command end
end

function M.repeat_test()
  local root = M.project_root()
  local command = last_tests[root]
  if not command then vim.notify('No test to repeat for this project', vim.log.levels.WARN); return end
  run_command(command, root, 'Test')
end

function M.setup_debugger()
  local dap = require('dap')
  require('rust_tests').setup_adapter(dap)
  dap.adapters.lldb = function(callback)
    local command = vim.fn.exepath('lldb-dap')
    if command == '' then
      vim.notify('lldb-dap is not on PATH. Install the system LLDB package.', vim.log.levels.ERROR)
      return
    end
    callback({ type = 'executable', command = command })
  end
  dap.adapters.rust_gdb = function(callback)
    local command = vim.fn.exepath('rust-gdb')
    if command == '' then
      vim.notify('rust-gdb is not on PATH. Install the Rust toolchain and GDB.', vim.log.levels.ERROR)
      return
    end
    callback({ type = 'executable', command = command, args = { '--interpreter=dap' } })
  end
  local function launch_config(ft, adapter, name)
    return {
      name = name, type = adapter, request = 'launch',
      program = function()
        local root = M.build_root()
        local prefix = ft == 'rust' and '/target/debug/' or '/build/'
        local path = vim.fn.input('Executable: ', root .. prefix, 'file')
        if path == '' then return dap.ABORT end
        return vim.fn.fnamemodify(path, ':p')
      end,
      cwd = M.build_root, stopOnEntry = false,
    }
  end
  dap.configurations.rust = { launch_config('rust', 'rust_gdb', 'Launch executable (rust-gdb)') }
  for _, ft in ipairs({ 'c', 'cpp', 'asm', 'nasm' }) do
    dap.configurations[ft] = { launch_config(ft, 'lldb', 'Launch executable (system LLDB)') }
  end
  -- External tools are managed outside Neovim; loading DAP never downloads them.
end

-- Resolve the file under the terminal cursor before changing windows. gF
-- also understands the line-number suffix used by compiler output.
local function terminal_file_jump(with_line)
  local path = vim.fn.expand('<cfile>')
  if path == '' then return end
  local filename = vim.v.count1 == 1 and resolve_source_file(path) or nil
  if not filename then
    local found = vim.fn.findfile(path, vim.bo.path, vim.v.count1)
    if found ~= '' then filename = vim.fs.abspath(found) end
  end
  if not filename then
    vim.notify('Source file not found: ' .. path, vim.log.levels.WARN)
    return
  end
  local line
  if with_line then
    local text = vim.api.nvim_get_current_line()
    local cursor = vim.fn.col('.')
    local _, finish = text:find(path, 1, true)
    while finish and finish < cursor do
      _, finish = text:find(path, finish + 1, true)
    end
    local suffix = finish and text:sub(finish + 1) or ''
    line = tonumber(suffix:match('^%s*line%s+(%d+)') or suffix:match('^%s*[^%w]?%s*(%d+)'))
  end
  require('navigation_history').open_source(vim.fn.bufadd(filename))
  if line and line > 0 then
    vim.api.nvim_win_set_cursor(0, { math.min(line, vim.api.nvim_buf_line_count(0)), 0 })
    vim.cmd('normal! zv')
  end
end

local function terminal_quickfix_jump(direction)
  local list = vim.fn.getqflist({ items = 1, idx = 0 })
  local index = list.idx
  local item
  for _ = 1, vim.v.count1 do
    repeat
      index = index + direction
      item = list.items[index]
      if not item then
        vim.notify('No more quickfix entries', vim.log.levels.WARN)
        return
      end
    until item.valid == 1 and item.bufnr > 0
  end
  require('navigation_history').open_source(item.bufnr)
  vim.cmd.cc({ args = { tostring(index) } })
end

local function quickfix_enter()
  local list, is_loclist = current_list()
  local origin = is_loclist and list.filewinid or vim.fn.win_getid(vim.fn.winnr('#'))
  if origin and origin > 0 and vim.api.nvim_win_is_valid(origin)
      and vim.bo[vim.api.nvim_win_get_buf(origin)].buftype == 'terminal' then
    local index = vim.fn.line('.')
    local item = list.items[index]
    if item and item.valid == 1 and item.bufnr > 0 then
      if is_loclist then
        vim.fn.setloclist(origin, {}, 'a', { idx = index })
        M.jump_to_compiler_location()
      else
        require('navigation_history').open_source(item.bufnr)
        vim.cmd.cc({ args = { tostring(index) } })
        require('navigation_history').definition_list_jump(list.id)
      end
      return
    end
  end
  vim.cmd.normal({ args = { vim.keycode('<CR>') }, bang = true })
  if not is_loclist then require('navigation_history').definition_list_jump(list.id) end
end

function M.setup()
  vim.opt.autoread = true
  vim.lsp.handlers['textDocument/rename'] = rename_and_save
  local group = vim.api.nvim_create_augroup('UserExternalReload', { clear = true })
  local jump_group = vim.api.nvim_create_augroup('UserCompilerOutputJump', { clear = true })
  local browser_links = require('browser_links')
  local function bind_output_jump(buf)
    vim.keymap.set('n', 'gd', function()
      if not browser_links.open_under_cursor() then M.jump_to_compiler_location() end
    end, { buffer = buf, desc = 'Open web link or go to compiler source location' })
  end
  vim.api.nvim_create_autocmd('FileType', {
    group = jump_group,
    pattern = 'qf',
    callback = function(event)
      bind_output_jump(event.buf)
      vim.keymap.set('n', '<CR>', quickfix_enter, { buffer = event.buf, desc = 'Open quickfix location' })
    end,
  })
  vim.api.nvim_create_autocmd('TermOpen', {
    group = jump_group,
    callback = function(event)
      -- A terminal can start in a different directory from the editor.
      -- Keep its launch directory for jumps after the shell has exited.
      local name = vim.api.nvim_buf_get_name(event.buf)
      local cwd = name:match('^term://(.-)//%d+:')
      if cwd then cwd = vim.fs.normalize(cwd, { expand_env = false }) end
      vim.b[event.buf].compiler_terminal_cwd =
        cwd and vim.fn.isdirectory(cwd) == 1 and cwd or vim.fn.getcwd()
      bind_output_jump(event.buf)
      local navigation = require('navigation_history')
      local function jump_map(key, callback, description)
        vim.keymap.set('n', key, callback, { buffer = event.buf, desc = description })
      end
      jump_map('gf', function() terminal_file_jump(false) end, 'Open file under cursor')
      jump_map('gF', function() terminal_file_jump(true) end, 'Open file at source line')
      jump_map('<leader>o', function() navigation.terminal_jump(-1) end, 'Go backward in the jumplist')
      for _, key in ipairs({ '<leader>i', '<Tab>' }) do
        jump_map(key, function() navigation.terminal_jump(1) end, 'Go forward in the jumplist')
      end
      jump_map(']q', function() terminal_quickfix_jump(1) end, 'Next quickfix error')
      jump_map('[q', function() terminal_quickfix_jump(-1) end, 'Previous quickfix error')
      if event.buf == vim.api.nvim_get_current_buf() then vim.cmd.startinsert() end
    end,
  })
  vim.api.nvim_create_autocmd('TermRequest', {
    group = jump_group,
    callback = function(event)
      if vim.bo[event.buf].buftype ~= 'terminal' then return end
      local host, encoded_path = event.data.sequence:match('^\27%]7;file://([^/]*)(/[^%c]*)')
      if not host or (host ~= '' and host ~= 'localhost' and host ~= vim.uv.os_gethostname()) then return end
      local cwd = vim.uri_decode(encoded_path)
      if vim.fn.isdirectory(cwd) == 1 then vim.b[event.buf].compiler_terminal_cwd = cwd end
    end,
    desc = 'Remember terminal shell directory from OSC 7',
  })
  vim.api.nvim_create_autocmd({ 'FocusGained', 'TermClose' }, {
    group = group, callback = function() vim.cmd('checktime') end,
  })
  vim.api.nvim_create_autocmd('VimLeavePre', { group = group, callback = function()
    stop_build(true)
  end })
  vim.api.nvim_create_user_command('Build', function(opts) M.build(opts.args) end, { nargs = '*', force = true })
  vim.api.nvim_create_user_command('BuildStop', function() stop_build(false) end, { force = true })
  vim.api.nvim_create_user_command('Test', function(opts) M.test(opts.args) end,
    { nargs = '?', complete = 'file', force = true })
  vim.api.nvim_create_user_command('TestRepeat', M.repeat_test, { force = true })
  require('rust_tests').setup()
  local map = vim.keymap.set
  map('n', '<leader>gg', '<cmd>Git<cr>', { desc = 'Git status' })
  map('n', '<leader>gb', '<cmd>Telescope git_branches<cr>', { desc = 'Git branches' })
  map('n', '<leader>gl', '<cmd>Telescope git_commits<cr>', { desc = 'Git commit log' })
  map('n', '<leader>gc', '<cmd>Git commit<cr>', { desc = 'Git commit' })
  map('n', '<leader>gf', '<cmd>Git blame<cr>', { desc = 'Blame current file' })
  map('n', '<leader>gu', function() require('gitsigns').toggle_signs() end, { desc = 'Toggle Git signs' })
  map('n', '<leader>gi', function() require('gitsigns').toggle_current_line_blame() end,
    { desc = 'Toggle inline Git blame' })
  map('n', ']h', function() require('gitsigns').nav_hunk('next') end, { desc = 'Next Git hunk' })
  map('n', '[h', function() require('gitsigns').nav_hunk('prev') end, { desc = 'Previous Git hunk' })
  map('n', '<leader>gs', function() require('gitsigns').stage_hunk() end, { desc = 'Stage hunk' })
  map('n', '<leader>gp', function() require('gitsigns').preview_hunk() end, { desc = 'Preview hunk' })
  map('n', '<leader>gh', function() require('gitsigns').blame_line({ full = true }) end, { desc = 'Blame line' })
  map('n', '<leader>gd', function() require('gitsigns').diffthis() end, { desc = 'Diff file against Git index' })
  map('n', '<leader>bb', function() M.build() end, { desc = 'Build / repeat build' })
  map('n', '<leader>bc', function()
    vim.ui.input({ prompt = 'Build command: ' }, function(input) if input and input ~= '' then M.build(input) end end)
  end, { desc = 'Set and run build command' })
  map('n', '<leader>bs', '<cmd>BuildStop<cr>', { desc = 'Stop build' })
  map('n', '<leader>bo', '<cmd>copen<cr>', { desc = 'Open build quickfix' })
  map('n', '<leader>tt', function() M.test() end, { desc = 'Run current lit test' })
  map('n', '<leader>tr', M.repeat_test, { desc = 'Repeat last lit test' })
  map('n', ']q', '<cmd>cnext<cr>', { desc = 'Next quickfix error' })
  map('n', '[q', '<cmd>cprevious<cr>', { desc = 'Previous quickfix error' })
  local function debug_key(key, method, description)
    map('n', key, function() require('dap')[method]() end, { desc = description })
  end
  debug_key('<leader>db', 'toggle_breakpoint', 'Toggle breakpoint')
  debug_key('<leader>dc', 'continue', 'Debug start / continue')
  debug_key('<leader>dt', 'terminate', 'Terminate debugger')
  debug_key('<leader>dn', 'step_over', 'Debug step over')
  debug_key('<leader>di', 'step_into', 'Debug step into')
  debug_key('<leader>do', 'step_out', 'Debug step out')
  map('n', '<leader>dr', function() require('dap').repl.toggle() end, { desc = 'Debug console' })
  map('n', '<leader>dv', function()
    local widgets = require('dap.ui.widgets')
    widgets.centered_float(widgets.scopes)
  end, { desc = 'Debug variables / scopes' })
  map('n', '<leader>dh', function() require('dap.ui.widgets').hover() end, { desc = 'Debug value under cursor' })
end

return M
