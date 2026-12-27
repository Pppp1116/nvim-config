local M = {}
local api = vim.api
local method = 'workspace/symbol'
local search_generation = 0
local group = api.nvim_create_augroup('UserWorkspaceSearch', { clear = true })
api.nvim_create_autocmd({ 'BufLeave', 'WinLeave', 'DirChanged' }, {
  group = group,
  callback = function() search_generation = search_generation + 1 end,
})

local function normalized(path)
  return vim.uv.fs_realpath(path) or vim.fs.normalize(path)
end

local function contains(root, directory)
  if type(root) ~= 'string' or root == '' then return nil end
  root = normalized(root)
  return (root == directory or vim.fs.relpath(root, directory) ~= nil) and #root or nil
end

-- Neovim 0.13 converts SymbolInformation ranges against the requesting
-- buffer, even when the location belongs to another file. Convert each
-- symbol against its own document so UTF-16 offsets remain correct.
function M.setup()
  if M.installed then return end
  local convert = vim.lsp.util.symbols_to_items
  vim.lsp.util.symbols_to_items = function(symbols, bufnr, encoding)
    local items = {}
    for _, symbol in ipairs(symbols) do
      local location = symbol.location
      if not location or location.range then
        local target = location and vim.uri.to_buf(location.uri) or bufnr
        vim.list_extend(items, convert({ symbol }, target, encoding))
      end
    end
    return items
  end
  M.installed = true
end

-- Telescope's built-in workspace picker addresses a buffer, which cannot
-- access an unattached workspace client. The dynamic finder below issues
-- the same LSP request directly, without opening any source buffer.
local function project_picker(client)
  local config = require('telescope.config').values
  local entry_maker = require('telescope.make_entry').gen_from_lsp_symbols({})
  local channel = require('plenary.async.control').channel
  local request_id
  local function find(prompt)
    if request_id then client:cancel_request(request_id); request_id = nil end
    if prompt == '' or client:is_stopped() then return {} end
    local tx, rx = channel.oneshot()
    local sent, id = client:request(method, { query = prompt }, function(err, result)
      tx({ error = err, symbols = result })
    end)
    if not sent then return {} end
    request_id = id
    local response = rx()
    if request_id == id then request_id = nil end
    if response.error then
      local code = response.error.code
      if code ~= -32800 and code ~= -32801 and code ~= -32802 then
        vim.schedule(function()
          vim.notify('Workspace symbol search: ' .. tostring(response.error.message), vim.log.levels.WARN)
        end)
      end
      return {}
    end
    if not response.symbols then return {} end
    -- Convert against the actual target file, not the current Oil/terminal
    -- buffer. Native locations_to_items reads unloaded files without loading
    -- real editing buffers or creating swap files.
    local locations, metadata = {}, {}
    for _, symbol in ipairs(response.symbols) do
      local location = symbol.location
      if location and location.range and type(location.uri) == 'string' and location.uri:match('^file:') then
        locations[#locations + 1] = location
        metadata[location] = symbol
      end
    end
    local items = vim.lsp.util.locations_to_items(locations, client.offset_encoding)
    for _, item in ipairs(items) do
      local symbol = metadata[item.user_data]
      item.kind = vim.lsp.protocol.SymbolKind[symbol.kind] or 'Unknown'
      item.text = ('[%s] %s'):format(item.kind, symbol.name)
    end
    return items
  end
  require('telescope.pickers').new({}, {
    prompt_title = 'Rust Workspace Symbols',
    finder = require('telescope.finders').new_dynamic({ fn = find, entry_maker = entry_maker }),
    previewer = config.qflist_previewer({}),
    sorter = config.generic_sorter({}),
    attach_mappings = function(_, map)
      map('i', '<C-space>', require('telescope.actions').to_fuzzy_refine)
      return true
    end,
  }):find()
end

local function search_project(directory, project)
  search_generation = search_generation + 1
  local generation = search_generation
  local buf, win = api.nvim_get_current_buf(), api.nvim_get_current_win()
  local function current()
    return search_generation == generation and api.nvim_get_current_win() == win
      and api.nvim_get_current_buf() == buf and require('workflows').current_directory() == directory
  end
  project.ensure(directory, function(client)
    if not current() then return end
    if not client then
      vim.notify('Rust Analyzer could not start for this project.', vim.log.levels.WARN)
      return
    end
    local deadline = vim.uv.now() + 30000
    local function open_when_ready()
      if not current() then return end
      if client:is_stopped() then
        vim.notify('Rust Analyzer stopped before workspace search was ready.', vim.log.levels.WARN)
      elseif project.ready(client) or (client.initialized and vim.uv.now() >= deadline) then
        if client:supports_method(method) then project_picker(client)
        else vim.notify('Rust Analyzer does not support workspace symbols.', vim.log.levels.WARN) end
      elseif vim.uv.now() < deadline then
        vim.defer_fn(open_when_ready, 100)
      else
        vim.notify('Rust Analyzer is still starting. Try Space fw again shortly.', vim.log.levels.WARN)
      end
    end
    if not project.ready(client) then vim.notify('Rust Analyzer is indexing this workspace…') end
    open_when_ready()
  end)
end

function M.search()
  local directory = require('workflows').current_directory()
  local project = require('rust_project')
  if project.marker(directory) then search_project(directory, project); return end
  search_generation = search_generation + 1
  local buf = api.nvim_get_current_buf()
  local picker = require('telescope.builtin').lsp_dynamic_workspace_symbols
  if #vim.lsp.get_clients({ bufnr = buf, method = method }) > 0 then
    picker({ bufnr = buf })
    return
  end

  -- Oil, terminal and unnamed buffers have no LSP attachment. Reuse an
  -- already-attached source from the most specific containing workspace,
  -- never an arbitrary client belonging to another project.
  local best_buf, best_length = nil, -1
  if directory then
    directory = normalized(directory)
    for _, client in ipairs(vim.lsp.get_clients()) do
      local length = contains(client.root_dir, directory) or -1
      for _, folder in ipairs(client.workspace_folders or {}) do
        if folder.uri:match('^file:') then
          length = math.max(length, contains(vim.uri.to_fname(folder.uri), directory) or -1)
        end
      end
      if length >= 0 and length >= best_length then
        for candidate in pairs(client.attached_buffers) do
          if api.nvim_buf_is_loaded(candidate) and vim.bo[candidate].buftype == ''
            and client:supports_method(method, candidate)
            and (length > best_length or not best_buf or candidate < best_buf) then
            best_buf, best_length = candidate, length
          end
        end
      end
    end
  end
  if best_buf then
    picker({ bufnr = best_buf })
  else
    vim.notify('No workspace symbol server ready here. Open a source file in this project and wait for LSP to attach.',
      vim.log.levels.WARN)
  end
end

return M
