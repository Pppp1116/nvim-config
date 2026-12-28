#!/usr/bin/env python3
"""Exercise the actual configured keys and native Neovim undo blocks."""
from pathlib import Path
import tempfile
import time
from stress_ui import Editor

def poll(e, condition, *args, timeout=5):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if e.lua(f"local args={{...}}; return ({condition})", *args):
            return
        time.sleep(0.03)
    raise AssertionError((condition, e.lua("return {vim.fn.mode(),vim.api.nvim_buf_get_lines(0,0,-1,false),vim.fn.undotree(),vim.fn.execute('messages')}")))

def keys(e, value):
    e.keys(value)
    time.sleep(0.15)

def lines(e):
    return e.lua("return vim.api.nvim_buf_get_lines(0,0,-1,false)")

def check(e, expected):
    poll(e, "vim.deep_equal(vim.api.nvim_buf_get_lines(0,0,-1,false),args[1])", expected)

def seq(e):
    return e.lua("return vim.fn.undotree().seq_cur")

def cursor_count(e):
    return e.lua("return #vim.api.nvim_buf_get_extmarks(0,vim.api.nvim_create_namespace('nvim.multicursor'),0,-1,{})")

def run(e, path, original, before, after, selection, change):
    path.write_text("\n".join(original)+"\n")
    e.open(path)
    e.lua("vim.fn.setreg('/', 'unrelated'); vim.fn.setreg(string.char(34), 'copied')")
    keys(e,"GA prior<Esc>gg0")
    check(e,before)
    original_seq=seq(e)
    for k in selection:
        keys(e,k)
    assert cursor_count(e)==2,(path, cursor_count(e))
    keys(e,change)
    poll(e,"vim.fn.mode()=='n'")
    check(e,after)
    keys(e,"<Esc>")
    poll(e,"vim.fn.mode()=='n'")
    assert cursor_count(e)==0
    assert e.lua("return vim.fn.getreg('/')")=="unrelated"
    assert e.lua("return vim.fn.getreg('\"')")=="copied"
    assert seq(e)==original_seq+1,(path,seq(e),original_seq)
    keys(e,"u")
    check(e,before)
    assert seq(e)==original_seq
    keys(e,"U")
    check(e,after)
    keys(e,"u")
    check(e,before)
    keys(e,"u")
    check(e,original)

with tempfile.TemporaryDirectory(prefix="native-multicursor-") as directory:
    root=Path(directory)
    project=root/"project"
    project.mkdir()
    editor=Editor(root)
    try:
        if not editor.lua("return vim.fn.has('nvim-0.13')==1"):
            print("SKIP: native multicursors require Neovim 0.13")
        else:
            # Three matches separated by non-matching identifiers.
            run(editor,project/"words.txt",["foo", "foobar", "foo", "foo"],
                ["foo","foobar","foo","foo prior"],["long_name","foobar","long_name","long_name prior"],
                ["<C-n>","<C-n>","<C-n>"],"clong_name<Esc>")
            # Same-line selections and a change whose length differs.
            run(editor,project/"same-line.txt",["foo foo foo"],["foo foo foo prior"],["long_name long_name long_name prior"],
                ["<C-n>","<C-n>","<C-n>"],"clong_name<Esc>")
            # Manual characterwise selection, punctuation and Unicode.
            run(editor,project/"visual.txt",["é.x","é.x","é.x"],["é.x","é.x","é.x prior"],["DONE","DONE","DONE prior"],
                ["v2l","<C-n>","<C-n>"],"cDONE<Esc>")
            run(editor,project/"multiline.txt",["foo","bar","foo","bar","foo","bar"],
                ["foo","bar","foo","bar","foo","bar prior"],["Z","Z","Z prior"],
                ["vj2l","<C-n>","<C-n>"],"cZ<Esc>")
            run(editor,project/"linewise.txt",["foo","bar","foo","bar","foo","bar"],
                ["foo","bar","foo","bar","foo","bar prior"],["Z","bar","Z","bar","Z","bar prior"],
                ["V","<C-n>","<C-n>"],"cZ<Esc>")
            # Add vertical cursors via the user's original key mappings.
            run(editor,project/"vertical.txt",["alpha","beta","gamma"],["alpha","beta","gamma prior"],
                ["Xalpha","Xbeta","Xgamma prior"],["<C-Down>","<C-Down>"],"iX<Esc>")
            # A second independent edit must create another undo boundary.
            path=project/"independent.txt";path.write_text("a\na\na\n");editor.open(path)
            keys(editor,"gg0<C-Down><C-Down>")
            poll(editor,"#vim.api.nvim_buf_get_extmarks(0,vim.api.nvim_create_namespace('nvim.multicursor'),0,-1,{})==2")
            keys(editor,"iX<Esc>")
            check(editor,["Xa","Xa","Xa"])
            first=seq(editor)
            keys(editor,"aY<Esc><Esc>")
            check(editor,["XYa","XYa","XYa"])
            assert seq(editor)==first+1
            keys(editor,"u");check(editor,["Xa","Xa","Xa"])
            keys(editor,"u");check(editor,["a","a","a"])
            # From the bottom row, Ctrl-Up is the symmetric counterpart.
            keys(editor,"G0<C-Up><C-Up>")
            poll(editor,"#vim.api.nvim_buf_get_extmarks(0,vim.api.nvim_create_namespace('nvim.multicursor'),0,-1,{})==2")
            keys(editor,"iZ<Esc><Esc>")
            check(editor,["Za","Za","Za"])
            keys(editor,"u");check(editor,["a","a","a"])
            path=project/"block.txt";path.write_text("a\nb\nc\n")
            editor.open(path);keys(editor,"gg0<C-v>jj<C-n>")
            keys(editor,"iZ<Esc><Esc>")
            check(editor,["Za","Zb","Zc"])
            keys(editor,"u");check(editor,["a","b","c"])
            # Rapid selections, wrapping, and the user's save-and-leave mapping.
            path=project/"wrap.txt";path.write_text("foo\nfoo\nfoo\n")
            editor.open(path);keys(editor,"G0<C-n><C-n><C-n>")
            poll(editor,"#vim.api.nvim_buf_get_extmarks(0,vim.api.nvim_create_namespace('nvim.multicursor'),0,-1,{})==2")
            keys(editor,"cbarjk")
            poll(editor,"vim.fn.mode()=='n' and not vim.bo.modified")
            check(editor,["bar","bar","bar"])
            assert path.read_text()=="bar\nbar\nbar\n"
            keys(editor,"<Esc>u");check(editor,["foo","foo","foo"])
            keys(editor,"U");check(editor,["bar","bar","bar"])
            assert editor.lua("return #stress_errors==0"),editor.lua("return stress_errors")
            print("Native multicursor changes, undo/redo, separate edits, same-line, visual, Unicode, vertical and registers passed")
    finally:
        stderr=editor.close()
    assert not any(err in stderr for err in ("E5108:","E5113:","Error detected")),stderr
