local M = {}

function M.guard_special_keys()
  local function cancel() return nil end
  local ignored = { input = cancel, output = cancel }
  setmetatable(require('mini.surround').config.custom_surroundings, {
    __index = function(_, key)
      -- getcharstr() encodes special keys with K_SPECIAL, an invalid UTF-8 lead byte.
      if key:byte() == 0x80 then return ignored end
    end,
  })
end

return M
