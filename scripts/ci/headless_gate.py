#!/usr/bin/env python3
"""Run the pinned Godot compiler and startup against the imported project."""

import argparse
import json
import os
import re
import subprocess
import sys
from pathlib import Path
from tempfile import TemporaryDirectory

GODOT_VERSION = re.compile(r"4\.7\.stable(?:\.[\w.-]+)?")
ANSI_ESCAPE = re.compile(r"\x1b\[[0-?]*[ -/]*[@-~]")
DIAGNOSTIC = re.compile(
    r"(?im)^\s*(?:(?:SCRIPT |SHADER |USER )?ERROR|(?:SCRIPT |USER )?WARNING)\s*:"
    r"|\b(?:Parse Error|Compile Error|Shader compilation failed)\b"
)


def run_engine(command, env, check_diagnostics=True, marker=None):
    result = subprocess.run(
        command, env=env, capture_output=True, text=True, stdin=subprocess.DEVNULL,
        encoding="utf-8", errors="replace", timeout=900,
    )
    log = ANSI_ESCAPE.sub("", result.stdout + "\n" + result.stderr)
    if result.returncode or (check_diagnostics and DIAGNOSTIC.search(log)) or (
        marker is not None and marker not in log
    ):
        print(log, file=sys.stderr)
        raise RuntimeError(f"Godot gate failed with exit {result.returncode}: {command[5:]}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN", "godot"))
    args = parser.parse_args()
    version = subprocess.check_output([args.godot, "--version"], text=True, timeout=15).strip()
    if not GODOT_VERSION.fullmatch(version):
        raise RuntimeError(f"Expected Godot 4.7 stable, found {version}")

    paths = subprocess.check_output(
        ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard", "--", "*.gd"]
    ).decode().split("\0")
    scripts = sorted({path for path in paths if path and Path(path).is_file()})
    with TemporaryDirectory(prefix="tls-godot-gate-") as tmp:
        scratch = Path(tmp)
        # Prevent the game and editor from reading or writing the owner's settings and saves.
        env = dict(os.environ, XDG_DATA_HOME=tmp, XDG_CONFIG_HOME=tmp, XDG_CACHE_HOME=tmp)
        if os.name == "nt":
            env.update(APPDATA=tmp, LOCALAPPDATA=tmp)
        manifest = scratch / "scripts.json"
        manifest.write_text(json.dumps(scripts), encoding="utf-8")
        project = [args.godot, "--headless", "--path", ".", "--log-file", str(scratch / "godot.log")]
        imports = (
            Path(".godot/global_script_class_cache.cfg"),
            Path("data/i18n/translations.en.translation"),
            Path("data/i18n/translations.ru.translation"),
        )
        # A fresh editor loads autoloads before creating imports. Bootstrap first,
        # then require the steady-state import, parse and launch to be diagnostic-free.
        if not all(path.is_file() for path in imports):
            run_engine(project + ["--import"], env, check_diagnostics=False)
        for path in imports:
            if not path.is_file() or not path.stat().st_size:
                raise RuntimeError(f"Godot import did not generate {path}")
        run_engine(project + ["--import"], env)
        run_engine(
            project + ["--debug", "--script", "res://scripts/ci/parse_project.gd", "--", str(manifest)],
            env, marker=f"GDScript gate checked {len(scripts)} files, 0 failed",
        )
        run_engine(project + ["--quit"], env)
    print(f"Godot {version} imported, compiled {len(scripts)} GDScripts and started cleanly")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (RuntimeError, OSError, subprocess.SubprocessError) as error:
        raise SystemExit(str(error)) from error
