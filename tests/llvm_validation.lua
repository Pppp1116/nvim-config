-- Test the actual :LLVMCheck workflow with a deterministic llvm-as fixture.
local api = vim.api
local root = vim.fn.tempname()
local saved_path = vim.env.PATH
local function wait_for(check, reason) assert(vim.wait(2000, check, 20), reason) end
local function run()
  vim.fn.mkdir(root, 'p')
  local tool = root .. '/llvm-as'
  vim.fn.writefile({ '#!/bin/sh', 'input=$(cat)', 'case "$input" in',
    '  *SLOW*) sleep 0.35; echo "llvm-as: <stdin>:1:2: error: stale" >&2; exit 1 ;;',
    '  *INVALID*) echo "llvm-as: <stdin>:2:3: error: fixture" >&2; exit 1 ;;',
    '  *) exit 0 ;;', 'esac' }, tool)
  vim.uv.fs_chmod(tool, 493) -- 0755
  vim.env.PATH = root .. ':' .. saved_path
  local file = root .. '/test.ll'
  vim.fn.writefile({ '; original', 'INVALID' }, file)
  vim.cmd.edit(file)
  local buf = api.nvim_get_current_buf()
  assert(vim.bo.filetype == 'llvm' and vim.fn.exists(':LLVMCheck') == 2)
  local function diagnostics() return vim.diagnostic.get(buf, { namespace = api.nvim_get_namespaces().UserLLVMAs }) end
  vim.cmd.LLVMCheck()
  wait_for(function() return #diagnostics() == 1 end, 'validator did not report error')
  local item = diagnostics()[1]
  assert(item.lnum == 1 and item.col == 2 and item.source == 'llvm-as' and item.message == 'fixture')
  api.nvim_buf_set_lines(buf, 0, -1, false, { '; valid' })
  vim.cmd.write() -- BufWritePost must check and clear the previous diagnostic.
  wait_for(function() return #diagnostics() == 0 end, 'successful save did not clear diagnostics')
  api.nvim_buf_set_lines(buf, 0, -1, false, { 'SLOW' })
  vim.cmd.LLVMCheck()
  api.nvim_buf_set_lines(buf, 0, -1, false, { '; changed while checking' })
  vim.cmd.LLVMCheck()
  vim.wait(650, function() return false end)
  assert(#diagnostics() == 0, 'old validator result overwrote current diagnostics')
  api.nvim_buf_set_lines(buf, 0, -1, false, { '; original', 'INVALID' })
  vim.cmd.LLVMCheck()
  wait_for(function() return #diagnostics() == 1 end, 'validator did not report second error')
  vim.bo.filetype = 'text'
  assert(#diagnostics() == 0 and vim.fn.exists(':LLVMCheck') == 0, 'LLVM diagnostics leaked into another filetype')
end
local ok, err = xpcall(run, debug.traceback)
vim.env.PATH = saved_path
vim.fn.delete(root, 'rf')
if not ok then api.nvim_err_writeln(err); vim.cmd.cquit() end
print('LLVM validation reports, clears and discards stale diagnostics')
vim.cmd('qa!')
