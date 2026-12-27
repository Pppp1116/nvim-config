-- Randomized Unicode offsets and an in-flight workspace request during LSP exit.
local api = vim.api
local root = vim.fn.tempname()
vim.fn.mkdir(root, 'p')
local source = root .. '/source.txt'
vim.fn.writefile({ 'source' }, source)
vim.cmd.edit(source)
local buf = api.nvim_get_current_buf()
local function wait_for(check, reason)
  local deadline = vim.uv.now() + 5000
  while not check() do
    assert(vim.uv.now() < deadline, reason)
    coroutine.yield()
  end
end
local function run()
  math.randomseed(82017)
  local alphabet = { 'a', 'é', '😀', '中', '🧑', 'Ω', 'é' }
  for trial = 1, 150 do
    local target = root .. '/target' .. trial .. '.txt'
    local prefix = {}
    for _ = 1, math.random(0, 15) do prefix[#prefix + 1] = alphabet[math.random(#alphabet)] end
    prefix = table.concat(prefix)
    vim.fn.writefile({ prefix .. 'name' }, target)
    for _, encoding in ipairs({ 'utf-8', 'utf-16', 'utf-32' }) do
      local offset = vim.str_utfindex(prefix, encoding)
      local range = { start = { line = 0, character = offset }, ['end'] = { line = 0, character = offset + 4 } }
      local uri = vim.uri.from_fname(target)
      local items = vim.lsp.util.symbols_to_items({ { name = 'name', kind = 12, location = { uri = uri, range = range } } }, buf, encoding)
      assert(#items == 1 and items[1].col == #prefix + 1 and items[1].end_col == #prefix + 5)
      local locations = vim.lsp.util.locations_to_items({ { uri = uri, range = range } }, encoding)
      assert(locations[1].col == items[1].col and locations[1].end_col == items[1].end_col)
      assert(not api.nvim_buf_is_loaded(vim.uri.to_buf(uri)), 'symbol conversion loaded the target')
    end
  end
  local slow_started, fast_replied, stale_started = false, false, false
  local retry_count = 0
  local function start(name, slow)
    return assert(vim.lsp.start({ name = name, root_dir = root, cmd = function(dispatch)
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
          local id, result, err, delay = seq, nil, nil, 0
          if method == 'initialize' then
            result = { capabilities = { workspaceSymbolProvider = true, textDocumentSync = 1 } }
          elseif method == 'workspace/symbol' then
            if params.query ~= '' then
              if slow then slow_started = true; return true, id end
              fast_replied = true
              if params.query == 'needleagainx' then stale_started = true; delay = 350 end
              if params.query == 'retry' then retry_count = retry_count + 1 end
              local pos = { line = 0, character = 0 }
              result = { { name = params.query, kind = 12, location = { uri = vim.uri.from_fname(source), range = { start = pos, ['end'] = pos } } } }
              if params.query == 'retry' and retry_count == 1 then
                err, result = { code = -32801, message = 'content modified' }, nil
              elseif params.query == 'retry' and retry_count == 2 then result = {} end
            else result = {} end
          end
          vim.defer_fn(function()
            if done then done(id) end
            callback(err, result, id)
          end, delay)
          return true, id
        end,
      }
    end }, { reuse_client = function() return false end }))
  end
  local slow, fast = start('stress-slow', true), start('stress-fast', false)
  wait_for(function() return #vim.lsp.get_clients({ bufnr = buf, method = 'workspace/symbol' }) == 2 end, 'clients did not attach')
  api.nvim_input(' fw')
  wait_for(function() return vim.bo.filetype == 'TelescopePrompt' end, 'picker did not open')
  api.nvim_input('needle')
  wait_for(function() return slow_started and fast_replied end, 'requests did not start')
  -- The healthy response has already arrived, then the other server exits.
  vim.lsp.get_client_by_id(slow):stop(true)
  wait_for(function()
    local entry = require('telescope.actions.state').get_selected_entry()
    return entry and entry.symbol_name == 'needle'
  end, 'workspace picker hung after a client disconnected')
  api.nvim_input('again')
  wait_for(function()
    local entry = require('telescope.actions.state').get_selected_entry()
    return entry and entry.symbol_name == 'needleagain'
  end, 'search did not recover after disconnect')
  api.nvim_input('x')
  wait_for(function() return stale_started end, 'delayed query did not start')
  api.nvim_input('y')
  wait_for(function()
    local entry = require('telescope.actions.state').get_selected_entry()
    return entry and entry.symbol_name == 'needleagainxy'
  end, 'new query waited for or was overwritten by a stale one')
  local deadline = vim.uv.now() + 500
  wait_for(function() return vim.uv.now() >= deadline end, 'delay failed')
  assert(require('telescope.actions.state').get_selected_entry().symbol_name == 'needleagainxy')
  require('telescope.actions').close(api.nvim_get_current_buf())
  vim.lsp.get_client_by_id(fast):stop(true)
  local rust = start('rust-analyzer', false)
  wait_for(function() return vim.lsp.get_client_by_id(rust).initialized end, 'Rust fixture not initialized')
  if api.nvim_get_mode().mode ~= 'n' then api.nvim_input('<Esc>') end
  wait_for(function() return api.nvim_get_mode().mode == 'n' end, 'normal mode not restored')
  api.nvim_input(' fw')
  wait_for(function() return vim.bo.filetype == 'TelescopePrompt' end, 'Rust picker did not open')
  api.nvim_input('retry')
  wait_for(function()
    local entry = require('telescope.actions.state').get_selected_entry()
    return entry and entry.symbol_name == 'retry'
  end, 'transient Rust query was not retried')
  assert(retry_count >= 3 and retry_count <= 5, "retry count: " .. retry_count)
  require('telescope.actions').close(api.nvim_get_current_buf())
  vim.lsp.get_client_by_id(rust):stop(true)
end
local test = coroutine.create(run)
local function step()
  local ok, err = coroutine.resume(test)
  if not ok then api.nvim_err_writeln(debug.traceback(test, err)); vim.cmd.cquit() end
  if coroutine.status(test) == 'dead' then
    vim.fn.delete(root, 'rf')
    print('450 Unicode symbol conversion pairs and live picker restart passed')
    vim.cmd('qa!')
  else
    vim.defer_fn(step, 10)
  end
end
vim.defer_fn(step, 10)
