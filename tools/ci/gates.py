#!/usr/bin/env python3
"""Run the same fail-fast static and simulation checks locally and in CI."""

import argparse
import importlib.util
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
ANSI = re.compile(r"\x1b\[[0-?]*[ -/]*[@-~]")
DIAGNOSTIC = re.compile(
    r"^\s*(?:(?:SCRIPT|SHADER|USER) )?(?:WARN(?:ING)?|ERROR)\s*[: ]"
    r"|^\s*FAIL(?:ED)?(?:\s|:|$)"
    r"|^\s*[A-Za-z]+Warning\s*:"
    r"|:(?:\s*line )?\d+(?::\d+)?:\s*(?:[A-Za-z]*Warning|error)\s*:"
    r"|^\s*(?:::|##\[)(?:warning|error)(?=[:\] ])"
    r"|\bskipped tools for: (?!none\b)",
    re.IGNORECASE | re.MULTILINE,
)
STATIC_CHECKS = (
    ("tools/gen_integrity_manifest.py", "--check"),
    ("tools/qa_sim/secret_scan.py",),
    ("tools/qa_sim/export_refs_check.py", "--preset", "Android"),
    ("tools/qa_sim/export_refs_check.py", "--preset", "Release APK"),
    ("tools/scene_node_check.py",),
    ("tools/qa_sim/tscn_connections_check.py",),
    ("tools/flow_check.py",),
    ("tools/qa_sim/msaa_guard_check.py",),
    ("tools/qa_sim/hint_binding_check.py",),
    ("tools/qa_sim/viewport_write_guard.py",),
    ("tools/qa_sim/touch_target_gate.py",),
    ("tools/qa_sim/menu_style_unify_check.py",),
    ("tools/qa_sim/skill_tree_canon_check.py",),
    ("tools/qa_sim/ui_close_check.py",),
    ("tools/qa_sim/telegraph_audit.py",),
    ("tools/qa_sim/doc_ctrl_check.py",),
)
SIMULATIONS = (
    ("tools/qa_sim/balance_sim.py",),
    ("tools/qa_sim/achievements_sim.py",),
    ("tools/qa_sim/daily_sim.py",),
    ("tools/qa_sim/ngplus_table.py",),
    ("tools/qa_sim/endings_sim.py",),
    ("tools/qa_sim/puzzle_economy_sim.py",),
    ("tools/qa_sim/lighting_stage_sim.py",),
    ("tools/qa_sim/i18n_placeholder_fuzz.py", "--check"),
    ("tools/qa_sim/privacy_audit.py", "--check"),
    ("tools/qa_sim/store_answers.py", "--check"),
    ("tools/qa_sim/listing_audit.py",),
    ("tools/qa_sim/project_input_check.py",),
    ("tools/qa_sim/settings_consumer_check.py",),
    ("tools/qa_sim/title_check.py",),
    ("tools/qa_sim/hardcoded_text_gate.py",),
    ("tools/qa_sim/i18n_truth_gate.py",),
    ("tools/qa_sim/drawcall_estimate.py",),
    ("tools/qa_sim/difficulty_curve.py", "--check"),
    ("tools/qa_sim/consistency_check.py", "--check"),
    ("tools/qa_sim/save_migration_sim.py", "--static"),
    ("tools/qa_sim/branch_absorb_sim.py", "--demo"),
    ("tools/qa_sim/gemini_handoff.py", "--check"),
    ("tools/af5_check.py",),
)


def run_steps(commands):
    env = dict(
        os.environ,
        LC_ALL="C",
        TZ="UTC",
        PYTHONDONTWRITEBYTECODE="1",
        PYTHONHASHSEED="0",
        PYTHONUTF8="1",
        RUFF_NO_CACHE="true",
        TLS_SKIP_TEMP_CLEANUP="1",
    )
    for command in commands:
        label = " ".join(command[:3] if len(command) > 2 and command[1] == "-m" else command[:2])
        print(f"Running {label}", flush=True)
        result = subprocess.run(
            command,
            cwd=ROOT,
            env=env,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            encoding="utf-8",
            errors="replace",
        )
        if result.stdout:
            print(result.stdout, end="", flush=True)
        diagnostic = DIAGNOSTIC.search(ANSI.sub("", result.stdout))
        print(f"{label} exited {result.returncode}", flush=True)
        if result.returncode:
            return result.returncode if result.returncode > 0 else 128 - result.returncode
        if diagnostic:
            print(f"Gate diagnostic in {label}; failing despite exit 0", file=sys.stderr)
            return 1
    return 0


def static_steps(base):
    for tool in ("actionlint", "shellcheck"):
        if not shutil.which(tool):
            raise RuntimeError(f"Required CI tool unavailable: {tool}; install tools/ci/requirements.txt")
    for module in ("gdtoolkit", "ruff"):
        if importlib.util.find_spec(module) is None:
            raise RuntimeError(f"Required CI module unavailable: {module}; install tools/ci/requirements.txt")
    workflows = sorted(
        p.relative_to(ROOT).as_posix()
        for p in (ROOT / ".github/workflows").iterdir()
        if p.suffix in {".yml", ".yaml"} and p.is_file()
    )
    if not workflows:
        raise RuntimeError("No GitHub Actions workflows found")
    yield ("git", "rev-parse", "--verify", "--end-of-options", f"{base}^{{commit}}")
    yield ("actionlint", "-no-color", *workflows)
    yield (sys.executable, "tools/lint_changed.py", "--base", base)
    for check in STATIC_CHECKS:
        yield (sys.executable, *check)
    yield (sys.executable, "-m", "tools.ci.project_gate")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    subcommands = parser.add_subparsers(dest="mode", required=True)
    static = subcommands.add_parser("static", help="check workflows, changed code and release sources")
    static.add_argument("--base", default="HEAD", help="commit used by the changed-file lint")
    subcommands.add_parser("sims", help="run simulations in a fixed order")
    run = subcommands.add_parser("run", help="run one external check with strict diagnostics")
    run.add_argument("command", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    if args.mode == "static":
        return run_steps(static_steps(args.base))
    if args.mode == "sims":
        return run_steps((sys.executable, *sim) for sim in SIMULATIONS)
    command = args.command[1:] if args.command[:1] == ["--"] else args.command
    if not command:
        run.error("a command is required")
    return run_steps([command])


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (OSError, RuntimeError) as exc:
        raise SystemExit(str(exc)) from exc
