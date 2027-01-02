local M = {}
local selection_modes = { 'o', 'x' }
local prefixes = { o = {}, x = {} }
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
local function rank(keys)
  local result = {}
  for i, key in ipairs(keys) do result[key] = i end
  return result
end

-- A menu is a discovery aid, not a second source of keybindings. All filters
-- below act on WhichKey's tree only; native/plugin/user mappings are retained.
local top = rank({ 'a', 'i', 'w', 'e', 'b', 'W', 'E', 'B', 'f', 't', 'F', 'T',
  '$', '<home>', '%', '{', '}', 'gg', 'G' })
local object_order = rank({ 'a', 'F', '=', 'f', 'w', 'W', ')', ']', '}', '>', '"', "'", 'p', 'n', 'l' })
local visual_top = rank({ 'a', 'i', 'w', 'e', 'b', 'W', 'E', 'B', 'f', 't', 'F', 'T',
  '$', '<home>', '%', '{', '}', 'g', 'G', '[', ']', 's', 'p', 'X',
  '<c-n>', '<space>', '"', 'V', 'z' })
local window_order = rank({ 'k', 'o', 'T', 'x', '+', '-', '_', '|', '<', '>', 'J', 'K', 'H', 'L' })
local bracket_order = rank({ 'd', 'q', 'b', 'f', 'F', 'a', 'A', 't', 'T', 'r', 'R', 'i', 'I', 'l', 'L', 'D', 'e', 'E', 'n', 'N' })
local z_order = rank({ 'z', 't', 'b', 'a', 'o', 'c', 'f', 'R', 'M', '=', 'g' })
local g_order = rank({ 'd', 'r', 'c', 'g', 'v', 'i', 'f', 't', 'T', ';', ',', 'u', 'U', '~', 'n', 'N', 'e', 'w', 'x' })
local surround_order = rank({ 'a', 'd', 'r', 'f', 'F', 'h' })
local leader_order = rank({ 'f', 'r', 'x', 'c', 'b', 'u', '<space>', 'j', 'J', 'y', 'Y', 'p', 'P', 's', 'v', 'q', '=', 'w' })
local gr_order = rank({ 'r', 'i', 't', 'x' })
local leader_groups = {
  ['<space>f'] = rank({ 'f', 'g', 'w', 's', 'e', 'b', 'p', '.', 'h' }),
  ['<space>r'] = rank({ 'n', 'a', 'm' }),
  ['<space>x'] = rank({ 'd', 'q', 'e', 'w', 't' }),
  ['<space>c'] = rank({ 'f', 'h', 'v' }),
}
local compact = true

local function canonical(lhs)
  -- WhichKey presets and Neovim's map API spell modifier names differently.
  -- Keep the case of the actual letter (W and w are distinct motions).
  return lhs:gsub('<[^>]+>', string.lower):gsub('^<leader>', '<space>'):gsub('^ ', '<space>')
end

local function object_visible(key, mode)
  return object_order[key] ~= nil and (mode == 'x' or (key ~= 'n' and key ~= 'l'))
end

function M.filter(mapping)
  local mode, lhs = mapping.mode, canonical(mapping.lhs)
  local mode_prefixes = prefixes[mode]
  if mode_prefixes then
    -- Keep this integration guard even in the full menu.
    local callback = mode_prefixes[mapping.lhs]
    if callback and mapping.callback == callback then return false end
  end
  if not compact then return true end
  if mode_prefixes and mapping.preset and basic_motions[lhs] then return false end

  if mode == 'o' or mode == 'x' then
    local object = lhs:match('^[ia](.)$') or (mode == 'x' and lhs:match('^[ia][nl](.)$'))
    if object then return object_visible(object, mode) end
    if mode == 'o' then return top[lhs] ~= nil or lhs == 'g' end
  end
  if mode ~= 'n' and mode ~= 'x' then return true end

  local win = lhs:match('^<c%-w>(.+)$')
  if win then return window_order[win] ~= nil end
  local bracket = lhs:match('^[%[%]](.+)$')
  if bracket then
    -- These letters can refer to unrelated built-in navigation in a buffer
    -- without Tree-sitter. Keep the actual syntax-aware mappings, not guesses.
    if bracket_order[bracket] == nil then return false end
    if bracket:match('^[afritlAFRITL]$') then
      return (mapping.desc or ''):match('^Go to previous ') ~= nil
        or (mapping.desc or ''):match('^Go to next ') ~= nil
    end
    return true
  end
  local fold = lhs:match('^z(.+)$')
  if fold then return z_order[fold] ~= nil end
  local gr = lhs:match('^gr(.+)$')
  if gr then return gr_order[gr] ~= nil or (mode == 'x' and gr == 'a') end
  local go = lhs:match('^g(.+)$')
  if go then
    -- Oil and other filetypes may add real, buffer-local commands to g.
    if go == 'O' then return false end
    return g_order[go] ~= nil or go == 'r' or go == 'cc'
      or (type(mapping.buffer) == 'number' and mapping.buffer > 0)
  end
  local surround = lhs:match('^s(.+)$')
  if surround then
    local action = surround:sub(1, 1)
    if surround_order[action] then return true end
  end
  -- Visual's root otherwise contains dozens of generic presets and system
  -- commands. Keep editing and selection tools, plus the discoverable groups.
  if mode == 'x' and (vim.fn.strchars(lhs) == 1 or lhs:match('^<[^>]+>$')) then
    return visual_top[lhs] ~= nil or lhs == '<c-w>' or mapping.plugin ~= nil
  end
  return true
end

function M.priority(item)
  local state = require('which-key.state').state
  if not state or not state.node or not compact then return 0 end
  local prefix = canonical(state.node.keys)
  local mode = state.mode.mode
  local key = canonical(item.raw_key or item.key)
  local order
  if prefix == '' then
    order = mode == 'x' and visual_top or (mode == 'o' and top or nil)
  elseif prefix == '<c-w>' then order = window_order
  elseif prefix == '[' or prefix == ']' then order = bracket_order
  elseif prefix == 'z' then order = z_order
  elseif prefix == 'g' then order = g_order
  elseif prefix == 'gr' then order = gr_order
  elseif prefix == 's' then order = surround_order
  elseif prefix == '<space>' then order = leader_order
  elseif leader_groups[prefix] then order = leader_groups[prefix]
  elseif prefixes[mode] and prefixes[mode][state.node.keys] then order = object_order end
  -- gg sits under g in WhichKey's tree: keep the group next to G.
  if prefix == '' and mode == 'o' and key == 'g' then key = 'gg' end
  return order and (order[key] or 1000) or 0
end

local descriptions = {
  ['Go to first non-whitespace character'] = 'Start of text',
  ['Next end of word'] = 'Word end', ['cnext'] = 'Next quickfix', ['cprevious'] = 'Prev quickfix',
  [':cnext'] = 'Next quickfix', [':cprevious'] = 'Prev quickfix',
  ['Next listed buffer'] = 'Next buffer', ['Previous listed buffer'] = 'Prev buffer',
  [':bnext'] = 'Next buffer', [':bprevious'] = 'Prev buffer',
  ['Next end of WORD'] = 'WORD end', ['Move to next char'] = 'Find char',
  ['Move to prev char'] = 'Find char back', ['Move before next char'] = 'Till char',
  ['Move before prev char'] = 'Till char back', ['Start of line (non ws)'] = 'Start of text',
  ['Prev empty line'] = 'Previous paragraph', ['Next empty line'] = 'Next paragraph',
  ['Chunk (user.name)'] = 'WORD (user.name)', ['Around textobject'] = 'Around', ['Inside textobject'] = 'Inside',
  ['Around next textobject'] = 'Next object', ['Around previous textobject'] = 'Prev object',
  ['Inside next textobject'] = 'Next object', ['Inside previous textobject'] = 'Prev object',
  ['Find open buffers'] = 'Open buffers', ['Find workspace symbols'] = 'Workspace symbols',
  ['Find document symbols'] = 'Document symbols', ['Search project text'] = 'Search project',
  ['Toggle all diagnostics'] = 'Toggle diagnostics', ['Toggle inline warnings'] = 'Toggle warnings',
  ['Go to file'] = 'Smart file search', ['Show diagnostic'] = 'Diagnostic',
  ['Show diagnostics under the cursor'] = 'Diagnostic', ['Close all other windows'] = 'Close others',
  ['Break out into a new tab'] = 'Move to tab', ['Swap current with next'] = 'Swap windows',
  ['Increase height'] = 'Taller', ['Decrease height'] = 'Shorter',
  ['Increase width'] = 'Wider', ['Decrease width'] = 'Narrower',
  ['Max out the width'] = 'Max width', ['Max out the height'] = 'Max height',
  ['Move window to far left'] = 'Move far left', ['Move window to far right'] = 'Move far right',
  ['Move window to far top'] = 'Move far up', ['Move window to far bottom'] = 'Move far down',
  ['Open web link or go to definition'] = 'Go to definition / link',
  ['Open web link or go to local declaration'] = 'Go to declaration / link',
  ['Opens filepath or URI under cursor with the system handler (file explorer, web browser, …)'] = 'Open externally',
  ['Go to [count] newer position in change list'] = 'Newer change',
  ['Go to [count] older position in change list'] = 'Older change',
  ['vim.lsp.codelens.run()'] = 'Run code lens', ['vim.lsp.buf.code_action()'] = 'Code action',
  ['vim.lsp.buf.references()'] = 'References', ['vim.lsp.buf.implementation()'] = 'Implementation',
  ['vim.lsp.buf.type_definition()'] = 'Type definition',
  ['Jump to the next diagnostic in the current buffer'] = 'Next diagnostic',
  ['Jump to the previous diagnostic in the current buffer'] = 'Previous diagnostic',
  ['Jump to the last diagnostic in the current buffer'] = 'Last diagnostic',
  ['Jump to the first diagnostic in the current buffer'] = 'First diagnostic',
  ['Paste over selection without replacing copy'] = 'Paste, keep copy',
  ['Select word or add next occurrence'] = 'Add occurrence',
  ['Add surrounding to selection'] = 'Add surround', ['Add surrounding'] = 'Add',
  ['Delete surrounding'] = 'Delete', ['Replace surrounding'] = 'Replace',
  ['Find left surrounding'] = 'Find left', ['Find right surrounding'] = 'Find right',
  ['Highlight surrounding'] = 'Highlight',
  ['Find next left surrounding'] = 'Next left', ['Find previous left surrounding'] = 'Previous left',
  ['Find next right surrounding'] = 'Next right', ['Find previous right surrounding'] = 'Previous right',
  ['Delete next surrounding'] = 'Delete next', ['Delete previous surrounding'] = 'Delete previous',
  ['Replace next surrounding'] = 'Replace next', ['Replace previous surrounding'] = 'Replace previous',
  ['Highlight next surrounding'] = 'Highlight next', ['Highlight previous surrounding'] = 'Highlight previous',
  ['Argument or parameter'] = 'Argument', ['Assignment right-hand side'] = 'Assignment RHS',
  ['Function definition'] = 'Function', ['Matching (){}[]'] = 'Matching bracket',
  ['Search forwards and select'] = 'Select next match', ['Search backwards and select'] = 'Select prev match',
  ['Go to file under cursor'] = 'Open file at cursor', ['Go to last insert'] = 'Last insert',
  ['Last visual selection'] = 'Last selection', ['Go to implementation'] = 'Implementation',
  ['Go to type definition'] = 'Type definition', ['Find references'] = 'References',
  ['Close current window'] = 'Close window', ['Equalize split sizes'] = 'Equalize splits',
  ['Flash syntax selection'] = 'Syntax selection', ['Yank line to system clipboard'] = 'Copy line',
  ['Save all named modified buffers'] = 'Save all files',
  ['Paste from system clipboard'] = 'Paste clipboard', ['Paste before from system clipboard'] = 'Paste before',
  ['Yank to system clipboard'] = 'Copy clipboard', 
  ['Toggle fold under cursor'] = 'Toggle fold', ['Open fold under cursor'] = 'Open fold',
  ['Close fold under cursor'] = 'Close fold',
}

function M.describe(desc)
  if not compact then return desc end
  local direct = descriptions[desc]
  if direct then return direct end
  local direction, target = desc:match('^Go to (%a+) (.+)$')
  if direction == 'next' or direction == 'previous' then
    target = target:gsub('parameter or argument', 'argument'):gsub('type declaration', 'type'):gsub('return statement', 'return')
    return (direction == 'next' and 'Next ' or 'Prev ') .. target
  end
  return desc
end

function M.toggle_full()
  compact = not compact
  local config = require('which-key.config')
  config.layout.width = compact and { min = 14, max = 26 } or { min = 20 }
  config.win.height = compact and { min = 1, max = 18 } or { min = 4, max = 25 }
  local buffers = require('which-key.buf')
  buffers.clear()
  buffers.get({ mode = 'n' })
  vim.notify(compact and 'WhichKey: compact menus' or 'WhichKey: full menus')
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
