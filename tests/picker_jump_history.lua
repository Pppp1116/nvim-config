-- Real mappings and picker selection, with a deterministic LSP server.
local api = vim.api
local root = vim.fn.tempname()
local source = root .. '/source.txt'
local target = root .. '/other.txt'
local prefix = 'é😀 '
local destination = prefix .. 'target'
local uri = vim.uri_from_fname(source)
local client_id
local response, delay = 'single', 0

local function wait_for(check, reason)
  local deadline = vim.uv.now() + 5000
  while not check() do assert(vim.uv.now() < deadline, reason); coroutine.yield() end
end

local function loc(file, line, col)
  local start = { line = line, character = col }
  return { uri = vim.uri_from_fname(file), range = {
    start = start, ['end'] = { line = line, character = col + 6 },
  } }
end

local function server(dispatch)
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
      local id, result = seq, nil
      local location = loc(source, 0, vim.str_utfindex(prefix, 'utf-16'))
      if method == 'initialize' then
        result = { capabilities = { implementationProvider = true, documentSymbolProvider = true,
          workspaceSymbolProvider = true, positionEncoding = 'utf-16', textDocumentSync = 1 } }
      elseif method == 'textDocument/documentSymbol' or method == 'workspace/symbol' then
        assert(method == 'workspace/symbol' or params.textDocument.uri == uri)
        result = { { name = 'target', kind = 12, location = location } }
      elseif method == 'textDocument/implementation' then
        result = response == 'multiple' and { location, loc(target, 0, 0) } or { location }
      end
      vim.defer_fn(function()
        if done then done(id) end
        callback(nil, result, id)
      end, method == 'textDocument/implementation' and delay or 0)
      return true, id
    end,
  }
end

local function run()
  vim.o.columns, vim.o.lines = 100, 34
  vim.fn.mkdir(root, 'p')
  vim.fn.writefile({ destination, 'middle', 'origin' }, source)
  vim.fn.writefile({ 'second implementation' }, target)
  vim.cmd.cd(root)
  vim.cmd.edit(source)
  local buf = api.nvim_get_current_buf()
  client_id = assert(vim.lsp.start({ name = 'picker-jump-fixture', root_dir = root,
    cmd = server, offset_encoding = 'utf-16' }))
  wait_for(function() return #vim.lsp.get_clients({ bufnr = buf, method = 'textDocument/implementation' }) == 1 end,
    'fixture did not attach')
  local function at(row, col)
    return api.nvim_get_current_buf() == buf and api.nvim_get_mode().mode == 'n'
      and vim.deep_equal(api.nvim_win_get_cursor(0), { row, col })
  end
  local function press(key, row, col)
    api.nvim_input(key)
    wait_for(function() return at(row, col) end, key .. ' did not reach expected position')
  end
  local function history()
    press('<C-o>', 3, 2)
    press('<C-i>', 1, #prefix)
    press('<C-o>', 3, 2)
  end
  api.nvim_win_set_cursor(0, { 3, 2 })
  press('gri', 1, #prefix); history()
  for _, key in ipairs({ ' fs', ' fw' }) do
    api.nvim_input(key)
    wait_for(function() return vim.bo.filetype == 'TelescopePrompt' end, key .. ' did not open')
    api.nvim_input('target')
    wait_for(function()
      local entry = require('telescope.actions.state').get_selected_entry()
      return entry and entry.filename and vim.fs.abspath(entry.filename) == source and entry.lnum == 1
    end, key .. ' did not find same-file location')
    press('<CR>', 1, #prefix)
    history()
  end
  api.nvim_input(' fg')
  local function grep() return require('snacks').picker.get({source='grep'})[1] end
  wait_for(function() return grep() and vim.bo.filetype == 'snacks_picker_input' end, 'grep did not open')
  api.nvim_input('target')
  wait_for(function()
    local p=grep()
    local item=p and p:current()
    return item and not item.grep_header and item.pos[1] == 1 and item.file == 'source.txt'
  end, 'grouped grep did not find same-file location')
  press('<CR>', 1, #prefix); history()
  -- Canceling a picker leaves the forward history intact.
  api.nvim_input(' fs')
  wait_for(function() return vim.bo.filetype == 'TelescopePrompt' end, 'picker did not open')
  press('<Esc>', 3, 2)
  press('<C-i>', 1, #prefix)
  press('<C-o>', 3, 2)
  -- A delayed response may not move the cursor after leaving its origin.
  delay = 250
  api.nvim_input('gri')
  coroutine.yield()
  api.nvim_win_set_cursor(0, { 2, 0 })
  local deadline = vim.uv.now() + 500
  while vim.uv.now() < deadline do coroutine.yield() end
  assert(at(2, 0), 'stale implementation response moved the cursor')
  delay = 0
  response = 'multiple'
  api.nvim_input('gri')
  wait_for(function() return vim.bo.buftype == 'quickfix' end, 'multiple implementations did not open list')
  assert(#vim.fn.getqflist() == 2 and vim.fn.getqflist({ title = 1 }).title == 'Implementation')
  press('<C-o>', 2, 0)
  print('Implementation, document/workspace symbol and grep history; UTF-16, cancellation and multiple results passed')
end

local co = coroutine.create(run)
local function step()
  local ok, err = coroutine.resume(co)
  if not ok then api.nvim_err_writeln(debug.traceback(co, err)) end
  if not ok or coroutine.status(co) == 'dead' then
    local client = client_id and vim.lsp.get_client_by_id(client_id)
    if client then client:stop(true) end
    vim.fn.delete(root, 'rf')
    vim.cmd(ok and 'qa!' or 'cquit!')
  else vim.defer_fn(step, 25) end
end
vim.defer_fn(step, 100)
