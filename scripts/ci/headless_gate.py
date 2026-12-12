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

ROOT = Path(__file__).resolve().parents[2]
GODOT_VERSION = re.compile(r"4\.7\.stable(?:\.[\w.-]+)?")
ANSI_ESCAPE = re.compile(r"\x1b\[[0-?]*[ -/]*[@-~]")
DIAGNOSTIC = re.compile(
    r"(?im)^[ \t]*(?:(?:SCRIPT|SHADER|USER)[ \t]+)?(?:ERROR|WARN(?:ING)?)[ \t]*:"
    r"|^[^\r\n]+?:\d+(?::\d+)?:[ \t]*(?:ERROR|WARN(?:ING)?)[ \t]*:"
    r"|\b(?:Parse Error|Compile Error|Shader compilation failed)\b"
)


def run_engine(command, env, check_diagnostics=True, marker=None):
    result = subprocess.run(
        command, cwd=ROOT, env=env, capture_output=True, text=True, stdin=subprocess.DEVNULL,
        encoding="utf-8", errors="replace", timeout=900, check=False,
    )
    log = ANSI_ESCAPE.sub("", result.stdout + "\n" + result.stderr)
    if result.returncode:
        failure = f"exited with code {result.returncode}"
    elif check_diagnostics and DIAGNOSTIC.search(log):
        failure = "reported a warning or error"
    elif marker is not None and marker not in log.splitlines():
        failure = "did not report a successful script scan"
    else:
        return
    print(log, file=sys.stderr)
    raise RuntimeError(f"Godot gate {failure}: {command[-1]}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN", "godot"))
    args = parser.parse_args()
    godot = args.godot
    if Path(godot).parent != Path(".") or Path(godot).is_file():
        godot = str(Path(godot).resolve())
    version = subprocess.check_output(
        [godot, "--version"], cwd=ROOT, encoding="utf-8", errors="replace", timeout=15,
    ).strip()
    if not GODOT_VERSION.fullmatch(version):
        raise RuntimeError(f"Expected Godot 4.7 stable, found {version}")

    paths = subprocess.check_output(
        ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard", "--", "*.gd"],
        cwd=ROOT,
        encoding="utf-8",
    ).split("\0")
    scripts = sorted({path for path in paths if path and (ROOT / path).is_file()})
    with TemporaryDirectory(prefix="tls-godot-gate-") as tmp:
        scratch = Path(tmp)
        # Prevent the game and editor from reading or writing the owner's settings and saves.
        env = dict(
            os.environ, LC_ALL="C", TZ="UTC",
            XDG_DATA_HOME=tmp, XDG_CONFIG_HOME=tmp, XDG_CACHE_HOME=tmp,
        )
        if os.name == "nt":
            env.update(APPDATA=tmp, LOCALAPPDATA=tmp)
        manifest = scratch / "scripts.json"
        manifest.write_text(json.dumps(scripts), encoding="utf-8")
        project = [
            godot, "--headless", "--path", ".", "--language", "en",
            "--log-file", str(scratch / "godot.log"),
        ]
        imports = (
            ROOT / ".godot/global_script_class_cache.cfg",
            ROOT / "data/i18n/translations.en.translation",
            ROOT / "data/i18n/translations.ru.translation",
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
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8", errors="replace")
    try:
        raise SystemExit(main())
    except (RuntimeError, OSError, subprocess.SubprocessError) as error:
        raise SystemExit(str(error)) from error
