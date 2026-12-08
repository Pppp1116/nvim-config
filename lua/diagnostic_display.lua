local M = {}

function M.setup()
  local config = vim.diagnostic.config()
  local severity = vim.diagnostic.severity
  local normal, without_warnings = {}, {}
  for _, handler in ipairs({ 'virtual_text', 'signs', 'underline' }) do
    local options = config[handler]
    normal[handler] = options
    if options then
      without_warnings[handler] = vim.tbl_extend('force', type(options) == 'table' and options or {}, {
        severity = { severity.ERROR, severity.INFO, severity.HINT },
      })
    else
      without_warnings[handler] = false
    end
  end

  local warnings_hidden = false
  vim.keymap.set('n', '<leader>xw', function()
    warnings_hidden = not warnings_hidden
    vim.diagnostic.config(warnings_hidden and without_warnings or normal)
  end, { desc = 'Toggle inline warnings' })
end

return M
