-- Requires an installed Rust toolchain + Rust Analyzer. No project dependencies.
local api = vim.api
local root = vim.fn.tempname()
local outside = root .. '-unrelated'
local function write_project(directory, name)
  vim.fn.mkdir(directory .. '/src', 'p')
  vim.fn.writefile({ '[package]', 'name = "' .. name .. '"', 'version = "0.1.0"', 'edition = "2024"' }, directory .. '/Cargo.toml')
  vim.fn.writefile({ 'mod other;', 'fn main() { other::rare_workspace_needle(); }' }, directory .. '/src/main.rs')
  local lines = {}
  for i = 1, 20 do lines[i] = '// comment' end
  lines[21] = 'pub fn rare_workspace_needle() {}'
  vim.fn.writefile(lines, directory .. '/src/other.rs')
end
local function wait_for(check, reason, ms)
  local deadline = vim.uv.now() + (ms or 8000)
  while not check() do assert(vim.uv.now() < deadline, reason); coroutine.yield() end
end
local function clients()
  return vim.lsp.get_clients({ name = 'rust-analyzer', _uninitialized = true })
end
local function find_client(directory)
  for _, client in ipairs(clients()) do
    if client.root_dir == directory then return client end
  end
end
local function swaps()
  return vim.fn.glob(vim.fn.stdpath('state') .. '/swap/*', false, true)
end
local function run()
  write_project(root, 'eager-workspace')
  write_project(root .. '-second', 'another-eager-workspace')
  write_project(root .. '-terminal', 'terminal-eager-workspace')
  vim.fn.mkdir(outside, 'p')
  vim.fn.writefile({ vim.json.encode({ ['rust-analyzer'] = { workspace = { symbol = { search = { limit = 64 } } } } }) }, root .. '/rust-analyzer.json')
  vim.o.columns, vim.o.lines = 160, 45
  vim.cmd.cd(root)
  local client
  wait_for(function() client = find_client(root); return client and client.initialized end,
    'Rust Analyzer did not start from empty project buffer', 45000)
  assert(#clients() == 1 and not next(client.attached_buffers), 'eager server attached to a document or duplicated')
  assert(client.settings['rust-analyzer'].workspace.symbol.search.limit == 64, 'project settings not applied')
  assert(#swaps() == 0, 'eager startup created a swap')
  require('oil').open(root .. '/src')
  wait_for(function() return vim.bo.filetype == 'oil' end, 'Oil not opened')
  assert(not next(client.attached_buffers), 'Oil attached to Rust Analyzer')
  local oil = api.nvim_get_current_buf()
  assert(#clients() == 1)
  local state = require('telescope.actions.state')
  api.nvim_input(' fw')
  wait_for(function() return vim.bo.filetype == 'TelescopePrompt' and api.nvim_get_mode().mode == 'i' end, 'Space fw did not open', 45000)
  api.nvim_input('rare_workspace_needle')
  local selected
  wait_for(function() selected = state.get_selected_entry(); return selected
    and selected.symbol_name:find('rare_workspace_needle', 1, true) end, 'workspace search yielded no symbol', 30000)
  assert(selected.filename == root .. '/src/other.rs' and selected.lnum == 21 and selected.col == 8,
    vim.inspect(selected))
  assert(not next(client.attached_buffers), 'workspace search opened an editing buffer')
  assert(#swaps() == 0, 'workspace search created a swap before selection')
  local prompt = api.nvim_get_current_buf()
  require('telescope.actions').select_default(prompt)
  wait_for(function() return api.nvim_buf_get_name(0) == root .. '/src/other.rs' end, 'jump failed')
  assert(vim.deep_equal(api.nvim_win_get_cursor(0), {21, 7}), vim.inspect(api.nvim_win_get_cursor(0)))
  wait_for(function()
    return vim.lsp.buf_is_attached(0, client.id) and vim.fn.exists(':RustLsp') == 2
  end, 'Rust file did not reuse eager client')
  assert(#clients() == 1, 'opening Rust duplicated the server')
  assert(#swaps() == 1, 'real source swap should remain enabled')
  vim.cmd.edit(root .. '/src/main.rs')
  wait_for(function() return vim.lsp.buf_is_attached(0, client.id) end, 'second source failed to attach')
  assert(#clients() == 1 and vim.fn.maparg('gd','n',false,true).buffer == 1)
  local definition
  api.nvim_win_set_cursor(0, {2, 20})
  wait_for(function()
    local response = client:request_sync('textDocument/definition', vim.lsp.util.make_position_params(0, client.offset_encoding), 1000, 0)
    definition = response and response.result
    return definition and #definition > 0
  end, 'real definition returned no result', 30000)
  -- From a different project Oil should start that workspace, not reuse the former project's server.
  require('oil').open(root .. '-second')
  wait_for(function() return vim.bo.filetype == 'oil' and api.nvim_get_current_buf() ~= oil end, 'second Oil not opened')
  local second
  wait_for(function() second = find_client(root .. '-second'); return second and second.initialized end,
    'second Rust project did not start', 45000)
  assert(second.id ~= client.id and not next(second.attached_buffers) and #clients() == 2)
  vim.cmd.edit(root .. '-second/src/main.rs')
  wait_for(function() return vim.lsp.buf_is_attached(0, second.id) end, 'second source attached incorrectly')
  assert(not vim.lsp.buf_is_attached(0, client.id) and #clients() == 2)
  wait_for(function() return require('rust_project').ready(second) and not next(second.requests) end,
    'second workspace did not settle', 45000)
  local old_id = second.id
  vim.cmd('lsp restart')
  wait_for(function()
    second = find_client(root .. '-second')
    return second and second.id ~= old_id and second.initialized and vim.lsp.buf_is_attached(0, second.id)
  end, 'native restart did not restore the second workspace', 45000)
  assert(#clients() == 2 and not vim.lsp.buf_is_attached(0, client.id))
  require('oil').open(outside)
  wait_for(function() return vim.bo.filetype == 'oil' end, 'unrelated Oil not opened')
  vim.wait(300)
  assert(#clients() == 2, 'non-Rust directory started a server')
  vim.cmd.enew()
  local terminal = api.nvim_get_current_buf()
  local job = vim.fn.jobstart({ 'sh' }, { term = true, cwd = root .. '-terminal' })
  assert(job > 0)
  local third
  wait_for(function() third = find_client(root .. '-terminal'); return third and third.initialized end,
    'terminal project did not start', 45000)
  assert(#clients() == 3 and not next(third.attached_buffers))
  assert(api.nvim_get_current_buf() == terminal and vim.fn.jobwait({job}, 0)[1] == -1)
  vim.fn.jobstop(job)
end
local co = coroutine.create(run)
local function step()
  local ok, err = coroutine.resume(co)
  if not ok then api.nvim_err_writeln(debug.traceback(co, err)); vim.cmd.cquit() end
  if coroutine.status(co) == 'dead' then
    for _, client in ipairs(clients()) do client:stop(true) end
    for _, path in ipairs({ root, root .. '-second', root .. '-terminal', outside }) do vim.fn.delete(path, 'rf') end
    print('Rust project eager startup, no hidden swaps, workspace search, same-client attach and multi-project isolation passed')
    vim.cmd('qa!')
  else
    vim.defer_fn(step, 50)
  end
end
vim.defer_fn(step, 20)
