#!/usr/bin/env python3
"""Space xd uses actual compiler text when available and native fallback otherwise."""
import tempfile
import json
import re
import shutil
import subprocess
from pathlib import Path
from stress_ui import Editor

# rustc's SGR style and Unicode byte offsets, independent of Rust installation.
RENDERED = (
    "\x1b[0m\x1b[1m\x1b[38;5;9merror[E0308]\x1b[0m: mismatched types\n"
    " --> fixture.rs:2:22\n"
    "  |\n"
    "2 |     let width: u32 = bytes[0];\n"
    "  |                ---   \x1b[91m^^^^^^^^ expected `u32`, found `u8`\x1b[0m\n"
    "  |                expected due to this\n"
    "help: you can convert a `u8` to a `u32`\n"
    "  |     let width: u32 = bytes[0]\x1b[32m.into()\x1b[0m;\n"
    "  |                              +++++++\n"
)
P = "vim.b.lsp_floating_preview"
def run():
    with tempfile.TemporaryDirectory(prefix="diagnostic-popup-") as tmp:
        root=Path(tmp); project=root/"project"; project.mkdir()
        file=project/"fixture.rs"
        file.write_text("fn main() {\n    let width: u32 = bytes[0];\n    let y = 0;\n}\n")
        editor=Editor(root)
        try:
            editor.open(file)
            editor.lua("""
                _G.diag_ns=vim.api.nvim_create_namespace('compiler-popup-fixture')
                _G.make_diag=function(rendered,source,message,code,row,col,finish)
                  return {lnum=row,col=col,end_lnum=row,end_col=finish,source=source,
                    message=message,code=code,severity=vim.diagnostic.severity.ERROR,
                    user_data={lsp={data={rendered=rendered}}}}
                end
                _G.set_diag=function(ds) vim.diagnostic.set(diag_ns,0,ds) end
                _G.popup=function() return vim.b.lsp_floating_preview end
                _G.contents=function()
                  return table.concat(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(popup()),0,-1,false),string.char(10))
                end
                _G.window=vim.api.nvim_get_current_win()
                _G.source=vim.api.nvim_get_current_buf()
                _G.terms=0
                vim.api.nvim_create_autocmd('TermOpen',{callback=function() terms=terms+1 end})
            """)
            editor.lua("""
                local rendered=...
                local rust=make_diag(rendered,'rustc','mismatched types\\nexpected `u32`, found `u8`','E0308',1,21,29)
                local rust2=make_diag(rendered,'rustc','second span','E0308',1,25,29)
                local ra=make_diag(nil,'rust-analyzer','expected u32, found u8','E0308',1,21,29)
                local warn=make_diag(nil,'other-lsp','independent warning','W1',1,0,3)
                warn.severity=vim.diagnostic.severity.WARN
                local unrelated=make_diag(nil,'other-lsp','not on this line','E2',2,0,4)
                set_diag({rust, rust2, ra, warn, unrelated})
                vim.api.nvim_win_set_cursor(0,{2,21})
            """,RENDERED)
            editor.keys(" xd")
            editor.wait(P+" and vim.api.nvim_win_is_valid("+P+")")
            content=editor.lua("return contents()")
            assert content.count("error[E0308]")==1 and "help: you can convert" in content and ".into()" in content,content
            # Distinct diagnostic survives; RA duplicate may remain if overlapping
            # rustc primary spans make the correspondence ambiguous.
            assert "independent warning" in content and "not on this line" not in content,content
            assert "\x1b" not in content,content
            assert editor.lua("return terms==0 and vim.api.nvim_get_current_win()==window and vim.api.nvim_get_current_buf()==source and vim.fn.mode()=='n' and not vim.bo.modified")
            groups=editor.lua("""
                local b=vim.api.nvim_win_get_buf(popup())
                local n=vim.api.nvim_get_namespaces()['user.compiler_diagnostic']
                return vim.tbl_map(function(mark) return mark[4].hl_group end,vim.api.nvim_buf_get_extmarks(b,n,0,-1,{details=true}))
            """)
            assert "UserCompilerAnsi9Bold" in groups and "UserCompilerAnsi2" in groups,groups
            old=editor.lua("return popup()")
            editor.keys(" xd")
            editor.wait(P+" and "+P+"~=args[1]",old)
            assert not editor.lua("return vim.api.nvim_win_is_valid(...)",old)
            editor.keys("<Esc>")
            editor.wait("not "+P+" or not vim.api.nvim_win_is_valid("+P+")")
            # Long output scrolls from the source window without moving it.
            long=RENDERED+"\n"+"\n".join(f"note: context {i}" for i in range(90))
            editor.lua("set_diag({make_diag(...,'rustc','long report','E0308',1,21,29)})",long)
            editor.keys(" xd")
            editor.wait(P+" and vim.api.nvim_win_is_valid("+P+")")
            assert editor.lua("return vim.api.nvim_win_call(popup(),function() return vim.fn.line('w0') end)")==1
            editor.keys("<C-d>")
            editor.wait("vim.api.nvim_win_call(popup(),function() return vim.fn.line('w0') end)>1")
            editor.keys("<C-u>")
            editor.wait("vim.api.nvim_win_call(popup(),function() return vim.fn.line('w0') end)==1")
            assert editor.lua("return vim.deep_equal(vim.api.nvim_win_get_cursor(0),{2,21})")
            editor.keys("<Esc>")
            editor.wait("not "+P+" or not vim.api.nvim_win_is_valid("+P+")")
            # No compiler rendering: normal Neovim diagnostic, not a custom view.
            editor.lua("set_diag({make_diag(nil,'clangd','ordinary diagnostic','E-plain',1,21,29)})")
            editor.keys(" xd")
            editor.wait(P+" and vim.api.nvim_win_is_valid("+P+")")
            assert "ordinary diagnostic" in editor.lua("return contents()")
            assert not editor.lua("return contents():find('Compiler diagnostic',1,true)~=nil")
            editor.keys("<Esc>")
            editor.wait("not "+P+" or not vim.api.nvim_win_is_valid("+P+")")
            # Multiline span interior is eligible; exclusive end at column zero isn't.
            editor.lua("""
                local d=make_diag(...,'rustc','multiline','E0308',0,0,0)
                d.end_lnum=2;d.end_col=0
                set_diag({d})
            """,RENDERED)
            editor.keys(" xd")
            editor.wait(P+" and vim.api.nvim_win_is_valid("+P+")")
            assert "help:" in editor.lua("return contents()")
            editor.keys("<Esc>")
            editor.wait("not "+P+" or not vim.api.nvim_win_is_valid("+P+")")
            editor.lua("vim.api.nvim_win_set_cursor(0,{3,0})")
            editor.keys(" xd")
            assert editor.lua("return not "+P+" or not vim.api.nvim_win_is_valid("+P+")")
            # Moving a tracked range before the compiler rechecks falls
            # back to the native message, rather than showing stale source.
            editor.lua("set_diag({make_diag(...,'rustc','stale excerpt','E0308',1,21,29)})",RENDERED)
            editor.lua("vim.api.nvim_buf_set_lines(0,0,0,false,{'// added line'}); vim.api.nvim_win_set_cursor(0,{3,21})")
            editor.keys(" xd")
            editor.wait(P+" and vim.api.nvim_win_is_valid("+P+")")
            assert "stale excerpt" in editor.lua("return contents()") and "help:" not in editor.lua("return contents()")
            editor.keys("<Esc>")
            editor.wait("not "+P+" or not vim.api.nvim_win_is_valid("+P+")")
            # ANSI sequences are data, never a terminal command. Unicode
            # offsets remain bytes so Neovim highlights the entire character.
            payload="\x1b[31mé😀\x1b[0m \x1b[2Jkeep \x1b]7;file:///tmp\x07end"
            editor.lua("set_diag({make_diag(...,'rustc','controls','E1',2,21,29)})",payload)
            editor.keys(" xd")
            editor.wait(P+" and vim.api.nvim_win_is_valid("+P+")")
            assert editor.lua("return contents()")=="é😀 keep end",editor.lua("return contents()")
            mark=editor.lua("local n=vim.api.nvim_get_namespaces()['user.compiler_diagnostic'];return vim.api.nvim_buf_get_extmarks(vim.api.nvim_win_get_buf(popup()),n,0,-1,{details=true})[1]")
            assert mark[2]==0 and mark[3]['end_col']==len("é😀".encode()),mark
            editor.keys("<Esc>")
            editor.wait("not "+P+" or not vim.api.nvim_win_is_valid("+P+")")
            assert editor.lua("return terms==0 and #stress_errors==0")
        finally:
            editor.lua("vim.bo.modified=false")
            stderr=editor.close()
            assert not stderr,stderr
    print("Compiler popup: ANSI spans, independent diagnostics, repeat, scrolling, dismissal, native fallback and multiline scope passed")

def real_rustc():
    rustc=shutil.which("rustc")
    if rustc is None:
        return
    with tempfile.TemporaryDirectory(prefix="diagnostic-real-rustc-") as tmp:
        root=Path(tmp); project=root/"project"; project.mkdir()
        file=project/"fixture.rs"
        file.write_text("fn read_header(bytes: &[u8]) -> u32 {\n    let width: u32 = bytes[0];\n    width\n}\nfn main() {}\n")
        result=subprocess.run([rustc,"--error-format=json","--json=diagnostic-rendered-ansi","--emit=metadata",file.name],
                              cwd=project,text=True,capture_output=True,timeout=30)
        assert result.returncode!=0
        report=next(d for line in result.stderr.splitlines() if (d:=json.loads(line)).get("code") and d["code"]["code"]=="E0308")
        span=next(s for s in report["spans"] if s["is_primary"])
        editor=Editor(root)
        try:
            editor.open(file)
            editor.lua("""
                local d,s=...
                local ns=vim.api.nvim_create_namespace('real-rustc')
                vim.diagnostic.set(ns,0,{{lnum=s.line_start-1,col=s.column_start-1,
                  end_lnum=s.line_end-1,end_col=s.column_end-1,severity=1,source='rustc',
                  code=d.code.code,message=d.message,user_data={lsp={data={rendered=d.rendered}}}}})
                vim.api.nvim_win_set_cursor(0,{s.line_start,s.column_start-1})
            """,report,span)
            editor.keys(" xd")
            editor.wait(P+" and vim.api.nvim_win_is_valid("+P+")")
            actual=editor.lua("return table.concat(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(vim.b.lsp_floating_preview),0,-1,false),string.char(10))")
            expected=re.sub(r"\x1b\[[0-9;]*m","",report["rendered"]).strip()
            assert actual==expected,(actual,expected)
            editor.keys("<Esc>")
            editor.wait("not "+P+" or not vim.api.nvim_win_is_valid("+P+")")
        finally:
            stderr=editor.close()
            assert not stderr,stderr
    print("Actual rustc E0308 report preserved byte-for-byte (minus SGR styles and surrounding whitespace)")

if __name__=="__main__":
    run()
    real_rustc()
