#!/usr/bin/env python3
"""Actual RPC UI regression for first-use selectors and preserving split cursors."""
import tempfile
import time
from pathlib import Path
from stress_ui import Editor

def poll(editor, condition, *args):
    # A new RPC round trip lets deferred startinsert/close requests actually
    # run; a nested vim.wait can hold the input-mode transition until return.
    deadline = time.monotonic() + 8
    while time.monotonic() < deadline:
        if editor.lua(f'local args={{...}}; return ({condition})', *args):
            return
        time.sleep(0.05)
    raise AssertionError((condition, editor.lua("return {mode=vim.api.nvim_get_mode().mode,ft=vim.bo.filetype,window=vim.api.nvim_get_current_win()}")))

with tempfile.TemporaryDirectory(prefix="nvim-approved-ui-") as directory:
    root = Path(directory)
    project = root / "project"
    project.mkdir()
    source = project / "source.txt"
    source.write_text("".join(f"line {i}\n" for i in range(1, 101)))
    editor = Editor(root)
    try:
        editor.open(source)
        editor.keys("93G0")
        poll(editor, "vim.api.nvim_win_get_cursor(0)[1] == 93")
        original = editor.lua("return vim.api.nvim_get_current_win()")
        editor.keys(" s")
        poll(editor, "stress_windows() == 2")
        cursor = editor.lua("return vim.api.nvim_win_get_cursor(...)", original)
        assert cursor == [93, 0], cursor
        editor.keys(":Term printf done<CR>")
        poll(editor, "vim.bo.buftype == 'terminal'")
        assert editor.lua("return vim.api.nvim_win_get_cursor(...)", original) == [93, 0]
        editor.lua("vim.api.nvim_set_current_win(...)", original)
        # Selector should be initialized by the FIRST use, not by opening Smart.
        editor.lua("""
          _G.selection_count = 0
          _G.selection_value = nil
          vim.ui.select({'one','two'}, {prompt='First selection'}, function(item)
            selection_count = selection_count + 1
            selection_value = item
          end)
        """)
        poll(editor, "vim.bo.filetype == 'snacks_picker_input' and require('snacks').picker.get({source='select'})[1] ~= nil")
        old_picker_win = editor.lua("return vim.api.nvim_get_current_win()")
        editor.keys("<Esc>")
        poll(editor, "vim.api.nvim_get_current_win() == args[1] and selection_count == 1 and selection_value == nil and not vim.api.nvim_win_is_valid(args[2])", original, old_picker_win)
        assert editor.lua("return #require('snacks').picker.get({source='select'}) == 0")
        editor.lua("""
          vim.ui.select({'one','two'}, {prompt='Choose'}, function(item)
            selection_count = selection_count + 1
            selection_value = item
          end)
        """)
        poll(editor, "vim.bo.filetype == 'snacks_picker_input' and vim.fn.mode() == 'i' and require('snacks').picker.get({source='select'})[1] and require('snacks').picker.get({source='select'})[1]:current()")
        editor.keys("two")
        poll(editor, "require('snacks').picker.get({source='select'})[1] and require('snacks').picker.get({source='select'})[1]:current() and require('snacks').picker.get({source='select'})[1]:current().item == 'two'")
        editor.keys("<CR>")
        poll(editor, "selection_count == 2 and selection_value == 'two' and vim.api.nvim_get_current_win() == args[1]", original)
        assert editor.lua("return #stress_errors == 0"), editor.lua("return stress_errors")
    finally:
        stderr = editor.close()
    assert not any(e in stderr for e in ("E5108:", "E5113:", "Error detected")), stderr
    print("Source cursor retained through terminal split; first-use Snacks selection and single Esc passed")
