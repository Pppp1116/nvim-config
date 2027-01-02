local M = {}
local api = vim.api
local last
local max_hits = 10000

-- Resume only the latest Telescope/grouped search. Other Snacks pickers must
-- not steal Space f. from the search the user was actually working with.
api.nvim_create_autocmd('User', {
  group = api.nvim_create_augroup('UserGroupedGrepResume', { clear = true }),
  pattern = 'TelescopeFindPre',
  callback = function() last = nil end,
})

local function text(field)
  if field.text ~= nil then return field.text end
  return vim.base64.decode(field.bytes)
end

local function display(value)
  -- Keep file names and offsets exact for navigation; escape control bytes
  -- only in the picker. Tabs occupy one cell in the preview.
  return (value:gsub('\t', ' '):gsub('[%z\1-\31\127]', function(c)
    return string.format('\\x%02x', c:byte())
  end))
end

local function format(item)
  if item.grep_header then
    return {
      { item.open and '▾  ' or '▸  ', 'TelescopePromptPrefix' },
      { display(item.file), 'SnacksPickerFile' },
      { '  ' .. item.count .. (item.truncated and '+' or ''), 'TelescopeResultsComment' },
    }
  end
  local raw = item.line
  local indent = #(raw:match('^[ \t]*') or '')
  local chunks = { { string.format('     %4d  ', item.pos[1]), 'TelescopeResultsComment' } }
  local offset = indent
  for _, range in ipairs(item.ranges) do
    local start, finish = math.max(indent, range.start), math.max(indent, range['end'])
    if start > offset then chunks[#chunks + 1] = { display(raw:sub(offset + 1, start)) } end
    if finish > start then
      chunks[#chunks + 1] = { display(raw:sub(start + 1, finish)), 'TelescopeMatching' }
    end
    offset = math.max(offset, finish)
  end
  chunks[#chunks + 1] = { display(raw:sub(offset + 1)) }
  return chunks
end

function M.open(initial)
  if vim.fn.executable('rg') ~= 1 then
    vim.notify('Install ripgrep to search project text', vim.log.levels.WARN)
    return
  end
  initial = initial or {}
  local cwd = initial.cwd or vim.fn.getcwd()
  local snacks = require('snacks')
  local collapsed = initial.collapsed or {}
  local cache, reuse, query_key, manual_generation, first_generation
  local generation = 0
  local ref
  local state = { cwd = cwd, search = initial.search or '', collapsed = collapsed }
  last = state

  local function rows(group, emit)
    local open = not collapsed[group.file]
    emit({ file = group.file, cwd = cwd, text = group.file, grep_header = true,
      open = open, count = #group.hits, truncated = group.truncated, positions = {} })
    if open then
      for _, item in ipairs(group.hits) do
        -- Snacks mutates items during matching; cached rows must remain fresh.
        emit(vim.tbl_extend('force', {}, item))
      end
    end
  end

  local function finder(opts, ctx)
    generation = generation + 1
    local search = ctx.filter.search
    state.search, state.regex, state.hidden, state.ignored = search, opts.regex, opts.hidden, opts.ignored
    state.follow = opts.follow
    local key = vim.inspect({ search, opts.regex, opts.hidden, opts.ignored, opts.follow })
    local this_generation = generation
    local function title(value)
      vim.schedule(function()
        if not ctx.picker.closed and generation == this_generation then
          ctx.picker.title = value
          ctx.picker:update_titles()
        end
      end)
    end
    if query_key and key ~= query_key then
      collapsed = {}
      state.collapsed = collapsed
    end
    query_key = key
    if search == '' then cache = nil; reuse = false; title('Project search'); return {} end
    if reuse and cache and cache.key == key then
      reuse = false
      title(cache.title)
      local items = {}
      for _, group in ipairs(cache.groups) do rows(group, function(item) items[#items + 1] = item end) end
      return items
    end
    reuse = false
    cache = nil
    title('Project search')
    -- Stable file order, exact byte offsets, and one result per matching line.
    -- JSON also handles filenames containing colons and multiple matches.
    local args = { '--json', '--no-config', '--smart-case', '--sort', 'path',
      '--glob', '!.git', '--max-count', tostring(max_hits + 1) }
    if opts.regex == false then args[#args + 1] = '--fixed-strings' end
    if opts.hidden then args[#args + 1] = '--hidden' end
    if opts.ignored then args[#args + 1] = '--no-ignore' end
    if opts.follow then args[#args + 1] = '--follow' end
    vim.list_extend(args, { '--', search, '.' })
    local proc = require('snacks.picker.source.proc').proc({
      cmd = 'rg', args = args, cwd = cwd, notify = false,
    }, ctx)
    return function(emit)
      local groups, pending = {}, {}
      local total, truncated = 0, false
      proc(function(item)
        local ok, event = pcall(vim.json.decode, item.text)
        if not ok or not event.data then return end
        local data = event.data
        if not data.path then return end
        local file = text(data.path):gsub('^%./', '')
        if event.type == 'match' and data.line_number and #data.submatches > 0 then
          if total >= max_hits then
            truncated = true
            if pending[file] then pending[file].truncated = true end
            return
          end
          total = total + 1
          local group = pending[file] or { file = file, hits = {} }
          pending[file] = group
          local line = text(data.lines):gsub('\r?\n$', '')
          -- rg offsets are bytes, not Unicode character indices.
          local first = data.submatches[1]
          group.hits[#group.hits + 1] = {
            file = file, cwd = cwd, text = file .. ':' .. data.line_number .. ':' .. line,
            line = line, ranges = data.submatches, positions = {}, pos = { data.line_number, first.start },
            end_pos = { data.line_number, first['end'] },
          }
        elseif event.type == 'end' and pending[file] then
          local group = pending[file]
          pending[file] = nil
          groups[#groups + 1] = group
          rows(group, emit)
        end
      end)
      if not ctx.async:aborted() then
        local summary = ('Project search · %d%s results in %d%s files'):format(
          total, truncated and '+' or '', #groups, truncated and '+' or '')
        cache = { key = key, groups = groups, title = summary }
        title(summary)
      end
    end
  end

  local function select_header(picker, file)
    for item, index in picker:iter() do
      if item.grep_header and item.file == file then picker.list:view(index); return end
    end
  end

  local function toggle(picker, item, open)
    if not item or picker.input.filter:clone({ trim = true }).search ~= state.search then return end
    if open == nil then
      if not item.grep_header then return end
      open = not item.open
    end
    if open then collapsed[item.file] = nil else collapsed[item.file] = true end
    reuse = true
    manual_generation = generation + 1
    local expected = manual_generation
    picker:find({ refresh = true, on_done = function()
      if not picker.closed and generation == expected then select_header(picker, item.file) end
    end })
  end

  local function confirm(picker, item)
    if not item then return end
    -- Never act on a previous query while the input's debounce is pending.
    if picker.input.filter:clone({ trim = true }).search ~= state.search then return end
    if item.grep_header then toggle(picker, item); return end
    picker.list:set_selected()
    local win = picker.main
    local from = api.nvim_win_is_valid(win) and {
      win = win, buf = api.nvim_win_get_buf(win), pos = api.nvim_win_get_cursor(win),
    }
    require('snacks_navigation').confirm(picker, function()
      if from and api.nvim_get_current_buf() == from.buf then
        require('navigation_history').record_picker_jump(from)
      end
    end)
  end

  local function right(picker, item)
    if not item or not item.grep_header then return end
    if not item.open then toggle(picker, item, true)
    else picker.list:view(picker.list.cursor + 1) end
  end
  local function left(picker, item)
    if not item then return end
    if item.grep_header and item.open then toggle(picker, item, false)
    elseif not item.grep_header then select_header(picker, item.file) end
  end

  local acts = require('snacks.picker.actions')
  local function manual(action)
    return function(picker, ...)
      manual_generation = generation
      return action(picker, ...)
    end
  end
  local function list_done()
    local picker = ref and ref()
    if not picker or picker.closed then return end
    local current_generation = generation
    vim.schedule(function()
      if picker.closed or generation ~= current_generation or picker.finder:running()
        or current_generation == manual_generation or current_generation == first_generation then return end
      first_generation = current_generation
      -- Enter normally jumps to a result, rather than toggling the first header.
      for item, index in picker:iter() do
        if not item.grep_header then picker.list:view(index); return end
      end
    end)
  end

  local function qflist(picker)
    if picker.input.filter:clone({ trim = true }).search ~= state.search then return end
    local entries = {}
    if cache then
      for _, group in ipairs(cache.groups) do vim.list_extend(entries, group.hits) end
    else
      for item in picker:iter() do if not item.grep_header then entries[#entries + 1] = item end end
    end
    local qf = {}
    for _, item in ipairs(entries) do
      qf[#qf + 1] = { filename = require('snacks').picker.util.path(item),
        lnum = item.pos[1], col = item.pos[2] + 1, text = item.line }
    end
    picker:close()
    vim.fn.setqflist({}, ' ', { title = 'Project search: ' .. state.search, items = qf })
    vim.cmd('botright copen')
  end

  local function scroll(picker, _, action)
    if picker.preview.win:valid() then
      return acts[action.name == 'grep_scroll_down' and 'preview_scroll_down' or 'preview_scroll_up'](picker)
    end
    return acts[action.name == 'grep_scroll_down' and 'list_scroll_down' or 'list_scroll_up'](picker)
  end
  local keys = {
    ['<C-j>'] = false, ['<C-k>'] = false, ['<Tab>'] = false, ['<S-Tab>'] = false,
    ['<C-a>'] = false, ['<S-CR>'] = false, ['<C-s>'] = false, ['<C-t>'] = false, ['<C-v>'] = false,
    ['<C-g>'] = false,
    ['<C-q>'] = { 'grep_qflist', mode = { 'i', 'n' } },
    ['<C-d>'] = { 'grep_scroll_down', mode = { 'i', 'n' } },
    ['<C-u>'] = { 'grep_scroll_up', mode = { 'i', 'n' } },
  }
  return snacks.picker.grep({
    cwd = cwd, title = 'Project search', search = state.search, finder = finder, format = format,
    regex = initial.regex ~= false, hidden = initial.hidden, ignored = initial.ignored, follow = initial.follow,
    matcher = { sort = false, sort_empty = false, on_done = list_done },
    limit_live = max_hits * 2 + 1,
    jump = { close = true, match = false },
    actions = {
      confirm = manual(confirm), grep_right = manual(right), grep_left = manual(left), grep_qflist = qflist,
      grep_scroll_down = manual(scroll), grep_scroll_up = manual(scroll),
      list_up = manual(acts.list_up), list_down = manual(acts.list_down),
      list_top = manual(acts.list_top), list_bottom = manual(acts.list_bottom),
    },
    win = {
      input = { keys = keys },
      list = { keys = vim.tbl_extend('force', {}, keys, {
        ['h'] = 'grep_left', ['l'] = 'grep_right', ['<Left>'] = 'grep_left', ['<Right>'] = 'grep_right',
      }) },
    },
    layout = {
      preview = false,
      layout = {
        box = 'vertical', backdrop = false, width = 0.9, min_width = 48,
        height = 0.85, min_height = 10, border = 'rounded', title = '{title}', title_pos = 'center',
        { win = 'input', height = 1, border = 'bottom' },
        { box = 'horizontal',
          { win = 'list', border = 'none' },
          { win = 'preview', width = 0.45, border = 'left' },
        },
      },
    },
    on_show = function(picker)
      ref = picker:ref()
      -- The actual matching text is already highlighted by rg byte ranges.
      -- Use the same non-bold cursorline as the Telescope search pickers.
      local ns = api.nvim_create_namespace('UserGroupedGrep')
      api.nvim_set_hl(ns, 'SnacksPickerListCursorLine', { link = 'TelescopeSelection' })
      api.nvim_set_hl(ns, 'SnacksPickerPrompt', { link = 'TelescopePromptPrefix' })
      -- Snacks' default counter counts rows (including headers), not hits.
      -- The actual result/file count is in the title instead.
      local bg = api.nvim_get_hl(0, { name = 'SnacksPickerInput', link = false }).bg
        or api.nvim_get_hl(0, { name = 'NormalFloat', link = false }).bg
      if bg then api.nvim_set_hl(ns, 'SnacksPickerTotals', { fg = bg }) end
      for _, window in ipairs({ picker.input.win, picker.list.win }) do
        if window:valid() then api.nvim_win_set_hl_ns(window.win, ns) end
      end
      list_done()
    end,
    on_close = function(picker)
      local search = picker.input.filter:clone({ trim = true }).search
      if search ~= state.search then state.collapsed = {} end
      state.search = search
    end,
  })
end

function M.resume()
  if last then return M.open(last) end
  vim.cmd('Telescope resume')
end

return M
