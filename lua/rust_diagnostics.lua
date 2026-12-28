-- A presentation-only view of rust-analyzer's push (rustc) and pull
-- diagnostics. Never change the diagnostic store: floats, jumps and code
-- actions still use the server's original positions and messages.
local M = {}
local api, diagnostic = vim.api, vim.diagnostic
local ERROR, WARN, INFO, HINT = 1, 2, 3, 4
local handler = 'user/rust_compact'
local display_ns = api.nvim_create_namespace('user.rust_diagnostics')
local opener_ns = api.nvim_create_namespace('user.rust_diagnostic_openers')
local attached, managed, visible, pending, counts = {}, {}, {}, {}, {}
local warnings_hidden = false

local tokens = {
  L_PAREN = '(', R_PAREN = ')', L_BRACK = '[', R_BRACK = ']',
  L_CURLY = '{', R_CURLY = '}', SEMICOLON = ';',
}
local closers = { ['('] = ')', ['['] = ']', ['{'] = '}' }

local function lsp(d)
  return d.user_data and d.user_data.lsp or {}
end

local function rendered(d)
  local data = lsp(d).data
  return type(data) == 'table' and type(data.rendered) == 'string' and data.rendered or nil
end

local function expected(d)
  local token = d.source == 'rust-analyzer' and d.code == 'syntax-error'
    and d.message:match('^Syntax Error: expected (%u[%u_]+)$')
  return token and tokens[token] or nil
end

local function opener(buf, d)
  if d.end_lnum ~= d.lnum or d.end_col ~= d.col + 1
    or d.lnum < 0 or d.lnum >= api.nvim_buf_line_count(buf) then return nil end
  local line = api.nvim_buf_get_lines(buf, d.lnum, d.lnum + 1, false)[1] or ''
  local char = line:sub(d.col + 1, d.col + 1)
  return closers[char] and char or nil
end

local function same_span(a, b)
  return a.lnum == b.lnum and a.col == b.col and a.end_lnum == b.end_lnum
    and a.end_col == b.end_col
end

local function overlaps(a, b)
  return a.lnum == b.lnum and a.end_lnum == a.lnum and b.end_lnum == b.lnum
    and a.col < b.end_col and b.col < a.end_col
end

local function relates_to(d, parent, uri)
  local target = lsp(parent).range
  if not target then return false end
  for _, info in ipairs(lsp(d).relatedInformation or {}) do
    if info.location and info.location.uri == uri
      and vim.deep_equal(info.location.range, target) then return true end
  end
  return false
end

local function normalized(message)
  return vim.trim(message:gsub('`', ''):gsub('%s+', ' '))
end

local function equivalent(ra, rustc)
  if ra.source ~= 'rust-analyzer' or rustc.source ~= 'rustc'
    or not ra.code or ra.code ~= rustc.code or ra.severity ~= rustc.severity
    or not (same_span(ra, rustc) or overlaps(ra, rustc)) then return false end
  local ra_text = normalized(ra.message)
  if ra_text == normalized(rustc.message) then return true end
  -- rustc E0308 includes a heading; RA often reports just its detailed text.
  return ra.code == 'E0308' and rustc.message:match('^mismatched types\n')
    and ra_text == normalized(rustc.message:gsub('^mismatched types\n', ''))
end

-- Returns display copies, with only proven compiler duplicates grouped.
function M.compact(buf, diagnostics)
  local hidden, replacement, groups = {}, {}, {}
  local uri = vim.uri_from_bufnr(buf)
  local by_line = {}
  for _, d in ipairs(diagnostics) do
    by_line[d.lnum] = by_line[d.lnum] or {}
    by_line[d.lnum][#by_line[d.lnum] + 1] = d
  end
  -- A rustc mismatch may contain several primary spans. Its exact rendered
  -- message identifies the shared compiler report, not merely its error code.
  for _, d in ipairs(diagnostics) do
    if d.source == 'rustc' and d.severity == ERROR
      and d.message:match('^mismatched closing delimiter: .+\nunclosed delimiter$') then
      local char, key = opener(buf, d), rendered(d)
      if char and key then
        local group = { opening = d, char = char, related = { d } }
        for _, other in ipairs(diagnostics) do
          if other ~= d and other.source == 'rustc' and other.severity == ERROR
            and rendered(other) == key and other.message:match('^mismatched closing delimiter: .+\nmismatched closing delimiter$') then
            group.related[#group.related + 1] = other
            hidden[other] = true
          end
        end
        groups[#groups + 1] = group
      end
    end
  end
  -- EOF unclosed-delimiter errors carry the true opening span as related
  -- information, separately represented as a hint by rust-analyzer.
  for _, d in ipairs(diagnostics) do
    if d.source == 'rustc' and d.severity == ERROR and d.message == 'this file contains an unclosed delimiter' then
      local opening
      for _, other in ipairs(diagnostics) do
        if other.source == 'rustc' and other.message == 'unclosed delimiter'
          and relates_to(other, d, uri) and opener(buf, other) then
          if opening then opening = nil; break end -- multiple openers: leave original intact
          opening = other
        end
      end
      if opening then
        groups[#groups + 1] = { opening = opening, char = opener(buf, opening), related = { d } }
        hidden[d] = true
      end
    end
  end

  for _, group in ipairs(groups) do
    local d = group.opening
    local copy = vim.tbl_extend('force', d, {
      severity = ERROR, message = "Unclosed '" .. group.char .. "' (expected '" .. closers[group.char] .. "')",
      opener = group.char,
    })
    replacement[d] = copy
    local last = d.lnum
    for _, related in ipairs(group.related) do last = math.max(last, related.lnum) end
    local matches = {}
    for _, other in ipairs(diagnostics) do
      if expected(other) == closers[group.char]
        and (other.lnum == d.lnum or (other.lnum >= d.lnum and math.abs(other.lnum - last) <= 1)) then
        matches[#matches + 1] = other
      end
      if other.source == 'rustc' and other.severity == HINT
        and other.message == 'closing delimiter possibly meant for this' then
        for _, related in ipairs(group.related) do
          if relates_to(other, related, uri) then hidden[other] = true end
        end
      end
    end
    -- Do not guess which of multiple parser errors/openers is the same error.
    if #groups == 1 and #matches == 1 then hidden[matches[1]] = true end
  end

  -- Pair only unique, overlapping diagnostics from different producers.
  for _, ra in ipairs(diagnostics) do
    if ra.source == 'rust-analyzer' and not hidden[ra] then
      local matches = {}
      for _, rustc in ipairs(by_line[ra.lnum]) do
        if not hidden[rustc] and equivalent(ra, rustc) then matches[#matches + 1] = rustc end
      end
      if #matches == 1 then
        local duplicate = matches[1]
        local candidates = 0
        for _, other in ipairs(by_line[ra.lnum]) do
          if not hidden[other] and equivalent(other, duplicate) then candidates = candidates + 1 end
        end
        if candidates == 1 then hidden[duplicate] = true end
      end
    end
  end

  local result = {}
  for _, d in ipairs(diagnostics) do
    if not hidden[d] then
      local related_hint = false
      if d.source == 'rustc' and d.severity == HINT and d.message ~= 'unclosed delimiter' and not replacement[d] then
        for _, other in ipairs(diagnostics) do
          if other.source == 'rustc' and other.severity < HINT
            and (other.lnum == d.lnum or hidden[other]) and relates_to(d, other, uri) then
            related_hint = true; break
          end
        end
      end
      if not related_hint then
        local token = expected(d)
        result[#result + 1] = replacement[d] or (token and vim.tbl_extend('force', d, {
          message = "Expected '" .. token .. "'",
        }) or (d.source == 'rustc' and d.code == 'E0308' and d.message:match('^mismatched types\n')
          and vim.tbl_extend('force', d, { message = d.message:gsub('^mismatched types\n', '') }) or d))
      end
    end
  end
  return result
end

local function first_line(message)
  -- Notes/help remain in the native diagnostic float, not repeated inline.
  return (message:match('^[^\n]+') or message):gsub('\r', '')
end

local function render(buf)
  if buf <= 0 or not api.nvim_buf_is_valid(buf) or not api.nvim_buf_is_loaded(buf) then return end
  local opts = diagnostic.config()
  diagnostic.handlers.signs.hide(display_ns, buf)
  diagnostic.handlers.virtual_text.hide(display_ns, buf)
  api.nvim_buf_clear_namespace(buf, opener_ns, 0, -1)
  local all = {}
  for _, items in pairs(visible[buf] or {}) do vim.list_extend(all, items) end
  if #all == 0 then return end
  local compact = M.compact(buf, all)
  table.sort(compact, function(a, b)
    if a.severity ~= b.severity then return a.severity < b.severity end
    if (a.opener ~= nil) ~= (b.opener ~= nil) then return a.opener ~= nil end
    if a.lnum ~= b.lnum then return a.lnum < b.lnum end
    if a.col ~= b.col then return a.col < b.col end
    return a.message < b.message
  end)
  local rows, selected = {}, {}
  for _, d in ipairs(compact) do
    if d.lnum >= 0 and d.lnum < api.nvim_buf_line_count(buf) then
      local row = rows[d.lnum]
      if not row then
        row = { first = vim.tbl_extend('force', d, { message = first_line(d.message) }), extra = 0 }
        rows[d.lnum] = row
        selected[#selected + 1] = row.first
      else
        row.extra = row.extra + 1
      end
      -- Highlight just the verified unmatched opener, not a whole error range.
      if d.opener and opener(buf, d) == d.opener then
        api.nvim_buf_set_extmark(buf, opener_ns, d.lnum, d.col, {
          end_col = d.col + 1, hl_group = 'UserUnclosedDelimiter', priority = 1000,
        })
      end
    end
  end
  for _, row in pairs(rows) do
    if row.extra > 0 then row.first.message = row.first.message .. ' (+' .. row.extra .. ' more)' end
  end
  if opts.signs then
    if opts.signs == true then opts.signs = {} end
    diagnostic.handlers.signs.show(display_ns, buf, selected, opts)
  end
  if opts.virtual_text then
    if opts.virtual_text == true then opts.virtual_text = {} end
    diagnostic.handlers.virtual_text.show(display_ns, buf, selected, opts)
  end
end

local function queue(buf)
  if pending[buf] then return end
  pending[buf] = true
  vim.schedule(function()
    pending[buf] = nil
    render(buf)
  end)
end

function M.setup()
  api.nvim_set_hl(0, 'UserUnclosedDelimiter', { link = 'Error', default = true })
  diagnostic.handlers[handler] = {
    show = function(ns, buf, diagnostics)
      if not managed[ns] then return end
      if buf == 0 then buf = api.nvim_get_current_buf() end
      visible[buf] = visible[buf] or {}
      visible[buf][ns] = diagnostics
      queue(buf)
    end,
    hide = function(ns, buf)
      if not managed[ns] then return end
      if buf == 0 then buf = api.nvim_get_current_buf() end
      if visible[buf] and visible[buf][ns] then
        visible[buf][ns] = nil
        queue(buf)
      end
    end,
  }
  diagnostic.config({ [handler] = false })
  local group = api.nvim_create_augroup('UserRustDiagnosticDisplay', { clear = true })
  api.nvim_create_autocmd('DiagnosticChanged', {
    group = group, callback = function(event) counts[event.buf] = nil end,
  })
  api.nvim_create_autocmd('BufWipeout', {
    group = group, callback = function(event)
      visible[event.buf], pending[event.buf], counts[event.buf] = nil, nil, nil
    end,
  })
end

function M.attach(client)
  if client.name ~= 'rust-analyzer' or type(client.id) ~= 'number' or attached[client.id] then return end
  attached[client.id] = true
  local provider = client.server_capabilities.diagnosticProvider
  local identifier = type(provider) == 'table' and provider.identifier or nil
  for _, ns in ipairs({
    vim.lsp.diagnostic.get_namespace(client.id, false),
    vim.lsp.diagnostic.get_namespace(client.id, true, identifier),
  }) do
    managed[ns] = true
    diagnostic.config({
      signs = false, virtual_text = false,
      [handler] = warnings_hidden and { severity = { ERROR, INFO, HINT } } or true,
    }, ns)
  end
end

function M.warning_filter(hidden)
  warnings_hidden = hidden
  -- Keep the global custom handler disabled. Only RA's own namespaces
  -- should participate in compaction, including when warnings are hidden.
  for ns in pairs(managed) do
    diagnostic.config({ [handler] = hidden and { severity = { ERROR, INFO, HINT } } or true }, ns)
  end
end

function M.counts()
  local buf = api.nvim_get_current_buf()
  if not counts[buf] then
    local result = { error = 0, warn = 0, info = 0, hint = 0 }
    local keys = { [ERROR] = 'error', [WARN] = 'warn', [INFO] = 'info', [HINT] = 'hint' }
    local diagnostics = diagnostic.get(buf)
    if vim.bo[buf].filetype == 'rust' then diagnostics = M.compact(buf, diagnostics) end
    for _, d in ipairs(diagnostics) do
      local key = keys[d.severity]
      if key then result[key] = result[key] + 1 end
    end
    counts[buf] = result
  end
  return counts[buf]
end

return M
