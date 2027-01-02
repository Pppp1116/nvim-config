#!/usr/bin/env python3
"""Exercise the searchable project tree and its explicit expansion policy."""
from pathlib import Path
import tempfile
import time
import subprocess
from stress_ui import Editor

def wait(editor, condition, *args, timeout=6):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if editor.lua(f"local args={{...}};return ({condition})", *args):
            return
        time.sleep(0.03)
    raise AssertionError((condition, args, editor.lua("return {vim.fn.mode(),vim.fn.execute('messages'),stress_errors}")))

def keys(editor, value):
    editor.keys(value)
    time.sleep(.15)

def visible(editor):
    return editor.lua("""local p=project_picker();local t={};for item in p:iter() do
        t[#t+1]={item.file,item.dir or false,item.open or false,item.parent and item.parent.file or ''} end;return t""")

def current(editor):
    return editor.lua("local p=project_picker();return p and p:current() and p:current().file")

def select(editor, path):
    path = str(path)
    for _ in range(60):
        if current(editor) == path: return
        rows = [item[0] for item in visible(editor)]
        assert path in rows, (path, rows)
        key = "<Down>" if rows.index(current(editor)) < rows.index(path) else "<Up>"
        keys(editor, key)
    raise AssertionError(("could not select",path,current(editor)))

def run():
    with tempfile.TemporaryDirectory(prefix="nvim-project-picker-") as directory:
        root = Path(directory)
        project = root / "project"
        project.mkdir()
        (project / ".gitignore").write_text("target/\n")
        subprocess.run(["git","init","-q",str(project)], check=True)
        for file in ("src/decoder/qoi.txt", "src/decoder/png.txt", "src/render/shaders/vertex.txt",
                     "tests/unit/qoi.txt", "assets/sample.qoi", "target/debug/qoi.txt", "README.md"):
            path = project / file
            path.parent.mkdir(parents=True,exist_ok=True)
            path.write_text(file+"\n")
        source = project/"src/decoder/qoi.txt"
        target = project/"tests/unit/qoi.txt"
        editor = Editor(root)
        try:
            if not editor.lua("return vim.fn.executable('fd')==1 or vim.fn.executable('fdfind')==1"):
                # The hierarchy search requires fd; the old picker remains usable.
                editor.open(source)
                keys(editor,"  ")
                wait(editor,"require('snacks').picker.get({source='smart'})[1]~=nil")
                keys(editor,"png")
                wait(editor,"(function() local p=require('snacks').picker.get({source='smart'})[1];return p and p:current() and p:current().file:find('png.txt',1,true)~=nil end)()")
                keys(editor,"<CR>")
                wait(editor,"vim.api.nvim_buf_get_name(0)==args[1]",str(source.parent/"png.txt"))
                print("Smart picker fallback without fd passed")
                return
            editor.lua("_G.project_picker=function() return require('snacks').picker.get({source='explorer'})[1] end")
            editor.open(source)
            def open_picker():
                keys(editor, "  ")
                wait(editor, "project_picker()~=nil and project_picker():current()~=nil and not project_picker():is_active()")
                time.sleep(.25)
            def close_picker():
                keys(editor, "<Esc>")
                wait(editor, "project_picker()==nil and vim.fn.mode()=='n'")
            def opened(path):
                return any(item[0] == str(path) and item[2] for item in visible(editor))
            def shown(path):
                return any(item[0] == str(path) for item in visible(editor))
            open_picker()
            wait(editor, "project_picker():current().file==args[1]", str(source))
            wait(editor,"(function() for i in project_picker():iter() do if i.file==args[1] then return false end end return true end)()",str(project/"target"))
            assert opened(project/"src") and opened(project/"src/decoder")
            assert not opened(project/"src/render") and not opened(project/"tests")
            rows=visible(editor); assert len(rows)==len({i[0] for i in rows}),rows

            render = project/"src/render"
            shaders = render/"shaders"
            select(editor, render); keys(editor,"<CR>")
            wait(editor, "(function() for i in project_picker():iter() do if i.file==args[1] then return i.open end end end)()", str(render))
            assert shown(shaders)
            select(editor, shaders); keys(editor,"<CR>")
            wait(editor, "(function() for i in project_picker():iter() do if i.file==args[1] then return true end end return false end)()",str(shaders/"vertex.txt"))
            select(editor, render); keys(editor,"<CR>")
            wait(editor, "(function() for i in project_picker():iter() do if i.file==args[1] then return not i.open end end end)()",str(render))
            assert not shown(shaders)
            close_picker()
            open_picker();wait(editor,"project_picker():current().file==args[1]",str(source))
            assert not opened(render)
            select(editor,render);keys(editor,"<CR>")
            wait(editor,"(function() for i in project_picker():iter() do if i.file==args[1] then return true end end return false end)()",str(shaders/"vertex.txt"))
            assert opened(shaders), "nested manual expansion was lost"

            original=visible(editor)
            browse_focus=current(editor)
            browse_top=editor.lua('return project_picker().list.top')
            keys(editor,"qoi")
            wait(editor,"(function() for i in project_picker():iter() do if i.file==args[1] then return true end end return false end)()",str(target))
            filtered=visible(editor)
            assert any(row[0]==str(target) and row[3]==str(target.parent) for row in filtered)
            assert not any(row[0].endswith('/target/debug/qoi.txt') for row in filtered)
            keys(editor,"<BS><BS><BS>")
            wait(editor,"project_picker().input.filter.pattern==''")
            deadline=time.monotonic()+5
            while time.monotonic()<deadline and visible(editor)!=original: time.sleep(.05)
            assert visible(editor)==original, (visible(editor),original)
            wait(editor,'project_picker():current().file==args[1] and project_picker().list.top==args[2]',browse_focus,browse_top)

            keys(editor,"qoi")
            wait(editor,"(function() for i in project_picker():iter() do if i.file==args[1] then return true end end return false end)()",str(target))
            select(editor,target);keys(editor,"<CR>")
            wait(editor,"project_picker()==nil and vim.api.nvim_buf_get_name(0)==args[1]",str(target))
            open_picker();wait(editor,"project_picker():current().file==args[1]",str(target))
            assert opened(project/"tests") and opened(project/"tests/unit")
            assert opened(render) and opened(shaders)
            assert not opened(project/"src/decoder"), "previous automatic branch became permanent"
            close_picker()
            keys(editor,"<C-o>");wait(editor,"vim.api.nvim_buf_get_name(0)==args[1]",str(source))

            keys(editor," fe")
            wait(editor,"vim.bo.filetype=='oil' and not vim.b.oil_rendering")
            open_picker()
            wait(editor,"project_picker():current().file==args[1]",str(source.parent))
            close_picker()
            assert editor.lua("return vim.bo.filetype=='oil' and #stress_errors==0")
            print("Project root, active branch, nested expansion memory, temporary search, ignore filtering, direct open, history and Oil passed")
        finally:
            stderr=editor.close()
            assert not stderr,stderr

if __name__ == '__main__': run()
