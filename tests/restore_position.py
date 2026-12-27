#!/usr/bin/env python3
"""Exercise last-position restore across genuine ShaDa sessions and explicit jumps."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory(prefix="nvim-position-") as home:
    home = Path(home)
    source, target, commit, short = [home / name for name in
                                     ("source.txt", "target.txt", "COMMIT_EDITMSG", "short.txt")]
    for path in (source, target, commit, short):
        path.write_text("first line\nsecond line\nthird line\nfourth line\n")
    env = dict(os.environ, XDG_STATE_HOME=str(home / "state"), XDG_CACHE_HOME=str(home / "cache"),
               POSITION_TARGET=str(target), POSITION_COMMIT=str(commit), POSITION_SHORT=str(short))
    shada = home / "seed.shada"

    def run(file, code, shada_file=shada, *extra):
        result = subprocess.run(
            ["nvim", "--headless", "--cmd", "set shada-=r/tmp/", "-i", str(shada_file), "-u", str(root / "init.lua"),
             *extra, str(file), "-c",
             "lua vim.api.nvim_create_autocmd('VimEnter', { once=true, nested=true, callback=function() "
             "local ok, err = xpcall(function() " + code +
             " end, debug.traceback); if not ok then vim.api.nvim_err_writeln(err) end; "
             "vim.schedule(function() vim.cmd(ok and 'qa!' or 'cquit 1') end) end })"], cwd=root, env=env, capture_output=True, text=True, timeout=15,
        )
        assert result.returncode == 0, result.stdout + result.stderr

    run(source, """
      local api = vim.api
      for _, path in ipairs({vim.env.POSITION_TARGET, vim.env.POSITION_COMMIT, vim.env.POSITION_SHORT}) do
        vim.cmd.edit(path)
        api.nvim_win_set_cursor(0, {3, 5})
      end
      vim.cmd.edit(vim.env.POSITION_TARGET)
      api.nvim_win_set_cursor(0, {3, 5})
      vim.cmd.edit(vim.env.POSITION_SHORT)
    """)
    short.write_text("first line\n")
    cases = [
        (target, """assert(vim.deep_equal(vim.api.nvim_win_get_cursor(0), {3,5}), 'cursor was not restored: '..vim.inspect(vim.api.nvim_win_get_cursor(0))..' mark '..vim.inspect(vim.api.nvim_buf_get_mark(0, string.char(34))))""", []),
        (target, """assert(vim.api.nvim_win_get_cursor(0)[1] == 2, 'explicit +line was overwritten')""", ["+2"]),
        (commit, """assert(vim.bo.filetype == 'gitcommit' and vim.api.nvim_win_get_cursor(0)[1] == 1,
                      'commit message cursor was restored')""", []),
        (short, """assert(vim.api.nvim_win_get_cursor(0)[1] == 1, 'stale out-of-range mark was restored')""", []),
        (source, """
          local api = vim.api
          api.nvim_win_set_cursor(0, {2,1})
          local origin = api.nvim_get_current_buf()
          local target = vim.fn.bufadd(vim.env.POSITION_TARGET)
          vim.fn.bufload(target)
          assert(api.nvim_get_current_buf() == origin
            and vim.deep_equal(api.nvim_win_get_cursor(0), {2,1}), 'hidden load moved the source window')
          assert(vim.lsp.util.show_document({uri=vim.uri_from_bufnr(target),
            range={start={line=1,character=2}, ['end']={line=1,character=2}}}, 'utf-8'))
          assert(api.nvim_get_current_buf() == target
            and vim.deep_equal(api.nvim_win_get_cursor(0), {2,2}), 'explicit LSP jump was overwritten')
        """, []),
    ]
    for i, (file, code, extra) in enumerate(cases):
        copy = home / f"case-{i}.shada"
        shutil.copyfile(shada, copy)
        run(file, code, copy, *extra)
    print("ShaDa restoration, explicit line/LSP jumps, special and shortened files, hidden loads passed")
