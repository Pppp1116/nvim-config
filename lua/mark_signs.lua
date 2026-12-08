local M = {}
local api = vim.api
local namespace = api.nvim_create_namespace('UserMarkSigns')

local function refresh(buf, global_marks)
  if not api.nvim_buf_is_loaded(buf) or vim.bo[buf].buftype ~= '' then return end

  api.nvim_buf_clear_namespace(buf, namespace, 0, -1)
  local line_count = api.nvim_buf_line_count(buf)
  local function place(marks, pattern, highlight)
    for _, mark in ipairs(marks) do
      local letter = mark.mark:sub(2)
      local owner, line = mark.pos[1], mark.pos[2]
      if owner == buf and line > 0 and line <= line_count and letter:match(pattern) then
        api.nvim_buf_set_extmark(buf, namespace, line - 1, 0, {
          sign_text = letter, sign_hl_group = highlight, priority = 1,
        })
      end
    end
  end

  place(vim.fn.getmarklist(buf), '^[a-z]$', 'UserLocalMarkSign')
  place(global_marks or vim.fn.getmarklist(), '^[A-Z]$', 'UserGlobalMarkSign')
end

local function refresh_visible()
  local global_marks = vim.fn.getmarklist()
  local seen = {}
  for _, win in ipairs(api.nvim_list_wins()) do
    local buf = api.nvim_win_get_buf(win)
    if not seen[buf] then
      seen[buf] = true
      refresh(buf, global_marks)
    end
  end
end

function M.setup()
  local group = api.nvim_create_augroup('UserMarkSigns', { clear = true })
  local function highlight()
    api.nvim_set_hl(0, 'UserLocalMarkSign', { fg = '#89B4FA' })
    api.nvim_set_hl(0, 'UserGlobalMarkSign', { fg = '#CBA6F7' })
  end

  api.nvim_create_autocmd('ColorScheme', { group = group, callback = highlight })
  api.nvim_create_autocmd('MarkSet', {
    group = group, pattern = '[a-zA-Z]',
    -- Moving a global mark can also remove its sign from another window.
    callback = refresh_visible,
  })
  api.nvim_create_autocmd({ 'BufWinEnter', 'TextChanged', 'TextChangedI', 'TextChangedP' }, {
    group = group, callback = function(event) refresh(event.buf) end,
  })
  highlight()
  refresh_visible()
end

return M
