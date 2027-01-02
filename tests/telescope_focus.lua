local api = vim.api
local root = vim.fn.tempname()
local function wait_for(check, reason)
  local deadline = vim.uv.now() + 5000
  while not check() do
    assert(vim.uv.now() < deadline, reason)
    coroutine.yield()
  end
end
local state = require('telescope.actions.state')
local actions = require('telescope.actions')
local function open(keys)
  api.nvim_input(keys)
  wait_for(function() return vim.bo.filetype == 'TelescopePrompt' end, 'picker did not open: ' .. keys)
  return api.nvim_get_current_buf()
end
local function close(buf)
  actions.close(buf)
  wait_for(function() return vim.bo.filetype ~= 'TelescopePrompt' end, 'picker did not close')
  if vim.bo.buftype == 'terminal' then return end
  api.nvim_input('<Esc>')
  wait_for(function() return api.nvim_get_mode().mode == 'n' end, 'normal mode not restored')
end
local function swap_files()
  return vim.fn.glob(vim.fn.stdpath('state') .. '/swap/*', false, true)
end
local function fixture_server(directory, name)
  return function(dispatch)
    local seq, closing = 0, false
    return {
      is_closing = function() return closing end,
      terminate = function() closing = true; vim.schedule(function() dispatch.on_exit(0, 0) end) end,
      notify = function(method)
        if method == 'exit' then closing = true; vim.schedule(function() dispatch.on_exit(0, 0) end) end
        return true
      end,
      request = function(method, params, callback, done)
        seq = seq + 1
        local id = seq
        local result
        if method == 'initialize' then
          result = { capabilities = { workspaceSymbolProvider = true, textDocumentSync = 1 } }
        elseif method == 'workspace/symbol' then
          result = params.query == '' and {} or {
            { name = name, kind = 12, location = { uri = vim.uri_from_fname(directory .. '/src/target.txt'),
              range = { start = { line = 0, character = 3 }, ['end'] = { line = 0, character = 9 } } } },
          }
        end
        vim.schedule(function()
          if done then done(id) end
          callback(nil, result, id)
        end)
        return true, id
      end,
    }
  end
end
local function start_client(directory, name)
  local id = vim.lsp.start({ name = name, root_dir = directory, cmd = fixture_server(directory, name) })
  assert(id)
  wait_for(function()
    return #vim.lsp.get_clients({ bufnr = 0, method = 'workspace/symbol' }) > 0
  end, 'fixture LSP failed to attach')
end
local function run()
  vim.o.columns = 160
  vim.o.lines = 48
  for _, dir in ipairs({ root, root .. '-other' }) do
    vim.fn.mkdir(dir .. '/src', 'p')
    vim.fn.writefile({ 'needle source' }, dir .. '/source.txt')
    vim.fn.writefile({ 'é😀needle destination' }, dir .. '/src/target.txt')
  end
  vim.cmd.cd(root)
  vim.cmd.edit(root .. '/source.txt')
  local source = api.nvim_get_current_buf()
  assert(vim.fn.swapname(source) ~= '', 'ordinary source swap should remain enabled')
  local swaps = swap_files()
  local config = require('telescope.config')
  assert(config.values.sorting_strategy == 'ascending' and config.values.layout_strategy == 'flex')
  local path, highlights = require('telescope.utils').transform_path({ path_display = {'filename_first'} }, 'src/target.txt')
  assert(path == 'target.txt src' and highlights[1][2] == 'TelescopeResultsComment')
  local icon = require('nvim-web-devicons').get_icon('target.rs', 'rs', { default = true })
  assert(icon == require('mini.icons').get('file', 'target.rs'))
  local function check_highlights()
    local match = api.nvim_get_hl(0, { name = 'TelescopeMatching', link = false })
    local comment = api.nvim_get_hl(0, { name = 'TelescopeResultsComment', link = false })
    assert(match.fg == 0x9cace7 and not match.bold and comment.fg == 0x7f849c)
    local selection = api.nvim_get_hl(0, { name = 'TelescopeSelection', link = false })
    local caret = api.nvim_get_hl(0, { name = 'TelescopeSelectionCaret', link = false })
    local prefix = api.nvim_get_hl(0, { name = 'TelescopePromptPrefix', link = false })
    assert(selection.bg == 0x30384a and not selection.fg and not selection.bold)
    assert(caret.bg == 0x30384a and caret.fg == 0x9cace7 and prefix.fg == 0x9cace7)
  end
  check_highlights()
  vim.cmd.colorscheme('default')
  vim.cmd.colorscheme('catppuccin')
  check_highlights()
  local previous_entry
  for _, size in ipairs({ {160, 48, 'horizontal'}, {80, 48, 'vertical'} }) do
    vim.o.columns, vim.o.lines = size[1], size[2]
    local buf = open(' ff')
    api.nvim_input('target')
    wait_for(function()
      local selected = state.get_selected_entry()
      return selected and selected.value:find('target.txt', 1, true)
    end, 'filename picker has no target')
    local picker = state.get_current_picker(buf)
    assert(picker.__flex_strategy == size[3], 'wrong responsive layout')
    assert(api.nvim_win_get_position(picker.prompt_win)[1] < api.nvim_win_get_position(picker.results_win)[1])
    wait_for(function()
      return picker.preview_win and api.nvim_win_is_valid(picker.preview_win)
        and table.concat(api.nvim_buf_get_lines(api.nvim_win_get_buf(picker.preview_win), 0, -1, false), '\n')
          :find('needle destination', 1, true)
    end, 'file preview did not load')
    local preview = api.nvim_win_get_buf(picker.preview_win)
    assert(not vim.bo[preview].swapfile, 'search preview unexpectedly creates a swap')
    previous_entry = state.get_selected_entry()
    close(buf)
    assert(vim.deep_equal(swap_files(), swaps), 'file preview created persistent swap')
  end
  vim.o.columns, vim.o.lines = 160, 48
  vim.cmd('Telescope live_grep')
  wait_for(function() return vim.bo.filetype == 'TelescopePrompt' end, 'native grep did not open')
  local grep = api.nvim_get_current_buf()
  assert(not state.get_selected_entry(), 'new grep inherited the previous file picker selection')
  -- An Enter before the new picker has results must not open a stale global
  -- entry, even if a delayed callback repopulates it.
  require('telescope.state').set_global_key('selected_entry', previous_entry)
  actions.select_default(grep)
  assert(vim.api.nvim_get_current_buf() == grep, 'stale selection opened a file')
  require('telescope.state').set_global_key('selected_entry', nil)
  api.nvim_input('needle')
  wait_for(function() return state.get_selected_entry() ~= nil end, 'grep has no matches')
  local entry = state.get_selected_entry()
  assert(entry.lnum == 1 and entry.col == (entry.filename:match('target.txt$') and 7 or 1))
  local display = entry.display(entry)
  assert(not display:find(':1:1:', 1, true), 'grep shows coordinates')
  close(grep)

  -- Two active servers, one in an adjacent path with a common prefix.
  start_client(root, 'needle_local')
  vim.cmd.edit(root .. '-other/source.txt')
  start_client(root .. '-other', 'needle_other')
  api.nvim_set_current_buf(source)
  local function search(expect)
    local buf = open(' fw')
    api.nvim_input('needle')
    wait_for(function()
      local selected = state.get_selected_entry()
      return selected and selected.symbol_name == expect
    end, 'workspace search did not return correct project: ' .. expect)
    return buf
  end
  for _, width in ipairs({ 80, 160 }) do
    vim.o.columns = width
    local prompt = search('needle_local')
    local picker = state.get_current_picker(prompt)
    assert(picker.layout_strategy == 'center' and not picker.preview_win, 'workspace picker is not compact')
    local symbol_entry = state.get_selected_entry()
    local symbol_display, hls = symbol_entry.display(symbol_entry, picker)
    assert(symbol_display:find('fn', 1, true) == 1 and symbol_display:find('needle_local', 1, true),
      'symbol kind and name are not first')
    assert(symbol_display:find('target.txt:1', 1, true), 'symbol path/line missing')
    assert(hls[1][2] == '@keyword' and hls[3][2] == 'TelescopeResultsComment', 'symbol display colors')
    assert(vim.fn.strdisplaywidth(symbol_display) + #picker.selection_caret <= api.nvim_win_get_width(picker.results_win))
    close(prompt)
  end
  require('oil').open(root .. '/src')
  wait_for(function() return vim.bo.filetype == 'oil' end, 'Oil did not open')
  local oil = api.nvim_get_current_buf()
  close(search('needle_local'))
  assert(api.nvim_get_current_buf() == oil, 'search unexpectedly replaced Oil buffer')
  local selection = search('needle_local')
  assert(state.get_selected_entry().col == 7, 'workspace symbol UTF-16 column was converted against the wrong file')
  actions.select_default(selection)
  wait_for(function() return api.nvim_buf_get_name(0) == root .. '/src/target.txt' end, 'symbol selection did not open file')
  assert(vim.fn.swapname(api.nvim_get_current_buf()) ~= '', 'selected real file has no swap')
  assert(api.nvim_win_get_cursor(0)[2] == 6, 'symbol selection jumped to the wrong byte')
  -- A terminal in this workspace can use the same source client.
  vim.cmd.enew()
  local terminal = api.nvim_get_current_buf()
  local job = vim.fn.jobstart({'sh'}, { term = true, cwd = root })
  assert(job > 0)
  if api.nvim_get_mode().mode == 't' then
    api.nvim_input('jk')
    wait_for(function() return api.nvim_get_mode().mode ~= 't' end, 'terminal did not enter Normal mode')
  end
  close(search('needle_local'))
  assert(api.nvim_get_current_buf() == terminal and vim.fn.jobwait({job}, 0)[1] == -1)
  vim.fn.jobstop(job)
  if api.nvim_get_mode().mode == 't' then
    api.nvim_input('<C-\\><C-n>')
    wait_for(function() return api.nvim_get_mode().mode ~= 't' end, 'terminal mode did not exit')
  end
  require('oil').open(root .. '-other')
  wait_for(function() return vim.bo.filetype == 'oil' end, 'second Oil did not open')
  close(search('needle_other'))
  -- No server here: a useful warning, never search the unrelated project.
  local outside = root .. '-unrelated'
  vim.fn.mkdir(outside, 'p')
  require('oil').open(outside)
  wait_for(function() return vim.bo.filetype == 'oil' end, 'outside Oil did not open')
  local original = vim.notify
  local warning
  vim.notify = function(message) warning = message end
  api.nvim_input(' fw')
  wait_for(function() return warning ~= nil end, 'no explanation without a server')
  vim.notify = original
  assert(warning:find('No workspace symbol server ready here', 1, true))
  assert(vim.bo.filetype == 'oil')
  vim.fn.delete(outside, 'rf')
end
local test = coroutine.create(run)
local function step()
  local ok, err = coroutine.resume(test)
  if not ok then
    api.nvim_err_writeln(debug.traceback(test, err))
    vim.cmd.cquit()
  elseif coroutine.status(test) == 'dead' then
    vim.fn.delete(root, 'rf')
    vim.fn.delete(root .. '-other', 'rf')
    print('Telescope Focus visuals, previews, grep and workspace-scoped symbol search passed')
    vim.cmd('qa!')
  else
    vim.defer_fn(step, 20)
  end
end
vim.defer_fn(step, 20)
