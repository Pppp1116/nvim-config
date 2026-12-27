-- Exercise ordered LSP workspace edits with a filesystem and buffer oracle.
local api = vim.api
local root = vim.fn.tempname()
local function file(path, line)
  vim.fn.mkdir(vim.fs.dirname(path), 'p')
  vim.fn.writefile({ line }, path)
end
local function text(path, value, version)
  return { textDocument = { uri = vim.uri.from_fname(path), version = version or vim.NIL }, edits = {
    { range = { start = { line = 0, character = 0 }, ['end'] = { line = 0, character = 3 } }, newText = value },
  } }
end
local function resource(kind, path, options, target)
  if kind == 'rename' then
    return { kind = kind, oldUri = vim.uri.from_fname(path), newUri = vim.uri.from_fname(target), options = options }
  end
  return { kind = kind, uri = vim.uri.from_fname(path), options = options }
end
local function apply(...)
  return pcall(vim.lsp.util.apply_workspace_edit, { documentChanges = { ... } }, 'utf-16')
end
local function contents(path)
  return vim.fn.readfile(path)[1]
end
local function buffer(path)
  local buf = vim.uri.to_buf(vim.uri.from_fname(path))
  vim.fn.bufload(buf)
  return buf
end
local function line(buf)
  return api.nvim_buf_get_lines(buf, 0, 1, false)[1]
end
local function clear_buffers()
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if api.nvim_buf_get_name(buf):find(root, 1, true) == 1 then api.nvim_buf_delete(buf, { force = true }) end
  end
end
local function run()
  math.randomseed(90210)
  for trial = 1, 60 do
    local dir = root .. '/case' .. trial .. ({ ' space', '$HOME', '%percent', '[bracket]', 'é😀' })[trial % 5 + 1]
    local a, b = dir .. '/a.txt', dir .. '/b.txt'
    file(a, 'old')
    file(b, 'old')
    local abuf, bbuf = buffer(a), buffer(b)
    local kind = math.random(1, 9)
    if kind == 1 then
      -- An invalid create must reject the entire edit, including valid earlier edits.
      local ok = apply(text(a, 'new'), resource('create', b))
      assert(not ok and contents(b) == 'old' and line(abuf) == 'old', 'create truncated an existing file')
    elseif kind == 2 then
      local ok = apply(resource('create', b, { ignoreIfExists = true }), text(a, 'new'))
      assert(ok and contents(b) == 'old' and line(abuf) == 'new', 'ignored create changed a file')
    elseif kind == 3 then
      vim.lsp.util.buf_versions[abuf], vim.lsp.util.buf_versions[bbuf] = 7, 9
      local ok = apply(text(a, 'new', 7), text(b, 'new', 8))
      assert(not ok and line(abuf) == 'old' and line(bbuf) == 'old', 'stale version partially edited a workspace')
    elseif kind == 4 then
      local old_dir, new_dir = dir .. '/old', dir .. '/new'
      local old, new = old_dir .. '/child.txt', new_dir .. '/child.txt'
      file(old, 'old')
      local old_buf = buffer(old)
      local ok, err = apply(resource('rename', old_dir, nil, new_dir), text(new, 'new'))
      assert(ok, err)
      assert(vim.fn.filereadable(old) == 0 and contents(new) == 'old'
        and api.nvim_buf_get_name(old_buf) == new and line(old_buf) == 'new', 'directory rename lost its ordered text edit')
    elseif kind == 5 then
      local new, moved = dir .. '/new.txt', dir .. '/moved.txt'
      local ok, err = apply(resource('create', new), resource('rename', new, nil, moved), text(moved, 'new'))
      assert(ok, err)
      assert(vim.fn.filereadable(new) == 0 and vim.fn.filereadable(moved) == 1 and line(buffer(moved)) == 'new', 'chained create and rename failed')
    elseif kind == 6 then
      local malformed = text(b, 'new')
      malformed.edits[1].range.start.line = -1
      local ok = apply(text(a, 'new'), malformed)
      assert(not ok and line(abuf) == 'old' and line(bbuf) == 'old', 'malformed edit partially changed a workspace')
    elseif kind == 8 then
      local new = dir .. '/absent.txt'
      local ok, err = apply(resource('create', new, { ignoreIfExists = true }), text(new, 'new'))
      assert(ok, err)
      assert(vim.fn.filereadable(new) == 1 and line(buffer(new)) == 'new', 'ignore-if-exists skipped an absent file')
    elseif kind == 9 then
      local ok = apply(text(a, 'new'), resource('rename', dir, nil, dir .. '/child'))
      assert(not ok and line(abuf) == 'old' and contents(b) == 'old', 'invalid directory rename partially applied')
    else
      local ok, err = apply(resource('create', b, { overwrite = true }), text(b, 'new'))
      assert(ok, err)
      assert(contents(b) == nil and line(bbuf) == 'new', 'overwrite did not reset the existing buffer')
    end
    clear_buffers()
    vim.fn.delete(dir, 'rf')
  end
end
local ok, err = xpcall(run, debug.traceback)
clear_buffers()
vim.fn.delete(root, 'rf')
if not ok then api.nvim_err_writeln(err); vim.cmd.cquit() end
print('60 randomized workspace transactions passed')
vim.cmd('qa!')
