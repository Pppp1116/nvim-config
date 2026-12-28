local M = {}

function M.setup()
  local config = vim.diagnostic.config()
  local severity = vim.diagnostic.severity
  local normal, without_warnings = {}, {}
  for _, handler in ipairs({ 'virtual_text', 'signs', 'underline' }) do
    local options = config[handler]
    normal[handler] = options
    if options then
      local enabled = type(options) == 'table' and options.severity
      local visible = { severity.ERROR, severity.INFO, severity.HINT }
      -- Preserve any existing severity list when toggling warnings, notably
      -- the underline handler's exclusion of errors.
      if vim.islist(enabled) then
        visible = vim.tbl_filter(function(value) return value ~= severity.WARN end, enabled)
      end
      without_warnings[handler] = vim.tbl_extend('force', type(options) == 'table' and options or {}, {
        severity = visible,
      })
    else
      without_warnings[handler] = false
    end
  end

  local warnings_hidden = false
  vim.keymap.set('n', '<leader>xw', function()
    warnings_hidden = not warnings_hidden
    vim.diagnostic.config(warnings_hidden and without_warnings or normal)
    require('rust_diagnostics').warning_filter(warnings_hidden)
  end, { desc = 'Toggle inline warnings' })
end

return M
