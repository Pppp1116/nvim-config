-- Space is the leader key. See README.md for the everyday shortcuts.
require('parameter_hint_cursor').setup()
vim.lsp.log.set_level(vim.lsp.log.levels.ERROR)
vim.g.mapleader = ' '
vim.g.maplocalleader = ' '
vim.opt.termguicolors = true
vim.opt.number = true
vim.opt.relativenumber = true
vim.opt.signcolumn = 'yes:2'
vim.opt.cursorline = true
vim.opt.mouse = 'a'
vim.opt.clipboard = ''

-- Neovide uses the same editor configuration, with a GUI font matching Kitty.
if vim.g.neovide then
  vim.o.guifont = 'Hack,IosevkaTerm_Nerd_Font_Mono:h12'
  -- Shorter transitions keep the GUI smooth without waiting for it to settle.
  vim.g.neovide_scroll_animation_length = 0.08
  vim.g.neovide_position_animation_length = 0.06
  vim.g.neovide_cursor_animation_length = 0.05
  vim.g.neovide_cursor_short_animation_length = 0.015
  vim.g.neovide_hide_mouse_when_typing = true
end

-- Keep swap files and persistent undo in Neovim's state directory.
vim.opt.swapfile = true
-- Ask before editing a file with a swap owned by another live Nvim process.
vim.api.nvim_clear_autocmds({ group = 'nvim.swapfile', event = 'SwapExists' })
require('swap_conflict').setup()
vim.opt.undofile = true
local swap_dir = vim.fn.stdpath('state') .. '/swap'
vim.fn.mkdir(swap_dir, 'p', 448) -- 0700
vim.opt.directory = { swap_dir .. '//' }
local undo_dir = vim.fn.stdpath('state') .. '/undo'
vim.fn.mkdir(undo_dir, 'p', 448) -- 0700
vim.opt.undodir = undo_dir .. '//'

vim.opt.ignorecase = true
vim.opt.smartcase = true
vim.opt.splitright = true
vim.opt.splitbelow = true
vim.opt.splitkeep = 'cursor'
vim.opt.jumpoptions:append('view')
vim.opt.scrolloff = 8
vim.opt.wrap = false
vim.opt.virtualedit = 'block'
vim.opt.expandtab = true
vim.opt.shiftwidth = 4
vim.opt.tabstop = 4
vim.opt.autoindent = true
vim.opt.updatetime = 250
vim.opt.timeoutlen = 300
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
local editing_feedback = vim.api.nvim_create_augroup('UserEditingFeedback', { clear = true })
vim.api.nvim_create_autocmd('TextYankPost', {
  group = editing_feedback,
  desc = 'Briefly highlight yanked text',
  callback = function() (vim.hl.hl_op or vim.hl.on_yank)() end,
})
vim.api.nvim_create_autocmd('BufReadPost', {
  group = editing_feedback,
  desc = 'Restore the last cursor position in ordinary files',
  callback = function(args)
    local buf = args.buf
    -- Do not reposition a hidden load, transient window, or special buffer.
    if buf ~= vim.api.nvim_get_current_buf() or vim.fn.win_gettype() ~= ''
      or vim.bo[buf].buftype ~= '' then return end
    local ft = vim.bo[buf].filetype
    if ft == '' then ft = vim.filetype.match({ buf = buf }) end
    if ft == 'gitcommit' or ft == 'gitrebase' or ft == 'oil' then return end
    local pos = vim.api.nvim_buf_get_mark(buf, '"')
    if pos[1] > 0 and pos[1] <= vim.api.nvim_buf_line_count(buf) then
      -- Explicit :edit +line and location jumps set their target after BufReadPost.
      pcall(vim.api.nvim_win_set_cursor, 0, pos)
    end
  end,
})
-- Neovim's built-in detection currently assigns .ll to Lifelines.
vim.filetype.add({ extension = { ll = 'llvm' } })
vim.opt.shell = '/bin/sh'

-- Use the user's Rust toolchain without changing the login shell.
vim.env.PATH = vim.fn.expand('~/.cargo/bin') .. ':' .. vim.fn.expand('~/.local/bin') .. ':' .. vim.env.PATH
-- Prefer isolated, user-installed providers over distribution defaults.
local python_host = vim.fn.exepath('pynvim-python')
if python_host ~= '' then vim.g.python3_host_prog = python_host end
local node_host = vim.fn.exepath('neovim-node-host')
if node_host ~= '' then vim.g.node_host_prog = node_host end

-- Install lazy.nvim on first launch, then put it on the runtime path.
local lazy = vim.fn.stdpath('data') .. '/lazy/lazy.nvim'
if not vim.uv.fs_stat(lazy) then
  local result = vim.fn.system({ 'git', 'clone', '--filter=blob:none', '--branch=stable',
    'https://github.com/folke/lazy.nvim.git', lazy })
  if vim.v.shell_error ~= 0 then error('Could not install lazy.nvim: ' .. result) end
end
vim.opt.rtp:prepend(lazy)

require('lazy').setup({
  -- Colors, statusline, and editor integrations.
  {
    'catppuccin/nvim',
    name = 'catppuccin',
    priority = 1000,
    config = function()
      require('catppuccin').setup({
        flavour = 'mocha',
        kitty = false, -- Preserve the configured RGB palette exactly.
        color_overrides = { mocha = { base = '#1b1d25' } },
      })
      vim.cmd.colorscheme('catppuccin')
    end
  },
  {
    'nvim-lualine/lualine.nvim',
    opts = {
      options = { theme = function() return require('mode_colors').statusline_theme() end,
        icons_enabled = false, globalstatus = true,
        component_separators = '', section_separators = '' },
      sections = {
        lualine_a = { { 'mode', fmt = require('snippet_display').format_mode } },
        lualine_b = {},
        lualine_c = { { 'filename', path = 0, fmt = function(value)
          if vim.b.user_project_picker then return 'Project files' end
          if vim.bo.buftype == 'terminal' and vim.b.user_fish_terminal then
            local suffix = vim.bo.modified and ' [+]'
              or ((not vim.bo.modifiable or vim.bo.readonly) and ' [-]' or '')
            return 'fish' .. suffix
          end
          return value
        end } },
        lualine_x = {
          { 'diagnostics', cond = function() return not vim.b.user_project_picker and vim.diagnostic.is_enabled() end,
            sources = { require('rust_diagnostics').counts }, sections = { 'error', 'warn' },
            symbols = { error = 'E:', warn = 'W:' } },
        },
        lualine_y = { { 'filetype', cond = function() return not vim.b.user_project_picker and vim.o.columns >= 80 end } },
        lualine_z = {
          { 'location', cond = function() return not vim.b.user_project_picker end },
          { 'progress', cond = function() return not vim.b.user_project_picker end },
        },
      },
      extensions = {
        { filetypes = { 'oil' }, sections = {
          lualine_a = { 'mode' },
          lualine_c = { function() return vim.bo.modified and 'Pending changes' or 'Files' end },
          lualine_y = { 'filetype' },
          lualine_z = { 'location', 'progress' },
        } },
        'quickfix',
      },
    },
  },
  { 'SmiteshP/nvim-navic', opts = { icons = { enabled = false } } },
  {
    'mg979/vim-visual-multi',
    cond = vim.fn.has('nvim-0.13') == 0, -- Native multicursors have atomic undo on 0.13.
    branch = 'master',
    keys = { { '<C-n>', mode = { 'n', 'x' } }, { '<C-Down>' }, { '<C-Up>' } },
    init = function() vim.g.VM_leader = '\\' end
  },
  {
    'folke/which-key.nvim',
    opts = {
      -- MiniSurround uses s as a no-op prefix. Auto triggers exclude single
      -- letter prefixes, so a pause after s would otherwise drop the prefix
      -- at timeoutlen and let a enter Insert mode instead of surrounding.
      triggers = { { '<auto>', mode = 'nxso' }, { 's', mode = { 'n', 'x' } } },
      win = { no_overlap = false, padding = { 0, 1 }, height = { min = 1, max = 18 } },
      layout = { spacing = 2, width = { min = 14, max = 26 } },
      icons = { mappings = false, keys = { Bar = '|' } },
      replace = { desc = { { '<Plug>%(?(.*)%)?', '%1' }, { '^%+', '' },
        { '<[cC]md>', '' }, { '<[cC][rR]>', '' }, { '<[sS]ilent>', '' },
        { '^lua%s+', '' }, { '^call%s+', '' }, { '^:%s*', '' }, require('which_key_menu').describe } },
      filter = require('which_key_menu').filter,
      sort = { require('which_key_menu').priority, 'local', 'order', 'group', 'alphanum', 'mod' },
      spec = {
        { 'g', group = 'Go to / edit', mode = { 'n', 'x' } },
        { 'g', group = 'Go to', mode = 'o' }, { 'z', group = 'Folds / view', mode = { 'n', 'x' } },
        { 'gr', group = 'LSP', mode = { 'n', 'x' } },
        { '<leader>', group = 'Commands', mode = { 'n', 'x' } },
        { 's', group = 'Surround', mode = { 'n', 'x' } },
        { '[', group = 'Previous', mode = { 'n', 'x' } }, { ']', group = 'Next', mode = { 'n', 'x' } },
        { '<leader>f', group = 'Find' },
        { '<leader>b', group = 'Buffers' },
        { '<leader>r', group = 'Refactor' },
        { '<leader>c', group = 'Code' },
        { '<leader>x', group = 'Diagnostics' },
        { '<leader>u', group = 'Settings' },
      },
    },
  },

  -- Editing, syntax highlighting, and structural navigation.
  { 'sphamba/smear-cursor.nvim', opts = { enabled = false, smear_insert_mode = false } },
  {
    'nvim-mini/mini.surround',
    version = false,
    opts = {},
    config = function(_, opts)
      require('mini.surround').setup(opts)
      require('surround_input').guard_special_keys()
    end,
  },
  {
    'folke/flash.nvim',
    lazy = false,
    opts = { modes = { char = { multi_line = false }, search = { enabled = false } } },
    config = function(_, opts)
      require('flash').setup(opts)
      -- Use the original Mocha colors, including in Kitty.
      local mocha = require('catppuccin.palettes.mocha')
      local function highlights()
        vim.api.nvim_set_hl(0, 'FlashLabel', { bg = mocha.pink, fg = mocha.base, bold = true })
        vim.api.nvim_set_hl(0, 'FlashMatch', { fg = mocha.lavender })
        vim.api.nvim_set_hl(0, 'FlashCurrent', { fg = mocha.lavender, bold = true })
        vim.api.nvim_set_hl(0, 'FlashBackdrop', { fg = mocha.overlay1 })
      end
      local group = vim.api.nvim_create_augroup('UserFlashHighlights', { clear = true })
      vim.api.nvim_create_autocmd('ColorScheme', { group = group, callback = highlights })
      highlights()
    end,
    keys = {
      { '<leader>j', function()
        require('flash').jump({
          label = {
            before = true,
            after = false,
            style = 'inline',
            format = function(label) return { { ' ' .. label.match.label .. ' ', label.hl_group } } end,
          },
        })
      end,
        mode = { 'n', 'x', 'o' }, desc = 'Flash jump' },
      { '<leader>J', function() require('flash').treesitter() end,
        mode = { 'n', 'x', 'o' }, desc = 'Flash syntax selection' },
    },
  },
  {
    'MeanderingProgrammer/render-markdown.nvim',
    ft = 'markdown',
    dependencies = { 'nvim-treesitter/nvim-treesitter', 'nvim-mini/mini.icons' },
    opts = {
      file_types = { 'markdown' },
      -- Real documents only: leave LSP/Blink hover and scratch buffers alone.
      ignore = function(buf)
        return vim.bo[buf].buftype ~= '' or not vim.bo[buf].buflisted
          or vim.api.nvim_buf_get_name(buf) == ''
      end,
      -- Never disable shared Markdown Tree-sitter query patterns (including
      -- the native concealed code fences used by completion documentation).
      patterns = { markdown = { disable = false } },
      render_modes = { 'n' },
      win_options = { conceallevel = { default = 0, rendered = 3 } },
      sign = { enabled = false },
      heading = {
        icons = { '● ', '○ ', '· ' },
        foregrounds = { '@keyword', '@type' },
        backgrounds = { '@keyword', '@type' },
      },
      code = {
        language = false, border = 'none',
        highlight = 'CursorLine', highlight_inline = '@markup.raw',
      },
      latex = { enabled = false },
    },
  },
  {
    'nvim-treesitter/nvim-treesitter',
    branch = 'main',
    lazy = false,
    build = ':TSUpdate',
    config = function()
      vim.api.nvim_create_autocmd('FileType', {
        pattern = { 'c', 'cpp', 'asm', 'nasm', 'llvm', 'rust', 'python',
          'sh', 'bash', 'fish', 'json', 'jsonc', 'toml', 'yaml', 'yaml.*' },
        callback = function(event)
          -- A missing parser leaves the built-in syntax highlighting intact.
          pcall(vim.treesitter.start, event.buf)
        end,
        desc = 'Use Tree-sitter highlighting when a parser is installed',
      })
      vim.api.nvim_create_autocmd('FileType', {
        callback = function(event)
          if vim.bo[event.buf].buftype ~= '' then return end
          local lang = vim.treesitter.language.get_lang(event.match)
          if not lang or #vim.treesitter.query.get_files(lang, 'indents') == 0 then return end
          local ok, query = pcall(vim.treesitter.query.get, lang, 'indents')
          if not ok or not query then return end

          require('context_indent').setup_buffer(event.buf)
          local undo = vim.b[event.buf].undo_indent
          vim.b[event.buf].undo_indent = (undo and undo .. ' | ' or '') .. 'setlocal indentexpr<'
        end,
        desc = 'Use Tree-sitter indentation when a parser and indentation query are installed',
      })
    end,
  },
  {
    'nvim-treesitter/nvim-treesitter-textobjects',
    branch = 'main',
    lazy = false,
    dependencies = { 'nvim-treesitter/nvim-treesitter' },
    config = function() require('structural_navigation').setup_motions() end
  },
  {
    'nvim-mini/mini.ai',
    version = false,
    dependencies = { 'nvim-treesitter/nvim-treesitter-textobjects' },
    config = function() require('structural_navigation').setup_textobjects() end
  },

  -- Project search and file browsing.
  {
    'folke/snacks.nvim',
    init = function()
      -- Lazy-load the same UI selector from its first use.
      vim.ui.select = function(items, opts, on_choice)
        return require('snacks').picker.select(items, opts, on_choice)
      end
    end,
    opts = { picker = { win = { input = { keys = {
      ['<Esc>'] = { 'close', mode = { 'n', 'i' } },
    } } }, sources = {
      smart = { confirm = require('snacks_navigation').confirm },
      files = { confirm = require('snacks_navigation').confirm },
    } } },
    keys = {
      { '<leader><space>', function()
        require('project_picker').open()
      end, desc = 'Go to file' },
      { '<leader>fp', function()
        require('snacks').picker.projects({
          dev = { '~/Desktop/Projects' },
          patterns = { '.sl', '.git', 'Cargo.toml', 'CMakeLists.txt', 'pyproject.toml' },
        })
      end, desc = 'Projects' },
    },
  },
  {
    'nvim-telescope/telescope.nvim',
    dependencies = { 'nvim-lua/plenary.nvim', { 'nvim-mini/mini.icons', opts = {} } },
    opts = function()
      require('mini.icons').mock_nvim_web_devicons()
      require('telescope_navigation').setup()
      local mappings = {
        ['<C-j>'] = false,
        ['<C-k>'] = false,
        ['<C-d>'] = 'preview_scrolling_down',
        ['<C-u>'] = 'preview_scrolling_up',
        ['<C-e>'] = 'close',
        ['<esc>'] = 'close',
        ['<CR>'] = 'select_default',
      }
      return {
        defaults = {
          mappings = { i = mappings, n = mappings },
          path_display = { 'filename_first' },
          sorting_strategy = 'ascending',
          layout_strategy = 'flex',
          layout_config = {
            width = 0.92, height = 0.85,
            horizontal = { prompt_position = 'top' },
            vertical = { prompt_position = 'top' },
          },
        },
        pickers = { live_grep = { disable_coordinates = true } },
      }
    end,
  },
  {
    'stevearc/oil.nvim',
    dependencies = { { 'nvim-mini/mini.icons', opts = {} } },
    config = function(_, opts)
      require('oil').setup(opts)
      require('oil_swap').setup()
    end,
    opts = {
      default_file_explorer = true,
      -- Refresh clean Oil views after external filesystem changes.
      watch_for_changes = true,
      -- File-extension and named-directory icons; Kitty bundles the symbol font.
      columns = { 'icon' },
      win_options = { winhighlight = require('ui').oil_winhighlight() },
      keymaps = {
        ['<C-s>'] = false,
        ['<C-l>'] = false,
        ['<leader>rn'] = {
          callback = function() require('workflows').rename_oil_entry() end,
          mode = 'n',
          desc = 'Rename file or directory',
        },
        ['jk'] = {
          callback = function() require('workflows').save_current_file() end,
          mode = 'n',
          desc = 'Review pending filesystem changes',
        },
      },
      view_options = { show_hidden = true },
    },
  },

  -- Completion and language servers.
  {
    'saghen/blink.cmp',
    version = '1.*',
    config = function(_, opts)
      require('blink.cmp').setup(opts)
      -- Record accepted completions across sessions until explicitly disabled.
      local record_completions = true
      if record_completions then require('customcomplete.logger') end
    end,
    opts = {
      keymap = {
        preset = 'default',
        ['<C-n>'] = false,
        ['<C-p>'] = false,
        ['<C-y>'] = false,
        ['<C-j>'] = false,
        ['<C-k>'] = false,
        ['<C-d>'] = { 'scroll_documentation_down', 'fallback' },
        ['<C-u>'] = { 'scroll_documentation_up', 'fallback' },
        ['<CR>'] = { 'fallback' },
        ['<A-Up>'] = { function(cmp)
          local move = function() vim.api.nvim_feedkeys(vim.keycode('<Up>'), 'n', false) end
          if not cmp.hide({ callback = move }) then move() end
          return true
        end },
        ['<A-Down>'] = { function(cmp)
          local move = function() vim.api.nvim_feedkeys(vim.keycode('<Down>'), 'n', false) end
          if not cmp.hide({ callback = move }) then move() end
          return true
        end },
        ['<Tab>'] = { 'accept', 'snippet_forward', 'select_and_accept', 'fallback' },
        ['<C-e>'] = { 'cancel', 'fallback' },
      },
      appearance = { nerd_font_variant = 'mono' },
      fuzzy = {
        implementation = 'rust',
        frecency = { enabled = false },
        use_proximity = false,
        max_typos = 0,
        sorts = function()
          if vim.bo.filetype == 'rust' then
            return { 'exact', 'sort_text', 'score', 'label' }
          end
          return { 'exact', 'score', 'sort_text', 'label' }
        end,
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
        -- Keep delimiters supplied by completion items, but never guess extra brackets.
        accept = { resolve_timeout_ms = 1000, auto_brackets = { enabled = false } },
        list = { max_items = 80, selection = {
          -- Highlight what Tab will accept, unless Tab should advance a snippet.
          preselect = function() return not require('blink.cmp').snippet_active({ direction = 1 }) end,
          auto_insert = false,
        } },
        menu = { min_width = 16, max_height = 8, border = 'rounded',
          draw = { columns = { { 'label' }, { 'kind', gap = 1 }, { 'label_description' } },
            components = { label = { width = { max = 36 } }, kind = { width = { max = 10 } },
              label_description = { width = { max = 24 }, text = function(ctx)
                return ctx.source_id == 'lsp' and ctx.label_description or ctx.source_name
              end } } } },
        documentation = { auto_show = false, auto_show_delay_ms = 300,
          window = { max_width = 60, max_height = 12, border = 'rounded' } },
        ghost_text = { enabled = false },
      },
      signature = { enabled = true, window = { border = 'rounded', max_width = 60, max_height = 8, direction_priority = { 's', 'n' } } },
      cmdline = {
        keymap = { preset = 'inherit', ['<CR>'] = false, ['<A-Up>'] = false, ['<A-Down>'] = false },
        completion = {
          list = { selection = { preselect = true, auto_insert = false } },
          menu = { auto_show = true },
          ghost_text = { enabled = false },
        },
      },
    },
  },
  {
    'mrcjkb/rustaceanvim',
    version = '8.*',
    lazy = false,
    dependencies = { 'saghen/blink.cmp' },
    init = function()
      vim.g.rustaceanvim = {
        tools = { code_actions = { ui_select_fallback = true } },
        server = {
          auto_attach = function(buf) return require('rust_project').auto_attach(buf) end,
          before_init = function(params, config) require('rust_project').configure_detached(params, config) end,
          cmd = function(directory)
            -- Resolve from the project or Rust file, even if Neovim opened elsewhere.
            local name = vim.api.nvim_buf_get_name(0)
            local cwd = directory or (name ~= '' and vim.fs.dirname(name) or nil)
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
            workspace = { symbol = { search = { kind = 'all_symbols', limit = 512, excludeImports = true } } },
            diagnostics = { enable = true, experimental = { enable = false } },
            inlayHints = { closingBraceHints = { enable = false }, chainingHints = { enable = false } },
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
        dap = { adapter = false, autoload_configurations = false },
      }
    end,
  },
  {
    'neovim/nvim-lspconfig',
    dependencies = { 'saghen/blink.cmp' },
    config = function()
      vim.lsp.config('clangd', {
        cmd = { 'clangd', '--background-index', '--clang-tidy', '--completion-style=detailed' },
        filetypes = { 'c', 'cpp', 'objc', 'objcpp', 'cuda' },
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
      if vim.fn.executable('ruff') == 1 then
        vim.lsp.config('ruff', {
          -- Match BasedPyright's position encoding in shared Python buffers.
          capabilities = { general = { positionEncodings = { 'utf-16' } } },
          on_attach = function(client) client.server_capabilities.hoverProvider = false end,
        })
        vim.lsp.enable('ruff')
      end
      vim.lsp.config('asm_lsp', {
        filetypes = { 'asm', 'nasm', 'vmasm' },
        capabilities = require('blink.cmp').get_lsp_capabilities(),
      })
      vim.lsp.enable('asm_lsp')
      vim.lsp.config('lua_ls', {
        capabilities = require('blink.cmp').get_lsp_capabilities(),
        on_init = function(client)
          local root = client.root_dir
          local config_dir = vim.fn.stdpath('config')
          if not root or vim.uv.fs_realpath(root) ~= vim.uv.fs_realpath(config_dir) then return end

          client.settings = vim.tbl_deep_extend('force', client.settings, {
            Lua = {
              runtime = { version = 'LuaJIT', path = { 'lua/?.lua', 'lua/?/init.lua' } },
              diagnostics = { globals = { 'vim' } },
              workspace = {
                checkThirdParty = false,
                library = vim.api.nvim_get_runtime_file('', true),
              },
            },
          })
          client:notify('workspace/didChangeConfiguration', { settings = client.settings })
        end,
      })
      vim.lsp.enable('lua_ls')
      -- Use system-installed language servers; keep the same Blink completion
      -- capabilities and native LSP mappings without another plugin manager.
      for _, server in ipairs({ 'bashls', 'fish_lsp', 'jsonls', 'tombi', 'yamlls' }) do
        vim.lsp.config(server, { capabilities = require('blink.cmp').get_lsp_capabilities() })
        vim.lsp.enable(server)
      end
    end,
  },
}, {
  install = { missing = true },
  checker = { enabled = false },
  rocks = { enabled = false },
  change_detection = { notify = false },
})

vim.api.nvim_create_user_command('WhichKeyFull', require('which_key_menu').toggle_full, { desc = 'Toggle full WhichKey menus' })

-- Editor-wide mappings. Language-server mappings are installed on attach.
local map = vim.keymap.set
local native_multicursor = vim.fn.has('nvim-0.13') == 1 and require('native_multicursor') or nil
if native_multicursor then native_multicursor.setup() end
map('n', 'U', '<C-r>', { desc = 'Redo' })
map({ 'n', 'i', 'x' }, '<C-z>', require('save_quit').run, { desc = 'Save all and quit' })
map({ 'n', 'x', 'o' }, '<Home>', '^', { desc = 'Go to first non-whitespace character' })
map('i', '<Home>', function()
  if vim.bo.buftype ~= '' then return '<Home>' end
  return '<Cmd>normal! ^<CR>'
end, { expr = true, desc = 'Go to first non-whitespace character' })
map('x', '<', '<gv', { desc = 'Shift selection left and reselect' })
map('x', '>', '>gv', { desc = 'Shift selection right and reselect' })
require('mode_colors').setup()
require('snippet_display').setup()

-- Blink's Enter fallback expands manually typed empty brace blocks.
map('i', '<CR>', require('brace_newline').enter, { expr = true, desc = 'Newline or expand empty brace block' })

-- Blink uses this after completion and snippet navigation decline Tab.
local function indent_tab()
  if vim.fn.mode() ~= 'i' or vim.bo.buftype ~= '' or not vim.bo.modifiable then return '<Tab>' end
  local line = vim.api.nvim_get_current_line()
  local first = line:find('[^ \t]')
  if first then
    return vim.fn.col('.') < first and '<Cmd>normal! ^<CR>' or '<Tab>'
  end

  local option = vim.bo.indentexpr ~= '' and 'indentkeys' or vim.bo.cindent and 'cinkeys'
  if option then
    -- Let the configured indent expression or C indent handle the line.
    local reindent = '<C-f><End>'
    if vim.tbl_contains(vim.opt_local[option]:get(), '!^F') then return reindent end
    return '<Cmd>setlocal ' .. option .. '+=!^F<CR>' .. reindent .. '<Cmd>setlocal ' .. option .. '-=!^F<CR>'
  end

  if not vim.bo.autoindent then return '<Tab>' end
  local previous = vim.fn.line('.') - 1
  local indent = vim.fn.getline(previous):match('^[ \t]*')
  if vim.bo.expandtab and not vim.bo.copyindent then
    indent = string.rep(' ', math.max(vim.fn.indent(previous), 0))
  end
  if line == indent then return '<End>' end
  return '<Home>' .. string.rep('<Del>', #line) .. indent:gsub('\t', '<C-v><Tab>')
end
map('i', '<Tab>', indent_tab, { expr = true, desc = 'Move to code or reindent a blank line' })
-- Bypass Blink when Normal-mode Tab explicitly requests indentation.
map('i', '<Plug>(UserIndentTab)', indent_tab, { expr = true, desc = 'Apply Tab indentation' })
map('n', '<Tab>', function()
  if vim.bo.buftype ~= '' or not vim.bo.modifiable then return end
  local first = vim.api.nvim_get_current_line():find('[^ \t]')
  if first and vim.fn.col('.') < first then
    vim.cmd.normal({ args = { '^' }, bang = true })
  else
    vim.api.nvim_feedkeys(vim.keycode('i<Plug>(UserIndentTab)<Esc>'), 'n', false)
  end
end, { desc = 'Apply Insert-mode Tab indentation' })

local navigation = require('navigation_history')
local browser_links = require('browser_links')
navigation.setup()
map('n', 'gd', function()
  if not browser_links.open_under_cursor() then
    vim.cmd.normal({ args = { vim.v.count1 .. 'gd' }, bang = true })
  end
end, { desc = 'Open web link or go to local declaration' })

-- Bare :term reuses this window's interactive shell. Explicit commands are native.
require('window_terminal').setup()
map('ca', 'term', function()
  if vim.fn.getcmdtype() == ':' and vim.fn.getcmdline():match('^%s*term$') then return 'Term' end
  return 'term'
end, { expr = true, desc = 'Open or reuse the Fish terminal for :term' })
map('t', 'jk', '<C-\\><C-n>', { desc = 'Enter terminal Normal mode' })
map('t', 'jj', 'jj', { remap = false, desc = 'Send jj to terminal immediately' })
local function paste_terminal_register(register)
  local text = vim.fn.getreg(register)
  -- Terminal programs can treat raw newlines as Enter if bracketed paste is off.
  text = text:gsub('[\r\n]+$', ''):gsub('\r\n', '\n'):gsub('[\r\n]', ' ')
  if text ~= '' then vim.api.nvim_paste(text, false, -1) end
end
for register in ('"0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ-.*+:%#/_'):gmatch('.') do
  map('t', '<C-\\>r' .. register, function()
    paste_terminal_register(register)
  end, { desc = 'Paste terminal register ' .. register })
end

-- Delete and change preserve copied text unless a register is explicit.
for _, key in ipairs({ 'd', 'D', 'c', 'C', 'x' }) do
  map({ 'n', 'x' }, key, function()
    return vim.v.register == '"' and '"_' .. key or key
  end, { expr = true })
end
map('n', 'X', 'dd', { desc = 'Cut line' })
map('x', 'X', 'd', { desc = 'Cut selection' })
map('x', 'p', 'P', { desc = 'Paste over selection without replacing copy' })

-- Enter continues comments; Normal-mode o/O open an ordinary new line.
vim.api.nvim_create_autocmd('FileType', {
  group = vim.api.nvim_create_augroup('UserCommentContinuation', { clear = true }),
  callback = function(event)
    local options = vim.bo[event.buf]
    if options.buftype ~= '' then return end
    local flags = options.formatoptions:gsub('o', '')
    options.formatoptions = flags:find('r', 1, true) and flags or flags .. 'r'
  end,
})

-- Clipboard, saving, and file navigation.
map({ 'n', 'x' }, '<leader>y', '"+y', { desc = 'Yank to system clipboard' })
map('n', '<leader>Y', '"+yy', { desc = 'Yank line to system clipboard' })
local function clipboard_after()
  return vim.fn.getreg('+') == '' and '<Ignore>' or '"+p'
end
local function clipboard_preserved()
  return vim.fn.getreg('+') == '' and '<Ignore>' or '"+P'
end
if not vim.g.neovide then
  -- In the terminal frontend, explicitly select the clipboard when needed.
  -- Visual P replaces the selection without clobbering the unnamed register.
  map('n', '<leader>p', clipboard_after, { expr = true, desc = 'Paste from system clipboard' })
  map({ 'n', 'x' }, '<leader>P', clipboard_preserved, { expr = true, desc = 'Paste before from system clipboard' })
  map('x', '<leader>p', clipboard_preserved, { expr = true, desc = 'Paste from system clipboard' })
end
if vim.g.neovide then
  -- Adjust GUI scale without changing the configured font or the buffer.
  local modes = { 'n', 'i', 'x', 's', 'c', 't' }
  local function zoom(delta)
    local scale = tonumber(vim.g.neovide_scale_factor) or 1
    vim.g.neovide_scale_factor = math.max(0.6, math.min(2.0, math.floor((scale + delta) * 100 + 0.5) / 100))
  end
  for _, key in ipairs({ '<C-=>', '<C-+>', '<C-S-=>' }) do
    map(modes, key, function() zoom(0.1) end, { desc = 'Zoom Neovide in' })
  end
  map(modes, '<C-->', function() zoom(-0.1) end, { desc = 'Zoom Neovide out' })
  map(modes, '<C-0>', function() vim.g.neovide_scale_factor = 1.0 end, { desc = 'Reset Neovide zoom' })
  map(modes, '<F11>', function()
    vim.g.neovide_fullscreen = not (vim.g.neovide_fullscreen == true or vim.g.neovide_fullscreen == 1)
  end, { desc = 'Toggle Neovide fullscreen' })
end
if vim.g.neovide then
  -- Unlike Kitty, Neovide forwards these desktop shortcuts to the editor.
  -- Keep Ctrl+V for native block selection and the clipboard separate from Vim yanks.
  map('n', '<C-S-v>', clipboard_after, { expr = true, desc = 'Paste from system clipboard' })
  map('x', '<C-S-v>', clipboard_preserved, { expr = true, desc = 'Paste from system clipboard' })
  map('x', '<C-S-c>', '"+y', { desc = 'Yank to system clipboard' })
  map('s', '<C-S-v>', function()
    if vim.fn.getreg('+') == '' then return '<Ignore>' end
    -- Replace a snippet placeholder without ending snippet navigation.
    if vim.snippet.active() then return '<C-g>"_c<C-r><C-o>+' end
    return '<C-g>"+P'
  end, { expr = true, desc = 'Paste from system clipboard' })
  map('i', '<C-S-v>', function()
    local text = vim.fn.getreg('+')
    if text ~= '' then vim.api.nvim_paste(text, true, -1) end
  end, { desc = 'Paste from system clipboard' })
  map('c', '<C-S-v>', function()
    -- As with native UI paste, only the first line belongs in the command line.
    local text = vim.fn.getreg('+'):match('^[^\r\n]*')
    local cmd, pos = vim.fn.getcmdline(), vim.fn.getcmdpos()
    vim.fn.setcmdline(cmd:sub(1, pos - 1) .. text .. cmd:sub(pos), pos + #text)
  end, { desc = 'Paste from system clipboard' })
  map('t', '<C-S-v>', function() paste_terminal_register('+') end, { desc = 'Paste from system clipboard' })
end
map({ 'n', 'i', 'x', 's' }, '<C-s>', '<cmd>update<cr>', { desc = 'Save current buffer' })
map('n', '<leader>w', function() require('workflows').save_all() end, { desc = 'Save all named modified buffers' })
map('n', '<leader>fe', '<cmd>Oil<cr>', { desc = 'Browse files' })
map('n', '<leader>ff', '<cmd>Telescope find_files<cr>', { desc = 'Find files' })
map('n', '<leader>fg', function() require('grouped_grep').open() end, { desc = 'Search project text' })
map('n', '<leader>fb', '<cmd>Telescope buffers<cr>', { desc = 'Find open buffers' })
map('n', '<leader>bd', function() require('workflows').close_file() end, { desc = 'Close file, keep splits' })
map('n', '<leader>fw', function() require('workspace_symbols').search() end, { desc = 'Find workspace symbols' })
map('n', '<leader>f.', function() require('grouped_grep').resume() end, { desc = 'Resume search' })
-- Built-in buffer motions already accept counts (2]b, 2[b).
if vim.tbl_isempty(vim.fn.maparg(']b', 'n', false, true)) then
  map('n', ']b', function() vim.cmd.bnext({ count = vim.v.count1 }) end, { desc = 'Next listed buffer' })
end
if vim.tbl_isempty(vim.fn.maparg('[b', 'n', false, true)) then
  map('n', '[b', function() vim.cmd.bprevious({ count = vim.v.count1 }) end, { desc = 'Previous listed buffer' })
end
map('n', '<leader>fh', '<cmd>Telescope help_tags<cr>', { desc = 'Search help' })

-- Let an open popup handle Escape and scrolling first.
local popup = require('popup')
map('n', '<Esc>', function()
  if not popup.close() and not (native_multicursor and native_multicursor.clear()) then vim.cmd.nohlsearch() end
end, { desc = 'Close documentation or diagnostic popup, or clear search highlighting' })
map('n', '<C-d>', function() popup.scroll('<C-d>') end, { desc = 'Scroll popup or editor down' })
map('n', '<C-u>', function() popup.scroll('<C-u>') end, { desc = 'Scroll popup or editor up' })

-- Split navigation and management in Normal mode.
map('n', '<C-k>', '<C-w>j', { desc = 'Focus lower split' })
map('n', '<C-j>', '<C-w>h', { desc = 'Focus left split' })
map('n', '<C-l>', '<C-w>l', { desc = 'Focus right split' })
map('n', '<leader>v', '<C-w>v', { desc = 'Split vertically' })
map('n', '<leader>s', '<C-w>s', { desc = 'Split horizontally' })
map('n', '<leader>q', '<cmd>close<cr>', { desc = 'Close current window' })
map('n', '<leader>=', '<C-w>=', { desc = 'Equalize split sizes' })

-- Diagnostics and manual formatting.
map('n', '<leader>xd', function() require('diagnostic_popup').open() end, { desc = 'Show diagnostic' })
local inline_diagnostic_options = { spacing = 2, prefix = '│', current_line = true }
map('n', '<leader>xt', function()
  vim.diagnostic.enable(not vim.diagnostic.is_enabled())
end, { desc = 'Toggle all diagnostics' })
map('n', '<leader>xq', vim.diagnostic.setloclist, { desc = 'List diagnostics' })
map('n', '<leader>cf', function()
  local buf = vim.api.nvim_get_current_buf()
  vim.lsp.buf.format({ bufnr = buf, async = false, timeout_ms = 1000 })
  if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].buftype == '' and vim.api.nvim_buf_get_name(buf) ~= '' then
    vim.api.nvim_buf_call(buf, function() vim.cmd.update() end)
  end
end, { desc = 'Format and save file' })

vim.diagnostic.config({ severity_sort = true, update_in_insert = false,
  underline = { severity = { vim.diagnostic.severity.WARN, vim.diagnostic.severity.INFO, vim.diagnostic.severity.HINT } },
  virtual_text = inline_diagnostic_options, float = { border = 'rounded', focus = false } })
require('rust_signature').setup()
require('rust_diagnostics').setup()
require('diagnostic_display').setup()
require('mark_signs').setup()
require('ui').setup()

-- Install buffer-local mappings and enable features the client supports.
local lsp_keymaps = require('lsp_keymaps')
local lsp_group = vim.api.nvim_create_augroup('UserLsp', { clear = true })
vim.api.nvim_create_autocmd('LspAttach', {
  group = lsp_group,
  callback = function(event)
    local client = vim.lsp.get_client_by_id(event.data.client_id)
    if client then
      require('lsp_edit_guard').attach(client)
      require('rust_diagnostics').attach(client)
    end
    if client and client.server_capabilities.documentSymbolProvider
      and client:supports_method('textDocument/documentSymbol', event.buf) then
      require('ui').attach_context(client, event.buf)
    end
    if client and client:supports_method('textDocument/inlayHint', event.buf) then
      vim.lsp.inlay_hint.enable(true, { bufnr = event.buf })
    end
    local function bind(key, action, desc, owner, fallback)
      lsp_keymaps.bind(event.buf, key, action, desc, owner, fallback)
    end
    bind('gd', function()
      if not browser_links.open_under_cursor() then navigation.definition() end
    end, 'Open web link or go to definition')
    bind('grr', navigation.references, 'Find references')
    bind('gri', function() navigation.definition('textDocument/implementation') end, 'Go to implementation')
    bind('grt', function() navigation.definition('textDocument/typeDefinition') end, 'Go to type definition')
    bind('<leader>fs', '<cmd>Telescope lsp_document_symbols<cr>', 'Find document symbols')
    bind('K', function() vim.lsp.buf.hover({ focus = false }) end, 'Documentation')
    bind('<leader>rn', vim.lsp.buf.rename, 'Rename symbol')
    if (not client or client.name ~= 'rust-analyzer')
      and #vim.lsp.get_clients({ bufnr = event.buf, name = 'rust-analyzer' }) == 0 then
      bind('<leader>ra', vim.lsp.buf.code_action, 'Code action')
    end
    bind('<leader>uh', function()
      vim.lsp.inlay_hint.enable(not vim.lsp.inlay_hint.is_enabled({ bufnr = event.buf }), { bufnr = event.buf })
    end, 'Toggle type hints')
    if client and client.name == 'rust-analyzer' then
      bind('<leader>rm', '<cmd>RustLsp expandMacro<cr>', 'Expand Rust macro', 'rust-analyzer')
      bind('<leader>xe', '<cmd>RustLsp explainError current<cr>', 'Explain Rust error', 'rust-analyzer')
      bind('<leader>ra', '<cmd>RustLsp codeAction<cr>', 'Rust code actions', 'rust-analyzer',
        { vim.lsp.buf.code_action, 'Code action' })
    elseif client and client.name == 'clangd' then
      bind('<leader>ch', navigation.switch_source_header, 'Switch C/C++ source and header', 'clangd')
    end
  end,
})
vim.api.nvim_create_autocmd('LspDetach', {
  group = lsp_group,
  callback = function(event)
    require('ui').detach_context(event.buf, event.data.client_id)
    lsp_keymaps.detach(event.buf, event.data.client_id)
  end,
})
vim.api.nvim_create_autocmd('BufWipeout', {
  group = lsp_group,
  callback = function(event) lsp_keymaps.forget(event.buf) end,
})

-- Set up saving, external reloads and terminal/quickfix navigation.
require('workflows').setup()
require('workspace_symbols').setup()
require('lsp_edit_guard').setup()
require('rust_project').setup()
