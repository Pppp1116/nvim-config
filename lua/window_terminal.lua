-- Only bare :term/:Term manages shell ownership. The native :terminal
-- command and explicit :Term commands remain independent terminal launches.
local M = {}
local api, fn = vim.api, vim.fn
local terminals = {}
local abandoned_order = 0

local function running(buf)
  if not api.nvim_buf_is_loaded(buf) or vim.bo[buf].buftype ~= 'terminal' then return false end
  local job = vim.b[buf].terminal_job_id
  return type(job) == 'number' and job > 0 and fn.jobwait({ job }, 0)[1] == -1
end

local function abandon(entry)
  if not entry.win then return end
  entry.win = nil
  abandoned_order = abandoned_order + 1
  entry.order = abandoned_order
end

local function candidates(win, tab)
  local owned, orphan, latest = nil, nil, -1
  for buf, entry in pairs(terminals) do
    if not running(buf) then
      terminals[buf] = nil
    else
      if entry.win and not api.nvim_win_is_valid(entry.win) then abandon(entry) end
      if entry.win then
        entry.tab = api.nvim_win_get_tabpage(entry.win)
        if entry.win == win then owned = buf end
      elseif not api.nvim_tabpage_is_valid(entry.tab) then
        -- A closed tab cannot lend its terminal to another tab. The job
        -- and buffer are still available through ordinary buffer commands.
        terminals[buf] = nil
      elseif entry.tab == tab and #fn.win_findbuf(buf) == 0 and entry.order > latest then
        orphan, latest = buf, entry.order
      end
    end
  end
  return owned, orphan
end

local function open_new(opts, managed)
  local command = opts.args
  local fish = false
  if command == '' then
    local executable = fn.exepath('fish')
    if executable ~= '' then
      command = 'exec ' .. fn.shellescape(executable)
      fish = true
    elseif managed then
      -- Passing an explicit shell command also keeps the exited fallback
      -- buffer/window intact instead of native :terminal auto-closing it.
      command = 'exec ' .. fn.shellescape(vim.o.shell)
    end
  end
  api.nvim_cmd({
    cmd = 'terminal', args = command == '' and {} or { command },
    bang = opts.bang, mods = opts.smods,
  }, {})
  local buf = api.nvim_get_current_buf()
  if fish and vim.bo[buf].buftype == 'terminal' then vim.b[buf].user_fish_terminal = true end
  return buf
end

local function claim(buf, win, tab)
  terminals[buf] = { win = win, tab = tab }
  -- Hiding by switching files or closing a split must not unload the shell.
  vim.bo[buf].bufhidden = 'hide'
end

function M.open(opts)
  if opts.args ~= '' or opts.bang or opts.mods ~= '' then
    open_new(opts)
    return
  end
  local win, tab, current = api.nvim_get_current_win(), api.nvim_get_current_tabpage(), api.nvim_get_current_buf()
  local owned, orphan = candidates(win, tab)
  if running(current) then
    -- Do not transfer a different live window's terminal even if the
    -- user deliberately displays the same buffer in both windows.
    local entry = terminals[current]
    if not owned and entry and not entry.win and entry.tab == tab
      and #fn.win_findbuf(current) == 1 then claim(current, win, tab) end
    vim.cmd.startinsert()
    return
  end
  local buf = owned or orphan
  if buf then
    -- Reuse the loaded terminal, never reopen a term:// name (which would
    -- start another process). Only claim an orphan after the switch succeeds.
    api.nvim_win_set_buf(win, buf)
    if not owned then claim(buf, win, tab) end
    vim.cmd.startinsert()
    return
  end
  buf = open_new(opts, true)
  if running(buf) then claim(buf, api.nvim_get_current_win(), api.nvim_get_current_tabpage()) end
end

function M.setup()
  local group = api.nvim_create_augroup('UserWindowTerminals', { clear = true })
  api.nvim_create_autocmd('WinClosed', { group = group, callback = function(event)
    local win = tonumber(event.match)
    for _, entry in pairs(terminals) do
      if entry.win == win then abandon(entry) end
    end
  end })
  api.nvim_create_autocmd({ 'TermClose', 'BufWipeout' }, { group = group, callback = function(event)
    terminals[event.buf] = nil
  end })
  api.nvim_create_user_command('Term', M.open, {
    nargs = '*', bang = true, complete = 'shellcmd', desc = 'Open or reuse this window’s Fish terminal',
  })
end

return M
