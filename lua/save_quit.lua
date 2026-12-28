local M = {}
local pending = false

local function running_terminals()
  local jobs = {}
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].buftype == 'terminal' then
      local job = vim.b[buf].terminal_job_id
      if type(job) == 'number' and job > 0 and vim.fn.jobwait({ job }, 0)[1] == -1 then
        jobs[job] = true
      end
    end
  end
  return jobs
end

local function report(err)
  vim.notify(tostring(err), vim.log.levels.ERROR)
end

function M.run()
  if pending then return end
  local ok, err = pcall(vim.cmd.wqall)
  if ok then return end
  if not tostring(err):find('E948:', 1, true) then
    report(err)
    return
  end
  local approved_jobs = running_terminals()
  -- The terminal may have exited in the interval between wqall and the prompt.
  if next(approved_jobs) == nil then
    local quit, quit_err = pcall(vim.cmd.wqall)
    if not quit then report(quit_err) end
    return
  end
  pending = true
  local selected, select_err = pcall(vim.ui.select, { 'Keep editing', 'End terminal jobs and quit' }, {
    prompt = 'Terminal jobs are still running',
  }, function(choice)
    pending = false
    if choice ~= 'End terminal jobs and quit' then return end
    -- Don't force-write any files. An unnamed buffer, a failed write, a
    -- declined overwrite or pending Oil changes must prevent forced quit.
    local saved, write_error = pcall(vim.cmd.wall)
    if not saved then
      report(write_error)
      return
    end
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      if vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].modified then
        vim.notify('A buffer has unsaved changes; quit cancelled', vim.log.levels.WARN)
        return
      end
    end
    -- A job started while confirmation was pending was not approved.
    local current = running_terminals()
    for job in pairs(current) do
      if not approved_jobs[job] then
        vim.notify('A new terminal job started; quit cancelled', vim.log.levels.WARN)
        return
      end
    end
    if next(current) == nil then
      local quit, quit_err = pcall(vim.cmd.wqall)
      if not quit then report(quit_err) end
    else
      -- Explicit user authorization covers these jobs only. No modified
      -- buffer remains, so this cannot discard unsaved buffer contents.
      vim.cmd('qa!')
    end
  end)
  if not selected then
    pending = false
    report(select_err)
  end
end

return M
