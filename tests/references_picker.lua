-- Exercise the real key, LSP location conversion, picker, and selection actions.
local api = vim.api
local root = vim.fn.tempname()
local source = root .. '/src/main.txt'
local target = root .. '/src/other $HOME.txt'
local source_lines = { 'needle declaration', 'same needle use' }
local long = string.rep('x', 100) .. 'é😀needle end'
local function wait_for(check, reason)
  local deadline = vim.uv.now() + 5000
  while not check() do assert(vim.uv.now() < deadline, reason); coroutine.yield() end
end
local state = require('telescope.actions.state')
local function picker() return state.get_current_picker(api.nvim_get_current_buf()) end
local response, delay = 'all', 0
local clients = {}
local function server(encoding)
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
          result = { capabilities = { referencesProvider = true, textDocumentSync = 1, positionEncoding = encoding } }
        elseif method == 'textDocument/references' then
          assert(params.context.includeDeclaration, 'native include-declaration behavior was lost')
          local function loc(file, line, prefix)
            local col = vim.str_utfindex(prefix, encoding)
            return { uri = vim.uri_from_fname(file), range = { start = { line = line, character = col },
              ['end'] = { line = line, character = col + 6 } } }
          end
          local other = loc(target, 0, string.rep('x', 100) .. 'é😀')
          result = response == 'one' and { other } or {
            loc(source, 0, ''), loc(source, 1, 'same '), other,
          }
        end
        vim.defer_fn(function()
          if done then done(id) end
          callback(nil, result, id)
        end, method == 'textDocument/references' and delay or 0)
        return true, id
      end,
    }
  end
end
local function run()
  vim.o.columns, vim.o.lines = 100, 34
  vim.fn.mkdir(root .. '/src', 'p')
  vim.fn.writefile(source_lines, source)
  vim.fn.writefile({ long }, target)
  vim.cmd.cd(root)
  vim.cmd.edit(source)
  local origin = api.nvim_get_current_buf()
  vim.fn.setqflist({}, ' ', { title = 'Existing list', items = { { bufnr = origin, lnum = 2, col = 1, text = 'keep this' } } })
  local quickfix = vim.fn.getqflist()
  for _, encoding in ipairs({ 'utf-8', 'utf-16' }) do
    clients[#clients+1] = assert(vim.lsp.start({ name = 'references-' .. encoding, root_dir = root,
      cmd = server(encoding), offset_encoding = encoding }))
  end
  wait_for(function() return #vim.lsp.get_clients({ bufnr = origin, method = 'textDocument/references' }) == 2 end,
    'reference servers did not start')
  local function open(expected)
    api.nvim_input('grr')
    wait_for(function() return vim.bo.filetype == 'TelescopePrompt' end, 'reference picker did not open')
    wait_for(function() local p = picker(); return p and p.manager and p.manager:num_results() == expected end,
      'wrong reference count or duplicates')
    local p = picker()
    assert(p.prompt_title == 'LSP References' and not p.preview_win)
    assert(api.nvim_win_get_position(p.prompt_win)[1] < api.nvim_win_get_position(p.results_win)[1])
    return p
  end
  local function select(query, file, row, col)
    api.nvim_input(query)
    wait_for(function() local e = state.get_selected_entry(); return e and e.filename == file and e.lnum == row end,
      'fuzzy search did not select expected result')
    api.nvim_input('<CR>')
    wait_for(function() return api.nvim_buf_get_name(0) == file and api.nvim_get_mode().mode == 'n'
      and vim.deep_equal(api.nvim_win_get_cursor(0), { row, col }) end, 'reference jump wrong file or byte column')
  end
  local function back()
    api.nvim_input('<C-o>')
    wait_for(function() return api.nvim_get_current_buf() == origin
      and vim.deep_equal(api.nvim_win_get_cursor(0), { 1, 0 }) end, 'reference origin not restored')
  end
  local p = open(3)
  -- No result is loaded into a hidden editor window to build the list.
  assert(not api.nvim_buf_is_loaded(vim.fn.bufnr(target)))
  api.nvim_input('other')
  wait_for(function() local e = state.get_selected_entry(); return e and e.filename == target end, 'target not selected')
  local entry = state.get_selected_entry()
  local display, highlights = entry.display(entry, p)
  assert(display:find('needle', 1, true) and display:find('other $HOME.txt:1', 1, true) and display:find('…', 1, true))
  assert(display:sub(highlights[1][1][1] + 1, highlights[1][1][2]) == 'needle', 'wrong source range highlighted')
  assert(highlights[2][2] == 'TelescopeResultsComment')
  assert(vim.fn.strdisplaywidth(display) <= api.nvim_win_get_width(p.results_win))
  api.nvim_input('<CR>')
  local target_col = 100 + #('é😀')
  wait_for(function() return api.nvim_buf_get_name(0) == target and vim.deep_equal(api.nvim_win_get_cursor(0), {1,target_col}) end,
    'cross-file UTF-8 byte column lost')
  back()
  api.nvim_input('<C-i>')
  wait_for(function() return api.nvim_buf_get_name(0) == target end, 'Ctrl+I did not return to reference')
  back()
  open(3); select('same', source, 2, 5); back()
  api.nvim_input('<C-i>')
  wait_for(function() return api.nvim_get_current_buf() == origin and vim.deep_equal(api.nvim_win_get_cursor(0), {2,5}) end,
    'same-file forward history was lost')
  back()
  response = 'one'; vim.o.columns = 55; open(1); require('telescope.actions').close(api.nvim_get_current_buf())
  api.nvim_input('<Esc>')
  wait_for(function() return api.nvim_get_mode().mode == 'n' and api.nvim_get_current_buf() == origin end,
    'closing single-result picker jumped unexpectedly')
  -- A late reply cannot open a picker after the origin changes.
  delay = 200
  api.nvim_input('grr'); coroutine.yield()
  api.nvim_win_set_cursor(0, { 2, 0 })
  local until_time = vim.uv.now() + 500
  while vim.uv.now() < until_time do coroutine.yield() end
  assert(vim.bo.filetype ~= 'TelescopePrompt' and api.nvim_get_current_buf() == origin, 'stale reference request opened')
  assert(vim.deep_equal(vim.fn.getqflist(), quickfix), 'reference picker replaced existing quickfix list')
  print('Compact references, Unicode, duplicate clients, cursor history, single result and stale request passed')
end
local co = coroutine.create(run)
local function step()
  local ok, err = coroutine.resume(co)
  if not ok then api.nvim_err_writeln(debug.traceback(co, err)) end
  if not ok or coroutine.status(co) == 'dead' then
    for _, id in ipairs(clients) do local client = vim.lsp.get_client_by_id(id); if client then client:stop(true) end end
    vim.fn.delete(root, 'rf'); vim.cmd(ok and 'qa!' or 'cquit!')
  else vim.defer_fn(step, 25) end
end
vim.defer_fn(step, 100)
