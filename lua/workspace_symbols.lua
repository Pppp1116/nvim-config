local M = {}
local api = vim.api
local method = 'workspace/symbol'
local paths = require('literal_paths')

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
local function open_picker(buf)
  local config = require('telescope.config').values
  local pickers = require('telescope.pickers')
  local finders = require('telescope.finders')
  local actions = require('telescope.actions')
  local channel = require('plenary.async.control').channel
  local opts = { bufnr = buf }
  local abort_pending, prompt_buffer, pending_text

  local function query(prompt)
    if not api.nvim_buf_is_loaded(buf) then return {} end
    local send, receive = channel.oneshot()
    local clients = vim.lsp.get_clients({ bufnr = buf, method = method })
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
    detach = api.nvim_create_autocmd('LspDetach', {
      buffer = buf,
      callback = function(event)
        local id = event.data.client_id
        if waiting[id] then complete(id) end
      end,
    })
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
    prompt_title = 'LSP Dynamic Workspace Symbols',
    finder = finders.new_dynamic({
      entry_maker = require('telescope.make_entry').gen_from_lsp_symbols(opts),
      fn = query,
    }),
    previewer = config.qflist_previewer(opts),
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

function M.search()
  local buf = api.nvim_get_current_buf()
  if #vim.lsp.get_clients({ bufnr = buf, method = method }) > 0 then
    open_picker(buf)
    return
  end

  -- Oil, terminal and unnamed buffers have no LSP attachment. Reuse an
  -- already-attached source from the most specific containing workspace,
  -- never an arbitrary client belonging to another project.
  local directory = require('workflows').current_directory()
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
