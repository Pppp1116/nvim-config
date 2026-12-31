local M = {}
local api = vim.api
local paths = require('literal_paths')
local width = vim.fn.strdisplaywidth

-- Width in screen cells, not bytes, so path columns stay aligned with Unicode.
local function shorten(text, limit, left)
  if limit <= 0 then return '' end
  if width(text) <= limit then return text end
  if limit == 1 then return '…' end
  local count = vim.fn.strchars(text)
  local lo, hi = 0, count
  local function part(n) return vim.fn.strcharpart(text, left and count - n or 0, n) end
  while lo < hi do
    local mid = math.floor((lo + hi + 1) / 2)
    if width(part(mid)) <= limit - 1 then lo = mid else hi = mid - 1 end
  end
  return left and ('…' .. part(lo)) or (part(lo) .. '…')
end

local function root_for(buf)
  local file = api.nvim_buf_get_name(buf)
  local best
  for _, client in ipairs(vim.lsp.get_clients({ bufnr = buf, method = 'textDocument/references' })) do
    local root = client.root_dir
    if type(root) == 'string' and root ~= '' and paths.relative(root, file)
      and (not best or #root > #best) then best = root end
  end
  return best or vim.fn.getcwd()
end

local function excerpt(item, limit)
  local raw = item.text or ''
  local indent = #(raw:match('^[ \t]*') or '')
  -- Replace tabs with one space only for display. Byte offsets are unchanged.
  local text = raw:sub(indent + 1):gsub('\t', ' ')
  local first = math.max(0, math.min(#text, (item.col or 1) - 1 - indent))
  local last = item.end_lnum == item.lnum and (item.end_col or item.col) or (#raw + 1)
  last = math.max(first, math.min(#text, (last or 1) - 1 - indent))
  local before, hit, after = text:sub(1, first), text:sub(first + 1, last), text:sub(last + 1)
  if width(text) > limit then
    local hit_width = math.min(limit, width(hit))
    local context = limit - hit_width
    local before_width = math.min(width(before), math.max(math.floor(context * 0.45), context - width(after)))
    before = shorten(before, before_width, true)
    hit = shorten(hit, limit - width(before), false)
    after = shorten(after, limit - width(before) - width(hit), false)
  end
  local code = before .. hit .. after
  return code .. string.rep(' ', math.max(0, limit - width(code))), #before, #before + #hit
end

function M.open(items, from)
  local root = root_for(from.buf)
  local opts = require('telescope.themes').get_dropdown({
    previewer = false,
    layout_config = {
      width = function(_, columns)
        return math.min(columns, math.max(58, math.min(100, math.floor(columns * 0.64))))
      end,
      height = function(_, _, lines) return math.min(lines, math.max(10, math.floor(lines * 0.5))) end,
    },
  })
  local unique, seen = {}, {}
  for _, item in ipairs(items) do
    local key = vim.inspect({ item.filename, item.bufnr, item.lnum, item.col })
    if not seen[key] then unique[#unique + 1] = item; seen[key] = true end
  end
  table.sort(unique, function(a, b)
    if a.filename ~= b.filename then return (a.filename or '') < (b.filename or '') end
    if a.lnum ~= b.lnum then return a.lnum < b.lnum end
    return a.col < b.col
  end)
  local make_native = require('telescope.make_entry').gen_from_quickfix(opts)
  local function make_entry(item)
    local entry = make_native(item)
    local path = (paths.relative(root, entry.filename) or entry.filename) .. ':' .. entry.lnum
    entry.ordinal = (item.text or '') .. ' ' .. path
    entry.display = function(_, picker)
      local available = math.max(8, api.nvim_win_get_width(picker.results_win) - width(picker.selection_caret))
      local path_width = math.max(1, math.floor(available * 0.42))
      local code_width = math.max(1, available - path_width - 2)
      local code, start, finish = excerpt(item, code_width)
      local location = shorten(path, path_width, true)
      return code .. '  ' .. location, {
        { { start, finish }, 'TelescopeMatching' },
        { { #code + 2, #code + 2 + #location }, 'TelescopeResultsComment' },
      }
    end
    return entry
  end
  require('telescope.pickers').new(opts, {
    prompt_title = 'LSP References',
    finder = require('telescope.finders').new_table({ results = unique, entry_maker = make_entry }),
    previewer = false,
    sorter = require('telescope.config').values.generic_sorter(opts),
    push_cursor_on_edit = true,
    push_tagstack_on_edit = true,
  }):find()
end

return M
