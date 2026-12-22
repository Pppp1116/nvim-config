# Neovim for Rust, C, C++, Lua, Python and assembly

The leader key is Space. The Catppuccin Mocha theme matches Kitty. Type `jk` to
return to Normal mode from Insert mode or a selected snippet placeholder and
save the current file. Escape returns to Normal mode without saving.
Use Ctrl+S to save the current buffer, Space w to save modified files,
and Space cf to format and save the current file.

## Shortcuts

| Key | Action |
| --- | --- |
| Space Space | Oil file browser with file-type and named-folder icons (`-` goes to parent inside Oil) |
| Space rn (Oil) | Stage a rename for the selected file or folder |
| `jk` (Oil) | Review and save pending filesystem edits |
| Space ff | Find files by name |
| Space fg / fb | Search project / switch buffers |
| ]b / [b | Next / previous listed buffer |
| Space w | Save all modified files |
| Ctrl+S | Save the current buffer. In Oil, review pending file operations. |
| Space y or Space Y | Copy a motion or selection, or the current line, to the system clipboard |
| Space p / P | Paste from the system clipboard after / before the cursor |
| gd / grr / K | Open link or go to definition / references / documentation |
| Space o / i | Go backward / forward in Neovim’s jumplist |
| Ctrl+L / Ctrl+O / Space O | Go backward through file switches and definition jumps |
| Space I | Go forward through file switches and definition jumps |
| gri / grt | Implementation / type definition |
| Space fs / fw | Document / workspace symbols (`fr` is reserved for project search and replace) |
| Space rn / ra | Rename symbol and save affected files / code action |
| Space br / tt (Rust) | Rust run targets / tests |
| Space rm / xe (Rust) | Expand Rust macro / explain Rust error |
| Space ch (C/C++) | Switch between source and header with clangd |
| Space cv (LLVM IR) | Validate current buffer with `llvm-as` |
| Space uh | Toggle inferred type and parameter hints (enabled by default) |
| Space cf | Format and save the current file |
| Space xd / xq | Diagnostic popup / diagnostic list |
| Space xw | Toggle warning text, signs, and underlines in the editor. Warnings stay in the diagnostic list and popup. |
| Space xt | Toggle all diagnostics, including inline messages, signs, underlines, and status bar counts |
| ]d / [d | Next / previous diagnostic |
| Ctrl+Space | Open completion |
| Down / Up or Ctrl+J / Ctrl+K | Next / previous completion suggestion |
| Ctrl+D / Ctrl+U | Scroll completion documentation down / up |
| Tab (Insert mode) | Accept a completion, advance a snippet, or move to or apply indentation |
| Ctrl+E | Dismiss completion |
| Ctrl+J / Ctrl+K in Telescope | Next / previous result |
| Ctrl+D / Ctrl+U in Telescope | Scroll the preview down / up |
| Ctrl+E / Esc in Telescope | Close the picker |
| Enter in Telescope | Open the selected result |
| Ctrl+D / Ctrl+U with documentation or diagnostics open | Scroll the popup from the editor |
| Esc with documentation or diagnostics open | Close the popup and return to the editor |
| Enter | Accept a selected suggestion, expand a pair, or insert an indented newline |
| Ctrl+I / Ctrl+K / Ctrl+J (Normal mode) | Focus the split above / below / left, including from Oil |
| Ctrl+W then `l` | Focus the right split |
| Space v / s | Split vertically / horizontally |
| Space q / = | Close the current window / equalize split sizes |
| `:term` | Open the interactive Fish terminal |
| `jk` or Ctrl+\ then Ctrl+N (terminal) | Enter Normal mode to navigate terminal output |
| Ctrl+R then `"` (terminal) | Paste the unnamed register. Use a register name such as `a` to paste from it. |
| Ctrl+D at an empty shell prompt | Exit the shell |
| Ctrl+N (normal/visual) | Select word / add next occurrence for multicursor editing |
| Ctrl+Up / Ctrl+Down | Add cursor above / below |
| Space gg / gb / gl / gc | Git status / branches / commit log / commit |
| Space gf | Full-file Git blame view (close with `q`) |
| Space gu | Toggle Gitsigns |
| Space gi | Toggle concise inline Git blame for the current line (off by default) |
| ]h / [h | Next / previous Git hunk |
| Space gs / gp / gh | Stage hunk / preview hunk / blame current line |
| Space gd | Diff the current file against the Git index with Gitsigns |
| Space bb / bc / bs | Build or repeat / set build command / stop build |
| Space tt / tr | Run current LLVM lit test / repeat; in Rust files, choose or repeat a Nextest test |
| Space td / tc (Rust) | Debug a selected Nextest test using GDB DAP / record it with rr |
| Space tp / tg / ts (Rust) | Replay a recorded test / interactive GDB / trace failed I/O with strace |
| Space bo, ]q / [q | Open quickfix, next / previous build error |
| gd in quickfix or terminal Normal mode | Open the source line from compiler output |
| Space db / dc / dt | Breakpoint / debug continue / terminate |
| Space dn / di / do | Debug step over / into / out |
| Space dr / dv / dh | Debug console / variables / value under cursor |

## Navigation and structural editing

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
| ]s / [s | Next / previous statement start |
| ]S / [S | Next / previous statement end |
| ]e / [e | Next / previous spelling issue, including rare or regional words |
| ]E / [E | Next / previous misspelling |
| aa / ia | Around / inside a parameter or argument. Try `daa` to delete, `cia` to change its contents, or `vaa` to select. |
| a= / i= | Entire assignment / right-hand side. Use `va=` to select the assignment or `ci=` to replace its value. |
| aF / iF | Around a function definition / inside its body |
| af / if | Around a function call / inside its argument list |
| an / in | Around / inside the next text object. Follow with an object key, as in `vina`. |
| al / il | Around / inside the previous text object. Follow with an object key, as in `vila`. |

Flash and bracket motions work in Normal, Visual and operator-pending modes.
Ctrl+L, Ctrl+O and Space O go backward through the session history of file
switches and definition jumps. Space I goes forward. In-file motions, edit
locations and special buffers do not add history stops. A new file switch or
definition jump clears its forward history. Space o and Space i use the native
jumplist.
On a qualified path separator, `gd` uses the nearest identifier on the same
line, preferring the right-hand symbol in a tie.
Tab also advances the jumplist in Normal mode. Ctrl+I requires a terminal that
sends distinct key codes for Ctrl+I and Tab, such as Kitty with its keyboard
protocol enabled by Neovim.
Structural motions and assignment objects use Tree-sitter captures in Rust, C,
C++, Lua and Python. Type motions apply to Rust, C, C++ and Python.
Lowercase letters target starts and uppercase letters target ends. `[` moves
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
the following comma when present, or the preceding comma for the last item.
`an` and `in` use mini.ai's next-object behavior. Use `Space J` for incremental
syntax selection. See `:help MiniAi-builtin-textobjects` for the other default objects.
Flash highlights matches for `f`, `F`, `t`, and `T` on the current line.

The current search match uses bold dark text on yellow. Other matches use
yellow text on a muted background. Trailing spaces and tabs have a red
underline, and splits use brighter separators.

## Build and test

Rust test discovery uses `cargo nextest list` and offers the binary ID and full test name, so similarly named tests stay separate. Use `:RustTest [name]`, `:RustTestDebug [name]`, `:RustTestRecord [name]`, `:RustTestGdb [name]`, `:RustTestStrace [name]`, and `:RustTestReplay [trace]`. `:RustTestRepeat` rediscovers the previous test before running its last action. `:RustTestDebug` retains Nextest's test environment while using Neovim's existing GDB DAP interface. Terminal actions use a horizontal output pane and save rr traces for replay even when the selected test fails. The original `:RustLsp testables` command is still available.

Rust GDB loads a read-only printer from `~/.config/gdb/rust_dev.py` for
`PathBuf`, borrowed `Path` and `OsStr` values, and common Linux I/O error
representations. It displays the type of arbitrary erased errors when debug
symbols identify it. GDB and rr helpers request full debug information for
Rust builds unless the environment already sets a profile override.

For a failed Rust `unwrap()` in rr replay, enter `rust-unwrap`, then `continue`. Use `rr-origin FUNCTION` to reverse to a known error-producing operation and show its call stack. For a missing file on Linux, `:RustTestStrace` can identify the failed syscall, followed by `rr-origin __libc_open64` (or `rr-origin std::sys::fs::unix::File::open_c`). `rr` does not support GDB syscall catchpoints during replay. For errors that never involve a syscall, reverse-step through the Rust call chain or watch the error's storage.

Builds save modified named files, run asynchronously from the build root, and fill
quickfix with compiler output. Defaults are `cargo build --message-format=short`,
`cmake --build build` (when configured), or `make`. Use `:Build your command` or
Space bc to override. Space bb repeats that build root's last command for this session.
The Git root is used as the project root. A build file or configured `build/` at
that root takes precedence over nested build files. LLVM's `llvm/CMakeLists.txt`
also selects the repository root. Otherwise, the nearest build file sets the build root.

`:Test path/to/test.ll` runs a specific LLVM lit test. `:TestRepeat` repeats the
last lit command for the project. Space tt tests the current file; Space tr repeats
the last lit test. Lit runs from the Git root using `build/bin/llvm-lit` or
`llvm-lit` on PATH. Build and test commands share quickfix and `:BuildStop`.

Successful builds clear old errors. Custom commands must emit compiler-style
`file:line:column: message` output or another format supported by `errorformat`.
Press `gd` on an HTTP or HTTPS link to open it in your default browser. Markdown
file links open relative to the Markdown file, with `#L20` and `#L20-L32`
fragments jumping to line 20. In a Neovim terminal buffer, press `jk` to enter
Normal mode first. In quickfix and terminal output, `gd` also jumps from
compiler diagnostics to their source lines. Relative terminal paths use the
shell's current directory, including
after `cd`.

## Editing and completion

Persistent undo and crash-recovery swap files live in Neovim's state directory.
Run `nvim -r path/to/file` to recover unsaved edits after a crash. Unmodified
buffers reload after external changes, including branch switches. Checks run on
focus and terminal exit. Use `:term` for an interactive Fish terminal and
Ctrl+D at an empty prompt to exit the shell. Press `jk` to inspect terminal
output in Normal mode. Ctrl+\ followed by Ctrl+N is the native fallback.
Escape goes to the terminal program. Neovim's shell commands and the full
`:terminal` command use POSIX sh.
Ordinary yanks, deletes, and changes use Vim's internal registers.
In Terminal mode, press Ctrl+R followed by a register name to paste it at the
prompt. Use `"` for the unnamed register or `+` / `*` to explicitly paste from
the system clipboard. Register paste joins multiple lines with spaces and
omits trailing line breaks, so the shell waits for you to press Enter.
Ctrl+R alone reaches Fish after a 150 ms chord timeout. Insert, Select and Terminal mode use this short timeout; Normal mode retains 400 ms for leader mappings.

Start Neovim in your project directory. Blink completion appears as you type,
with LSP, path, snippet and buffer sources. Rust prioritizes LSP and path results,
then falls back to words from the current buffer when they have no results.
The source column distinguishes LSP suggestions from paths or buffer words.
`Ctrl+Space` opens completion manually. Snippet placeholders have a distinct
highlight, and the statusline shows `SELECT` while a placeholder is selected.
Backspace clears the selected placeholder and keeps you in Insert mode. Tab
accepts a selected suggestion or advances an active snippet. Outside a snippet,
Tab accepts the first visible suggestion when none is selected. Shift+Tab goes
back a placeholder. With no completion or snippet action, Tab moves through
leading whitespace to the first character of code or reindents a blank line
using the buffer's indentation settings. Tab inserts normally after reaching
the code. Use Ctrl+T and Ctrl+D to adjust indentation by hand. Right moves the
cursor normally. Up and Down move the cursor when the completion menu is closed.
Blink also completes commands and arguments in the `:` prompt.
Exact matches rank first. Language completion uses Blink's fuzzy score before
the language server's sort text, with a nearby-word boost and one typo allowed
per four typed characters. Rust additionally combines the fuzzy score with a
smaller rust-analyzer relevance bonus. Command-line and special-buffer
completion keep strict matching. Recent use is disabled for all files.
Deprecated Rust suggestions are hidden, and completion docs show full function
signatures. Type-directed term search is disabled because the installed
rust-analyzer panics while handling completion requests in this project.
Accept a Rust LSP suggestion with Tab, or select it and press Enter. This inserts
the symbol and its use statement. For an unresolved name, Space ra can offer an
import fix.
The menu has at most 8 rows. Labels are capped at 36 columns, documentation at
60 columns by 12 rows. Signature help appears while entering function arguments.
Each source window has a top bar with its path relative to the Git root and, when
the language server supplies document symbols, its namespace, type and current
function. Without Git, the path is relative to the working directory when possible.
Long paths and symbol chains shorten to keep the filename and nearest function
visible. Terminals, Oil, quickfix and other special windows have no top bar.
Inactive splits have slightly darker backgrounds. Matching brackets use a peach
highlight, and inlay hints use muted text. Space uh toggles the hints for the
current buffer.
The global status bar shows the short mode, Git branch, filename with modified or
readonly marker, Git added/changed/deleted counts, diagnostic errors and warnings,
file type, line and column, and file percentage. Git counts appear at widths of at
least 100 columns; branch and file type appear at 80 columns. Diagnostic counts
include language server diagnostics and LLVM IR checks from `llvm-as`.
Inline blame, when toggled on, appears after a short pause as author, relative
date and commit summary at the end of the current line.
Ctrl+S and `:w` save the current buffer. In Oil, `jk`, Ctrl+S, and `:w`
open a confirmation for pending filesystem edits. Space w saves modified named
files and leaves pending Oil changes for review in Oil. Space cf waits up to one second per
formatter and saves the result. Visual Multi uses its default backslash leader.
Esc exits multicursor mode.
Inline diagnostics stay visible and refresh while you type;
`cargo check` diagnostics refresh after the save completes.

## Language support

Rust Analyzer is selected by rustup from each Rust file's project toolchain,
even when Neovim was started outside the project. rustfmt and Clippy also use rustup.
Rustaceanvim manages the single Rust language server, with `cargo check` on save,
build scripts, procedural macros, auto-import/snippet completion, run/test targets,
macro expansion and error explanations. Rust-src is installed for standard-library
navigation. Cargo uses normal default features rather than forcing all features.
Per-project `rust-analyzer.json` settings can override the defaults. For example:
`{"rust-analyzer":{"cargo":{"features":["your-feature"]}}}`.
Use `:RustAnalyzer restart` after changing toolchains and `:RustLsp` for Rust tools.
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

## Setup and debugging

Run `:Lazy install` once to download declared plugins and
`:TSInstall rust c cpp lua python asm nasm llvm` to install parsers and queries. Reopen
source buffers to activate syntax features. Enter, `o`, and `O` use Tree-sitter
indentation when the language has an indentation query, including Rust, C, C++,
Lua, and Python. Other files use Neovim's filetype indentation. Missing plugins are not
downloaded automatically at startup, so offline launches work. `lazy-lock.json`
records installed plugin revisions. Use `:Lazy` to manage plugins and
`:checkhealth vim.lsp` to troubleshoot language servers. `:LspLog` opens the
LSP error log.

Debugging uses nvim-dap with `rust-gdb` for Rust and the system `lldb-dap` for
C, C++, and assembly. Keep `rust-gdb` and GDB on PATH for Rust; install the `lldb`
package on Fedora and keep `lldb-dap` on PATH for the other languages. Loading the
debugger does not trigger downloads. Build with debug symbols (Cargo's default
debug build or CMake Debug), set a breakpoint with Space db, then press Space dc
and select the executable path.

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
