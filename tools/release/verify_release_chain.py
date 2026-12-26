#!/usr/bin/env python3
"""Static post-merge verifier for the Android release pipeline chain.

Confirms that every required release gate script exists and is chained in
.github/workflows/release-build.yml without touching data/config/ads_config.json.
"""
from __future__ import annotations

import argparse
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[2]
REQUIRED_SCRIPTS = (
    "tools/release/check_live_privacy.py",
    "tools/release/prod_ads_preflight.py",
    "tools/release/check_android_presets.py",
    "tools/release/prepare_rewarded_android.py",
    "tools/qa_sim/release_export_check.py",
    "scripts/ci/check_android_archives.py",
    "tools/release/check_16kb_alignment.py",
    "tools/release/artifact_manifest.py",
    "tools/qa_sim/aab_check.py",
)
REQUIRED_WORKFLOW_STEPS = (
    "tools/release/prod_ads_preflight.py --check-env",
    "tools/release/check_android_presets.py",
    "tools/release/check_live_privacy.py",
    "tools/release/prod_ads_preflight.py --inject",
    "tools/release/prod_ads_preflight.py --check",
    "tools/release/prepare_rewarded_android.py",
    "tools/qa_sim/release_export_check.py --aab",
    "scripts/ci/check_android_archives.py",
    "tools/release/check_16kb_alignment.py",
    "tools/release/artifact_manifest.py verify",
)


def verify(root: Path = ROOT) -> list[str]:
    problems: list[str] = []
    for rel in REQUIRED_SCRIPTS:
        if not (root / rel).is_file():
            problems.append(f"missing release script: {rel}")
    wf_path = root / ".github/workflows/release-build.yml"
    if not wf_path.is_file():
        problems.append("missing .github/workflows/release-build.yml")
        return problems
    text = wf_path.read_text(encoding="utf-8")
    last_pos = -1
    for needle in REQUIRED_WORKFLOW_STEPS:
        match = re.search(re.escape(needle) + r"(?:\s|$)", text)
        pos = match.start() if match else -1
        if pos < 0:
            problems.append(f"release-build.yml missing step: {needle}")
        elif pos < last_pos:
            problems.append(f"release-build.yml out-of-order step: {needle}")
        else:
            last_pos = pos
    if "git checkout -- data/config/ads_config.json" not in text:
        problems.append("release-build.yml does not restore data/config/ads_config.json in cleanup")
    return problems


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", type=Path, default=ROOT)
    args = parser.parse_args(argv)
    problems = verify(args.repo)
    if problems:
        for problem in problems:
            print(f"RELEASE_CHAIN FAIL {problem}", file=sys.stderr)
        return 1
    print(f"RELEASE_CHAIN PASS scripts={len(REQUIRED_SCRIPTS)} steps={len(REQUIRED_WORKFLOW_STEPS)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
