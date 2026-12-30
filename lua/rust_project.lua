-- Workspace startup is independent of document attachment. In particular,
-- do not load a hidden Rust file just to start the server: that creates a
-- real editing buffer and can trigger a swap conflict.
local M = {}
local api = vim.api
local pending, roots, indexing, retry_after = {}, {}, {}, {}

-- Rustaceanvim forwards detachedFiles only in the initialization options.
-- Neovim follows initialization with didChangeConfiguration; RA replaces its
-- detached list from that message, so keep the two settings in sync.
function M.configure_detached(params, config)
  local options = params.initializationOptions
  local files = type(options) == 'table' and options.detachedFiles
  if type(files) ~= 'table' or #files == 0 then return end
  config.settings = vim.deepcopy(config.settings or {})
  local settings = config.settings['rust-analyzer'] or {}
  config.settings['rust-analyzer'] = settings
  settings.detachedFiles = vim.deepcopy(files)
  -- A real Cargo script or explicitly configured project is not a scratch
  -- rustc file. Preserve those workflows and any linked project configuration.
  if type(settings.linkedProjects) == 'table' and #settings.linkedProjects > 0 then return end
  for _, file in ipairs(files) do
    local buf = vim.fn.bufnr(file)
    local lines = buf >= 0 and api.nvim_buf_is_loaded(buf) and api.nvim_buf_get_lines(buf, 0, 2, false)
      or (vim.fn.filereadable(file) == 1 and vim.fn.readfile(file, '', 2) or {})
    local first, second = lines[1] or '', lines[2] or ''
    if first:match('^#!.*%f[%w]cargo%f[%W]') or first:match('^%-%-%-')
      or (first:match('^#!') and second:match('^%-%-%-')) then return end
  end
  -- Cargo script mode injects nightly -Z flags, even for an ordinary .rs
  -- file on stable. Keep native RA diagnostics; don't run Cargo flycheck
  -- for a manifest-less scratch file which the user compiles with rustc.
  settings.checkOnSave = false
  options.checkOnSave = false
end

local function normalize(path)
  return vim.uv.fs_realpath(path) or vim.fs.normalize(path)
end

function M.marker(directory)
  if not directory or vim.fn.isdirectory(directory) ~= 1 then return nil end
  local root = vim.fs.root(directory, { 'Cargo.toml', 'rust-project.json' })
  return root and normalize(root)
end

local function enabled()
  return vim.tbl_get(vim.g.rustaceanvim or {}, 'server', 'auto_attach') ~= false
end

local function client_for(root)
  for _, client in ipairs(vim.lsp.get_clients({ name = 'rust-analyzer', _uninitialized = true })) do
    if not client:is_stopped() then
      if client.root_dir and normalize(client.root_dir) == root then return client end
      for _, folder in ipairs(client.workspace_folders or {}) do
        if folder.uri:match('^file:') and normalize((vim.uri and vim.uri.to_fname or vim.uri_to_fname)(folder.uri)) == root then
          return client
        end
      end
    end
  end
end

local function start(root, server)
  local cmd = type(server.cmd) == 'function' and server.cmd(root) or server.cmd
  local settings = vim.deepcopy(type(server.settings) == 'function'
    and server.settings(root, server.default_settings) or server.settings or {})
  local override = vim.tbl_get(settings, 'rust-analyzer', 'server', 'path')
  if type(override) == 'string' then cmd = { override } end
  if type(cmd) ~= 'table' or not cmd[1] or vim.fn.executable(cmd[1]) ~= 1 then
    vim.notify('Rust Analyzer executable not available for ' .. root, vim.log.levels.WARN)
    return nil
  end

  -- Reuse Rustaceanvim's effective settings/capabilities and command support,
  -- but start with the native attach=false API. Do not send a fictitious
  -- didOpen or install Rustaceanvim's global snippet-edit monkeypatch.
  local capabilities = vim.deepcopy(server.capabilities)
  if capabilities.experimental then capabilities.experimental.snippetTextEdit = false end
  if vim.tbl_get(capabilities, 'workspace', 'didChangeWatchedFiles', 'dynamicRegistration')
    and not vim.tbl_get(settings, 'rust-analyzer', 'files', 'watcher') then
    settings = vim.tbl_deep_extend('force', settings, { ['rust-analyzer'] = { files = { watcher = 'server' } } })
  end
  local handlers = vim.tbl_extend('force', {}, server.handlers or {})
  handlers['experimental/serverStatus'] = function(err, result, ctx, config)
    if result and result.quiescent then indexing[ctx.client_id] = false end
    require('rustaceanvim.server_status').handler(err, result, ctx, config)
  end
  local id = vim.lsp.start({
    name = 'rust-analyzer', cmd = cmd, cmd_cwd = root, root_dir = root,
    filetypes = { 'rust' }, capabilities = capabilities, settings = settings,
    init_options = vim.tbl_deep_extend('force', {}, server.init_options or {}, settings['rust-analyzer'] or {}),
    handlers = handlers,
    on_init = function(client, result)
      indexing[client.id] = true
      require('lsp_edit_guard').attach(client)
      if server.on_init then server.on_init(client, result) end
    end,
    on_attach = function(client, buf)
      require('rustaceanvim.commands').create_rust_lsp_command(buf)
      if server.on_attach then server.on_attach(client, buf) end
    end,
    on_exit = function(code, signal, client_id)
      indexing[client_id] = nil
      require('rustaceanvim.server_status').reset_client_state(client_id)
      if server.on_exit then server.on_exit(code, signal, client_id) end
    end,
  }, { attach = false })
  if id then indexing[id] = true end
  return id and vim.lsp.get_client_by_id(id) or nil
end

function M.ready(client)
  return client and client.initialized and not client:is_stopped() and not indexing[client.id]
end

-- Resolve Cargo workspace roots using the same metadata implementation as
-- Rustaceanvim. Coalesce simultaneous BufEnter, OilEnter and search requests.
function M.ensure(directory, callback)
  local marker = M.marker(directory)
  if not marker then if callback then callback(nil) end; return end
  local existing = client_for(roots[marker] or marker)
  if existing then if callback then callback(existing) end; return end
  if not enabled() then if callback then callback(nil) end; return end
  if pending[marker] then
    if callback then table.insert(pending[marker], callback) end
    return
  end
  if not callback and retry_after[marker] and vim.uv.now() < retry_after[marker] then return end
  pending[marker] = callback and { callback } or {}
  local function finish(client)
    local callbacks = pending[marker] or {}
    pending[marker] = nil
    retry_after[marker] = not client and (vim.uv.now() + 10000) or nil
    for _, done in ipairs(callbacks) do done(client) end
  end
  local server = require('rustaceanvim.config.internal').server
  local resolved, resolve_error = pcall(require('rustaceanvim.cargo').get_config_root_dir, server, marker, function(root)
    if not root or not enabled() then finish(nil); return end
    root = normalize(root)
    roots[marker] = root
    local ok, client = pcall(function() return client_for(root) or start(root, server) end)
    if not ok then
      vim.notify('Rust Analyzer startup failed: ' .. tostring(client), vim.log.levels.WARN)
      finish(nil)
    else
      finish(client)
    end
  end)
  if not resolved then
    vim.notify('Rust workspace discovery failed: ' .. tostring(resolve_error), vim.log.levels.WARN)
    finish(nil)
  end
end

function M.auto_attach(buf)
  if not enabled() or vim.bo[buf].buftype ~= '' then return false end
  local name = api.nvim_buf_get_name(buf)
  if not require('rustaceanvim.os').is_valid_file_path(name) then return false end
  local directory = vim.fs.dirname(name)
  if M.marker(directory) then
    M.ensure(directory, function(client)
      if client and not client:is_stopped() and api.nvim_buf_is_loaded(buf) and api.nvim_buf_get_name(buf) == name
        and vim.bo[buf].filetype == 'rust' then
        vim.lsp.buf_attach_client(buf, client.id)
      end
    end)
    return false -- prevent Rustaceanvim from starting a second client
  end
  -- Retain Rustaceanvim's normal detached/standalone Rust-file behavior.
  local cmd = require('rustaceanvim.config.internal').server.cmd
  cmd = type(cmd) == 'function' and cmd() or cmd
  return type(cmd) == 'function' or (type(cmd) == 'table' and vim.fn.executable(cmd[1]) == 1)
end

function M.setup()
  local group = api.nvim_create_augroup('UserRustProject', { clear = true })
  local scheduled = false
  local function enter()
    if scheduled then return end
    scheduled = true
    vim.schedule(function()
      scheduled = false
      if vim.bo.buftype == '' or vim.bo.buftype == 'terminal' or vim.bo.filetype == 'oil' then
        M.ensure(require('workflows').current_directory())
      end
    end)
  end
  api.nvim_create_autocmd({ 'VimEnter', 'BufEnter', 'TermOpen' }, { group = group, callback = enter })
  api.nvim_create_autocmd('DirChanged', {
    group = group,
    callback = function()
      local directory = vim.v.event.cwd
      if directory then vim.schedule(function() M.ensure(directory) end) end
      enter()
    end,
  })
  api.nvim_create_autocmd('User', { group = group, pattern = 'OilEnter', callback = enter })
  api.nvim_create_autocmd('TermRequest', {
    group = group,
    callback = function(event)
      if event.buf == api.nvim_get_current_buf() and event.data.sequence:match('^\27%]7;') then enter() end
    end,
  })
end

return M
