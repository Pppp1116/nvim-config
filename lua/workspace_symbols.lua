local M = {}
local api = vim.api
local method = 'workspace/symbol'
local paths = require('literal_paths')
local search_generation = 0
local group = api.nvim_create_augroup('UserWorkspaceSearch', { clear = true })
api.nvim_create_autocmd({ 'BufLeave', 'WinLeave', 'DirChanged' }, {
  group = group,
  callback = function() search_generation = search_generation + 1 end,
})


local function normalized(path)
  return vim.uv.fs_realpath(path) or paths.normalize(path)
end

local function contains(root, directory)
  if type(root) ~= 'string' or root == '' then return nil end
  root = normalized(root)
  return (paths.relative(root, directory) ~= nil) and #root or nil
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

-- Telescope's stock dynamic finder waits for every server response. If a
-- server exits before replying, the picker can remain stuck indefinitely.
-- Track the original participants and complete on detach, cancellation or
-- timeout, retaining results already received from the other servers.
local function open_picker(buf, project_client)
  local config = require('telescope.config').values
  local pickers = require('telescope.pickers')
  local finders = require('telescope.finders')
  local actions = require('telescope.actions')
  local channel = require('plenary.async.control').channel
  local opts = require('telescope.themes').get_dropdown({
    bufnr = buf, previewer = false,
    layout_config = {
      width = function(_, columns)
        return math.min(columns, math.max(58, math.min(100, math.floor(columns * 0.64))))
      end,
      height = function(_, _, lines) return math.min(lines, math.max(10, math.floor(lines * 0.5))) end,
    },
  })
  -- Preserve the native entry's filename, byte column, symbol name and
  -- selection metadata. Only change how the entry is presented.
  local kinds = { Function = 'fn', Method = 'fn', Struct = 'struct', Enum = 'enum',
    Interface = 'trait', TypeParameter = 'type', Constant = 'const',
    EnumMember = 'variant', Field = 'field', Variable = 'var', Module = 'mod',
    Class = 'class', Namespace = 'ns', Constructor = 'ctor', Property = 'prop',
    Package = 'pkg', Operator = 'op', Boolean = 'bool' }
  local base = project_client and project_client.root_dir or vim.fn.getcwd()
  local original_entry = require('telescope.make_entry').gen_from_lsp_symbols(opts)
  local function shorten(text, width, left)
    if vim.fn.strdisplaywidth(text) <= width then return text end
    if width <= 1 then return '…' end
    local chars = vim.fn.strchars(text)
    while vim.fn.strdisplaywidth(text) > width - 1 do
      chars = chars - 1
      text = vim.fn.strcharpart(text, left and 1 or 0, chars)
    end
    return left and ('…' .. text) or (text .. '…')
  end
  local function make_entry(item)
    local entry = original_entry(item)
    local kind = kinds[entry.symbol_type] or entry.symbol_type:lower()
    local name = entry.symbol_name
    local path = paths.relative(base, entry.filename) or entry.filename
    path = path .. ':' .. entry.lnum
    entry.ordinal = name .. ' ' .. path .. ' ' .. kind
    entry.display = function(_, picker)
      local width = math.max(12, api.nvim_win_get_width(picker.results_win) - #picker.selection_caret)
      local kind_width = math.min(7, math.max(3, math.floor(width / 5)))
      local name_width = math.max(4, math.floor((width - kind_width - 2) * 0.46))
      local path_width = math.max(1, width - kind_width - name_width - 2)
      local function pad(text, size)
        return text .. string.rep(' ', math.max(0, size - vim.fn.strdisplaywidth(text)))
      end
      local first = pad(shorten(kind, kind_width), kind_width)
      local second = pad(shorten(name, name_width), name_width)
      local last = shorten(path, path_width, true)
      return first .. ' ' .. second .. ' ' .. last, {
        { { 0, #first }, '@keyword' },
        { { #first + 1, #first + 1 + #second }, 'Normal' },
        { { #first + #second + 2, #first + #second + 2 + #last }, 'TelescopeResultsComment' },
      }
    end
    return entry
  end
  local abort_pending, prompt_buffer, pending_text

  local function query(prompt)
    local clients
    if project_client then
      if prompt == '' or project_client:is_stopped() then return {} end
      clients = { project_client }
    else
      if not api.nvim_buf_is_loaded(buf) then return {} end
      clients = vim.lsp.get_clients({ bufnr = buf, method = method })
    end
    local send, receive = channel.oneshot()
    if #clients == 0 then return {} end
    local waiting, items, seen = {}, {}, {}
    for _, client in ipairs(clients) do waiting[client.id] = { client = client } end
    local finished, timer, detach = false, nil, nil
    local function finish(aborted)
      if finished then return end
      finished = true
      abort_pending = nil
      if detach then pcall(api.nvim_del_autocmd, detach) end
      if timer and not timer:is_closing() then timer:stop(); timer:close() end
      for _, record in pairs(waiting) do
        if record.id and record.client.requests[record.id] then record.client:cancel_request(record.id) end
      end
      -- LspDetach and buffer callbacks may temporarily make the source
      -- buffer current. Telescope renders its entries in the prompt context.
      vim.schedule(function()
        local active = prompt_buffer and api.nvim_buf_is_valid(prompt_buffer)
          and api.nvim_get_current_buf() == prompt_buffer
        send(not aborted and active and items or {})
      end)
    end
    abort_pending = function() finish(true) end
    pending_text = api.nvim_buf_get_lines(prompt_buffer, 0, -1, false)
    local function complete(id)
      waiting[id] = nil
      if not next(waiting) then finish(false) end
    end
    if project_client then
      -- An unattached workspace server does not emit a buffer detach event.
      local function check_stopped()
        if finished then return end
        if project_client:is_stopped() then complete(project_client.id)
        else vim.defer_fn(check_stopped, 100) end
      end
      vim.defer_fn(check_stopped, 100)
    else
      detach = api.nvim_create_autocmd('LspDetach', {
        buffer = buf,
        callback = function(event)
          local id = event.data.client_id
          if waiting[id] then complete(id) end
        end,
      })
    end
    timer = vim.defer_fn(function() finish(false) end, 5000)
    local function request_client(client)
      local record = waiting[client.id]
      if finished or not record then return end
      record.attempt = (record.attempt or 0) + 1
      local sent, id = client:request(method, { query = prompt }, function(err, result)
        if finished or not waiting[client.id] then return end
        local codes = vim.lsp.protocol.ErrorCodes
        local transient = err and (err.code == codes.ContentModified or err.code == codes.RequestCancelled
          or err.code == codes.ServerCancelled)
        if client.name == 'rust-analyzer' and prompt ~= '' and record.attempt < 3
          and (transient or (not err and (not result or #result == 0))) then
          vim.defer_fn(function() request_client(client) end, 150 * record.attempt)
          return
        end
        if not err and result then
          local ok, converted = pcall(vim.lsp.util.symbols_to_items, result, buf, client.offset_encoding)
          if ok then
            for _, item in ipairs(converted) do
              local key = vim.inspect({ item.filename, item.lnum, item.col, item.text })
              if not seen[key] then items[#items + 1] = item; seen[key] = true end
            end
          end
        end
        complete(client.id)
      end, buf)
      if sent and waiting[client.id] then waiting[client.id].id = id
      elseif not sent then complete(client.id) end
    end
    for _, client in ipairs(clients) do request_client(client) end
    return receive()
  end

  pickers.new(opts, {
    prompt_title = 'Workspace symbols',
    finder = finders.new_dynamic({
      entry_maker = make_entry,
      fn = query,
    }),
    previewer = false,
    sorter = config.generic_sorter(opts),
    attach_mappings = function(prompt_buf, map)
      prompt_buffer = prompt_buf
      -- The dynamic finder processes queries serially. Release its pending
      -- request as soon as the prompt changes, rather than making typing wait.
      local function abort(force)
        local previous, text = abort_pending, pending_text
        if previous then
          vim.schedule(function()
            if abort_pending == previous and (force or not api.nvim_buf_is_valid(prompt_buf)
                or not vim.deep_equal(text, api.nvim_buf_get_lines(prompt_buf, 0, -1, false))) then
              previous()
            end
          end)
        end
      end
      api.nvim_buf_attach(prompt_buf, false, {
        on_lines = function() abort(false) end,
        on_detach = function() abort(true) end,
      })
      map('i', '<c-space>', actions.to_fuzzy_refine)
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
        if client:supports_method(method) then open_picker(nil, client)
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
  if #vim.lsp.get_clients({ bufnr = buf, method = method }) > 0 then
    open_picker(buf)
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
    open_picker(best_buf)
  else
    vim.notify('No workspace symbol server ready here. Open a source file in this project and wait for LSP to attach.',
      vim.log.levels.WARN)
  end
end

return M
