local api = vim.api

local function check_highlights()
  local expected = {
    FlashLabel = { bg = 0xf5c2e7, fg = 0x1e1e2e, bold = true },
    FlashMatch = { fg = 0xb4befe },
    FlashCurrent = { fg = 0xb4befe, bold = true },
    FlashBackdrop = { fg = 0x7f849c },
    SnippetPlaceholderSelection = { bg = 0xa6e3a1, fg = 0x1e1e2e, bold = true },
  }
  for group, colors in pairs(expected) do
    local hl = api.nvim_get_hl(0, { name = group })
    assert(hl.fg == colors.fg and hl.bg == colors.bg and hl.bold == colors.bold and not hl.link,
      'wrong highlight for ' .. group)
  end
end

local function checked(callback)
  return function()
    local ok, err = xpcall(callback, debug.traceback)
    if not ok then
      api.nvim_err_writeln(err)
      vim.cmd.cquit()
    end
  end
end

vim.schedule(checked(function()
  check_highlights()
  vim.cmd.colorscheme('default')
  check_highlights()
  vim.cmd.colorscheme('catppuccin')
  check_highlights()

  local lines = { 'start', 'local alpha = alpha' }
  api.nvim_buf_set_lines(0, 0, -1, false, lines)
  api.nvim_win_set_cursor(0, { 1, 0 })
  api.nvim_input(' jalpha')
  vim.defer_fn(checked(function()
    local namespace = assert(api.nvim_get_namespaces().flash)
    local marks = api.nvim_buf_get_extmarks(0, namespace, 0, -1, { details = true })
    local labels = {}
    for _, mark in ipairs(marks) do
      local _, row, col, details = unpack(mark)
      if details.virt_text then
        assert(details.virt_text_pos == 'inline', 'Flash label overlays source text')
        assert(row == 1 and (col == 6 or col == 14), 'Flash label is not before a match')
        local text, highlight = unpack(details.virt_text[1])
        assert(#details.virt_text == 1 and text:match('^ %a $') and highlight == 'FlashLabel',
          'Flash label is missing padding or highlighting')
        labels[col] = text:sub(2, 2)
      end
    end
    assert(labels[6] and labels[14], 'Flash did not label both matches')
    api.nvim_input(labels[14])
    vim.defer_fn(checked(function()
      assert(vim.deep_equal(api.nvim_win_get_cursor(0), { 2, 14 }), 'Flash label did not jump to its match')
      assert(vim.deep_equal(api.nvim_buf_get_lines(0, 0, -1, false), lines), 'Flash changed the source text')
      print('Flash colors, colorscheme reloads and inline labels passed')
      vim.cmd('qa!')
    end), 50)
  end), 50)
end))
