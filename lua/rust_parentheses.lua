local M = {}
local api = vim.api

local function needs_close(pair, line, row, col)
  local open, close = pair:sub(1, 1), pair:sub(2)
  local parser = vim.treesitter.get_parser(0)
  local tree = parser and parser:parse()[1]
  if not tree then return false end

  local root = tree:root()
  local first = root:descendant_for_range(row, col, row, col + 1)
  if not first or first:type() ~= close then return false end

  -- Only consider missing delimiters at this run of closers. A missing
  -- delimiter later in the expression should not stop us skipping this one.
  local pattern = vim.pesc(close)
  local close_run = line:sub(col + 1):match('^[' .. pattern .. ' \t]*' .. pattern)
  local stop = col + #close_run
  local node = root:descendant_for_range(row, stop - 1, row, stop)
  while node do
    local end_row, end_col = node:end_()
    local is_error = node:type() == 'ERROR'
    if end_row ~= row or (end_col ~= stop and not (is_error and line:sub(stop + 1, end_col):match('^[ \t;]*$'))) then
      break
    end
    local last = node:child(node:child_count() - 1)
    if last and last:missing() and last:type() == close then return true end

    -- Recovery can leave bare opening delimiters in an ERROR node.
    if is_error then
      local balance = 0
      for child in node:iter_children() do
        if child:type() == open then balance = balance + 1 end
        if child:type() == close then balance = balance - 1 end
      end
      if balance > 0 then return true end
    end
    node = node:parent()
  end
  return false
end

function M.close(close)
  local mini_pairs = require('mini.pairs')
  local mapping = mini_pairs.config.mappings[close]
  local keys = mini_pairs.close(mapping.pair, mapping.neigh_pattern)
  if keys == close then return keys end

  local row, col = unpack(api.nvim_win_get_cursor(0))
  return needs_close(mapping.pair, api.nvim_get_current_line(), row - 1, col) and close or keys
end

function M.complete(source, context, item, done, apply)
  if item.client_name ~= 'rust-analyzer' then return source:execute(context, item, done, apply) end

  -- Blink compensates edit ranges for cursor movement during LSP resolve.
  -- Only crossing existing closers can safely reuse the original context.
  local row, col = unpack(context.cursor)
  local current_row, current_col = unpack(api.nvim_win_get_cursor(0))
  if api.nvim_get_current_buf() ~= context.bufnr or api.nvim_get_mode().mode ~= 'i'
    or current_row ~= row or api.nvim_get_current_line() ~= context.line
    or (current_col ~= col and not context.line:sub(col + 1, current_col):match('^[%)%]%}]+$')) then
    return done()
  end

  -- Blink can refresh the menu context after a skip while retaining an item
  -- fetched before it. In that case the acceptance cursor is already past
  -- the enclosing closer. Protect the text from the item's original cursor
  -- as well as from the acceptance cursor.
  local item_col = math.min(item.cursor_column or col, col)
  local delimiter = context.line:find('[()%[%]{}]', item_col + 1)
  local insert_col = col
  if delimiter and delimiter <= col then
    if not context.line:sub(delimiter, col):match('^[%)%]%}]+$') then return done() end
    insert_col = delimiter - 1
  end

  local edit = item.textEdit
  local first, last = edit.range.start, edit.range['end']
  if first.line ~= row - 1 or last.line ~= row - 1 or first.character > insert_col or last.character < insert_col then
    return done()
  end
  if delimiter then last.character = math.min(last.character, delimiter - 1) end

  -- Keep an existing argument list when the server also supplies a call snippet.
  if context.line:sub(last.character + 1):match('^%s*%(') then
    local name = item.filterText or item.label
    local text = edit.newText:gsub('%$0$', '')
    if vim.startswith(text, name) and text:sub(#name + 1):match('^%b()$') then
      edit.newText = name
    end
  end

  -- Snippets expand at the cursor after Blink applies the replacement.
  if current_col ~= insert_col then api.nvim_win_set_cursor(0, { row, insert_col }) end
  return source:execute(context, item, done, apply)
end

return M
