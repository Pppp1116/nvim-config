local M = {}
local api = vim.api
local paths = require('literal_paths')
local expansion_by_root = {}

local function location()
  local name = api.nvim_buf_get_name(0)
  local source = vim.bo.buftype == '' and name ~= '' and not name:find('://', 1, true)
  local directory = require('workflows').current_directory() or vim.fn.getcwd()
  directory = paths.normalize(directory)
  local cwd = paths.normalize(vim.fn.getcwd())
  local within_cwd = paths.relative(cwd, directory) ~= nil
  local function marker(markers)
    local found = vim.fs.root(directory, markers)
    -- An explicitly selected working directory bounds the workspace;
    -- don't climb into a larger unrelated ancestor repository.
    return found and (not within_cwd or paths.relative(cwd, found)) and found or nil
  end
  local root = marker({ '.git' })
    or marker({ { 'Cargo.toml', 'CMakeLists.txt', 'pyproject.toml', 'package.json' } })
    or (within_cwd and cwd ~= paths.normalize(vim.fn.expand('~')) and cwd or directory)
  return paths.normalize(root), source and paths.normalize(name) or directory, source
end

function M.open()
  local snacks = require('snacks')
  local active = snacks.picker.get({ source = 'explorer' })[1]
  if active and active:is_focused() then active:close(); return end
  local root, origin, source = location()
  -- Snacks' hierarchical search uses fd. Retain the old fuzzy picker if it
  -- isn't installed, rather than opening a tree which cannot be searched.
  if vim.fn.executable('fd') ~= 1 and vim.fn.executable('fdfind') ~= 1 then
    vim.notify('Install fd-find for the searchable file tree; using file search', vim.log.levels.INFO)
    return snacks.picker.smart({ cwd = root, filter = { cwd = true } })
  end
  local root_name = vim.fs.basename(root)
  local relative = paths.relative(root, origin) or ''
  local pieces = relative == '.' and {} or vim.split(relative, '/', { plain = true, trimempty = true })
  local title = root_name .. (#pieces > 0 and ' / ' .. table.concat(pieces, ' / ') or '')
  local budget = math.min(88, math.max(46, math.floor(vim.o.columns * 0.60) - 2), vim.o.columns - 2)
  -- Keep the root and file visible even when the path is very deep.
  if vim.fn.strdisplaywidth(title) > budget and #pieces > 2 then
    while #pieces > 2 and vim.fn.strdisplaywidth(root_name .. ' / … / ' .. table.concat(pieces, ' / ')) > budget do
      table.remove(pieces, 1)
    end
    title = root_name .. ' / … / ' .. table.concat(pieces, ' / ')
  end
  local tree = require('snacks.explorer.tree')
  local actions = require('snacks.explorer.actions')
  local expanded = expansion_by_root[root] or {}
  expansion_by_root[root] = expanded

  -- Restore explicit choices without forcing their collapsed ancestors open.
  -- Then open just the current file's path as a temporary orientation cue.
  tree:close_all(root)
  for dir, open in pairs(expanded) do
    if vim.fn.isdirectory(dir) == 1 then tree:find(dir).open = open
    else expanded[dir] = nil end
  end
  tree:open(origin)

  local browse_view, restore_view, was_searching
  local function remember_open(dir)
    while dir and dir ~= root and paths.relative(root, dir) do
      expanded[dir] = true
      dir = vim.fs.dirname(dir)
    end
  end
  local function open_folder(picker, item)
    if not item or not item.dir or item.file == root then return end
    -- Explicitly opening a search-result folder is a change of focus.
    if picker.input.filter.meta.searching then browse_view, restore_view = nil, nil end
    remember_open(item.file)
    tree:open(item.file)
    actions.update(picker, { target = item.file, refresh = true })
  end
  local function close_folder(picker, item)
    if not item then return end
    local dir = item.dir and item.open and item.file or item.parent and item.parent.file
    if not dir or dir == root then return end
    expanded[dir] = false -- leave child choices intact for re-expansion
    tree:close(dir)
    actions.update(picker, { target = dir, refresh = true })
  end
  local function confirm(picker, item)
    if not item then return end
    if item.dir then
      if picker.input.filter.meta.searching or not item.open then
        open_folder(picker, item)
      else
        close_folder(picker, item)
      end
      return
    end
    -- A single focused target is more predictable than bulk selection here.
    picker.list:set_selected()
    require('snacks_navigation').confirm(picker)
  end
  local function right(picker, item)
    if not item or not item.dir then return end
    if not item.open or picker.input.filter.meta.searching then
      open_folder(picker, item)
    else
      -- Descend one row to the first child, if one is visible.
      for child, index in picker:iter() do
        if child.parent and child.parent.file == item.file then
          picker.list:view(index)
          return
        end
      end
    end
  end
  local function left(picker, item)
    if not item or item.file == root then return end
    if item.dir and item.open and not picker.input.filter.meta.searching then
      close_folder(picker, item)
    elseif item.parent then
      actions.reveal(picker, item.parent.file)
    end
  end
  local picker_ref, manual_tick, focused_tick
  local function best_match(matcher)
    local picker = picker_ref and picker_ref()
    if not picker or picker.closed then return end
    local tick = matcher.tick
    if matcher:empty() then
      local view = restore_view
      restore_view = nil
      if view then
        vim.schedule(function()
          if picker.closed or picker.matcher.tick ~= tick or manual_tick == tick then return end
          for item, index in picker:iter() do
            if item.file == view.file then picker.list:view(index, view.top); return end
          end
        end)
      end
      return
    end
    -- Keep the alphabetically sorted hierarchy, but use the query's score
    -- to choose the initial target. Run after the explorer's own on_done.
    vim.schedule(function()
      if picker.closed or picker.matcher.tick ~= tick or manual_tick == tick or focused_tick == tick then return end
      focused_tick = tick
      local query = vim.trim(picker.input.filter.pattern):lower()
      if query == '' then return end
      local best_index, best_quality, best_score
      for item, index in picker:iter() do
        if not item.child_match_only and item.file and item.file ~= root then
          local file = vim.fs.basename(item.file):lower()
          local stem = not item.dir and file:gsub('%.[^.]+$', '') or file
          local quality = file == query and 3 or stem == query and 2 or vim.startswith(file, query) and 1 or 0
          local score = item.score or 0
          if not best_index or quality > best_quality or (quality == best_quality and score > best_score) then
            best_index, best_quality, best_score = index, quality, score
          end
        end
      end
      if best_index then picker.list:view(best_index) end
    end)
  end
  local picker_actions = require('snacks.picker.actions')
  local function manual(action)
    return function(picker, ...)
      manual_tick = picker.matcher.tick
      return action(picker, ...)
    end
  end
  local list_keys = {
    ['<CR>'] = 'project_confirm', ['<2-LeftMouse>'] = 'project_confirm', ['l'] = 'project_right', ['h'] = 'project_left',
    ['<Right>'] = 'project_right', ['<Left>'] = 'project_left',
    -- This is a navigator, not another filesystem mutation interface.
    ['a'] = false, ['d'] = false, ['r'] = false, ['c'] = false,
    ['m'] = false, ['o'] = false, ['p'] = false, ['y'] = false,
    ['<C-c>'] = false, ['<C-t>'] = false, ['.'] = false, ['<BS>'] = false,
    ['Z'] = false,
  }
  return snacks.picker.explorer({
    cwd = root, title = title, focus = 'input', follow_file = source,
    auto_close = true, jump = { close = true },
    tree = true, watch = false, diagnostics = false,
    -- Let the native explorer honor .gitignore, but don't add status badges.
    git_status = true, git_untracked = false,
    hidden = relative:match('^%.') ~= nil and relative ~= '.' or relative:find('/%.') ~= nil,
    exclude = { '.git' },
    matcher = { fuzzy = true, sort_empty = false, on_done = best_match },
    format = function(item, picker)
      local display = vim.tbl_extend('force', {}, item)
      display.status = nil
      local chunks = require('snacks.picker.format').file(display, picker)
      -- Reserve the same two cells for files so directory and file names
      -- align. Distinct chevrons convey state without relying on color.
      local disclosure = item.dir and item.file ~= root and (item.open and '▾ ' or '▸ ') or '  '
      table.insert(chunks, item.parent and 2 or 1, { disclosure, 'SnacksPickerDir' })
      if item.file and paths.normalize(item.file) == origin then
        chunks[#chunks + 1] = { '  ● current', 'SnacksPickerMatch' }
      end
      return chunks
    end,
    actions = {
      project_confirm = manual(confirm), project_right = manual(right), project_left = manual(left),
      list_up = manual(picker_actions.list_up), list_down = manual(picker_actions.list_down),
      list_top = manual(picker_actions.list_top), list_bottom = manual(picker_actions.list_bottom),
      list_scroll_up = manual(picker_actions.list_scroll_up), list_scroll_down = manual(picker_actions.list_scroll_down),
    },
    config = function(opts)
      if not opts.filter or not opts.filter.transform then return opts end
      local native_transform = opts.filter.transform
      opts.filter.transform = function(picker, filter)
        local searching = not filter:is_empty()
        if searching and not was_searching then
          local current = picker:current()
          browse_view = current and { file = current.file, top = picker.list.top } or nil
          restore_view = nil
        elseif not searching and was_searching then
          restore_view, browse_view = browse_view, nil
        end
        was_searching = searching
        return native_transform(picker, filter)
      end
      return opts
    end,
    win = {
      list = { keys = list_keys },
      input = { keys = { ['<CR>'] = { 'project_confirm', mode = { 'i', 'n' } } } },
    },
    layout = {
      preview = false,
      layout = {
        box = 'vertical', backdrop = false, width = 0.60, min_width = 48, max_width = 90,
        height = 0.66, min_height = 12, max_height = 25,
        border = 'rounded', title = '{title}', title_pos = 'left',
        { win = 'input', height = 1, border = 'bottom' },
        { win = 'list', border = 'none' },
      },
    },
    on_show = function(picker)
      picker_ref = picker:ref()
      for _, window in ipairs({ picker.input.win, picker.list.win }) do
        if window.buf and api.nvim_buf_is_valid(window.buf) then
          vim.b[window.buf].user_project_picker = true
        end
      end
      if not source then
        -- Oil/terminal have virtual buffer names. Reveal their real directory
        -- after the initial finder, unless the user has started a search.
        vim.defer_fn(function()
          if picker.closed or not picker.input.filter:is_empty() then return end
          actions.reveal(picker, origin)
        end, 100)
      end
    end,
  })
end

return M
