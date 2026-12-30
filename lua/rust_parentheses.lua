local M = {}
local api = vim.api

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

  local edit = item.textEdit
  local first, last = edit.range.start, edit.range['end']
  if first.line ~= row - 1 or last.line ~= row - 1 or first.character > col or last.character < col then
    return done()
  end

  local delimiter = context.line:find('[()%[%]{}]', col + 1)
  if delimiter then last.character = math.min(last.character, delimiter - 1) end

  -- rust-analyzer uses a default value in cfg's final snippet tabstop.
  -- Neovim does not select final tabstop text, so typing would leave the
  -- literal "predicate" in the attribute. Keep the final cursor position,
  -- but omit the non-semantic default in this one builtin attribute.
  if item.filterText == 'cfg' and item.insertTextFormat == vim.lsp.protocol.InsertTextFormat.Snippet
    and edit.newText == 'cfg(${0:predicate})' then
    edit.newText = 'cfg($0)'
  end

  -- Keep an existing argument list when the server also supplies a call snippet.
  if context.line:sub(last.character + 1):match('^%s*%(') then
    local name = item.filterText or item.label
    local text = edit.newText:gsub('%$0$', '')
    if vim.startswith(text, name) and text:sub(#name + 1):match('^%b()$') then
      edit.newText = name
    end
  end

  -- Snippets expand at the cursor after Blink applies the replacement.
  if current_col ~= col then api.nvim_win_set_cursor(0, context.cursor) end
  return source:execute(context, item, done, apply)
end

return M
