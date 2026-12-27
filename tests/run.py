#!/usr/bin/env python3
"""Run the config regression suite with isolated Neovim state and cache."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import os
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def run(case):
    name, argv, extra_env = case
    with tempfile.TemporaryDirectory(prefix="nvim-regression-") as temporary:
        env = dict(os.environ, XDG_STATE_HOME=temporary + "/state",
                   XDG_CACHE_HOME=temporary + "/cache", NVIM_LOG_FILE=temporary + "/nvim.log",
                   PATH=str(Path(sys.executable).parent) + os.pathsep + os.environ["PATH"],
                   **extra_env)
        try:
            proc = subprocess.run(argv, cwd=ROOT, env=env, text=True,
                                  stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=120)
            output = proc.stdout
            failed = proc.returncode != 0 or any(marker in output for marker in (
                "Error in command line:", "Error detected while processing", "E5113:", "E5108:"))
        except subprocess.TimeoutExpired as exc:
            output = (exc.stdout or b"").decode(errors="replace") + "\nTimed out"
            failed = True
    return name, failed, output


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--live", action="store_true", help="include installed real language servers")
    parser.add_argument("--jobs", type=int, default=4)
    args = parser.parse_args()
    import msgpack  # noqa: F401
    import pexpect  # noqa: F401

    cases = []
    for path in sorted((ROOT / "tests").glob("*.lua")):
        if path.stem in ("session_jumps", "live_navigation"):
            continue  # session_jumps is driven by Python; live_navigation requires --live
        source = path.read_text()
        argv = ["nvim", "--headless", "-i", "NONE", "-c", f"luafile {path}"]
        if "vim.defer_fn" not in source and "qa!" not in source:
            argv += ["-c", "qa!"]
        cases.append((path.stem, argv, {}))
    for path in sorted((ROOT / "tests").glob("*.py")):
        if path.name != "run.py":
            cases.append((path.stem + " (PTY/RPC)", [sys.executable, str(path)], {}))
    for name in ("oil_swap_conflict", "lsp_swap_jump", "parameter_hint_cursor"):
        option = "--full-config" if name == "parameter_hint_cursor" else "clean"
        cases.append((name + " " + option, [sys.executable, str(ROOT / "tests" / (name + ".py")), option], {}))
    if args.live:
        cases.append(("source navigation (live)", ["nvim", "--headless", "-i", "NONE", "-c",
                      "luafile tests/live_navigation.lua"], {}))
        cases.append(("config language servers (live)", ["nvim", "--headless", "-i", "NONE", "-c",
                      "luafile tests/config_language_servers.lua"], {"NVIM_TEST_LIVE_CONFIG_LANGUAGES": "1"}))
        for choice in ("clean", "dirty"):
            cases.append(("Rust definition swap (live, " + choice + ")", [sys.executable,
                          "tests/lsp_swap_jump.py", choice], {"NVIM_TEST_REAL_RUST": "1"}))
    failures = 0
    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        for name, failed, output in pool.map(run, cases):
            print(f"{'FAIL' if failed else 'PASS'} {name}", flush=True)
            if failed:
                print(output, flush=True)
                failures += 1
    print(f"{len(cases) - failures}/{len(cases)} passed")
    return bool(failures)


if __name__ == "__main__":
    sys.exit(main())
