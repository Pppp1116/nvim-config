local M = {}
local literal_paths = require('literal_paths')
local terminal_cwd

local function current_list()
  if vim.bo.buftype ~= 'quickfix' then return nil end
  local is_loclist = vim.fn.getwininfo(vim.api.nvim_get_current_win())[1].loclist == 1
  if is_loclist then
    return vim.fn.getloclist(0, { items = 1, context = 1, filewinid = 1 }), true
  end
  return vim.fn.getqflist({ items = 1, context = 1 }), false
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

-- Use the same directory context for workspace searches and source jumps.
function M.current_directory()
  local path = current_path()
  return vim.fn.isdirectory(path) == 1 and path or nil
end

-- Resolve relative diagnostic paths in projects without a VCS root.
local function root_for_path(start)
  return vim.fs.root(start, { { 'Cargo.toml', 'CMakeLists.txt', 'Makefile' } }) or start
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

-- Close the current file, not its windows. Use an already-loaded ordinary
-- buffer (or an empty buffer), so changing views cannot start a terminal or
-- load a conflicting swap from an unrelated hidden file.
function M.close_file()
  local api = vim.api
  local buf = api.nvim_get_current_buf()
  if vim.bo[buf].buftype ~= '' or vim.bo[buf].filetype == 'oil' then
    vim.notify('Space bd only closes ordinary file buffers.', vim.log.levels.WARN)
    return
  end
  if vim.bo[buf].modified then
    vim.notify('Save the file first', vim.log.levels.WARN)
    return
  end

  local previous, wrap
  for _, info in ipairs(vim.fn.getbufinfo({ buflisted = 1, bufloaded = 1 })) do
    local other = info.bufnr
    if other ~= buf and vim.bo[other].buftype == '' and vim.bo[other].filetype ~= 'oil' then
      if not wrap or other > wrap then wrap = other end
      if other < buf and (not previous or other > previous) then previous = other end
    end
  end
  local replacement = previous or wrap or api.nvim_create_buf(true, false)
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    if api.nvim_win_is_valid(win) and api.nvim_win_get_buf(win) == buf then
      api.nvim_win_set_buf(win, replacement)
    end
  end
  if api.nvim_buf_is_valid(buf) then
    local ok, err = pcall(api.nvim_buf_delete, buf, {})
    if not ok then vim.notify('Could not close file: ' .. tostring(err), vim.log.levels.WARN) end
  end
end

function M.save_all()
  local failures = {}
  for _, info in ipairs(vim.fn.getbufinfo({ bufloaded = 1, bufmodified = 1 })) do
    local bufnr = info.bufnr
    if vim.api.nvim_buf_is_loaded(bufnr) then
      local buftype = vim.bo[bufnr].buftype
      local name = vim.api.nvim_buf_get_name(bufnr)
      if name ~= '' and (buftype == '' or buftype == 'acwrite') and vim.bo[bufnr].filetype ~= 'oil' then
        local ok, err = pcall(vim.api.nvim_buf_call, bufnr, function() vim.cmd.write() end)
        if not ok then
          failures[#failures + 1] = name .. ': ' .. tostring(err)
        elseif vim.api.nvim_buf_is_valid(bufnr) and vim.bo[bufnr].modified then
          -- Declining an overwrite can return normally without saving.
          failures[#failures + 1] = name .. ': save canceled or unsaved changes remain'
        end
      end
    end
  end
  if #failures > 0 then
    vim.notify('Could not save:\n' .. table.concat(failures, '\n'), vim.log.levels.ERROR)
    return false
  end
  return true
end

local function resolve_source_path(path, list)
  local start = current_path()
  local root = vim.fs.root(start, { { '.git', '.sl' } }) or root_for_path(start)
  local filename = path
  if not path:match('^/') then
    local cwd = terminal_cwd()
    local candidates = {}
    local context = list and list.context
    if type(context) == 'table' and type(context.cwd) == 'string' and vim.fn.isdirectory(context.cwd) == 1 then
      table.insert(candidates, context.cwd)
    end
    if cwd then
      table.insert(candidates, cwd)
      local project = vim.fs.root(cwd, { { '.git', '.sl' } }) or root_for_path(cwd)
      if project then table.insert(candidates, project) end
    end
    table.insert(candidates, root)
    table.insert(candidates, vim.fn.getcwd())
    for _, dir in ipairs(candidates) do
      local candidate = vim.fs.joinpath(dir, path)
      if vim.fn.filereadable(candidate) == 1 then filename = candidate; break end
    end
  end
  return filename
end

local function parse_source_location(text)
  local path, line, column = text:match('^(.-)|(%d+)%s+col%s+(%d+)|')
  if not path then path, line, column = text:match('^(.-)|(%d+)|%s*(%d+)') end
  if not path then path, line, column = text:match('^(.-):(%d+):(%d+)%f[%s:%z,%)%]]') end
  if not path then path, line = text:match('^(.-)|(%d+)|') end
  if not path then path, line = text:match('^(.-):(%d+)%f[%s%z,%)%]]') end
  if not path then path, line = text:match('^(.-):(%d+):[^%d]') end
  if not path then path, line = text:match('^(.-):(%d+):$') end
  if not path then return end
  path = vim.trim(path)
  if (path:sub(1, 1) == '"' and path:sub(-1) == '"')
      or (path:sub(1, 1) == "'" and path:sub(-1) == "'") then
    path = path:sub(2, -2)
  end
  line, column = tonumber(line), tonumber(column) or 1
  if path ~= '' and line and line > 0 and column > 0 then return path, line, column end
end

local function source_location(text)
  -- Keep spaces inside filenames; only trim diagnostic prefixes and outer padding.
  text = text:gsub('\27%[[%d;]*m', '')
  text = text:gsub('^%s*%-%->%s*', ''):gsub('^%s*:::%s*', '')
  text = vim.trim(text)
  local py, pyline = text:match('^File "([^"]+)", line (%d+)')
  if py and tonumber(pyline) > 0 then return py, tonumber(pyline), 1 end

  -- Rust panic headers put a thread name (and sometimes ID) before the path.
  text = text:gsub('^thread%s+.-%s+panicked at%s+', '')
  local stripped = text:gsub('^.-%f[%w]at%s+([^%s:]+:%d+)', '%1')
  if stripped ~= text then
    -- A real filename can itself contain " at ". Prefer that exact path.
    local path, line, column = parse_source_location(text)
    if path and vim.fn.filereadable(resolve_source_path(path, current_list())) == 1 then
      return path, line, column
    end
    return parse_source_location(stripped)
  end
  return parse_source_location(text)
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

-- Jump from a quickfix entry or a rustc output line to its source location.
function M.jump_to_compiler_location(reuse_source_window)
  local origin_win = vim.api.nvim_get_current_win()
  local navigation = require('navigation_history')
  local terminal_origin = navigation.terminal_origin()
  local row = vim.fn.line('.')
  local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
  local list, is_loclist = current_list()
  local function diagnostic_line(index)
    local item = list and list.items[index]
    -- Unparsed quickfix entries have a display-only '||' prefix. Read their
    -- original diagnostic text instead of treating that prefix as a path.
    if item and item.valid ~= 1 then return item.text or '' end
    return lines[index] or ''
  end
  local path, line, column = source_location(diagnostic_line(row))
  local target_buf, lsp_byte_column
  local function loaded_source(buf)
    return buf and vim.api.nvim_buf_is_valid(buf) and vim.api.nvim_buf_is_loaded(buf)
      and vim.bo[buf].buftype == ''
  end
  if list then
    local items = list.items
    local function select_item(index)
      local item = items[index]
      if item and item.valid == 1 and item.bufnr > 0 then
        local filename = vim.api.nvim_buf_get_name(item.bufnr)
        if filename ~= '' and (loaded_source(item.bufnr) or vim.fn.filereadable(filename) == 1) then
          path, line, column = filename, item.lnum, item.col
          target_buf = item.bufnr
          -- LSP locations_to_items has already converted columns to bytes.
          local context = list.context
          lsp_byte_column = type(context) == 'table' and type(context.method) == 'string'
            and vim.startswith(context.method, 'textDocument/')
          return true
        end
        local parsed_path, parsed_line, parsed_column = source_location(diagnostic_line(index))
        if parsed_path then
          path, line, column = parsed_path, parsed_line, parsed_column
          return true
        end
      end
    end
    if select_item(row) then goto open_location end
    if not diagnostic_heading(diagnostic_line(row)) then
      for index = row - 1, math.max(1, row - 12), -1 do
        if diagnostic_heading(diagnostic_line(index)) then break end
        if select_item(index) then goto open_location end
      end
    end
    for index = row + 1, math.min(#items, row + 12) do
      if diagnostic_heading(diagnostic_line(index)) then break end
      if select_item(index) then goto open_location end
    end
  end

  if not path then
    if not diagnostic_heading(diagnostic_line(row)) then
      for index = row - 1, math.max(1, row - 12), -1 do
        if diagnostic_heading(diagnostic_line(index)) then break end
        path, line, column = source_location(diagnostic_line(index))
        if path then break end
      end
    end
    if not path then
      for index = row + 1, math.min(#lines, row + 12) do
        if diagnostic_heading(diagnostic_line(index)) then break end
        path, line, column = source_location(diagnostic_line(index))
        if path then break end
      end
    end
  end
  if not path then
    vim.notify('No source location near this diagnostic', vim.log.levels.WARN)
    return
  end

  ::open_location::
  local filename = resolve_source_path(path, list)
  if not loaded_source(target_buf) and vim.fn.filereadable(filename) == 0 then
    vim.notify('Source file not found: ' .. path, vim.log.levels.WARN)
    return
  end
  local wanted = literal_paths.normalize(filename)
  if reuse_source_window then
    -- Resolve the source before leaving the terminal (its cwd can differ).
    local api = vim.api
    local current = api.nvim_get_current_win()
    local previous = vim.fn.win_getid(vim.fn.winnr('#'))
    local target, fallback
    for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
      local buf = api.nvim_win_get_buf(win)
      local name = api.nvim_buf_get_name(buf)
      if win ~= current and api.nvim_win_get_config(win).relative == ''
          and vim.bo[buf].buftype == '' and vim.bo[buf].filetype ~= 'oil' and name ~= '' then
        if literal_paths.normalize(name) == wanted then
          target = win
          break
        end
        if not fallback or win == previous then fallback = win end
      end
    end
    target = target or fallback
    if not target then
      vim.notify('No existing source window', vim.log.levels.INFO)
      return
    end
    api.nvim_set_current_win(target)
  elseif list then
    local target = is_loclist and list.filewinid or vim.fn.win_getid(vim.fn.winnr('#'))
    local function editor_window(win)
      if not win or win <= 0 or not vim.api.nvim_win_is_valid(win)
        or vim.api.nvim_win_get_tabpage(win) ~= vim.api.nvim_get_current_tabpage()
        or vim.api.nvim_win_get_config(win).relative ~= '' then return false end
      local buf = vim.api.nvim_win_get_buf(win)
      return vim.bo[buf].buftype == '' and vim.bo[buf].filetype ~= 'oil'
    end
    -- Preserve the owner of a location list. For quickfix, prefer an existing
    -- code pane already displaying the target, never a terminal or Oil pane.
    if not is_loclist or not editor_window(target) then
      local fallback
      for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        if editor_window(win) then
          fallback = fallback or win
          if literal_paths.normalize(vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(win))) == wanted then
            target = win
            break
          end
        end
      end
      if not editor_window(target) then target = fallback end
    end
    if editor_window(target) then vim.api.nvim_set_current_win(target) end
  end
  -- Reuse a loaded buffer, including a named file that has never been saved.
  -- Re-editing an already visible modified file throws E37 or reloads disk.
  if literal_paths.normalize(vim.api.nvim_buf_get_name(0)) ~= wanted or not vim.api.nvim_buf_is_loaded(0) then
    local ok, err = pcall(function()
      if loaded_source(target_buf) then
        vim.api.nvim_win_set_buf(0, target_buf)
      else
        vim.cmd.edit(vim.fn.fnameescape(filename))
      end
    end)
    if not ok then
      if not tostring(err):find('E325:', 1, true) then error(err) end
      -- A declined swap conflict is a normal cancellation. If Neovim opened
      -- the requested buffer anyway, finish the jump without a Lua traceback.
    end
    if literal_paths.normalize(vim.api.nvim_buf_get_name(0)) ~= wanted or not vim.api.nvim_buf_is_loaded(0) then
      if (reuse_source_window or list) and vim.api.nvim_win_is_valid(origin_win) then
        vim.api.nvim_set_current_win(origin_win)
      end
      return
    end
  end
  local target = math.max(1, math.min(line or 1, vim.api.nvim_buf_line_count(0)))
  local text = vim.api.nvim_buf_get_lines(0, target - 1, target, false)[1]
  local byte_col = math.max(0, (column or 1) - 1)
  local char_col = vim.str_byteindex(text, 'utf-32', byte_col, false)
  if not lsp_byte_column and char_col ~= byte_col then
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
  navigation.record_terminal_jump(terminal_origin)
end

-- Neovim 0.13.0's built-in OSC 133 prompt marker only checks the lower
-- bound of the event row. A delayed request can refer to an unavailable
-- row in the terminal buffer. Keep the native callback for all valid events.
local function guard_terminal_prompt()
  local version = vim.version()
  if version.major ~= 0 or version.minor ~= 13 or version.patch ~= 0 then return end
  local api = vim.api
  for _, autocmd in ipairs(api.nvim_get_autocmds({ event = 'TermRequest', group = 'nvim.terminal' })) do
    if autocmd.desc == 'Mark shell prompts indicated by OSC 133 sequences for navigation'
      and type(autocmd.callback) == 'function' then
      local native = autocmd.callback
      api.nvim_del_autocmd(autocmd.id)
      api.nvim_create_autocmd('TermRequest', {
        group = autocmd.group, pattern = autocmd.pattern, desc = autocmd.desc .. ' (bounds checked)',
        callback = function(event)
          if event.data.sequence:match('^\027]133;A') then
            local row = event.data.cursor[1]
            if not api.nvim_buf_is_loaded(event.buf) or row < 1
              or row > api.nvim_buf_line_count(event.buf) then return end
          end
          return native(event)
        end,
      })
    end
  end
end

function M.setup()
  guard_terminal_prompt()
  vim.opt.autoread = true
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
      vim.keymap.set('n', 'gD', function() M.jump_to_compiler_location(true) end,
        { buffer = event.buf, desc = 'Go to compiler source in existing code window' })
      if event.buf == vim.api.nvim_get_current_buf() then vim.cmd.startinsert() end
    end,
  })
  vim.api.nvim_create_autocmd('TermRequest', {
    group = jump_group,
    callback = function(event)
      if vim.bo[event.buf].buftype ~= 'terminal' then return end
      local host, encoded_path = event.data.sequence:match('^\27%]7;file://([^/]*)(/[^%c]*)')
      if not host or (host ~= '' and host ~= 'localhost' and host ~= vim.uv.os_gethostname()) then return end
      local cwd = (vim.uri and vim.uri.decode or vim.uri_decode)(encoded_path)
      if vim.fn.isdirectory(cwd) == 1 then vim.b[event.buf].compiler_terminal_cwd = cwd end
    end,
    desc = 'Remember terminal shell directory from OSC 7',
  })
  vim.api.nvim_create_autocmd({ 'FocusGained', 'TermClose' }, {
    group = group, callback = function() vim.cmd('checktime') end,
  })
end

return M
