-- Real Rust Analyzer regression: a plain .rs scratch file is not a Cargo project.
if vim.fn.executable('rust-analyzer') == 0 or vim.fn.executable('cargo') == 0 then
  print('SKIP: Rust Analyzer/Cargo unavailable')
  vim.cmd('qa!')
  return
end
local api = vim.api
local root = vim.fn.tempname()
local plain = root .. '/plain'
local project = root .. '/project'
local scratch = plain .. '/test.rs'
vim.fn.mkdir(plain, 'p')
vim.fn.mkdir(project .. '/src', 'p')
vim.fn.writefile({}, scratch)
vim.fn.writefile({ '[package]', 'name = "standalone_regression"', 'version = "0.1.0"', 'edition = "2024"' }, project .. '/Cargo.toml')
vim.fn.writefile({ 'fn main() { let x: u32 = "text"; }' }, project .. '/src/main.rs')

local function wait_for(check, reason, ms)
  local end_time = vim.uv.now() + (ms or 25000)
  while not check() do assert(vim.uv.now() < end_time, reason); coroutine.yield() end
end
local function client()
  local c = vim.lsp.get_clients({ bufnr = 0, name = 'rust-analyzer' })[1]
  return c and c.initialized and c
end
local function diagnostic_from(source)
  return vim.iter(vim.diagnostic.get(0)):any(function(d) return d.code == 'E0308' and d.source == source end)
end
local function run()
  -- The hook must not alter normal Cargo projects or declared Cargo scripts.
  local configure = require('rust_project').configure_detached
  local default = { ['rust-analyzer'] = { checkOnSave = true } }
  local normal = { settings = default }
  configure({ initializationOptions = {} }, normal)
  assert(normal.settings == default and normal.settings['rust-analyzer'].checkOnSave)
  local script = plain .. '/script.rs'
  vim.fn.writefile({ '#!/usr/bin/env cargo', 'fn main() {}' }, script)
  local script_config = { settings = default }
  local script_params = { initializationOptions = { detachedFiles = { script }, checkOnSave = true } }
  configure(script_params, script_config)
  assert(script_config.settings['rust-analyzer'].checkOnSave and script_params.initializationOptions.checkOnSave)
  assert(vim.deep_equal(script_config.settings['rust-analyzer'].detachedFiles, { script }))
  assert(default['rust-analyzer'].detachedFiles == nil, 'detached setup mutated defaults')
  vim.fn.delete(script)
  -- Exercise the same empty, manually touched file that the user reported.
  vim.cmd.edit(scratch)
  wait_for(client, 'standalone Rust Analyzer did not attach')
  local standalone = client()
  local settings = standalone.settings['rust-analyzer']
  assert(vim.deep_equal(settings.detachedFiles, { scratch }), 'detached files were lost in configuration update')
  assert(settings.checkOnSave == false, 'standalone unexpectedly runs Cargo scripts')
  api.nvim_buf_set_lines(0, 0, -1, false, {
    'fn main() {', '    let mut value = String::new();', '    value.push_str("hello");',
    '    let invalid: u32 = "text";', '}',
  })
  vim.cmd.write()
  wait_for(function() return diagnostic_from('rust-analyzer') end, 'standalone lacks native type diagnostics')
  api.nvim_win_set_cursor(0, {3, 13})
  local hover
  wait_for(function()
    local response = standalone:request_sync('textDocument/hover',
      vim.lsp.util.make_position_params(0, standalone.offset_encoding), 1000, 0)
    hover = response and response.result
    return hover and hover ~= vim.NIL
  end, 'standalone standard-library hover missing')
  assert(vim.inspect(hover):find('push_str', 1, true))
  api.nvim_buf_set_lines(0, 3, 4, false, { '    let invalid: u32 = 1;' })
  vim.cmd.write()
  wait_for(function() return not diagnostic_from('rust-analyzer') end, 'standalone stale diagnostics')
  local deadline = vim.uv.now() + 2000
  while vim.uv.now() < deadline do coroutine.yield() end
  local messages = vim.fn.execute('messages')
  assert(not messages:find('Failed to discover workspace', 1, true) and not messages:find('cargo check failed to start', 1, true), messages)
  -- Real Cargo project in the same editor: distinct client, existing
  -- compiler checks, diagnostics and global defaults stay intact.
  vim.cmd.edit(project .. '/src/main.rs')
  wait_for(function() return client() and client().id ~= standalone.id end, 'Cargo client was not isolated')
  assert(client().settings['rust-analyzer'].checkOnSave == true)
  assert(client().settings['rust-analyzer'].detachedFiles == nil)
  vim.cmd.write()
  wait_for(function() return diagnostic_from('rustc') end, 'Cargo compiler diagnostics disabled')
  assert(vim.g.rustaceanvim.server.default_settings['rust-analyzer'].checkOnSave)
  print('Standalone Rust Analyzer type diagnostics and std hover, normal Cargo compiler checks passed')
end
local co = coroutine.create(run)
local function step()
  local ok, err = coroutine.resume(co)
  if not ok then
    api.nvim_err_writeln(tostring(err) .. '\n' .. debug.traceback(co))
  end
  if not ok or coroutine.status(co) == 'dead' then
    for _, c in ipairs(vim.lsp.get_clients()) do c:stop(true) end
    vim.fn.delete(root, 'rf')
    vim.cmd(ok and 'qa!' or 'cquit!')
  else
    vim.defer_fn(step, 100)
  end
end
vim.schedule(step)
