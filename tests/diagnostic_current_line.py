#!/usr/bin/env python3
"""Actual UI input: current-line diagnostics follow the cursor after idle."""
from pathlib import Path
import tempfile
import time

from stress_ui import Editor

def poll(e, condition, *args, timeout=5):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if e.lua("local args={...}; return (" + condition + ")", *args):
            return
        time.sleep(0.06)
    raise AssertionError((condition, e.lua("return {vim.fn.mode(),vim.fn.line('.'),preview_marks(),vim.fn.execute('messages')}")))

with tempfile.TemporaryDirectory(prefix="diagnostic-current-line-") as directory:
    root = Path(directory)
    project = root / "project"
    project.mkdir()
    source = project / "example.txt"
    source.write_text("first\nsecond\nthird\n")
    e = Editor(root)
    try:
        e.open(source)
        e.lua("""
          local ns=vim.api.nvim_create_namespace('current-line-ui')
          vim.diagnostic.set(ns,0,{
            {lnum=0,col=0,severity=1,message='first error'},
            {lnum=1,col=0,severity=2,message='second warning'},
          })
          function _G.preview_marks()
            local out={text={},sign={}}
            for _,mark in ipairs(vim.api.nvim_buf_get_extmarks(0,-1,0,-1,{details=true})) do
              if mark[4].virt_text then
                for _,part in ipairs(mark[4].virt_text) do
                  if part[1]:find('first error',1,true) or part[1]:find('second warning',1,true) then
                    out.text[#out.text+1]=mark[2]
                  end
                end
              elseif mark[4].sign_text then out.sign[#out.sign+1]=mark[2] end
            end
            table.sort(out.text);table.sort(out.sign)
            return out
          end
        """)
        poll(e,"vim.deep_equal(preview_marks(),{text={0},sign={0,1}})")
        e.keys("j")
        poll(e,"vim.deep_equal(preview_marks(),{text={1},sign={0,1}})")
        e.keys("j")
        poll(e,"vim.deep_equal(preview_marks(),{text={},sign={0,1}})")
        e.keys("gg")
        poll(e,"vim.deep_equal(preview_marks(),{text={0},sign={0,1}})")
        # Native split focus, including two windows on the same buffer.
        e.keys(" s")
        poll(e,"stress_windows()==2")
        e.keys("j")
        poll(e,"vim.deep_equal(preview_marks(),{text={1},sign={0,1}})")
        e.keys("<C-w>k")
        poll(e,"vim.fn.line('.')==1 and vim.deep_equal(preview_marks(),{text={0},sign={0,1}})")
        assert e.lua("return #vim.diagnostic.get(0)==2")
        print("Actual UI cursor moves and split focus retain signs and show current-line messages")
    finally:
        stderr = e.close()
    assert not any(error in stderr for error in ("E5108:", "E5113:", "Error detected")), stderr
