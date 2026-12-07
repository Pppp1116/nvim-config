local M = {}
local api = vim.api

local function needs_close(line, row, col)
  local parser = vim.treesitter.get_parser(0)
  local tree = parser and parser:parse()[1]
  if not tree then return false end

  local root = tree:root()
  local first = root:descendant_for_range(row, col, row, col + 1)
  if not first or first:type() ~= ')' then return false end

  local close_run = line:sub(col + 1):match('^[) \t]*%)')
  local stop = col + #close_run
  local node = root:descendant_for_range(row, stop - 1, row, stop)
  while node do
    local end_row, end_col = node:end_()
    if end_row ~= row or end_col ~= stop then break end
    local children = node:child_count()
    local last = children > 0 and node:child(children - 1)
    if last and last:missing() and last:type() == ')' then return true end

    -- At an unfinished file's EOF, recovery can leave bare delimiters in an ERROR node.
    if node:type() == 'ERROR' then
      local balance = 0
      for child in node:iter_children() do
        if child:type() == '(' then balance = balance + 1 end
        if child:type() == ')' then balance = balance - 1 end
      end
      if balance > 0 then return true end
    end
    node = node:parent()
  end
  return false
end

function M.close()
  local mini_pairs = require('mini.pairs')
  local keys = mini_pairs.close('()', mini_pairs.config.mappings[')'].neigh_pattern)
  if keys == ')' then return keys end

  local row, col = unpack(api.nvim_win_get_cursor(0))
  local line = api.nvim_get_current_line()
  return needs_close(line, row - 1, col) and ')' or keys
end

function M.complete(source, context, item, done, apply)
  local range = item.textEdit.range
  local first, last = range.start, range['end']
  local restore_cursor
  if item.client_name == 'rust-analyzer' then
    local row, col = unpack(context.cursor)
    -- Blink adjusts the edit using the cursor after LSP resolve. Discard edits
    -- if their context changed, except for moving over existing closers.
    if api.nvim_get_current_buf() ~= context.bufnr or api.nvim_get_mode().mode ~= 'i' then return done() end
    local current_row, current_col = unpack(api.nvim_win_get_cursor(0))
    if current_row ~= row or api.nvim_get_current_line() ~= context.line then return done() end
    if current_col ~= col then
      if not context.line:sub(col + 1, current_col):match('^[%)%]%}]+$') or last.line ~= row - 1 then
        return done()
      end
      last.character = math.min(last.character, col)
      -- Blink expands snippets at the cursor after applying the replacement.
      restore_cursor = context.cursor
    end
    if last.line == row - 1 then
      local closer = context.line:sub(col + 1, last.character):find('[%)%]%}]')
      if closer then last.character = col + closer - 1 end
    end
  end
  if first.line > last.line or (first.line == last.line and first.character > last.character) then return done() end
  if restore_cursor then api.nvim_win_set_cursor(0, restore_cursor) end
  return source:execute(context, item, done, apply)
end

return M
