-- A real LSP client with an in-process server that changes its index mid-request.
local api = vim.api
local root = vim.fn.tempname()
vim.fn.mkdir(root, 'p')
local source, target = root .. '/source.txt', root .. '/target.txt'
vim.fn.writefile({ 'source', 'another line' }, source)
vim.fn.writefile({ 'destination' }, target)
vim.cmd.edit(source)
local from = api.nvim_get_current_buf()
local count = 0
local id = assert(vim.lsp.start({ name = 'rust-analyzer', root_dir = root, cmd = function(dispatch)
  local seq, closing = 0, false
  return {
    is_closing = function() return closing end,
    terminate = function() closing = true; vim.schedule(function() dispatch.on_exit(0, 0) end) end,
    notify = function(method)
      if method == 'exit' then closing = true; vim.schedule(function() dispatch.on_exit(0, 0) end) end
      return true
    end,
    request = function(method, _, callback, done)
      seq = seq + 1
      local request_id, err, result = seq
      if method == 'initialize' then
        result = { capabilities = { definitionProvider = true, textDocumentSync = 1 } }
      elseif method == 'textDocument/definition' then
        count = count + 1
        if count == 2 then
          err = { code = -32801, message = 'content modified' }
        elseif count >= 3 then
          local pos = { line = 0, character = 2 }
          result = { uri = vim.uri.from_fname(target), range = { start = pos, ['end'] = pos } }
        end
      end
      vim.schedule(function()
        if done then done(request_id) end
        callback(err, result, request_id)
      end)
      return true, request_id
    end,
  }
end }))
assert(vim.wait(3000, function() return vim.lsp.get_client_by_id(id).initialized end))
api.nvim_feedkeys('gd', 'mx', false)
assert(vim.wait(3000, function() return api.nvim_buf_get_name(0) == target end), 'definition did not retry')
assert(count == 3 and api.nvim_win_get_cursor(0)[2] == 2)
api.nvim_feedkeys(vim.keycode('<C-o>'), 'mx', false)
assert(api.nvim_get_current_buf() == from)
count = 0
api.nvim_feedkeys('gd', 'mx', false)
api.nvim_win_set_cursor(0, { 2, 0 })
vim.wait(800)
assert(count == 1 and api.nvim_get_current_buf() == from, 'stale request was retried')
vim.lsp.get_client_by_id(id):stop(true)
vim.fn.delete(root, 'rf')
print('Rust definition retries transient index changes and ignores stale requests')
vim.cmd('qa!')
