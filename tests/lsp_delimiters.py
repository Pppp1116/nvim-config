#!/usr/bin/env python3
"""Actual Blink acceptance: plain function names stay plain, LSP snippets keep pairs."""
import sys
import tempfile
import time
from pathlib import Path

from stress_ui import Editor

def poll(e, condition, *args):
    deadline = time.monotonic() + 6
    while time.monotonic() < deadline:
        if e.lua("local args={...}; return (" + condition + ")", *args):
            return
        time.sleep(0.04)
    raise AssertionError((condition, e.lua("return {vim.fn.mode(),vim.api.nvim_get_current_line(),vim.fn.execute('messages')}")))

with tempfile.TemporaryDirectory(prefix="lsp-delimiters-") as directory:
    root = Path(directory)
    project = root / "project"
    project.mkdir()
    source = project / "example.py"
    source.write_text("pla\n")
    e = Editor(root)
    try:
        # Keep a real generic LSP peer instead of depending on a particular
        # installed Python language server's function snippet policy.
        e.lua("vim.lsp.enable({'basedpyright','ruff'}, false)")
        e.open(source)
        command = [sys.executable, str(Path(__file__).with_name("rust_cfg_completion.py")), "--server"]
        e.lua("""
            assert(vim.lsp.start({name='delimiter-fixture',cmd=...,
              capabilities=require('blink.cmp').get_lsp_capabilities(),
              root_dir=vim.fn.getcwd()}))
        """, command)
        poll(e, "#vim.lsp.get_clients({bufnr=0,name='delimiter-fixture'})==1")
        for prefix, label, expected in (
            ("pla", "plain_function", "plain_function"),
            ("sni", "snippet_function", "snippet_function(arg)"),
        ):
            e.lua("vim.snippet.stop(); vim.api.nvim_buf_set_lines(0,0,-1,false,{...});vim.api.nvim_win_set_cursor(0,{1,0})", prefix)
            e.keys("A")
            poll(e, "vim.fn.mode()=='i'")
            e.lua("require('blink.cmp').show({providers={'lsp'}})")
            poll(e, "require('blink.cmp').get_selected_item() and require('blink.cmp').get_selected_item().label==args[1]", label)
            e.keys("<Tab>")
            poll(e, "vim.api.nvim_get_current_line()==args[1]", expected)
            if prefix == "sni":
                poll(e, "vim.snippet.active() and vim.fn.mode()=='s'")
                e.keys("value")
                poll(e, "vim.api.nvim_get_current_line()=='snippet_function(value)'")
                e.keys("<Tab>")
                poll(e, "vim.api.nvim_win_get_cursor(0)[2]==#vim.api.nvim_get_current_line()")
            e.keys("<Esc>")
            poll(e, "vim.fn.mode()=='n'")
        print("Actual Blink LSP acceptance: plain function names and server snippets passed")
    finally:
        stderr = e.close()
    assert not any(error in stderr for error in ("E5108:", "E5113:", "Error detected")), stderr
