local M = {}
local selection_modes = { 'o', 'x' }
local prefixes = { o = {}, x = {} }
local custom_entries = {}
local basic_motions = { h = true, j = true, k = true, l = true, ['0'] = true }

-- Keep the operator menu focused on the motions and objects used most.
-- The other descriptions remain available to Visual mode.
local native_objects = {
  w = 'Word', W = 'Chunk (user.name)', p = 'Paragraph',
  [')'] = { 'Around ()', 'Inside ()' }, [']'] = { 'Around []', 'Inside []' },
  ['}'] = '{} block', ['>'] = '<> generics', ['"'] = 'Double quotes', ["'"] = 'Single quotes',
}
local ai_objects = { a = 'Argument', f = { 'Function call', 'Call arguments' } }
local other_native_objects = {
  s = 'Sentence', B = '{} block', ['('] = '() block', ['['] = '[] block',
  ['{'] = '{} block', ['<'] = '<> block', ['`'] = 'Backticks', b = '() block', t = 'Tag',
}
local other_ai_objects = {
  b = 'Bracket pair', q = 'Quote pair', t = 'Tag', ['?'] = 'Prompt for delimiters',
  ['_'] = 'Underscore-delimited text',
}
local top = {}
for _, key in ipairs({ 'i', 'a', 'w', 'e', 'b', '$', '^', '{', '}', '%', 'f', 't', 'G', 'gg' }) do
  top[key] = true
end

function M.filter(mapping)
  local mode_prefixes = prefixes[mapping.mode]
  if not mode_prefixes then return true end
  if mapping.preset and basic_motions[mapping.lhs] then return false end

  -- Mini.ai's prefix mappings always read another key. Represent them as
  -- groups in WhichKey's tree so its mapping timeout cannot skip the submenu.
  local callback = mode_prefixes[mapping.lhs]
  if callback and mapping.callback == callback then return false end
  if mapping.mode ~= 'o' then return true end
  local object = mapping.lhs:match('^[ia](.)$')
  if object then
    return native_objects[object] ~= nil or ai_objects[object] ~= nil
      or object == 'F' or object == '='
  end
  return top[mapping.lhs] == true
end

function M.priority(item)
  local state = require('which-key.state').state
  local mode_prefixes = state and state.mode and prefixes[state.mode.mode]
  if not mode_prefixes or not state.node or (state.node.keys ~= '' and not mode_prefixes[state.node.keys]) then return 0 end
  if mode_prefixes[item.keys] then return 0 end
  if custom_entries[item.keys] then return 1 end
  if item.group or item.keymap then return 2 end
  return 3
end

function M.setup_textobjects(config, descriptions)
  local all_native = vim.tbl_extend('force', other_native_objects, native_objects)
  local objects = vim.tbl_extend('force', all_native, other_ai_objects, ai_objects)
  for id, spec in pairs(config.custom_textobjects) do
    objects[id] = spec ~= false and (descriptions[id] or 'Custom text object') or all_native[id]
  end

  local spec = { mode = selection_modes, preset = true }
  for _, group in ipairs({
    { 'around', 'Around textobject', 1 }, { 'inside', 'Inside textobject', 2 },
    { 'around_next', 'Around next textobject', 1 }, { 'inside_next', 'Inside next textobject', 2 },
    { 'around_last', 'Around previous textobject', 1 }, { 'inside_last', 'Inside previous textobject', 2 },
  }) do
    local prefix = config.mappings[group[1]]
    if prefix ~= '' then
      for _, mode in ipairs(selection_modes) do
        prefixes[mode][prefix] = vim.fn.maparg(prefix, mode, false, true).callback
      end
      spec[#spec + 1] = { prefix, group = group[2] }
      for id, desc in pairs(objects) do
        local key = prefix .. id
        custom_entries[key] = config.custom_textobjects[id] ~= nil and config.custom_textobjects[id] ~= false
        spec[#spec + 1] = { key, desc = type(desc) == 'table' and desc[group[3]] or desc }
      end
    end
  end
  require('which-key').add(spec, { create = false })

  -- WhichKey normally skips operator/visual menus when typeahead is pending.
  -- A queued Mini.ai prefix needs a menu too, even when typed directly after
  -- the operator. Keep WhichKey's other safety checks (including macros).
  local state = require('which-key.state')
  local safe = state.safe
  state.safe = function(change)
    local ok, reason = safe(change)
    if not ok and reason and reason:match('^pending ') then
      local mode = require('which-key.util').mapmode()
      local mode_prefixes = prefixes[mode]
      local key = vim.fn.getcharstr(1)
      local callback = mode_prefixes and mode_prefixes[key]
      if callback and vim.fn.maparg(key, mode, false, true).callback == callback then return true end
    end
    return ok, reason
  end
end

return M
