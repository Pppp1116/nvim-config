-- Space is the leader key. See README.md for the everyday shortcuts.
vim.g.mapleader = ' '
vim.g.maplocalleader = ' '
vim.opt.termguicolors = true
vim.opt.number = true
vim.opt.relativenumber = true
vim.opt.signcolumn = 'auto:1-9'
vim.opt.cursorline = true
vim.opt.mouse = 'a'
vim.opt.clipboard = 'unnamedplus'
vim.opt.swapfile = false
vim.opt.undofile = true
local undo_dir = vim.fn.stdpath('state') .. '/undo'
vim.fn.mkdir(undo_dir, 'p', 448) -- 0700
vim.opt.undodir = undo_dir .. '//'
vim.opt.ignorecase = true
vim.opt.smartcase = true
vim.opt.splitright = true
vim.opt.splitbelow = true
vim.opt.scrolloff = 6
vim.opt.wrap = false
vim.opt.expandtab = true
vim.opt.shiftwidth = 4
vim.opt.tabstop = 4
vim.opt.updatetime = 250
vim.opt.timeoutlen = 400
vim.opt.completeopt = { 'menu', 'menuone', 'noselect' }
vim.opt.laststatus = 3
vim.opt.showmode = false
vim.opt.winborder = 'rounded'
vim.opt.pumheight = 8
vim.api.nvim_create_autocmd('VimEnter', {
  once = true,
  desc = 'Keep jump history local to this Neovim session',
  callback = function()
    for _, win in ipairs(vim.api.nvim_list_wins()) do
      vim.api.nvim_win_call(win, function() vim.cmd.clearjumps() end)
    end
  end,
})
-- Neovim's built-in detection currently assigns .ll to Lifelines.
vim.filetype.add({ extension = { ll = 'llvm' } })
local fish = vim.fn.exepath('fish')
if fish ~= '' then vim.opt.shell = fish end

-- Use the user's Rust toolchain without changing the login shell.
vim.env.PATH = vim.fn.expand('~/.cargo/bin') .. ':' .. vim.fn.expand('~/.local/bin') .. ':' .. vim.env.PATH
local lazy = vim.fn.stdpath('data') .. '/lazy/lazy.nvim'
if not vim.uv.fs_stat(lazy) then
  local result = vim.fn.system({ 'git', 'clone', '--filter=blob:none', '--branch=stable',
    'https://github.com/folke/lazy.nvim.git', lazy })
  if vim.v.shell_error ~= 0 then error('Could not install lazy.nvim: ' .. result) end
end
vim.opt.rtp:prepend(lazy)

require('lazy').setup({
  { 'catppuccin/nvim', name = 'catppuccin', priority = 1000,
    config = function()
      require('catppuccin').setup({ flavour = 'mocha' })
      vim.cmd.colorscheme('catppuccin')
    end },
  { 'nvim-lualine/lualine.nvim', opts = {
    options = { theme = 'catppuccin-mocha', icons_enabled = false, globalstatus = true,
      component_separators = '', section_separators = '' },
    sections = {
      lualine_a = { { 'mode', fmt = require('snippet_display').format_mode,
        color = require('snippet_display').mode_color } },
      lualine_b = { { 'branch', cond = function() return vim.o.columns >= 80 end } },
      lualine_c = { { 'filename', path = 0 } },
      lualine_x = {
        { 'diff', cond = function() return vim.o.columns >= 100 end,
          symbols = { added = '+', modified = '~', removed = '-' },
          source = function()
            local changes = vim.b.gitsigns_status_dict
            if not changes then return nil end
            return { added = changes.added, modified = changes.changed, removed = changes.removed }
          end },
        { 'diagnostics', cond = function() return vim.diagnostic.is_enabled() end,
          sources = { 'nvim_diagnostic' }, sections = { 'error', 'warn' },
          symbols = { error = 'E:', warn = 'W:' } },
      },
      lualine_y = { { 'filetype', cond = function() return vim.o.columns >= 80 end } },
      lualine_z = { 'location', 'progress' },
    },
    extensions = { 'oil', 'quickfix' },
  } },
  { 'lewis6991/gitsigns.nvim', opts = {
    current_line_blame = false,
    current_line_blame_opts = { delay = 1000, virt_text_pos = 'eol' },
    current_line_blame_formatter = '  <author> · <author_time:%R> · <summary>',
  } },
  { 'SmiteshP/nvim-navic', opts = { icons = { enabled = false } } },
  { 'tpope/vim-fugitive', cmd = { 'Git', 'G', 'Gdiffsplit', 'Gvdiffsplit', 'Gread', 'Gwrite' } },
  { 'mg979/vim-visual-multi', branch = 'master',
    keys = { { '<C-n>', mode = { 'n', 'x' } }, { '<C-Down>' }, { '<C-Up>' } },
    init = function() vim.g.VM_leader = '\\' end },
  { 'mfussenegger/nvim-dap', lazy = true,
    config = function() require('workflows').setup_debugger() end },
  { 'folke/which-key.nvim', opts = { spec = {
    { '<leader>f', group = 'Find' },
    { '<leader>r', group = 'Refactor' },
    { '<leader>c', group = 'Code' },
    { '<leader>g', group = 'Git' },
    { '<leader>x', group = 'Diagnostics' },
    { '<leader>b', group = 'Build and run' },
    { '<leader>t', group = 'Tests' },
    { '<leader>d', group = 'Debugger' },
    { '<leader>u', group = 'Settings' },
  } } },
  { 'nvim-mini/mini.pairs', version = false, opts = {} },
  { 'nvim-mini/mini.surround', version = false, opts = {},
    config = function(_, opts)
      require('mini.surround').setup(opts)
      require('surround_input').guard_special_keys()
    end },
  { 'folke/flash.nvim',
    opts = { modes = { char = { enabled = false }, search = { enabled = false } } },
    keys = {
      { '<leader>j', function() require('flash').jump() end,
        mode = { 'n', 'x', 'o' }, desc = 'Flash jump' },
      { '<leader>J', function() require('flash').treesitter() end,
        mode = { 'n', 'x', 'o' }, desc = 'Flash syntax selection' },
    } },
  { 'nvim-treesitter/nvim-treesitter', branch = 'main', lazy = false, build = ':TSUpdate',
    config = function()
      vim.api.nvim_create_autocmd('FileType', {
        pattern = { 'c', 'cpp', 'asm', 'nasm', 'llvm', 'rust' },
        callback = function(event)
          -- A missing parser leaves the built-in syntax highlighting intact.
          pcall(vim.treesitter.start, event.buf)
        end,
        desc = 'Highlight Rust, C, C++, assembly and LLVM IR with Tree-sitter when installed',
      })
    end },
  { 'nvim-treesitter/nvim-treesitter-textobjects', branch = 'main', lazy = false,
    dependencies = { 'nvim-treesitter/nvim-treesitter' },
    config = function() require('structural_navigation').setup_motions() end },
  { 'nvim-mini/mini.ai', version = false,
    dependencies = { 'nvim-treesitter/nvim-treesitter-textobjects' },
    config = function() require('structural_navigation').setup_textobjects() end },
  { 'nvim-telescope/telescope.nvim', dependencies = { 'nvim-lua/plenary.nvim' }, opts = {} },
  { 'stevearc/oil.nvim',
    dependencies = { { 'nvim-mini/mini.icons', opts = {} } },
    opts = {
    default_file_explorer = true,
    -- File-extension and named-directory icons; Kitty bundles the symbol font.
    columns = { 'icon' },
    view_options = { show_hidden = true },
  } },
  { 'saghen/blink.cmp', version = '1.*', opts = {
    keymap = { preset = 'default', ['<CR>'] = { 'accept', 'fallback' } },
    appearance = { nerd_font_variant = 'mono' },
    fuzzy = {
      implementation = 'rust',
      frecency = { enabled = true },
      use_proximity = true,
      sorts = { 'exact', 'score', 'sort_text', 'label' },
    },
    sources = {
      default = { 'lsp', 'path', 'snippets', 'buffer' },
      -- Keep LSP suggestions first; fall back to words already in the buffer
      -- when rust-analyzer has no result for an incomplete expression.
      per_filetype = { rust = { 'lsp', 'path', 'buffer' } },
      providers = {
        lsp = { override = { execute = require('rust_parentheses').complete } },
      },
    },
    completion = {
      -- Auto-import edits arrive during completionItem/resolve. Allow busy
      -- workspaces more than Blink's default 100 ms to return those edits.
      accept = { resolve_timeout_ms = 1000 },
      list = { max_items = 80, selection = { preselect = false, auto_insert = false } },
      menu = { min_width = 16, max_height = 8, border = 'rounded',
        draw = { columns = { { 'label' }, { 'kind', gap = 1 }, { 'source_name' } },
          components = { label = { width = { max = 36 } }, kind = { width = { max = 10 } },
            source_name = { width = { max = 7 } } } } },
      documentation = { auto_show = true, auto_show_delay_ms = 300,
        window = { max_width = 60, max_height = 12, border = 'rounded' } },
      ghost_text = { enabled = false },
    },
    signature = { enabled = true, window = { border = 'rounded', max_width = 60, max_height = 8 } },
    cmdline = { enabled = false },
  } },
  { 'Julian/lean.nvim',
    commit = 'c5ee3a933a349dbda2c33f687481745c48b0d093',
    event = { 'BufReadPre *.lean', 'BufNewFile *.lean' },
    dependencies = { 'saghen/blink.cmp' },
    init = function()
      -- Keep Space-based mappings and use the text Infoview without extra renderers.
      vim.g.lean_config = { mappings = false, graphics = { enabled = false } }
    end,
    config = function()
      vim.lsp.config('leanls', { capabilities = require('blink.cmp').get_lsp_capabilities() })
    end },
  { 'mrcjkb/rustaceanvim', version = '8.*', lazy = false, dependencies = { 'saghen/blink.cmp' },
    init = function()
      vim.g.rustaceanvim = {
        tools = { code_actions = { ui_select_fallback = true } },
        server = {
          cmd = function()
            -- Resolve from the Rust file's directory, even if Neovim was opened elsewhere.
            local name = vim.api.nvim_buf_get_name(0)
            local cwd = name ~= '' and vim.fs.dirname(name) or nil
            if not cwd or vim.fn.isdirectory(cwd) == 0 then cwd = vim.fn.getcwd() end
            if vim.fn.executable('rustup') == 1 then
              local result = vim.system({ 'rustup', 'which', 'rust-analyzer' },
                { cwd = cwd, text = true }):wait()
              local rust_analyzer = result.stdout and vim.trim(result.stdout) or ''
              if result.code == 0 and vim.fn.executable(rust_analyzer) == 1 then
                return { rust_analyzer }
              end
              vim.notify('Install rust-analyzer for the project toolchain with rustup component add rust-analyzer',
                vim.log.levels.ERROR)
            end
            return { 'rust-analyzer' }
          end,
          capabilities = require('blink.cmp').get_lsp_capabilities(),
          default_settings = { ['rust-analyzer'] = {
            cargo = { buildScripts = { enable = true } },
            procMacro = { enable = true },
            diagnostics = { enable = true, experimental = { enable = false } },
            completion = {
              autoimport = { enable = true },
              hideDeprecated = true,
              fullFunctionSignatures = { enable = true },
              -- This rust-analyzer build panics in term search on completion.
              termSearch = { enable = false },
            },
            checkOnSave = true,
            check = { command = 'check' },
          } },
          settings = function(root, defaults)
            local path = root and (root .. '/rust-analyzer.json')
            if not path or vim.fn.filereadable(path) == 0 then return defaults end
            local ok, overrides = pcall(function()
              return vim.json.decode(table.concat(vim.fn.readfile(path), '\n'))
            end)
            if not ok or type(overrides) ~= 'table' or type(overrides['rust-analyzer']) ~= 'table' then
              vim.notify('Invalid rust-analyzer.json: expected a rust-analyzer settings object', vim.log.levels.WARN)
              return defaults
            end
            return vim.tbl_deep_extend('force', {}, defaults, overrides)
          end,
        },
        dap = { autoload_configurations = false },
      }
    end,
  },
  { 'neovim/nvim-lspconfig', dependencies = { 'saghen/blink.cmp' },
    config = function()
      vim.lsp.config('clangd', {
        cmd = { 'clangd', '--background-index', '--clang-tidy', '--completion-style=detailed' },
        capabilities = require('blink.cmp').get_lsp_capabilities(),
      })
      vim.lsp.enable('clangd')
      vim.lsp.config('basedpyright', {
        capabilities = require('blink.cmp').get_lsp_capabilities(),
        settings = {
          basedpyright = { analysis = { typeCheckingMode = 'standard' } },
        },
      })
      vim.lsp.enable('basedpyright')
      vim.lsp.config('asm_lsp', {
        filetypes = { 'asm', 'nasm', 'vmasm' },
        capabilities = require('blink.cmp').get_lsp_capabilities(),
      })
      vim.lsp.enable('asm_lsp')
      vim.lsp.config('lua_ls', {
        capabilities = require('blink.cmp').get_lsp_capabilities(),
        settings = { Lua = { diagnostics = { globals = { 'vim' } },
          workspace = { checkThirdParty = false,
            library = vim.api.nvim_get_runtime_file('', true) } } },
      })
      vim.lsp.enable('lua_ls')
    end },
}, { install = { missing = false }, checker = { enabled = false }, change_detection = { notify = false } })

local map = vim.keymap.set
require('snippet_display').setup()
local navigation = require('navigation_history')
navigation.setup()
map('i', 'jk', '<Esc>', { desc = 'Leave insert mode' })
map('t', '<Esc>', '<C-\\><C-n>', { desc = 'Enter terminal normal mode' })
local function save_all(bufnr, from_insert_leave)
  bufnr = type(bufnr) == 'number' and bufnr or vim.api.nvim_get_current_buf()
  local ft = vim.bo[bufnr].filetype
  -- Keep Rust formatting explicit and avoid rewriting C/C++ on every InsertLeave.
  local skip_format = ft == 'rust' or (from_insert_leave and (ft == 'c' or ft == 'cpp'))
  if not skip_format
    and #vim.lsp.get_clients({ bufnr = bufnr, method = 'textDocument/formatting' }) > 0
  then
    -- Finish formatting before writing so the formatted text reaches disk.
    local ok, err = pcall(vim.lsp.buf.format, { bufnr = bufnr, async = false, timeout_ms = 2000 })
    if not ok then
      vim.notify('Formatting failed; saving current text: ' .. tostring(err), vim.log.levels.WARN)
    end
  end
  require('workflows').save_all()
end
map({ 'n', 'i' }, '<C-s>', save_all, { desc = 'Save all buffers (format non-Rust files)' })
map('x', '<C-s>', function()
  vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes('<Esc>', true, false, true), 'nx', false)
  save_all()
end, { desc = 'Save all buffers (format non-Rust files)' })
vim.api.nvim_create_autocmd('InsertLeave', {
  group = vim.api.nvim_create_augroup('UserFormatAndSaveOnInsertLeave', { clear = true }),
  callback = function(event)
    local buf = event.buf
    -- Snippet placeholders can enter Select mode and trigger InsertLeave.
    -- Wait for the mode transition before deciding whether to format.
    vim.schedule(function()
      if not vim.api.nvim_buf_is_loaded(buf) or vim.api.nvim_get_current_buf() ~= buf then return end
      local mode = vim.api.nvim_get_mode().mode
      if mode:match('^[sS]') or mode == '\19' then return end
      if mode:match('^n') then save_all(buf, true) end
    end)
  end,
  desc = 'Save on leaving insert mode; format outside Rust and C/C++',
})
map('n', '<leader>w', function() require('workflows').save_all() end, { desc = 'Save all named modified buffers' })
map('n', '<leader><space>', '<cmd>Oil<cr>', { desc = 'Browse files' })
map('n', '<leader>ff', '<cmd>Telescope find_files<cr>', { desc = 'Find files' })
map('n', '<leader>fg', '<cmd>Telescope live_grep<cr>', { desc = 'Search project text' })
map('n', '<leader>fb', '<cmd>Telescope buffers<cr>', { desc = 'Find open buffers' })
map('n', ']b', '<cmd>bnext<cr>', { desc = 'Next listed buffer' })
map('n', '[b', '<cmd>bprevious<cr>', { desc = 'Previous listed buffer' })
map('n', '<leader>fh', '<cmd>Telescope help_tags<cr>', { desc = 'Search help' })
map('n', '<Esc>', '<cmd>nohlsearch<cr>')
map('n', '<C-h>', '<C-w>h', { desc = 'Focus left split' })
map('n', '<C-j>', '<C-w>j', { desc = 'Focus lower split' })
map('n', '<C-k>', '<C-w>k', { desc = 'Focus upper split' })
map('n', '<C-l>', '<C-w>l', { desc = 'Focus right split' })
map('n', '<leader>xd', vim.diagnostic.open_float, { desc = 'Show diagnostic' })
local inline_diagnostic_options = { spacing = 2 }
map('n', '<leader>xt', function()
  vim.diagnostic.enable(not vim.diagnostic.is_enabled())
end, { desc = 'Toggle all diagnostics' })
map('n', '<leader>xq', vim.diagnostic.setloclist, { desc = 'List diagnostics' })
map('n', '<leader>cf', function() vim.lsp.buf.format({ async = false, timeout_ms = 1000 }) end, { desc = 'Format file' })

vim.diagnostic.config({ severity_sort = true, underline = true, update_in_insert = true,
  virtual_text = inline_diagnostic_options, float = { border = 'rounded' } })
require('diagnostic_display').setup()
require('mark_signs').setup()
require('ui').setup()
vim.api.nvim_create_autocmd('LspAttach', {
  group = vim.api.nvim_create_augroup('UserLsp', { clear = true }),
  callback = function(event)
    local client = vim.lsp.get_client_by_id(event.data.client_id)
    if client and client.server_capabilities.documentSymbolProvider
      and client:supports_method('textDocument/documentSymbol', event.buf) then
      local navic = require('nvim-navic')
      if not navic.is_available(event.buf) then navic.attach(client, event.buf) end
    end
    if client and client:supports_method('textDocument/inlayHint', event.buf) then
      vim.lsp.inlay_hint.enable(true, { bufnr = event.buf })
    end
    local function bind(key, action, desc)
      map('n', key, action, { buffer = event.buf, desc = desc })
    end
    bind('gd', navigation.definition, 'Go to definition')
    bind('grr', vim.lsp.buf.references, 'Find references')
    bind('gri', vim.lsp.buf.implementation, 'Go to implementation')
    bind('grt', vim.lsp.buf.type_definition, 'Go to type definition')
    bind('<leader>fs', '<cmd>Telescope lsp_document_symbols<cr>', 'Find document symbols')
    bind('<leader>fw', '<cmd>Telescope lsp_dynamic_workspace_symbols<cr>', 'Find workspace symbols')
    bind('K', vim.lsp.buf.hover, 'Documentation')
    bind('<leader>rn', vim.lsp.buf.rename, 'Rename symbol')
    if not client or client.name ~= 'rust-analyzer' then
      bind('<leader>ra', vim.lsp.buf.code_action, 'Code action')
    end
    bind('<leader>uh', function()
      vim.lsp.inlay_hint.enable(not vim.lsp.inlay_hint.is_enabled({ bufnr = event.buf }), { bufnr = event.buf })
    end, 'Toggle type hints')
    if client and client.name == 'rust-analyzer' then
      bind('<leader>br', '<cmd>RustLsp runnables<cr>', 'Rust run targets')
      bind('<leader>tt', '<cmd>RustLsp testables<cr>', 'Rust tests')
      bind('<leader>rm', '<cmd>RustLsp expandMacro<cr>', 'Expand Rust macro')
      bind('<leader>xe', '<cmd>RustLsp explainError current<cr>', 'Explain Rust error')
      bind('<leader>ra', '<cmd>RustLsp codeAction<cr>', 'Rust code actions')
    elseif client and client.name == 'clangd' then
      bind('<leader>ch', '<cmd>LspClangdSwitchSourceHeader<cr>', 'Switch C/C++ source and header')
    end
  end,
})
-- Blink handles automatic completion, signatures, snippets and popup sizing.
require('workflows').setup()
