#!/usr/bin/env python3
"""Real editor and interactive shell regression tests for bare :term."""
from pathlib import Path
import tempfile
import time
from stress_ui import Editor

def poll(e, condition, *args, timeout=8):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if e.lua(f"local args={{...}}; return ({condition})", *args):
            return
        time.sleep(0.04)
    raise AssertionError((condition, e.lua("return {mode=vim.fn.mode(),buf=vim.api.nvim_buf_get_name(0),win=vim.api.nvim_get_current_win(),messages=vim.fn.execute('messages')}")))

def keys(e, value):
    e.keys(value)

def wait_normal(e):
    poll(e, "vim.fn.mode()=='n'")

def normal(e):
    if e.lua("return vim.fn.mode()") == "t":
        keys(e, "jk")
        wait_normal(e)

def snapshot(e):
    return e.lua("return {vim.api.nvim_get_current_win(),vim.api.nvim_get_current_buf(),vim.b.terminal_job_id}")

def term(e, expected=None):
    normal(e)
    keys(e, ":term<CR>")
    poll(e, "vim.bo.buftype=='terminal' and vim.fn.mode()=='t'")
    win, buf, job = snapshot(e)
    if expected is not None:
        assert (buf, job) == tuple(expected), ((buf,job),expected)
    return win, buf, job

def text(e, buf):
    return "\n".join(e.lua("return vim.api.nvim_buf_get_lines(...,0,-1,false)", buf))

def output(e, buf, word):
    poll(e, "table.concat(vim.api.nvim_buf_get_lines(args[1],0,-1,false),'\\n'):find(args[2],1,true)~=nil",buf,word)

def alive(e, buf, job):
    return e.lua("local b,j=...; return vim.api.nvim_buf_is_loaded(b) and vim.b[b].terminal_job_id==j and vim.fn.jobwait({j},0)[1]==-1",buf,job)

def source(e, path):
    normal(e)
    e.open(path)
    wait_normal(e)

def split(e):
    normal(e)
    count=e.lua("return stress_windows()")
    keys(e," s")
    poll(e,"stress_windows()==args[1]",count+1)
    return e.lua("return vim.api.nvim_get_current_win()")

with tempfile.TemporaryDirectory(prefix="window-terminal-") as directory:
    root = Path(directory)
    project = root/"project"; project.mkdir()
    sub=project/"nested"; sub.mkdir()
    f=project/"main.txt"; f.write_text("first\nsecond\n")
    g=project/"lib.txt"; g.write_text("other\n")
    e=Editor(root)
    try:
        # Keep the real user's :term abbreviation and Fish behavior.
        fish=e.lua("return vim.fn.executable('fish')==1")
        e.open(f)
        original_win=e.lua("return vim.api.nvim_get_current_win()")
        # A dirty source file must survive creation of the terminal.
        keys(e,"A unsaved<Esc>")
        poll(e,"vim.bo.modified")
        source_buf=e.lua("return vim.api.nvim_get_current_buf()")
        win_a,a,job_a=term(e)
        assert win_a==original_win and e.lua("return stress_windows()")==1
        assert e.lua("return vim.bo[...].modified",source_buf)
        assert e.lua("return vim.fn.getbufline(...,1)[1]",source_buf)=="first unsaved"
        assert e.lua("return vim.b.user_fish_terminal == true")==fish
        # A command in the shell changes its own cwd; the editor does not.
        keys(e,"cd nested<CR>")
        keys(e,"printf 'OWNED_%s\\n' A<CR>")
        output(e,a,"OWNED_A")
        # Both repeated :term inside the same terminal and after changing files.
        normal(e);term(e,(a,job_a));source(e,g)
        e.lua("vim.cmd.lcd(vim.fn.fnameescape(...))",str(project))
        term(e,(a,job_a))
        keys(e,"pwd<CR>")
        output(e,a,str(sub))
        assert alive(e,a,job_a) and "OWNED_A" in text(e,a)
        # Native gd from terminal and Ctrl+O/Ctrl+I preserve the exact buffer.
        keys(e,f"printf '%s:%s:%s\\n' '{f}' 2 1<CR>")
        output(e,a,str(f)+":2:1")
        normal(e)
        e.lua("local needle=...; for row,line in ipairs(vim.api.nvim_buf_get_lines(0,0,-1,false)) do if line:find(needle,1,true) then vim.api.nvim_win_set_cursor(0,{row,0}); return end end; error('missing output')",str(f)+":2:1")
        keys(e,"gd")
        poll(e,"vim.api.nvim_buf_get_name(0)==args[1] and vim.fn.line('.')==2",str(f))
        keys(e,"<C-o>");poll(e,"vim.api.nvim_get_current_buf()==args[1]",a)
        keys(e,"<C-i>");poll(e,"vim.api.nvim_get_current_buf()==args[1]",source_buf)
        term(e,(a,job_a))
        source(e,g)
        # A distinct horizontal split gets B even while A is hidden:
        # terminal ownership is by window id, not current source buffer.
        win_b=split(e)
        actual,b,job_b=term(e)
        assert win_b==actual and b!=a and job_b!=job_a
        keys(e,"printf 'OWNED_%s\\n' B<CR>")
        output(e,b,"OWNED_B")
        assert alive(e,a,job_a)
        # gD from B must reuse the existing source window; neither job stops.
        keys(e,f"printf '%s:%s:%s\\n' '{g}' 1 1<CR>")
        output(e,b,str(g)+":1:1");normal(e)
        e.lua("local needle=...; for row,line in ipairs(vim.api.nvim_buf_get_lines(0,0,-1,false)) do if line:find(needle,1,true) then vim.api.nvim_win_set_cursor(0,{row,0}); return end end",str(g)+":1:1")
        keys(e,"gD");poll(e,"vim.api.nvim_get_current_win()==args[1]",win_a)
        assert e.lua("return vim.api.nvim_win_get_buf(...)",win_b)==b
        # Back to B and close its window. The job must be abandoned but live.
        e.lua("vim.api.nvim_set_current_win(...)",win_b)
        keys(e,":close<CR>");poll(e,"not vim.api.nvim_win_is_valid(args[1])",win_b)
        assert alive(e,b,job_b) and "OWNED_B" in text(e,b)
        assert e.lua("return #vim.fn.win_findbuf(...)",b)==0
        # A's associated shell has priority over the available orphan.
        term(e,(a,job_a));source(e,g)
        # A different tab cannot take the orphan from this tab.
        tab_a=e.lua("return vim.api.nvim_get_current_tabpage()")
        keys(e,":tabnew<CR>");poll(e,"vim.api.nvim_get_current_tabpage()~=args[1]",tab_a)
        win_c,c,job_c=term(e)
        assert c not in (a,b) and alive(e,b,job_b)
        normal(e);keys(e,":tabclose<CR>");poll(e,"vim.api.nvim_get_current_tabpage()==args[1]",tab_a)
        assert alive(e,c,job_c)
        # Now another split in the original tab should claim B, exact job/output.
        split(e);win_b2,b2,j2=term(e,(b,job_b))
        assert "OWNED_B" in text(e,b) and b2==b and j2==job_b
        # If B exits, :term replaces it (cannot take A or C).
        keys(e,"exit<CR>")
        poll(e,"not vim.api.nvim_buf_is_valid(args[1]) or vim.fn.jobwait({args[2]},0)[1]~=-1",b,job_b)
        normal(e)
        actual,d,job_d=term(e)
        assert actual==win_b2 and d not in (a,b,c) and alive(e,a,job_a) and alive(e,c,job_c)
        # Deliberately create a native sh terminal. Bare :term while inside
        # it stays there, but association still remembers this window's D.
        source(e,g)
        keys(e,":terminal<CR>")
        poll(e,"vim.bo.buftype=='terminal' and vim.fn.mode()=='t'")
        _,native,native_job=snapshot(e)
        assert native not in (a,b,c,d)
        assert not e.lua("return vim.b.user_fish_terminal == true")
        term(e,(native,native_job))
        source(e,g);term(e,(d,job_d))
        assert alive(e,native,native_job)
        # Explicit Term commands still create independent jobs, never replacing D.
        source(e,g);keys(e,":Term printf explicit-command<CR>")
        poll(e,"vim.bo.buftype=='terminal'")
        _,explicit,_=snapshot(e)
        assert explicit not in (a,b,c,d,native)
        output(e,explicit,"explicit-command")
        source(e,g);term(e,(d,job_d))
        assert alive(e,a,job_a)
        assert e.lua("return #stress_errors==0"),e.lua("return stress_errors")
        print("Real :term shell reuse, ownership, dirty source, cwd/scrollback, gd/gD/history, abandoned tabs, exit and explicit commands passed")
    finally:
        stderr=e.close()
    assert not any(err in stderr for err in ("E5108:","E5113:","Error detected")),stderr

# A manually duplicated terminal is visible but is still owned by its original
# window. Closing the owner does not make the buffer eligible for reuse while
# the duplicate display exists in another window.
with tempfile.TemporaryDirectory(prefix="window-terminal-orphan-") as directory:
    root=Path(directory);project=root/"project";project.mkdir()
    f=project/"file.txt";f.write_text("text\n")
    e=Editor(root)
    try:
        e.open(f);owner,a,job_a=term(e)
        normal(e)
        clone=split(e)
        assert e.lua("return vim.api.nvim_get_current_buf()")==a
        term(e,(a,job_a))  # already inside a running terminal: stay
        normal(e)
        e.lua("vim.api.nvim_set_current_win(...)",owner)
        keys(e,":close<CR>")
        poll(e,"not vim.api.nvim_win_is_valid(args[1])",owner)
        assert e.lua("return vim.api.nvim_win_get_buf(...)",clone)==a
        spare=split(e)
        source(e,f)
        win_b,b,job_b=term(e)
        assert win_b==spare and b!=a and alive(e,a,job_a)
        # Once the abandoned shell is hidden, the next bare :term may reuse
        # it. The original owner is gone, so there is no competing ownership.
        normal(e)
        e.lua("vim.api.nvim_set_current_win(...)",clone)
        source(e,f)
        term(e,(a,job_a))
        # Close that window while displaying code, not the terminal.
        source(e,f)
        keys(e,":close<CR>")
        poll(e,"not vim.api.nvim_win_is_valid(args[1])",clone)
        assert alive(e,a,job_a)
        source(e,f);split(e);term(e,(a,job_a))
        assert alive(e,b,job_b)
        print("Visible orphan protection and hidden owned-terminal abandonment passed")
    finally:
        stderr=e.close()
    assert not any(err in stderr for err in ("E5108:","E5113:","Error detected")),stderr
