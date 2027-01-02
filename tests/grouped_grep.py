#!/usr/bin/env python3
"""Exercise the actual Space fg picker and its search/navigation contracts."""
import tempfile
from pathlib import Path
from stress_ui import Editor

P = "require('snacks').picker.get({source='grep'})[1]"
def run():
    with tempfile.TemporaryDirectory(prefix='grouped-grep-') as tmp:
        root = Path(tmp)
        project = root / 'project'
        project.mkdir()
        (project / '.git').mkdir()
        (project / '.gitignore').write_text('ignored.txt\n')
        (project / 'ignored.txt').write_text('needle\n')
        (project / '.hidden.txt').write_text('needle\n')
        a = project / 'a:one.txt'
        b = project / 'b two.txt'
        a.write_text('é😀 needle needle\nNeedle upper\norigin\n')
        b.write_text('\tneedle elsewhere\nother\n')
        e = Editor(root)
        try:
            e.open(a)
            e.lua("vim.api.nvim_win_set_cursor(0,{3,2})")
            e.keys(' fg')
            e.wait(P + " ~= nil and vim.bo.filetype == 'snacks_picker_input'")
            e.lua("assert(not ("+P+"):current())")
            e.keys('needle')
            e.wait("(function() local p="+P+"; return p and not p.finder:running() and p.list:count()==5 and p:current() and not p:current().grep_header end)()")
            groups = e.lua("local p="+P+"; local t={}; for item in p:iter() do t[#t+1]={item.file,item.grep_header or false,item.count or 0,item.pos or {},item.ranges or {}} end return t")
            assert [v[:3] for v in groups] == [['a:one.txt',True,2],['a:one.txt',False,0],['a:one.txt',False,0],['b two.txt',True,1],['b two.txt',False,0]],groups
            assert groups[1][3] == [1,7] and len(groups[1][4]) == 2, groups
            # Initial focus is first match. Selecting a header toggles it
            # without changing the query, even while focus stays in input.
            e.keys('<Up><CR>')
            e.wait("(function() local p="+P+";return p and p.list:count()==3 and p:current().grep_header and not p:current().open end)()")
            e.keys('<CR>')
            e.wait("(function() local p="+P+";return p and p.list:count()==5 and p:current().grep_header and p:current().open end)()")
            e.keys('<Down><CR>')
            e.wait("vim.api.nvim_buf_get_name(0)==args[1] and vim.deep_equal(vim.api.nvim_win_get_cursor(0),{1,7}) and vim.fn.mode()=='n'",str(a))
            e.keys('<C-o>')
            e.wait("vim.deep_equal(vim.api.nvim_win_get_cursor(0),{3,2})")
            e.keys('<C-i>')
            e.wait("vim.deep_equal(vim.api.nvim_win_get_cursor(0),{1,7})")
            # Resume the same grep query after other Snacks pickers.
            e.keys(' f.')
            e.wait("(function() local p="+P+";return p and not p.finder:running() and p.list:count()==5 and p.input.filter.search=='needle' end)()")
            e.keys('<Esc>')
            e.wait(P+"==nil")
            # The preview is optional and does not create a file buffer.
            e.keys(' fg')
            e.wait(P+"~=nil")
            e.keys('elsewhere')
            e.wait("(function() local p="+P+";return p and p:current() and not p:current().grep_header end)()")
            e.keys('<M-p>')
            e.wait("(function() local p="+P+";return p and p.preview.win:valid() end)()")
            assert e.lua("return not vim.api.nvim_buf_is_loaded(vim.fn.bufnr(...))", str(b)) if e.lua("return vim.fn.bufnr(...)>0",str(b)) else True
            e.keys('<Esc>')
            e.wait(P+"==nil")
            # Send all real hits to quickfix, including collapsed groups.
            e.keys(' fg')
            e.wait(P+"~=nil")
            e.keys('needle')
            e.wait("(function() local p="+P+";return p and p.list:count()==5 and not p:current().grep_header end)()")
            e.keys('<Up><CR>')
            e.wait("(function() local p="+P+";return p and p.list:count()==3 end)()")
            e.keys('<C-q>')
            e.wait("vim.bo.buftype=='quickfix'")
            assert e.lua("return #vim.fn.getqflist()")==3
            e.lua("vim.cmd('cclose')")
            # Smart case, regexp semantics, stale results and invalid regex.
            e.keys(' fg')
            e.wait(P+"~=nil")
            e.keys('Needle')
            e.wait("(function() local p="+P+";return p and not p.finder:running() and p.list:count()==2 and p:current() and not p:current().grep_header end)()")
            e.keys('<C-u>')  # scroll, not delete the prompt
            e.keys('<Esc>')
            e.wait(P+"==nil")
            e.keys(' fg')
            e.wait(P+"~=nil")
            e.keys('needle|elsewhere')
            e.wait("(function() local p="+P+";return p and not p.finder:running() and p.list:count()==5 end)()")
            e.keys('<Esc>')
            e.wait(P+"==nil")
            e.keys(' fg')
            e.wait(P+"~=nil")
            e.keys('[')
            e.wait("(function() local p="+P+";return p and p.input.filter.search=='[' and not p.finder:running() and p.list:count()==0 end)()")
            e.keys('<CR>')
            assert e.lua("return "+P+"~=nil")
            e.keys('<Esc>')
            e.wait(P+"==nil")
            # Cross-file byte-accurate jump, and back/forward history.
            e.keys(' fg')
            e.wait(P+"~=nil")
            e.keys('elsewhere')
            e.wait("(function() local p="+P+";return p and p:current() and not p:current().grep_header end)()")
            e.keys('<CR>')
            e.wait("vim.api.nvim_buf_get_name(0)==args[1] and vim.deep_equal(vim.api.nvim_win_get_cursor(0),{1,8})",str(b))
            e.keys('<C-o>')
            e.wait("vim.api.nvim_buf_get_name(0)==args[1]",str(a))
            e.keys('<C-i>')
            e.wait("vim.api.nvim_buf_get_name(0)==args[1]",str(b))
            # Search cap counts matches, not headers; collapsing never
            # increases the number of cached matches.
            (project / 'many.txt').write_text('limitword\n'*10002)
            e.keys(' fg')
            e.wait(P+"~=nil")
            e.keys('limitword')
            e.wait("(function() local p="+P+";return p and not p.finder:running() and p.list:count()==10001 end)()")
            assert e.lua("return ("+P+").title:find('10000+',1,true)~=nil")
            e.keys('<Up><CR>')
            e.wait("(function() local p="+P+";return p and p.list:count()==1 and p:current().truncated end)()")
            e.keys('<Esc>')
            e.wait(P+"==nil")
            assert e.lua("return #stress_errors == 0"),e.lua("return stress_errors")
        finally:
            stderr=e.close()
            if stderr:print(stderr)
    print('Grouped grep search, collapse, resume, offsets and jump history passed')
if __name__=='__main__':run()
