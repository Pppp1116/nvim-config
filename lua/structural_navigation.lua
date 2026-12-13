local M = {}
local ts = vim.treesitter
local rust_parameter = '@rust_parameter.inner'

local function sibling(node, direction)
  local next_node = node[direction](node)
  while next_node and next_node:extra() do
    next_node = next_node[direction](next_node)
  end
  return next_node
end

local function rust_parameters(ai_type)
  local parser = ts.get_parser(0)
  if not parser then return {} end
  local tree = parser:parse()[1]
  if not tree then return {} end
  local query = ts.query.get('rust', 'textobjects')
  if not query then return {} end
  local regions = {}

  for id, node in query:iter_captures(tree:root(), 0) do
    if '@' .. query.captures[id] == rust_parameter then
      local start_row, start_col, end_row, end_col = node:range()
      if ai_type == 'a' then
        local following = sibling(node, 'next_sibling')
        local preceding = sibling(node, 'prev_sibling')
        if following and following:type() == ',' then
          end_row, end_col = following:end_()
          local next_item = following:next_sibling()
          if next_item and next_item:named() and not next_item:extra() then
            -- Also remove the whitespace before the next item, while keeping comments.
            end_row, end_col = next_item:start()
          end
        elseif preceding and preceding:type() == ',' then
          start_row, start_col = preceding:start()
        end
      end
      if end_col == 0 then
        end_row = end_row - 1
        end_col = vim.fn.col({ end_row + 1, '$' })
      end
      regions[#regions + 1] = {
        from = { line = start_row + 1, col = start_col + 1 },
        to = { line = end_row + 1, col = end_col },
      }
    end
  end
  return regions
end

function M.setup_textobjects()
  local ai = require('mini.ai')
  local argument = ai.gen_spec.argument()
  local function_definition = ai.gen_spec.treesitter({
    a = '@function.outer',
    i = '@function.inner',
  })
  ai.setup({
    -- Keep native g] (tag selection); bracket motions cover structural navigation.
    mappings = { goto_left = '', goto_right = '' },
    custom_textobjects = {
      a = function(ai_type)
        if vim.bo.filetype == 'rust' then return rust_parameters(ai_type) end
        return argument
      end,
      F = function(...)
        local parser = ts.get_parser(0)
        if not parser or not ts.query.get(parser:lang(), 'textobjects') then return {} end
        -- Refresh the tree before querying, including in buffers without a highlighter.
        parser:parse(true)
        return function_definition(...)
      end,
    },
  })
end

function M.setup_motions()
  require('nvim-treesitter-textobjects').setup({ move = { set_jumps = true } })
  local objects = {
    { 'f', '@function.outer', 'function' },
    { 'i', '@conditional.outer', 'conditional' },
    { 'l', '@loop.outer', 'loop' },
    { 'a', '@parameter.inner', 'parameter or argument' },
  }
  local modes = { 'n', 'x', 'o' }
  vim.api.nvim_create_autocmd('FileType', {
    pattern = { 'c', 'cpp', 'lua', 'rust' },
    desc = 'Map syntax-aware motions for supported source files',
    callback = function(event)
      local parser = ts.get_parser(event.buf)
      if not parser then return end
      local query = ts.query.get(parser:lang(), 'textobjects')
      if not query then return end
      local move = require('nvim-treesitter-textobjects.move')
      local undo = { vim.b[event.buf].undo_ftplugin or '' }
      for _, object in ipairs(objects) do
        local suffix, capture, description = unpack(object)
        if capture == '@parameter.inner' and event.match == 'rust' then capture = rust_parameter end
        if vim.tbl_contains(query.captures, capture:sub(2)) then
          for _, target in ipairs({ { suffix, 'start' }, { suffix:upper(), 'end' } }) do
            local key_suffix, edge = unpack(target)
            for _, direction in ipairs({ { ']', 'next' }, { '[', 'previous' } }) do
              local prefix, name = unpack(direction)
              local key = prefix .. key_suffix
              local action = move['goto_' .. name .. '_' .. edge]
              vim.keymap.set(modes, key, function() action(capture, 'textobjects') end,
                { buffer = event.buf, desc = 'Go to ' .. name .. ' ' .. description .. ' ' .. edge })
              for _, mode in ipairs(modes) do
                undo[#undo + 1] = 'silent! ' .. mode .. 'unmap <buffer> ' .. key
              end
            end
          end
        end
      end
      -- A space before a bar becomes part of the unmap key.
      vim.b[event.buf].undo_ftplugin = table.concat(undo, '|'):gsub('^|', '')
    end,
  })
end

return M
