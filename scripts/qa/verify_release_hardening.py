#!/usr/bin/env python3
"""Run the release and economy scenes in isolated Godot user profiles."""
import argparse
import os
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
ENGINE_ERRORS = (ROOT / "tools/qa_sim/engine_errors.sh").read_text(encoding="utf-8")
BAD = re.compile(re.search(r"^BAD='([^']+)'", ENGINE_ERRORS, re.MULTILINE)[1])
GATES = (
    ("scenes/tools/compile_gate_scene.tscn", "COMPILE_GATE bad=0"),
    ("scenes/tools/save_integrity_check_scene.tscn", "[save-integrity] DONE fails=0"),
    ("scenes/tools/attack_sim_scene.tscn", "[attack-sim] DONE fails=0"),
    ("scenes/tools/i18n_check_scene.tscn", "[i18n] fails=0"),
    ("tests/map_bonuses/check.tscn", "MAP_BONUS_RUNTIME failures=0"),
    ("tests/economy/check.tscn", "ECONOMY_RUNTIME failures=0"),
    ("scenes/tools/qa_headless_suite_scene.tscn", "[qa] DONE fails=0"),
)


def run_gate(engine, scene, marker):
    with tempfile.TemporaryDirectory(prefix="tls-zone-d-") as profile:
        env = os.environ.copy()
        env.pop("TLS_UDG_GUARDED", None)
        env.update(XDG_DATA_HOME=profile, APPDATA=profile, QA_SOAK_SEC="20")
        try:
            result = subprocess.run(
                [engine, "--headless", "--path", str(ROOT), f"res://{scene}"],
                cwd=ROOT,
                env=env,
                capture_output=True,
                text=True,
                errors="replace",
                timeout=120,
                check=False,
            )
        except subprocess.TimeoutExpired as error:
            print(f"{scene} timeout", flush=True)
            print((error.stdout or b"").decode(errors="replace")[-12000:])
            print((error.stderr or b"").decode(errors="replace")[-12000:])
            return False
        output = result.stdout + result.stderr
        passed = result.returncode == 0 and marker in result.stdout.splitlines() and not BAD.search(output)
        print(f"{scene} exit={result.returncode} {'PASS' if passed else 'FAIL'}", flush=True)
        if not passed:
            print(output[-18000:], flush=True)
        return passed


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default="godot")
    parser.add_argument("--economy-only", action="store_true", help="Run the economy and map bonus tests")
    options = parser.parse_args()
    selected = (gate for gate in GATES if not options.economy_only or gate[0].startswith("tests/"))
    results = [run_gate(options.godot, scene, marker) for scene, marker in selected]
    return 0 if all(results) else 1


if __name__ == "__main__":
    raise SystemExit(main())
