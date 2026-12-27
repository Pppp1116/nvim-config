-- Completion metadata only. Keep the rules in sync with semantic.py.
local M = {}
M.names = {
    'requires_import', 'same_module', 'same_crate', 'is_standard_library',
    'shared_path_segments',
}

local function word_set(words)
    local result = {}
    for word in words:gmatch('%S+') do result[word] = true end
    return result
end

local python_stdlib = word_set([[
__future__ _abc _aix_support _android_support _apple_support _ast _ast_unparse _asyncio
_bisect _blake2 _bz2 _codecs _codecs_cn _codecs_hk _codecs_iso2022 _codecs_jp _codecs_kr
_codecs_tw _collections _collections_abc _colorize _compat_pickle _contextvars _csv
_ctypes _curses _curses_panel _datetime _dbm _decimal _elementtree _frozen_importlib
_frozen_importlib_external _functools _gdbm _hashlib _heapq _hmac _imp _interpchannels
_interpqueues _interpreters _io _ios_support _json _locale _lsprof _lzma _markupbase
_math_integer _md5 _multibytecodec _multiprocessing _opcode _opcode_metadata _operator
_osx_support _overlapped _pickle _posixshmem _posixsubprocess _py_abc _py_warnings
_pydatetime _pydecimal _pyio _pylong _pyrepl _queue _random _remote_debugging _scproxy
_sha1 _sha2 _sha3 _signal _sitebuiltins _socket _sqlite3 _sre _ssl _stat _statistics
_string _strptime _struct _suggestions _symtable _sysconfig _thread _threading_local
_tkinter _tokenize _tracemalloc _types _typing _uuid _warnings _weakref _weakrefset
_winapi _wmi _zoneinfo _zstd abc annotationlib antigravity argparse array ast asyncio
atexit base64 bdb binascii bisect builtins bz2 cProfile calendar cmath cmd code codecs
codeop collections colorsys compileall compression concurrent configparser contextlib
contextvars copy copyreg csv ctypes curses dataclasses datetime dbm decimal difflib dis
doctest email encodings ensurepip enum errno faulthandler fcntl filecmp fileinput fnmatch
fractions ftplib functools gc genericpath getopt getpass gettext glob graphlib grp gzip
hashlib heapq hmac html http idlelib imaplib importlib inspect io ipaddress itertools json
keyword linecache locale logging lzma mailbox marshal math mimetypes mmap modulefinder
msvcrt multiprocessing netrc nt ntpath nturl2path numbers opcode operator optparse os
pathlib pdb pickle pickletools pkgutil platform plistlib poplib posix posixpath pprint
profile profiling pstats pty pwd py_compile pyclbr pydoc pydoc_data pyexpat queue quopri
random re readline reprlib resource rlcompleter runpy sched secrets select selectors
shelve shlex shutil signal site smtplib socket socketserver sqlite3 ssl stat statistics
string stringprep struct subprocess symtable sys sysconfig syslog tabnanny tarfile
tempfile termios textwrap this threading time timeit tkinter token tokenize tomllib trace
traceback tracemalloc tty turtle turtledemo types typing unicodedata unittest urllib uuid
venv warnings wave weakref webbrowser winreg winsound wsgiref xml xmlrpc zipapp zipfile
zipimport zlib zoneinfo
]])
local rust_stdlib = word_set('std core alloc')
local c_stdlib = word_set([[
assert.h complex.h ctype.h errno.h fenv.h float.h inttypes.h iso646.h limits.h
locale.h math.h setjmp.h signal.h stdalign.h stdarg.h stdatomic.h stdbool.h
stddef.h stdint.h stdio.h stdlib.h stdnoreturn.h string.h tgmath.h threads.h
time.h uchar.h wchar.h wctype.h stdbit.h stdckdint.h
]])
local cpp_stdlib = word_set([[
algorithm any array atomic bit bitset charconv
chrono compare complex concepts condition_variable coroutine deque exception
filesystem format forward_list functional future initializer_list iomanip ios
iosfwd iostream istream iterator limits list map memory mutex new numbers numeric
optional ostream queue random ranges ratio regex scoped_allocator set span sstream
stack stdexcept stop_token streambuf string string_view system_error thread tuple
type_traits typeindex typeinfo unordered_map unordered_set utility valarray variant
vector version barrier cassert cctype cerrno cfenv cfloat cinttypes climits
clocale cmath codecvt complex csetjmp csignal cstdarg cstddef cstdint cstdio
cstdlib cstring ctgmath ctime cuchar cwchar cwctype execution expected
latch memory_resource print semaphore source_location stacktrace stdfloat
syncstream flat_map flat_set spanstream
]])
local js_languages = word_set('javascript javascriptreact typescript typescriptreact')

function M.unknown()
    local result = {}
    for _, name in ipairs(M.names) do result[name] = -1 end
    return result
end

local function is_file(path)
    local stat = vim.uv.fs_stat(path)
    return stat and stat.type == 'file'
end

function M.python_module(file)
    if not file or not is_file(file) then return {} end
    local stem = vim.fs.basename(file):match('^(.*)%.pyi?$')
    if not stem then return {} end
    local parts = stem == '__init__' and {} or {stem}
    local directory = vim.fs.dirname(file)
    local parent = directory
    while is_file(vim.fs.joinpath(directory, '__init__.py'))
        or is_file(vim.fs.joinpath(directory, '__init__.pyi')) do
        table.insert(parts, 1, vim.fs.basename(directory))
        directory = vim.fs.dirname(directory)
    end
    return parent == directory and {} or parts
end

local function module_relationships(result, origin, current)
    if #origin == 0 or #current == 0 then return end
    local shared = 0
    for i = 1, math.min(#origin, #current) do
        if origin[i] ~= current[i] then break end
        shared = shared + 1
    end
    result.same_module = shared == #origin and shared == #current and 1 or 0
    result.same_crate = shared > 0 and 1 or 0
    result.shared_path_segments = shared
end

local function import_edit(language, text)
    for line in text:gmatch('[^\r\n]+') do
        line = vim.trim(line)
        if language == 'python' and (line:match('^from%s+[%.%w_]+%s+import%f[^%w_]')
            or line:match('^import%s+[%.%w_]')) then return true end
        if language == 'rust' and line:match('^use%s+') then return true end
        if (language == 'c' or language == 'cpp') and line:match('^#%s*include%s*[<"]') then return true end
        if language == 'go' and (line:match('^import%s*[("]') or line:match('^import%s+[%w_]+%s+"')) then return true end
        if js_languages[language] and line:match("^import%s+[%w_*{'\"]") then return true end
        if language == 'lua' and (line:match("^require%s*%(?%s*['\"]")
            or line:match("^local%s+[%w_]+%s*=%s*require%s*%(?%s*['\"]")) then return true end
    end
    return false
end

local function python_origin(auto)
    for line in auto:gmatch('[^\r\n]+') do
        local origin = line:match('^%s*from%s+([%.a-zA-Z_][%.a-zA-Z_0-9]*)%s+import%f[^%w_]')
        if origin then return origin end
    end
    for line in auto:gmatch('[^\r\n]+') do
        local origin = line:match('^%s*import%s+([a-zA-Z_][%.a-zA-Z_0-9]*)')
        if origin then return origin end
    end
end

function M.extract(item, language, file, current)
    local result = M.unknown()
    if item.source_id ~= 'lsp' then return result end
    local data = type(item.data) == 'table' and item.data or {}
    local texts = {}
    if type(item.additionalTextEdits) == 'table' then
        for _, edit in ipairs(item.additionalTextEdits) do
            if type(edit) == 'table' then
                local text = type(edit.newText) == 'string' and edit.newText or ''
                texts[#texts + 1] = text
                if import_edit(language, text) then result.requires_import = 1 end
            end
        end
    end

    if language == 'python' then
        local auto = data.autoImportText
        if item.detail == 'Auto-import' or (type(auto) == 'string' and auto ~= '') then
            result.requires_import = 1
        elseif type(data.symbolLabel) == 'string' and #texts == 0 then
            result.requires_import = 0
        end
        local origin = type(auto) == 'string' and python_origin(auto)
        if not origin and item.detail == 'Auto-import' then
            local details = type(item.labelDetails) == 'table' and item.labelDetails or {}
            local description = details.description
            if type(description) == 'string' then
                local valid = true
                for _, part in ipairs(vim.split(description, '.', {plain = true})) do
                    if not part:match('^[a-zA-Z_][a-zA-Z_0-9]*$') then valid = false end
                end
                if valid then origin = description end
            end
        end
        if origin then
            current = current or M.python_module(file)
            if origin:sub(1, 1) == '.' then
                local dots = #(origin:match('^%.+'))
                local package_length = #current
                if not (file or ''):match('/__init__%.pyi?$') then
                    package_length = package_length - 1
                end
                if dots <= package_length then
                    local parts = {}
                    for i = 1, package_length - dots + 1 do parts[#parts + 1] = current[i] end
                    for part in origin:sub(dots + 1):gmatch('[^.]+') do parts[#parts + 1] = part end
                    module_relationships(result, parts, current)
                elseif dots == 1 then
                    result.same_crate = 1
                end
            else
                local parts = vim.split(origin, '.', {plain = true})
                module_relationships(result, parts, current)
                if not python_stdlib[parts[1]] then
                    result.is_standard_library = 0
                elseif #current == 0 or parts[1] ~= current[1] then
                    result.is_standard_library = 1
                end
            end
        end
    elseif language == 'rust' then
        local imports = data.imports
        local paths = {}
        if type(imports) == 'table' and vim.islist(imports) then
            if #imports > 0 then
                result.requires_import = 1
                for _, entry in ipairs(imports) do
                    if type(entry) == 'table' then paths[#paths + 1] = entry.full_import_path end
                end
            elseif result.requires_import ~= 1 then result.requires_import = 0 end
        else
            local details = type(item.labelDetails) == 'table' and item.labelDetails or {}
            local path = type(details.detail) == 'string' and details.detail:match('^%(use ([^()]+)%)$')
            if path then
                result.requires_import = 1
                paths = {path}
            end
        end
        local matching = {}
        for _, path in ipairs(paths) do
            if type(path) == 'string' then
                local segments = vim.split(path, '::', {plain = true})
                local valid = #segments >= 2
                for _, segment in ipairs(segments) do
                    if not segment:match('^[a-zA-Z_][a-zA-Z_0-9]*$') then valid = false end
                end
                if valid and segments[#segments] == item.label then matching[path] = segments end
            end
        end
        local path, segments = next(matching)
        if path and next(matching, path) == nil then
            local root = segments[1]
            if root == 'crate' or root == 'self' or root == 'super' then
                result.same_crate = 1
                if root == 'self' then result.same_module = #segments == 2 and 1 or 0
                elseif root == 'super' then result.same_module = 0
                elseif #segments == 2 then result.shared_path_segments = 1 end
            else
                result.same_module, result.same_crate, result.shared_path_segments = 0, 0, 0
                result.is_standard_library = rust_stdlib[root] and 1 or 0
            end
        end
    elseif language == 'c' or language == 'cpp' then
        for _, text in ipairs(texts) do
            for line in text:gmatch('[^\r\n]+') do
                local header = line:match('^%s*#%s*include%s*<([^>]+)>')
                if c_stdlib[header] or (language == "cpp" and cpp_stdlib[header]) then
                    result.is_standard_library = 1
                end
            end
        end
    end
    return result
end

return M
