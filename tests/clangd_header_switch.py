#!/usr/bin/env python3
"""Exercise Space ch against real clangd, including literal paths and stale replies."""
from pathlib import Path
import shutil
import tempfile
import time
from stress_ui import Editor

def poll(editor, condition, *args, timeout=8):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if editor.lua(f'local args={{...}}; return ({condition})', *args):
            return
        time.sleep(0.05)
    raise AssertionError((condition, editor.current(), editor.lua("return vim.fn.execute('messages')")))

if not shutil.which("clangd"):
    print("SKIP: clangd is unavailable")
else:
    with tempfile.TemporaryDirectory(prefix="nvim-clangd-switch-") as directory:
        root = Path(directory)
        project = root / "project"
        folder = project / "literal # % name"
        folder.mkdir(parents=True)
        (project / "compile_flags.txt").write_text("-std=c11\n")
        source, header = folder / "store.c", folder / "store.h"
        header.write_text("#pragma once\nint total(int x, int y);\n")
        source.write_text('#include "store.h"\nint total(int x, int y) { return x + y; }\n'
                          'int main(void) { return total(2, 3) != 5; }\n')
        editor = Editor(root)
        try:
            editor.open(source)
            poll(editor, "#vim.lsp.get_clients({bufnr=0,name='clangd'})==1", timeout=30)
            editor.keys("3G0")
            poll(editor, "vim.fn.line('.')==3")
            editor.keys(" ch")
            poll(editor, "vim.api.nvim_buf_get_name(0)==args[1]", str(header))
            assert editor.lua("return vim.api.nvim_get_current_line()") == "#pragma once"
            poll(editor, "#vim.lsp.get_clients({bufnr=0,name='clangd'})==1")
            editor.keys("GA // unsaved<Esc>")
            poll(editor, "vim.bo.modified")
            editor.keys("<C-o>")
            poll(editor, "vim.api.nvim_buf_get_name(0)==args[1] and vim.fn.line('.')==3", str(source))
            editor.keys("<Tab>")
            poll(editor, "vim.api.nvim_buf_get_name(0)==args[1] and vim.bo.modified", str(header))
            assert editor.lua("return vim.api.nvim_get_current_line()").endswith("// unsaved")
            editor.keys(" ch")
            poll(editor, "vim.api.nvim_buf_get_name(0)==args[1]", str(source))
            # Create an actual terminal, keep it alive and move back to source.
            code_win = editor.lua("return vim.api.nvim_get_current_win()")
            editor.keys(" s")
            poll(editor, "stress_windows()==2")
            editor.keys(":Term sh<CR>")
            poll(editor, "vim.bo.buftype=='terminal' and vim.fn.mode()=='t'")
            term_win, term_buf, job = editor.lua("return {vim.api.nvim_get_current_win(),vim.api.nvim_get_current_buf(),vim.b.terminal_job_id}")
            editor.keys("printf retained-output<CR>")
            poll(editor, "table.concat(vim.api.nvim_buf_get_lines(0,0,-1,false),' '):find('retained-output',1,true)~=nil")
            editor.keys("jk")
            poll(editor, "vim.fn.mode()=='n'")
            editor.lua("vim.api.nvim_set_current_win(...)", code_win)
            # Delay delivery of a genuine server response, then change windows.
            # No fake location is supplied.
            editor.lua("""
                local c=vim.lsp.get_clients({bufnr=0,name='clangd'})[1]
                local request=c.request
                _G.header_reply_received=false
                _G.header_reply_delivered=false
                c.request=function(self,method,params,handler,buf)
                  if method~='textDocument/switchSourceHeader' then return request(self,method,params,handler,buf) end
                  return request(self,method,params,function(...)
                    local response={...}
                    header_reply_received=true
                    vim.defer_fn(function()
                      header_reply_delivered=true
                      handler(unpack(response,1,4))
                    end,800)
                  end,buf)
                end
            """)
            editor.keys(" ch")
            poll(editor, "header_reply_received")
            editor.lua("vim.api.nvim_set_current_win(...)", term_win)
            poll(editor, "header_reply_delivered")
            assert editor.lua("return vim.api.nvim_get_current_win()== (...)", term_win)
            assert editor.lua("local w,b,j=...; return vim.api.nvim_win_get_buf(w)==b and vim.b[b].terminal_job_id==j and vim.fn.jobwait({j},0)[1]==-1", term_win, term_buf, job)
            assert editor.lua("return table.concat(vim.api.nvim_buf_get_lines(...,0,-1,false),' '):find('retained-output',1,true)~=nil", term_buf)
            assert header.read_text().endswith("int total(int x, int y);\n")
            assert editor.lua("return #stress_errors==0"), editor.lua("return stress_errors")
        finally:
            stderr = editor.close()
        assert not any(error in stderr for error in ("E5108:", "E5113:", "Error detected")), stderr
        print("Real clangd literal source/header switch, dirty buffer, history and delayed terminal safety passed")
