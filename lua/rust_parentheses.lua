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
  local kind = vim.lsp.protocol.CompletionItemKind
  local row, col = unpack(context.cursor)
  if item.client_name == 'rust-analyzer'
    and (item.kind == kind.Method or item.kind == kind.Function)
    and context.line:sub(col + 1, col + 1) == ')'
  then
    -- Blink adjusts the edit's end using the current cursor after LSP resolve.
    -- Crossing the outer ')' during that wait must not extend the replacement.
    if api.nvim_get_current_buf() ~= context.bufnr or api.nvim_get_mode().mode ~= 'i' then return done() end
    local current_row, current_col = unpack(api.nvim_win_get_cursor(0))
    if current_row ~= row or api.nvim_get_current_line() ~= context.line then return done() end
    if current_col ~= col then
      if not context.line:sub(col + 1, current_col):match('^%)+$') then return done() end
      local edit_end = item.textEdit.range['end']
      if edit_end.line ~= row - 1 then return done() end
      edit_end.character = math.min(edit_end.character, col)
      -- Blink expands snippets at the cursor after applying the replacement.
      api.nvim_win_set_cursor(0, { row, col })
    end
  end
  return source:execute(context, item, done, apply)
end

return M
