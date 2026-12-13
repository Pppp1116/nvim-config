#!/usr/bin/env python3
"""Verify Space o cannot enter another process's ShaDa jump history."""

import os
from pathlib import Path
import subprocess
import tempfile


root = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory(prefix="nvim-jumps-") as temporary:
    directory = Path(temporary)
    for name in ("old.lua", "first.lua", "second.lua", "current.lua"):
        (directory / name).write_text("local value = 1\n")
    env = os.environ.copy()
    env["NVIM_JUMP_TEST_DIR"] = str(directory)
    env["XDG_STATE_HOME"] = str(directory / "state")
    env["XDG_CACHE_HOME"] = str(directory / "cache")
    for phase, file in (("seed", "current.lua"), ("verify", "current.lua")):
        env["NVIM_JUMP_TEST_PHASE"] = phase
        result = subprocess.run(
            ["nvim", "--headless", "-i", str(directory / "shared.shada"),
             "-u", "init.lua", str(directory / file),
             "-c", "lua dofile('tests/session_jumps.lua')"],
            cwd=root, env=env, capture_output=True, text=True, timeout=15,
        )
        if result.returncode:
            raise SystemExit(f"{phase} failed:\n{result.stdout}{result.stderr}")
    print("session jump history passed")
