#!/usr/bin/env python3
"""Real RA/Blink regression for on-demand docs, closing generics and hints."""
import shutil
import tempfile
import time
from pathlib import Path

from stress_ui import Editor

if not shutil.which("cargo") or not shutil.which("rust-analyzer"):
    print("Rust toolchain unavailable; live Rust workflow skipped")
    raise SystemExit(0)

def wait(editor, condition, timeout=16000):
    editor.lua(f"assert(vim.wait({timeout}, function() return ({condition}) end, 50), 'timed out')")

def typed(editor, text):
    for char in text:
        editor.keys("<lt>" if char == "<" else char)
        time.sleep(0.035)
        editor.lua("return vim.fn.mode()")

with tempfile.TemporaryDirectory(prefix="nvim-approved-rust-") as directory:
    root = Path(directory)
    project = root / "project"
    (project / "src").mkdir(parents=True)
    (project / "Cargo.toml").write_text('[package]\nname="editor_workflow"\nversion="0.1.0"\nedition="2024"\n')
    source = project / "src/main.rs"
    source.write_text('use std::collections::BTreeSet;\n\npub fn parse(input: &str) -> BTreeSet<&str> {\n    input\n        .lines()\n        .map(str::trim)\n        .collect()\n}\nfn main() { let values = parse("x"); println!("{values:?}"); }\n')
    editor = Editor(root)
    try:
        editor.open(source)
        wait(editor, "#vim.lsp.get_clients({bufnr=0,name='rust-analyzer'}) > 0", 30000)
        wait(editor, "#vim.lsp.inlay_hint.get({bufnr=0}) > 0", 30000)
        editor.lua("""
          local c = vim.lsp.get_clients({bufnr=0,name='rust-analyzer'})[1]
          assert(c.settings['rust-analyzer'].inlayHints.chainingHints.enable == false)
          assert(vim.lsp.inlay_hint.is_enabled({bufnr=0}))
          assert(vim.fn.maparg('K','n',false,true).desc == 'Documentation')
        """)
        editor.keys("ggO")
        wait(editor, "vim.fn.mode()=='i'")
        typed(editor, "use std::collections::BTreeS")
        wait(editor, "require('blink.cmp').is_menu_visible() and require('blink.cmp').get_selected_item() and require('blink.cmp').get_selected_item().label == 'BTreeSet'")
        time.sleep(0.7)
        assert not editor.lua("return require('blink.cmp').is_documentation_visible()"), "documentation opened unrequested"
        editor.keys("<C-space>")
        wait(editor, "require('blink.cmp').is_documentation_visible()")
        editor.keys("<C-space>")
        wait(editor, "not require('blink.cmp').is_documentation_visible()")
        editor.keys("<Tab>")
        wait(editor, "vim.api.nvim_get_current_line() == 'use std::collections::BTreeSet'")
        editor.keys("<Esc>")
        wait(editor, "vim.fn.mode()=='n'")
        editor.lua("vim.cmd('edit!')")
        editor.keys("2G0o")
        wait(editor, "vim.fn.mode()=='i'")
        typed(editor, "pub fn probe(input: &str) -> BTreeSet<")
        wait(editor, "require('blink.cmp').is_signature_visible()")
        typed(editor, "&str> {")
        wait(editor, "not require('blink.cmp').is_signature_visible()")
        editor.keys("<CR>")
        typed(editor, "parse(")
        wait(editor, "require('blink.cmp').is_signature_visible()")
        assert editor.lua("return #stress_errors == 0"), editor.lua("return stress_errors")
    finally:
        stderr = editor.close()
    assert not any(e in stderr for e in ("E5108:", "E5113:", "Error detected")), stderr
    print("Real Rust: K and regular hints intact; docs toggle, Tab, stale generic closure and argument signature passed")
