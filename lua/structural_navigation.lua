local M = {}
local ts = vim.treesitter
local rust_parameter = '@rust_parameter.inner'
local modes = { 'n', 'x', 'o' }

local function sibling(node, direction)
  local next_node = node[direction](node)
  while next_node and next_node:extra() do
    next_node = next_node[direction](next_node)
  end
  return next_node
end

-- An attribute preceding a list element belongs to that element, not a
-- separate Rust parameter. Some parser versions wrap stacked attributes in
-- an ERROR node, so recognize only error nodes made entirely of attributes.
local function is_attribute(node)
  if node:type() == 'attribute_item' then return true end
  if node:type() ~= 'ERROR' or node:child_count() == 0 then return false end
  for child in node:iter_children() do
    if child:type() ~= 'attribute_item' then return false end
  end
  return true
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
        local preceding = node:prev_sibling()
        -- Include attributes with 'aa', but preserve them with 'ia' so that
        -- changing the parameter's contents does not change its conditions.
        while preceding and (is_attribute(preceding) or preceding:extra()) do
          if is_attribute(preceding) then start_row, start_col = preceding:start() end
          preceding = preceding:prev_sibling()
        end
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
  local function treesitter(captures, overrides)
    local spec = ai.gen_spec.treesitter(captures)
    return function(...)
      local parser = ts.get_parser(0)
      if not parser or not ts.query.get(parser:lang(), 'textobjects') then return {} end
      -- Refresh the tree before querying, including in buffers without a highlighter.
      parser:parse(true)
      local lang_spec = overrides and overrides[parser:lang()] or spec
      return lang_spec(...)
    end
  end
  local assignment = { a = '@assignment.outer', i = '@assignment.rhs' }
  ai.setup({
    -- Keep native g] (tag selection); bracket motions cover structural navigation.
    mappings = { goto_left = '', goto_right = '' },
    custom_textobjects = {
      a = function(ai_type)
        if vim.bo.filetype == 'rust' then return rust_parameters(ai_type) end
        return argument
      end,
      F = treesitter({ a = '@function.outer', i = '@function.inner' }),
      ['='] = treesitter(assignment, {
        lua = ai.gen_spec.treesitter({ a = '@lua_assignment.outer', i = assignment.i }),
      }),
    },
  })
  require('which_key_menu').setup_textobjects(ai.config, {
    a = 'Argument or parameter',
    F = { 'Function definition', 'Function body' },
    ['='] = { 'Assignment', 'Assignment right-hand side' },
  })
end

function M.setup_motions()
  require('nvim-treesitter-textobjects').setup({ move = { set_jumps = true } })
  for _, prefix in ipairs({ '[', ']' }) do
    local direction = prefix == '[' and 'previous' or 'next'
    vim.keymap.set(modes, prefix .. 'e', prefix .. 's', { desc = 'Go to ' .. direction .. ' spelling issue' })
    vim.keymap.set(modes, prefix .. 'E', prefix .. 'S', { desc = 'Go to ' .. direction .. ' misspelling' })
  end
  ts.query.add_predicate('is-code?', function(match, _, _, predicate)
    return not match[predicate[2]][1]:extra()
  end)
  ts.query.add_predicate('is-rust-parameter-item?', function(match, _, _, predicate)
    return not is_attribute(match[predicate[2]][1])
  end)
  local objects = {
    { 'f', 'function', { 'function.outer' } },
    { 'i', 'conditional', { 'conditional.outer' } },
    { 'l', 'loop', { 'loop.outer' } },
    { 'a', 'parameter or argument', { 'parameter.inner' }, { rust = { rust_parameter:sub(2) } } },
    { 't', 'type declaration', { 'class.outer', 'type.outer' }, { rust = { 'type.outer' } } },
    { 'r', 'return statement', { 'return.outer' } },
    { 's', 'statement', { 'navigation_statement.outer' }, { lua = { 'statement.outer' } } },
  }
  vim.api.nvim_create_autocmd('FileType', {
    pattern = { 'c', 'cpp', 'lua', 'python', 'rust' },
    desc = 'Map syntax-aware motions for supported source files',
    callback = function(event)
      local parser = ts.get_parser(event.buf)
      if not parser then return end
      local query = ts.query.get(parser:lang(), 'textobjects')
      if not query then return end
      local move = require('nvim-treesitter-textobjects.move')
      local undo = { vim.b[event.buf].undo_ftplugin or '' }
      for _, object in ipairs(objects) do
        local suffix, description, defaults, overrides = unpack(object)
        local captures = {}
        for _, name in ipairs(overrides and overrides[parser:lang()] or defaults) do
          if vim.tbl_contains(query.captures, name) then captures[#captures + 1] = '@' .. name end
        end
        if #captures > 0 then
          for _, target in ipairs({ { suffix, 'start' }, { suffix:upper(), 'end' } }) do
            local key_suffix, edge = unpack(target)
            for _, direction in ipairs({ { ']', 'next' }, { '[', 'previous' } }) do
              local prefix, name = unpack(direction)
              local key = prefix .. key_suffix
              local action = move['goto_' .. name .. '_' .. edge]
              vim.keymap.set(modes, key, function()
                local start_operator = edge == 'start' and vim.api.nvim_get_mode().mode == 'no'
                action(captures, 'textobjects')
                -- The move plugin forces an inclusive Visual range for operators.
                -- Starts should be exclusive, as in native word/section motions:
                -- otherwise d]f deletes the first letter of the next function.
                -- Undo only the Visual mode introduced by the plugin, leaving
                -- explicit forced motions, end motions and selections intact.
                if start_operator and vim.api.nvim_get_mode().mode == 'v' then
                  vim.cmd('normal! v')
                end
              end, { buffer = event.buf, desc = 'Go to ' .. name .. ' ' .. description .. ' ' .. edge })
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
