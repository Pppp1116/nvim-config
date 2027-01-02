#!/usr/bin/env python3
"""Seeded editing and navigation stress through Neovim's attached RPC UI."""
import argparse
import os
from pathlib import Path
import random
import subprocess
import tempfile

import msgpack


class Editor:
    def __init__(self, root):
        self.log = (root / "stderr.log").open("w+")
        self.proc = subprocess.Popen(
            ["nvim", "--headless", "--embed", "-i", "NONE"], cwd=root / "project",
            env=dict(os.environ, XDG_STATE_HOME=str(root / "state"),
                     XDG_CACHE_HOME=str(root / "cache"), NVIM_LOG_FILE=str(root / "nvim.log")),
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=self.log, bufsize=0,
        )
        self.decoder = msgpack.Unpacker(self.proc.stdout, read_size=4096, raw=False)
        self.serial = 0
        self.redraws = 0
        self.call("nvim_ui_attach", 100, 30, {"ext_linegrid": True})
        self.lua("""
            _G.stress_errors = {}
            _G.stress_windows = function()
              return #vim.tbl_filter(function(win)
                return vim.api.nvim_win_get_config(win).relative == ''
              end, vim.api.nvim_tabpage_list_wins(0))
            end
            local notify = vim.notify
            vim.notify = function(message, level, opts)
              if level == vim.log.levels.ERROR then
                table.insert(stress_errors, tostring(message))
              end
              return notify(message, level, opts)
            end
        """)

    def call(self, method, *args):
        self.serial += 1
        self.proc.stdin.write(msgpack.packb([0, self.serial, method, args], use_bin_type=True))
        self.proc.stdin.flush()
        for message in self.decoder:
            if message[0] == 2 and message[1] == "redraw":
                self.redraws += 1
            if message[0] == 1 and message[1] == self.serial:
                assert message[2] is None, (method, message[2])
                return message[3]
        raise RuntimeError("editor RPC disconnected")

    def lua(self, code, *args):
        return self.call("nvim_exec_lua", code, args)

    def wait(self, condition, *args):
        self.lua(f"local args = {{...}}; assert(vim.wait(4000, function() return ({condition}) end, 10), 'timed out')", *args)

    def keys(self, keys):
        self.call("nvim_input", keys)

    def current(self):
        return self.lua("return vim.api.nvim_buf_get_name(0)")

    def open(self, path):
        if self.current() != str(path):
            self.lua("vim.cmd.edit(vim.fn.fnameescape(...))", str(path))
        assert self.current() == str(path), (self.current(), path)

    def close(self):
        if self.proc.poll() is None:
            try:
                self.call("nvim_command", "qa!")
            except (RuntimeError, BrokenPipeError):
                pass
        self.proc.wait(timeout=10)
        self.log.seek(0)
        stderr = self.log.read()
        self.log.close()
        return stderr


def run(seed, steps):
    rng = random.Random(seed)
    with tempfile.TemporaryDirectory(prefix="nvim-ui-stress-") as temporary:
        root = Path(temporary)
        project = root / "project"
        project.mkdir()
        suffixes = [" plain", "[brackets]", "$HOME", "#hash", "%percent", "é😀", "colon:3:7", "'quote'"]
        paths = [project / f"sample{index}{suffix}.txt" for index, suffix in enumerate(suffixes)]
        model = {str(path): [f"line{row} seed{seed}", f"é😀 needle{row} seed{seed}", "last"] for row, path in enumerate(paths)}
        disk = {path: lines.copy() for path, lines in model.items()}
        for path, lines in model.items():
            Path(path).write_text("\n".join(lines) + "\n")
        editor = Editor(root)
        trace = []
        try:
            editor.open(paths[0])
            for step in range(steps):
                operation = rng.choices(
                    ["edit", "switch", "save", "save_all", "split", "close", "resize", "find", "oil", "grep", "mark", "diagnostic"],
                    [28, 17, 7, 5, 5, 5, 5, 6, 4, 4, 5, 4], k=1,
                )[0]
                current = editor.current()
                trace.append((step, operation, Path(current).name))
                editor.lua("vim.v.errmsg = ''")
                if operation == "edit":
                    row = rng.randrange(3)
                    before = model[current][row]
                    token = f" zz{step}"
                    editor.lua("vim.api.nvim_win_set_cursor(0, {...})", row + 1, 0)
                    editor.keys(f"A{token}<Esc>")
                    editor.wait("vim.api.nvim_get_mode().mode == 'n' and vim.api.nvim_get_current_line() == args[1]", before + token)
                    model[current][row] = before + token
                    if rng.randrange(3) == 0:
                        editor.keys("u")
                        editor.wait("vim.api.nvim_get_current_line() == args[1]", before)
                        editor.keys("<C-r>")
                        editor.wait("vim.api.nvim_get_current_line() == args[1]", before + token)
                elif operation == "switch":
                    editor.open(rng.choice(paths))
                elif operation == "save":
                    editor.keys("ijk")
                    editor.wait("vim.api.nvim_get_mode().mode == 'n' and not vim.bo.modified")
                    disk[current] = model[current].copy()
                elif operation == "save_all":
                    editor.keys(" w")
                    editor.wait("#vim.fn.getbufinfo({bufmodified=1}) == 0")
                    disk = {path: lines.copy() for path, lines in model.items()}
                elif operation == "split":
                    count = editor.lua("return stress_windows()")
                    if count < 3 and editor.lua("return vim.fn.winwidth(0) >= 25 and vim.fn.winheight(0) >= 8"):
                        editor.keys(rng.choice([" v", " s"]))
                        editor.wait("stress_windows() == args[1]", count + 1)
                        editor.open(rng.choice(paths))
                elif operation == "close":
                    if editor.lua("return stress_windows()") > 1:
                        editor.lua("vim.cmd.close()")
                elif operation == "resize":
                    editor.call("nvim_ui_try_resize", rng.choice([45, 80, 110, 150]), rng.choice([16, 25, 40]))
                elif operation in {"find", "grep"}:
                    index = rng.randrange(len(paths))
                    target = paths[index]
                    if operation == "find":
                        editor.keys(" ff")
                        query = f"sample{index}"
                    else:
                        # Unique ASCII identifier preceded by a multibyte character.
                        query = f"needle{index} seed{seed}"
                        editor.keys(" fg")
                    if operation == "grep":
                        editor.wait("vim.bo.filetype == 'snacks_picker_input'")
                        editor.keys(query)
                        editor.wait("(function() local p=require('snacks').picker.get({source='grep'})[1];local e=p and p:current();return e and not e.grep_header and e.file:find(args[1],1,true) and e.pos[1]==2 and e.pos[2]==7 end)()",target.name)
                        entry = editor.lua("local e=require('snacks').picker.get({source='grep'})[1]:current(); return {e.file,e.pos[1],e.pos[2]}")
                    else:
                        editor.wait("vim.bo.filetype == 'TelescopePrompt'")
                        editor.keys(query)
                        editor.wait("(function() local s=require('telescope.actions.state'); local e=s.get_selected_entry(); local p=s.get_current_picker(vim.api.nvim_get_current_buf()); return e and p and p.manager and p.manager:find_entry(e) and (e.path or e.filename):find(args[1],1,true) end)()", target.name)
                        entry = editor.lua("local e=require('telescope.actions.state').get_selected_entry(); return {e.path or e.filename, e.lnum or 0, e.col or 0}")
                    editor.keys("<CR>")
                    editor.wait("vim.api.nvim_buf_get_name(0) == args[1] and vim.api.nvim_get_mode().mode == 'n'", str(target))
                    if operation == "grep":
                        try:
                            editor.wait("vim.deep_equal(vim.api.nvim_win_get_cursor(0), {2,7})")
                        except AssertionError:
                            print("grep target", entry, "actual", editor.lua("return {vim.api.nvim_win_get_cursor(0),vim.api.nvim_get_current_line(),vim.api.nvim_buf_get_name(0)}"), flush=True)
                            raise
                elif operation == "oil":
                    target = rng.choice(paths)
                    editor.keys(" fe")
                    editor.wait("vim.bo.filetype == 'oil' and vim.bo.modifiable and not vim.b.oil_rendering")
                    editor.lua("""
                        local name = ...
                        assert(vim.wait(4000,function()
                          for row=1,vim.api.nvim_buf_line_count(0) do
                            local e=require('oil').get_entry_on_line(0,row)
                            if e and e.name == name and vim.bo.modifiable and not vim.b.oil_rendering then
                              vim.api.nvim_win_set_cursor(0,{row,0}); return true
                            end
                          end
                        end), 'Missing Oil entry: '..name)
                    """, target.name)
                    editor.keys("<CR>")
                    editor.wait("vim.api.nvim_buf_get_name(0) == args[1] and vim.api.nvim_get_mode().mode == 'n'", str(target))
                elif operation == "mark":
                    editor.keys(rng.choice(["ma", "mB", "mb", "mC"]))
                elif operation == "diagnostic":
                    editor.lua("vim.diagnostic.set(vim.api.nvim_create_namespace('stress'),0,{{lnum=0,col=0,severity=1,message='fixture'}})")
                    editor.keys(" xw")
                # Verify every opened file, not just the current window.
                actual = editor.lua("""
                    local result = {}
                    for _,buf in ipairs(vim.api.nvim_list_bufs()) do
                      if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].buftype == '' then
                        local name = vim.api.nvim_buf_get_name(buf)
                        if name ~= '' then result[name] = vim.api.nvim_buf_get_lines(buf,0,-1,false) end
                      end
                    end
                    return result
                """)
                for path, lines in actual.items():
                    assert path in model and lines == model[path], (path, lines, model.get(path))
                for path, lines in disk.items():
                    assert Path(path).read_text() == "\n".join(lines) + "\n", f"unexpected disk contents: {path}"
                editor.lua("""
                    local name = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(0), ':t')
                    local win = vim.api.nvim_get_current_win()
                    if vim.api.nvim_win_get_width(win) >= vim.fn.strdisplaywidth(name) + 2 then
                      local bar = vim.api.nvim_eval_statusline(vim.wo.winbar, {winid=win,use_winbar=true}).str
                      assert(bar:find(name,1,true), 'winbar changed a literal filename: '..bar)
                    end
                """)
                errors = editor.lua("return {vim.v.errmsg, stress_errors}")
                assert errors == ["", []], errors
            print(f"seed {seed}: {steps} actions, {editor.redraws} UI redraw batches passed", flush=True)
        except Exception:
            print(f"seed {seed}, last operations: {trace[-20:]}", flush=True)
            print(editor.lua("return vim.api.nvim_get_mode().mode, vim.api.nvim_buf_get_name(0)"), flush=True)
            raise
        finally:
            stderr = editor.close()
            assert not stderr, stderr


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seed", type=int, default=20261227)
    parser.add_argument("--steps", type=int, default=180)
    args = parser.parse_args()
    run(args.seed, args.steps)
