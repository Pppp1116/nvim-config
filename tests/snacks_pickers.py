#!/usr/bin/env python3
"""Exercise the actual Snacks mappings, selection, history and project discovery."""
import os
from pathlib import Path
import tempfile

from stress_ui import Editor


def run():
    with tempfile.TemporaryDirectory(prefix="nvim-snacks-") as directory:
        root = Path(directory)
        project = root / "project"
        project.mkdir()
        source = project / "source.txt"
        source.write_text("source\nsecond\n")
        target = project / "target.txt"
        target.write_text("target\n")
        other = root / "outside.txt"
        other.write_text("outside\n")
        home = root / "home"
        projects = home / "Desktop" / "Projects"
        markers = {"sapling": ".sl", "git": ".git", "rust": "Cargo.toml",
                   "cpp": "CMakeLists.txt", "python": "pyproject.toml"}
        for name, marker in markers.items():
            path = projects / name
            path.mkdir(parents=True)
            (path / marker).touch()
            (path / "project.txt").write_text(name + "\n")

        # Keep test projects completely separate from the user's home.
        old_home = os.environ.get("HOME")
        os.environ["HOME"] = str(home)
        try:
            editor = Editor(root)
        finally:
            if old_home is None:
                os.environ.pop("HOME", None)
            else:
                os.environ["HOME"] = old_home
        stderr = ""
        try:
            editor.open(other)
            editor.open(source)
            editor.lua("vim.api.nvim_win_set_cursor(0, {2,0})")
            editor.lua("vim.api.nvim_buf_set_lines(0,0,1,false,{'unsaved source'})")
            editor.lua("_G.get_picker = function(source) return require('snacks').picker.get({source=source})[1] end")
            editor.lua("_G.get_file_picker = function() return get_picker('explorer') or get_picker('smart') end")
            editor.lua("""
                _G.editor_palette = function()
                  local result = { colors_name = vim.g.colors_name }
                  for _, name in ipairs({ 'Normal', 'NormalNC', '@keyword', '@type', '@function',
                      '@comment', 'LspInlayHint', 'DiagnosticVirtualTextError' }) do
                    result[name] = vim.api.nvim_get_hl(0, { name = name, link = false })
                  end
                  return result
                end
                _G.original_palette = editor_palette()
                assert(original_palette.colors_name == 'catppuccin-mocha')
                assert(original_palette.Normal.bg == 0x1b1d25 and original_palette['@keyword'].fg == 0x9cace7)
            """)
            editor.keys("  ")
            editor.wait("get_file_picker() ~= nil and #get_file_picker():items() >= 2")
            editor.lua("""
                local items = get_file_picker():items()
                local names = {}
                for _, item in ipairs(items) do
                  names[vim.fn.fnamemodify(require('snacks').picker.util.path(item), ':p')] = true
                end
                local source, target, other = ...
                assert(names[source] and names[target] and not names[other], vim.inspect(names))
            """, str(source), str(target), str(other))
            editor.keys("target")
            editor.wait("get_file_picker():current() and get_file_picker():current().file:find('target.txt',1,true) ~= nil")
            # File preview must not load a normal file or create its swap.
            editor.lua("assert(vim.fn.bufnr(...) == -1 or not vim.api.nvim_buf_is_loaded(vim.fn.bufnr(...)))", str(target))
            editor.keys("<CR>")
            editor.wait("vim.api.nvim_buf_get_name(0) == args[1] and vim.api.nvim_get_mode().mode == 'n'", str(target))
            editor.keys("<C-o>")
            editor.wait("vim.api.nvim_buf_get_name(0) == args[1] and vim.bo.modified and vim.api.nvim_get_current_line() == 'second'", str(source))
            editor.keys("<C-i>")
            editor.wait("vim.api.nvim_buf_get_name(0) == args[1]", str(target))
            editor.keys(" fe")
            editor.wait("vim.bo.filetype == 'oil' and vim.bo.modifiable and not vim.b.oil_rendering")
            editor.keys(" ff")
            editor.wait("vim.bo.filetype == 'TelescopePrompt'")
            editor.keys("<Esc>")
            editor.wait("vim.bo.filetype == 'oil' and vim.api.nvim_get_mode().mode == 'n'")

            editor.keys(" fp")
            editor.wait("get_picker('projects') ~= nil and #get_picker('projects'):items() >= 5")
            found = editor.lua("""
                local result = {}
                for _, item in ipairs(get_picker('projects'):items()) do
                  table.insert(result, vim.fn.fnamemodify(item.file, ':t'))
                end
                return result
            """)
            assert set(markers).issubset(found), found
            editor.keys("sapling")
            editor.wait("get_picker('projects'):current() and get_picker('projects'):current().file:find('sapling',1,true) ~= nil")
            editor.keys("<CR>")
            editor.wait("vim.fn.getcwd() == args[1] and get_picker('files') ~= nil", str(projects / "sapling"))
            editor.wait("#get_picker('files'):items() > 0")
            editor.keys("project.txt")
            editor.wait("get_picker('files'):current() and get_picker('files'):current().file:find('project.txt',1,true) ~= nil")
            editor.keys("<CR>")
            editor.wait("vim.api.nvim_buf_get_name(0) == args[1] and vim.api.nvim_get_mode().mode == 'n'", str(projects / "sapling" / "project.txt"))
            editor.lua("assert(vim.deep_equal(original_palette, editor_palette()), 'picker changed the editor palette')")
            assert editor.lua("return #stress_errors == 0"), editor.lua("return stress_errors")
        finally:
            stderr = editor.close()
            if stderr:
                print(stderr)
        assert not any(e in stderr for e in ("E5108:", "E5113:", "Error detected"))
        print("Snacks file selection, project scope, history, safe preview, Oil/Telescope and five project markers passed")


if __name__ == "__main__":
    run()
