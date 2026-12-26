local api = vim.api
local root = vim.fn.tempname()
local ids = {}
local server = [[
import json,sys
name=sys.argv[1]
i,o=sys.stdin.buffer,sys.stdout.buffer
while True:
    length=None
    while True:
        h=i.readline()
        if not h: sys.exit(0)
        if h in (b'\r\n',b'\n'): break
        if h.lower().startswith(b'content-length:'): length=int(h.split(b':',1)[1])
    m=json.loads(i.read(length))
    method=m.get('method')
    if method=='exit': break
    if 'id' not in m: continue
    result=None
    if method=='initialize': result={'capabilities':{'textDocumentSync':1,'documentSymbolProvider':True}}
    elif method=='textDocument/documentSymbol':
        r={'start':{'line':0,'character':0},'end':{'line':0,'character':12}}
        result=[{'name':name,'kind':12,'range':r,'selectionRange':r}]
    data=json.dumps({'jsonrpc':'2.0','id':m['id'],'result':result}).encode()
    o.write(('Content-Length: %d\r\n\r\n'%len(data)).encode()+data);o.flush()
]]
local function wait_symbol(name)
  assert(vim.wait(3000, function()
    api.nvim_exec_autocmds('CursorMoved', { buffer = api.nvim_get_current_buf() })
    local data = require('nvim-navic').get_data() or {}
    return data[#data] and data[#data].name == name
  end, 30), 'breadcrumbs did not refresh to ' .. name)
end
local function start(name)
  local id = vim.lsp.start({ name = 'fixture-symbols', cmd = { 'python', '-c', server, name }, root_dir = root },
    { reuse_client = function() return false end })
  assert(id)
  ids[#ids+1] = id
  assert(vim.wait(3000, function() local c=vim.lsp.get_client_by_id(id); return c and c.initialized end))
  wait_symbol(name)
  return id
end
local function stop(id)
  local c=vim.lsp.get_client_by_id(id); if c then c:stop(true) end
  assert(vim.wait(3000,function() return not vim.lsp.get_client_by_id(id) end))
  vim.wait(100)
end
local ok, err = xpcall(function()
  vim.fn.mkdir(root,'p')
  vim.cmd.edit(root..'/source.txt')
  api.nvim_buf_set_lines(0,0,-1,false,{'hello world!'})
  api.nvim_win_set_cursor(0,{1,4})
  local old=start('before_restart')
  stop(old)
  assert(not require('ui').winbar():find('before_restart', 1, true), 'stopped client showed stale breadcrumbs')
  local new=start('after_restart')
  assert(require('ui').winbar():find('after_restart', 1, true))
  stop(new)
end, debug.traceback)
for _,id in ipairs(ids) do local c=vim.lsp.get_client_by_id(id);if c then c:stop(true) end end
vim.fn.delete(root,'rf')
if not ok then api.nvim_err_writeln(err);vim.cmd.cquit() end
print('Breadcrumbs reconnect to restarted LSP')
vim.cmd('qa!')
