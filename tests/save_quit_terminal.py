#!/usr/bin/env python3
"""Exercise terminal-safe Ctrl+Z, including cancellation and unsaved buffers."""
import tempfile
from pathlib import Path
from stress_ui import Editor

def start(root):
    project = root / "project"
    project.mkdir()
    first = project / "first.txt"
    first.write_text("original\n")
    editor = Editor(root)
    editor.open(first)
    editor.keys("A changed<Esc>")
    editor.wait("vim.bo.modified")
    original = editor.lua("return vim.api.nvim_get_current_win()")
    editor.keys(" s:Term sleep 90<CR>")
    editor.wait("vim.bo.buftype == 'terminal' and vim.b.terminal_job_id ~= nil")
    if editor.lua("return vim.fn.mode()") != 't':
        editor.lua('vim.cmd.startinsert()')
    editor.wait("vim.fn.mode() == 't'")
    job = editor.lua("return vim.b.terminal_job_id")
    editor.keys("jk")
    editor.wait("vim.api.nvim_get_mode().mode == 'nt'")
    editor.keys("<C-w>k")
    editor.wait("vim.api.nvim_get_current_win() == args[1]", original)
    return editor, first, job, original

def prompt(editor):
    editor.keys("<C-z>")
    editor.wait("vim.bo.filetype == 'snacks_picker_input' and vim.fn.mode() == 'i' and require('snacks').picker.get({source='select'})[1] ~= nil")
    editor.wait("require('snacks').picker.get({source='select'})[1]:current() and require('snacks').picker.get({source='select'})[1]:current().item == 'Keep editing'")

def choose_end(editor):
    editor.keys("End terminal jobs")
    editor.wait("require('snacks').picker.get({source='select'})[1] and require('snacks').picker.get({source='select'})[1]:current() and require('snacks').picker.get({source='select'})[1]:current().item == 'End terminal jobs and quit'")
    editor.keys("<CR>")

with tempfile.TemporaryDirectory(prefix="nvim-terminal-quit-") as directory:
    root = Path(directory)
    canceled = root / "cancel"
    canceled.mkdir()
    editor, first, job, original = start(canceled)
    try:
        prompt(editor)
        editor.keys("<Esc>")
        editor.wait("vim.api.nvim_get_current_win() == args[1] and #require('snacks').picker.get({source='select'}) == 0", original)
        assert editor.lua("return vim.fn.jobwait({...},0)[1] == -1", job), "cancel killed the job"
        # Inject an unsaved unnamed buffer while the async prompt is visible.
        prompt(editor)
        editor.lua("""
          _G.unsaved = vim.api.nvim_create_buf(true, false)
          vim.api.nvim_buf_set_lines(unsaved, 0, -1, false, {'unique unsaved content'})
        """)
        choose_end(editor)
        editor.wait("#require('snacks').picker.get({source='select'}) == 0")
        assert editor.lua("return vim.api.nvim_buf_get_lines(unsaved,0,1,false)[1] == 'unique unsaved content' and vim.bo[unsaved].modified")
        assert editor.lua("return vim.fn.jobwait({...},0)[1] == -1", job)
        editor.lua("vim.api.nvim_buf_delete(unsaved,{force=true})")
        # New jobs after confirmation request are outside that approval.
        prompt(editor)
        new_job = editor.lua("""
          _G.extra_terminal = vim.api.nvim_create_buf(false, false)
          return vim.api.nvim_buf_call(extra_terminal, function()
            return vim.fn.jobstart({'sh','-c','sleep 90'}, {term=true})
          end)
        """)
        assert new_job > 0
        choose_end(editor)
        editor.wait("#require('snacks').picker.get({source='select'}) == 0")
        assert editor.lua("return vim.fn.jobwait({...},0)[1] == -1", new_job), "new job killed"
        assert editor.lua("return vim.fn.jobwait({...},0)[1] == -1", job), "original job killed"
    finally:
        editor.close()
    approved = root / "confirm"
    approved.mkdir()
    editor, first, job, original = start(approved)
    try:
        prompt(editor)
        choose_end(editor)
        try:
            editor.lua("return true")
        except (RuntimeError, BrokenPipeError):
            pass
        editor.proc.wait(timeout=10)
        assert editor.proc.returncode == 0
        assert first.read_text() == "original changed\n"
    finally:
        editor.close()
    print("Terminal quit: cancel, unsaved buffer, new-job protection, explicit successful quit passed")
