local M = {}
local api = vim.api
local ns = api.nvim_create_namespace('user.compiler_diagnostic')

local function report(d)
  local rendered = vim.tbl_get(d, 'user_data', 'lsp', 'data', 'rendered')
  return type(rendered) == 'string' and vim.trim(rendered) ~= '' and rendered or nil
end

-- Neovim 0.13 tracks diagnostics as extmarks as the user edits. A compiler
-- excerpt for a shifted/invalidated span may be stale; keep the native
-- message in that case. Older Neovim versions have only the stored range.
local function current_line(buf, row)
  local ok, shared = pcall(require, 'vim.diagnostic._shared')
  local found = {}
  for _, d in ipairs(vim.diagnostic.get(buf)) do
    local start, finish, end_col, valid = d.lnum, d.end_lnum or d.lnum, d.end_col or d.col, true
    local moved = false
    if ok and type(shared.get_logical_pos) == 'function' then
      local first, col, last, last_col, live = shared.get_logical_pos(d)
      -- A zero-column exclusive end may be represented by the end of
      -- the preceding line in Neovim's logical range.
      local same_end = last == d.end_lnum and last_col == d.end_col
      if not same_end and d.end_lnum > d.lnum and d.end_col == 0 and last == d.end_lnum - 1 then
        local line = api.nvim_buf_get_lines(buf, last, last + 1, false)[1]
        same_end = line ~= nil and last_col == #line
      end
      moved = first ~= d.lnum or col ~= d.col or not same_end
      start, finish, end_col, valid = first, last, last_col, live
    end
    if row >= start and row <= finish and (start == finish or row ~= finish or end_col ~= 0) then
      found[#found + 1] = { diagnostic = d, rendered = valid and not moved and report(d) or nil }
    end
  end
  table.sort(found, function(a, b)
    local x, y = a.diagnostic, b.diagnostic
    if x.severity ~= y.severity then return x.severity < y.severity end
    if x.col ~= y.col then return x.col < y.col end
    return x.message < y.message
  end)
  return found
end

-- The compiler uses SGR sequences for colors and bold text. Decode only that
-- presentation subset into buffer highlights. This is a regular readonly
-- float, not a terminal job: other escape sequences cannot do anything.
local function ansi_lines(raw)
  local lines, marks, fg, bold = {}, {}, nil, false
  local function sgr(params)
    local codes = vim.split(params, ';', { plain = true })
    local i = 1
    while i <= #codes do
      local code = tonumber(codes[i]) or 0
      if code == 0 then fg, bold = nil, false
      elseif code == 1 then bold = true
      elseif code == 22 then bold = false
      elseif code == 39 then fg = nil
      elseif code >= 30 and code <= 37 then fg = code - 30
      elseif code >= 90 and code <= 97 then fg = code - 90 + 8
      elseif code == 38 or code == 48 then
        local mode = tonumber(codes[i + 1])
        if mode == 5 then
          local color = tonumber(codes[i + 2])
          if code == 38 then fg = color and color >= 0 and color < 16 and color or nil end
          i = i + 2
        elseif mode == 2 then
          if code == 38 then fg = nil end
          i = i + 4
        end
      end
      i = i + 1
    end
  end
  local function strip(value)
    -- Other CSI/OSC/control sequences must remain inert. Dropping controls
    -- also ensures valid Neovim buffer lines; keep tabs for span alignment.
    return (value:gsub('\27%[[0-?]*[ -/]*[@-~]', '')
      :gsub('\27%][^\7\27]*\7', '')
      :gsub('\27%][^\27]*\27\\', '')
      :gsub('[%z\1-\8\11-\31\127]', ''))
  end
  for line in vim.gsplit(raw:gsub('\r\n', '\n'), '\n', { plain = true }) do
    local chunks, offset, col = {}, 1, 0
    local function append(fragment)
      fragment = strip(fragment)
      if fragment == '' then return end
      chunks[#chunks + 1] = fragment
      if fg or bold then
        marks[#marks + 1] = { row = #lines, start = col, finish = col + #fragment, fg = fg, bold = bold }
      end
      col = col + #fragment
    end
    while true do
      local first, last, params = line:find('\27%[([%d;]*)m', offset)
      if not first then append(line:sub(offset)); break end
      append(line:sub(offset, first - 1))
      sgr(params)
      offset = last + 1
    end
    lines[#lines + 1] = table.concat(chunks)
  end
  -- open_floating_preview trims empty leading/trailing lines; align marks
  -- with those same rows so an ANSI-only first line cannot shift highlights.
  local first, last = 1, #lines
  while first < last and lines[first] == '' do first = first + 1 end
  while last > first and lines[last] == '' do last = last - 1 end
  return vim.list_slice(lines, first, last), marks, first - 1
end

local function highlight(mark)
  local name = 'UserCompilerAnsi' .. tostring(mark.fg or 'Default') .. (mark.bold and 'Bold' or '')
  local color
  if vim.g.colors_name == 'catppuccin-mocha' then
    local p = require('catppuccin.palettes.mocha')
    local colors = { p.surface1, p.red, p.green, p.yellow, '#9cace7', p.mauve, p.teal, p.text,
      p.overlay1, p.red, p.green, p.yellow, '#9cace7', p.mauve, p.teal, p.text }
    color = mark.fg and colors[mark.fg + 1] or nil
  elseif mark.fg then
    local groups = { 'Comment', 'DiagnosticError', 'String', 'DiagnosticWarn', 'DiagnosticInfo', 'Special', 'DiagnosticHint', 'Normal' }
    color = api.nvim_get_hl(0, { name = groups[mark.fg % 8 + 1], link = false }).fg
  end
  api.nvim_set_hl(0, name, { fg = color, bold = mark.bold })
  return name
end

local function plain_report(d)
  local levels = { 'error', 'warning', 'info', 'hint' }
  local colors = { 31, 33, 36, 34 }
  local sev = d.severity or vim.diagnostic.severity.ERROR
  local title = levels[sev] or 'diagnostic'
  if d.code then title = title .. '[' .. tostring(d.code) .. ']' end
  if d.source then title = title .. ' (' .. d.source .. ')' end
  return ('\27[1;%dm%s:\27[0m %s'):format(colors[sev] or 37, title, d.message)
end

function M.open()
  local buf, row = api.nvim_get_current_buf(), api.nvim_win_get_cursor(0)[1] - 1
  local diagnostics = current_line(buf, row)
  if not vim.iter(diagnostics):any(function(item) return item.rendered ~= nil end) then
    return vim.diagnostic.open_float({ scope = 'line', max_width = math.max(1, math.min(100, vim.o.columns - 6)),
      max_height = math.max(1, math.floor(vim.o.lines * 0.68)) })
  end

  -- Keep every distinct report, including ordinary diagnostics on a line
  -- with compiler output. Multiple primary spans can carry the same report.
  local blocks, seen = {}, {}
  for _, item in ipairs(diagnostics) do
    if item.rendered then
      if not seen[item.rendered] then
        blocks[#blocks + 1] = vim.trim(item.rendered)
        seen[item.rendered] = true
      end
    else
      -- A native RA duplicate with an overlapping span and matching code
      -- and message is already included in its rich rustc report.
      local matches = 0
      for _, other in ipairs(diagnostics) do
        if other.rendered and require('rust_diagnostics').equivalent(item.diagnostic, other.diagnostic) then
          matches = matches + 1
        end
      end
      if matches ~= 1 then blocks[#blocks + 1] = plain_report(item.diagnostic) end
    end
  end
  local lines, marks, trimmed = ansi_lines(table.concat(blocks, '\n\n'))
  local floating, win = vim.lsp.util.open_floating_preview(lines, 'plaintext', {
    border = 'rounded', focus = false, focus_id = 'user-compiler-diagnostic',
    max_width = math.max(1, math.min(100, vim.o.columns - 6)),
    max_height = math.max(1, math.floor(vim.o.lines * 0.68)),
    title = ' Compiler diagnostic ', title_pos = 'center',
  })
  vim.wo[win].linebreak = false
  vim.wo[win].breakindent = false
  local styles = {}
  for _, mark in ipairs(marks) do
    local row_index = mark.row - trimmed
    if row_index >= 0 and row_index < #lines then
      local key = tostring(mark.fg) .. tostring(mark.bold)
      styles[key] = styles[key] or highlight(mark)
      api.nvim_buf_set_extmark(floating, ns, row_index, mark.start, {
        end_col = mark.finish, hl_group = styles[key],
      })
    end
  end
  return floating, win
end

return M
