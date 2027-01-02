# Neovim for Rust, C, C++, Lua, Python and assembly

The leader key is Space. The Catppuccin Mocha theme uses a slightly cooler charcoal editor background. Type `jk` to
return to Normal mode from Insert mode or a selected snippet placeholder and
save the current file. Escape returns to Normal mode without saving.
Use Ctrl+S to save the current buffer, Space w to save modified files,
and Space cf to format and save the current file.

Markdown documents soft-wrap prose and render headings, tables, checkboxes and code
blocks in Normal mode. Insert and Visual modes show the raw Markdown.
Use `:RenderMarkdown toggle` to switch the rendering off or on.

## Shortcuts

| Key | Action |
| --- | --- |
| Space Space | Searchable project tree, reveals current file; smart file search fallback if fd is missing |
| Space fp | Switch projects from ~/Desktop/Projects (project discovery requires fd or fdfind) |
| Space fe | Oil file browser with file-type and named-folder icons (`-` goes to parent inside Oil) |
| Space rn (Oil) | Stage a rename for the selected file or folder |
| `jk` (Oil) | Review and save pending filesystem edits |
| Space ff | Find files by name |
| Space fg / fb | Search project text grouped by file / switch buffers |
| Space fg Enter | Jump to a match or expand/collapse its file header (all groups start open) |
| Space f. | Resume the previous grouped grep or Telescope search |
| ]b / [b | Next / previous listed buffer (native; counts such as 2]b work) |
| Space w | Save all modified files |
| Ctrl+S | Save the current buffer. In Oil, review pending file operations. |
| Ctrl+Z (Normal, Insert, Visual) | Save all and quit; ask before ending running terminal jobs (never discard unsaved buffers) |
| u / U | Undo / redo |
| q{register}, q, @register | Start recording a macro, stop recording, replay |
| `:normal` / `:normal!` | Execute Normal-mode commands with / without mappings; accepts a line range |
| Space y or Space Y | Copy a motion or selection, or the current line, to the system clipboard |
| Space p / P (terminal frontend) | Paste system clipboard after / before the cursor; Visual paste preserves internal copied text |
| Ctrl+Shift+V (Neovide) | Paste system clipboard in editor, command line or terminal; Visual paste preserves internal copied text |
| Ctrl+Shift+C (Neovide, Visual) | Copy selected text to the system clipboard |
| Ctrl+= / Ctrl+- / Ctrl+0 (Neovide) | Zoom in / out / reset the GUI scale |
| F11 (Neovide) | Toggle fullscreen |
| d / D / c / C / x | Delete or change without replacing your unnamed register; an explicit named register still works |
| X | Cut the current line in Normal mode, or the selection in Visual mode |
| p (Visual mode) | Paste over a selection without overwriting the copied text |
| Space bd | Close the current unmodified ordinary buffer, keeping its splits |
| gd / grr / K | Open web link or go to definition / compact references picker / documentation |
| Ctrl+O | Go back through file switches, LSP jumps and search results |
| Ctrl+I (Normal mode) | Go forward through file switches, LSP jumps and search results |
| gri / grt | Implementation / type definition (single result jumps directly) |
| Space fs / fw | Document / workspace symbols (compact workspace dropdown; `fr` reserved for project search and replace) |
| Space rn / ra | Rename symbol / code action (searchable selector for ungrouped choices) |
| Space rm / xe (Rust) | Expand Rust macro / explain Rust error |
| Space ch (C/C++) | Switch between source and header with clangd |
| Space cv (LLVM IR) | Validate current buffer with `llvm-as` |
| Space uh | Toggle inferred type and parameter hints (enabled by default) |
| Space cf | Format and save the current file |
| Space xd / xq | Current-line diagnostic popup (full compiler output when available) / diagnostic list |
| Space xw | Toggle warning text, signs, and underlines in the editor. Warnings stay in the diagnostic list and popup. |
| Space xt | Toggle all diagnostics, including inline messages, signs, underlines, and status bar counts |
| ]d / [d | Next / previous diagnostic |
| Ctrl+Space | Open completion or toggle its documentation |
| Down / Up | Next / previous completion suggestion |
| Alt+Up / Alt+Down (Insert mode) | Close completion and move the cursor one line |
| Ctrl+D / Ctrl+U | Scroll completion documentation down / up |
| Tab (Insert mode) | Accept a completion, advance a snippet, or move to or apply indentation |
| Tab (Normal mode) | Apply the same Tab indentation or move to the first non-whitespace character, without accepting completions or changing mode |
| Ctrl+E | Dismiss completion |
| Down / Up in Telescope | Next / previous result |
| Ctrl+D / Ctrl+U in Telescope | Scroll the preview down / up |
| Ctrl+E / Esc in Telescope | Close the picker |
| Esc in Snacks | Close the picker in Normal or Insert mode |
| Enter in Telescope | Open the selected result |
| Ctrl+D / Ctrl+U with documentation or diagnostics open | Scroll the popup from the editor |
| Esc with documentation or diagnostics open | Close the popup and return to the editor |
| Home | Go to the first non-whitespace character in the current line |
| Delimiters (Insert mode) | Typed brackets and quotes are literal; completions retain supplied delimiters without guessing extra ones |
| Backspace (Insert mode) | Delete the preceding character |
| Enter | Indented newline, continue comments; expand an existing empty `{}` block in code; never accept a suggestion |
| o / O | Open a line below / above without continuing a comment |
| Ctrl+W k / Ctrl+K / Ctrl+J / Ctrl+L (Normal mode) | Focus the split above / below / left / right, including from Oil |
| Space v / s | Split vertically / horizontally |
| Space q / = | Close the current window / equalize split sizes |
| `:term` | Open or reuse this window’s interactive Fish terminal |
| `jk` or Ctrl+\ then Ctrl+N (terminal) | Enter Normal mode to navigate terminal output |
| Ctrl+\ then r then `"` (terminal) | Paste the unnamed register. Use a register name such as `a` to paste from it. |
| Ctrl+D at an empty shell prompt | Exit the shell |
| Ctrl+N (normal/visual) | Select word / add next occurrence for multicursor editing |
| Ctrl+Up / Ctrl+Down | Add cursor above / below |
| ]q / [q | Next / previous quickfix item |
| gd in quickfix or terminal Normal mode | Open the source line from compiler output |

## Navigation and structural editing

WhichKey menus prioritize common motions, text objects, surround operations,
window management, navigation, and the configured leader shortcuts. Use
`:WhichKeyFull` to toggle all menu entries for discovery. Redundant and less-used
commands (including structural motions in operator-pending mode)
remain usable in every mode; only their menu entries are hidden.

| Key | Action |
| --- | --- |
| Space j | Flash jump. Type part of a visible target, then press its label. |
| Space J | Flash syntax selection. Pick a labeled node around the cursor, use `;` and `,` to expand or shrink, and press Enter to accept. |
| ]f / [f | Next / previous function start |
| ]F / [F | Next / previous function end |
| ]i / [i | Next / previous conditional or match start |
| ]I / [I | Next / previous conditional or match end |
| ]l / [l | Next / previous loop start |
| ]L / [L | Next / previous loop end |
| ]a / [a | Next / previous parameter or argument start |
| ]A / [A | Next / previous parameter or argument end |
| ]t / [t | Next / previous type declaration start, including structs, enums, traits, impls, and classes |
| ]T / [T | Next / previous type declaration end |
| ]r / [r | Next / previous return statement start |
| ]R / [R | Next / previous return statement end |
| ]e / [e | Next / previous spelling issue, including rare or regional words |
| ]E / [E | Next / previous misspelling |
| aa / ia | Around / inside a parameter or argument. Try `daa` to delete, `cia` to change its contents, or `vaa` to select. |
| a= / i= | Entire assignment / right-hand side. Use `va=` to select the assignment or `ci=` to replace its value. |
| aF / iF | Around a function definition / inside its body |
| af / if | Around a function call / inside its argument list |
| an / in | Around / inside the next text object. Follow with an object key, as in `vina`. |
| al / il | Around / inside the previous text object. Follow with an object key, as in `vila`. |

Double Space opens a compact, searchable project tree with the current file and
its path revealed. Up/Down moves the selection; Enter opens a file or expands
and collapses a directory. Explicit folder choices are remembered for the
session, including nested choices hidden by a collapsed ancestor. The current
file's automatically opened branch follows navigation. Type to filter while
keeping matching files in their folders; clearing the query restores browsing
position. Install `fd` (`fd-find` on Fedora) for hierarchical search, otherwise
the previous smart file picker is used. Space ff remains flat fuzzy search,
and Space fe remains Oil for filesystem editing.

Flash and bracket motions work in Normal, Visual and operator-pending modes.
Ctrl+O goes back through the session history of file switches
and LSP or search-result jumps, including same-file symbol and grep results and jumps from terminal diagnostics. Ctrl+I goes forward. Oil and anonymous
buffers are not history destinations. Ordinary in-file motions leave this history intact.
A new file switch or explicit location jump clears its forward history. Ctrl+I requires a frontend that sends distinct key codes for Ctrl+I and Tab, such as Neovide or Kitty with its keyboard protocol enabled by Neovim.
Structural motions and assignment objects use Tree-sitter captures in Rust, C,
C++, Lua and Python. Type motions apply to Rust, C, C++ and Python.
Lowercase letters target starts and uppercase letters target ends. Operator
motions to starts are exclusive, so `d]f` preserves the next function. `[` moves
backward and `]` moves forward. The spelling keys use Neovim's spelling rules
when `:setlocal spell` is enabled.
Where a motion is available, its buffer-local mapping takes precedence over the
same Neovim shortcut. Use `:next` / `:previous` for the argument list,
`:first` / `:last` for its endpoints, `:lnext` / `:lprevious` for the location
list, `:lfirst` / `:llast` for its endpoints, and `:isearch` / `:ilist` for
include search. Use `:tnext` / `:tprevious` and `:tfirst` / `:tlast` for tag list
navigation. `:normal! ]r` or `:normal! [r` still jumps to a rare word.
Rust argument objects cover entire parameters
and call arguments, including nested generic types. The around object includes
the element’s attributes and the following comma when present, or the preceding
comma for the last item. Inner changes preserve attributes.
`an` and `in` use mini.ai's next-object behavior. Use `Space J` for incremental
syntax selection. See `:help MiniAi-builtin-textobjects` for the other default objects.
Flash highlights matches for `f`, `F`, `t`, and `T` on the current line.

The current search match uses bold dark text on yellow. Other matches use
yellow text on a muted background. Trailing spaces and tabs have a red
underline, and splits use brighter separators.
Errors use gutter signs without an underline. Inline details appear only on the
current cursor line after a short pause. Other diagnostic underlines remain
enabled. Rust diagnostics combine verified duplicate
rust-analyzer/rustc reports for the inline display and status count, mark the compiler-identified unmatched opening
delimiter, and show actual bracket characters rather than parser token names.
The diagnostic popup, list, native jumps and code actions keep the original reports.

## Terminal and diagnostic navigation

Press `gd` on an HTTP or HTTPS link to open it in your default browser. In a
Neovim terminal buffer, press `jk` to enter Normal mode first. In quickfix and
terminal output, `gd` also jumps from compiler diagnostics to their source
lines. Relative terminal paths use the shell's current directory, including
after `cd`. In terminal Normal mode, `gD` opens the diagnostic in an existing
code window, preserving the terminal. With no code window open, it does not
change windows or create a split.

## Editing and completion

Persistent undo and crash-recovery swap files live in Neovim's state directory.
A swap warning means another editor is using that file, or recovery data from
an earlier session remains. Return to the live editor or open read-only;
after a crash, recover and inspect the changes before deleting the swap file.
For a clean, live swap, choose Edit disk or Load all clean (L)
for this session. This never deletes swaps, and modified or stale swaps still prompt.
Run `:SwapAsk` to re-enable individual prompts. Details opens the native dialog.
Definition and type-definition jumps open the usual swap dialog directly.
LSP workspace edits, including symbol renames and code actions, check existing
destination buffers before making changes; resolve a conflicting file before retrying.
Search selections preserve the source cursor when a swap conflict is cancelled.
Run `nvim -r path/to/file` to recover unsaved edits after a crash. Unmodified
buffers reload after external changes, including branch switches. Checks run on
focus and terminal exit. Bare `:term` reuses the running Fish terminal associated
with the current window, independent of the source file. A new window reuses an
abandoned hidden managed shell in the same tab, or starts a new one. It never
changes an existing shell’s working directory or takes another live window’s
terminal. Exited shells are replaced; Ctrl+D at an empty prompt exits the shell.
Press `jk` to inspect terminal output in Normal mode. Ctrl+\ followed by Ctrl+N is the native fallback.
Escape goes to the terminal program. Neovim's shell commands and the full
`:terminal` command use POSIX sh.
Ordinary yanks, deletes, and changes use Vim's internal registers.
In Terminal mode, press Ctrl+\, then r, then a register name to paste it at the
prompt. Use `"` for the unnamed register or `+` / `*` to explicitly paste from
the system clipboard. Register paste joins multiple lines with spaces and
omits trailing line breaks, so the shell waits for you to press Enter.
In Neovide, Ctrl+Shift+V uses the same safe terminal paste behavior.
Ctrl+R and subsequent search characters reach the terminal without a register-mapping delay.

Ordinary files reopen at their last cursor position. Yanks briefly highlight the copied text.

Start Neovim in your project directory. Blink completion appears as you type,
with LSP, path, snippet and buffer sources. Rust prioritizes LSP and path results,
then falls back to words from the current buffer when they have no results.
The context column shows LSP module paths when supplied, or the source for non-LSP suggestions.
`Ctrl+Space` opens completion manually. Snippet placeholders have a distinct
highlight, and the statusline shows `SELECT` while a placeholder is selected.
Backspace clears the selected placeholder and keeps you in Insert mode. Tab
accepts the highlighted suggestion or advances an active snippet. The first
completion is highlighted automatically in Insert mode and the command line,
without inserting text. Inside a snippet, select a suggestion explicitly if you
want to accept it instead of advancing the placeholder. Shift+Tab goes back a
placeholder. With no completion or snippet action, Tab moves through
leading whitespace to the first character of code or reindents a blank line
using the buffer's indentation settings. In incomplete code, the native filetype
indenter is a fallback when Tree-sitter would incorrectly return column zero.
Tab inserts normally after reaching
the code. Use Ctrl+T and Ctrl+D to adjust indentation by hand. Right moves the
cursor normally. Up and Down move the cursor when the completion menu is closed.
Blink also completes commands and arguments in the `:` prompt.
Exact matches rank first. Rust uses the source's sort text before the fuzzy
score, and other filetypes use the fuzzy score before sort text. Labels break
ties. Fuzzy matching allows zero typos and ignores recent use and nearby words.
Deprecated Rust suggestions are hidden, and completion docs show full function
signatures. Type-directed term search is disabled because the installed
rust-analyzer panics while handling completion requests in this project.
Accept a Rust LSP suggestion with Tab. This inserts the symbol and, when needed,
its use statement. Enter inserts a newline instead. For an unresolved name, Space ra can offer an
import fix.
The menu has at most 8 rows. Labels are capped at 36 columns, documentation at
60 columns by 12 rows and is shown on demand with Ctrl+Space. Signature help appears while entering function arguments and leaves completed Rust generic arguments.
Each source window has a top bar with its path relative to the nearest Git or Sapling root and, when
the language server supplies document symbols, its namespace, type and current
function. Without a repository root, the path is relative to the working directory when possible.
Long paths and symbol chains shorten to keep the filename and nearest function
visible. Terminals, Oil, quickfix and other special windows have no top bar.
Splitting/resizing keeps each window's cursor on its original line, rather than moving it to keep the screen contents fixed. Inactive splits have slightly darker backgrounds. Matching brackets use a peach
highlight, and inlay hints use muted text without a separate background.
Parameter labels are more subdued than inferred types. Rust iterator-chain hints are disabled; ordinary type and parameter hints remain enabled. The Focus palette
uses cool periwinkle keywords (normal weight), muted types, modules and
punctuation, blue functions, and neutral variables. Space uh toggles the hints for the
current buffer. Parameter-name hints stay before the Insert-mode cursor; type
hints keep their native placement. If Neovim changes its internal renderer,
the cursor adjustment falls back to the native behavior with a warning.
The global status bar shows the short mode, filename with modified or readonly
marker, diagnostic errors and warnings, file type, line and column, and file
percentage. Diagnostic counts include language server diagnostics and LLVM IR
checks from `llvm-as`.
Ctrl+S and `:w` save the current buffer. In Oil, `jk`, Ctrl+S, and `:w`
open a confirmation for pending filesystem edits. Space w saves modified named
files and leaves pending Oil changes for review in Oil. Space cf waits up to one second per
formatter and saves the result. Neovim 0.13 uses native multicursors with atomic
undo/redo: Ctrl+N selects matches, Ctrl+Up/Down adds cursors, and Esc clears
them. Native advanced commands are documented in :help multicursor. Older
Neovim versions retain vim-visual-multi and its default backslash leader.
Inline diagnostics remain stable while typing and refresh after leaving Insert mode;
`cargo check` diagnostics refresh after the save completes.

## Language support

Rust Analyzer is selected by rustup from each Rust file's project toolchain,
even when Neovim was started outside the project. rustfmt and Clippy also use rustup.
Rustaceanvim manages the single Rust language server, with `cargo check` on save,
build scripts, procedural macros, auto-import/snippet completion,
macro expansion and error explanations. Rust-src is installed for standard-library
navigation. Cargo uses normal default features rather than forcing all features.
Plain standalone Rust files keep Rust Analyzer completion and native diagnostics,
without Cargo check-on-save. This avoids Cargo script nightly-only flags on stable
Rust; ordinary Cargo projects and declared Cargo scripts retain Cargo checks.
Rust Analyzer starts indexing when entering a Rust workspace (Cargo.toml or
rust-project.json), including from an empty editor, Oil or a terminal with a
known working directory. It does not open hidden source files or create swap
files to initialize the server. Opening Rust files attaches them to that same
workspace client. Workspace symbol search (Space fw) works before opening a
source file, waits asynchronously for initial indexing, and includes functions
and other symbol kinds with up to 512 results per Rust request. Workspace search
shows the symbol kind, name and dimmed path:line in a compact dropdown. Other language
servers still attach normally to their supported source filetypes.
Telescope shows filenames first, muted directory paths, and icons from MiniIcons;
its responsive layout keeps the prompt and best matches at the top.
Per-project `rust-analyzer.json` settings can override the defaults. For example:
`{"rust-analyzer":{"cargo":{"features":["your-feature"]}}}`.
Use native `:lsp restart` from a Rust file to restart its workspace client, and
`:RustLsp` for Rust tools. Reopen Neovim after changing project toolchains so the
Rust Analyzer executable is resolved again.
Rustaceanvim is pinned to version 8 for this Neovim setup.

C and C++ use `clangd` from PATH. External tools are managed outside Neovim.
clangd uses background indexing, clang-tidy diagnostics and detailed completions.
Accepting a C/C++ completion can add the header clangd identifies for that symbol.
Lua files use `lua-language-server` (`lua_ls`) from PATH for completion, diagnostics,
navigation, and formatting with Space cf. Neovim's own config uses LuaJIT and
gets completion for the `vim` API and modules under `lua/`. Other Lua projects
can set their runtime and libraries in a project-local `.luarc.json`.
Python uses `basedpyright-langserver` from PATH for completion, diagnostics,
and navigation. When `ruff` is on PATH, it also provides linting, code actions,
and formatting with Space cf.

Rust uses Tree-sitter for syntax highlighting and structural editing, alongside
rust-analyzer's semantic highlighting. C and C++ also use locally installed
Tree-sitter parsers for highlighting. LLVM IR (`.ll`) is detected as `llvm`.
`llvm-as` checks the current buffer after each save and reports inline diagnostics.
Use `:LLVMCheck` or Space cv to check edits before saving. It reads the buffer
through standard input and creates no bitcode file. Install `llvm-as` for these checks.

Assembly files (`.s`, `.S`, `.asm`) and NASM files (`.nasm`) use Tree-sitter
after `:TSInstall asm nasm`; until then, Neovim's built-in syntax highlighting
applies. Install `asm-lsp`
with `cargo install asm-lsp` for assembly completion and navigation. Run
`:TSUpdate` to refresh installed parsers after a plugin update.

Bash, Fish, JSON/JSONC, TOML and YAML use native LSP configuration through
nvim-lspconfig and the same Blink completion, diagnostics and navigation as other
languages. Install these external servers on PATH (no automatic downloads):

| Language | Executable |
| --- | --- |
| Bash | `bash-language-server` |
| Fish | `fish-lsp` |
| JSON/JSONC | `vscode-json-language-server` |
| TOML | `tombi` |
| YAML | `yaml-language-server` |

With Node/npm installed, `npm install -g bash-language-server fish-lsp vscode-langservers-extracted yaml-language-server`.
For TOML, install [Tombi](https://github.com/tombi-toml/tombi) (for example
`uv tool install tombi`), and ensure its executable is on PATH.
Tree-sitter highlighting falls back to native syntax if a parser is missing.

## Setup

Missing declared plugins are installed automatically on first launch using
`lazy-lock.json`. Run `:TSInstall rust c cpp lua python asm nasm llvm bash fish json toml yaml` to install
parsers and queries. Reopen
source buffers to activate syntax features. Enter, `o`, and `O` use Tree-sitter
indentation when the language has an indentation query, including Rust, C, C++,
Lua, and Python. Other files use Neovim's filetype indentation. Offline launches
work once the plugins are installed. `lazy-lock.json` records installed plugin revisions. Use `:Lazy` to manage plugins and
`:checkhealth vim.lsp` to troubleshoot language servers. `:LspLog` opens the
LSP error log.

For CMake projects, configure with `cmake -S . -B build -DCMAKE_EXPORT_COMPILE_COMMANDS=ON`.
clangd recognizes `compile_commands.json` in `build/`; for other build directories,
link it into the project root. This gives clangd the actual compiler flags and
include paths. Check that the file is populated; an empty
`[]` database leaves clangd without the project's compile commands. Existing
project formatting settings apply.
For a simple project without CMake, put one compiler flag per line in
`compile_flags.txt` at the project root. A shared `.h` extension is ambiguous:
Neovim opens it as C++ by default; use `:setfiletype c` for a C header when needed.

Rust toolchain binaries are added to Neovim's PATH. In a shell, use
`source ~/.cargo/env` if Cargo is not on your PATH yet.

### Completion recording

Accepted completion menus are saved in `stdpath('state')/completion.jsonl`
(usually `~/.local/state/nvim/completion.jsonl`). Run `:CompletionLogStatus`
to see the unimported size, including batches left over from an interrupted
import. Neovim warns once per session when the log exceeds 64 MiB. It keeps
recording; it never deletes or truncates data just to enforce a size limit.

To safely import recorded events into your existing CustomComplete database
**without training or modifying model weights**, run this from that project's directory:

```sh
uv run python -c "from completition_ranker import load_database; load_database('database', refresh=True).close()"
```

The importer uses the logger's lock, transactions and deduplication to move
events into the database and clear the imported batch. Keep the database if you
want to train on those events later. Do not manually clear the raw log before
importing. Total retained training data grows as you collect more; importing
keeps the active JSONL file manageable.

### Static checks

Optional developer check: run `luacheck init.lua lua after tests` from the configuration directory.
This uses the LuaJIT standard library and Neovim global; it does not add a runtime dependency.

### Regression suite

Run the headless and interactive PTY/RPC tests with isolated swap, undo and
completion-log state:

```sh
uv run --python 3.12 --with msgpack --with pexpect python tests/run.py
```

Add `--live` to exercise real Rust, C++, Python, Lua and configuration-language servers installed
on PATH. The runner reports failed assertions even when Neovim exits with zero.

The suite also includes seeded stress tests for navigation history, Unicode
symbol positions, language-server disconnects, workspace transactions, and
editing through an attached Neovim UI. To run a longer UI sequence with a
reproducible seed:

```sh
uv run --python 3.12 --with msgpack python tests/stress_ui.py --seed 100 --steps 500
```
