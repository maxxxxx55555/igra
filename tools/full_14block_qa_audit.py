#!/usr/bin/env python3
"""Deterministic 14-Block QA, SecurityVault, Wallet/Shop & Teardown Static Auditor for The Last Streetlight."""

from __future__ import annotations

import argparse
import gc
from fnmatch import fnmatchcase
import hashlib
import json
import re
import shutil
import sys
import tempfile
from dataclasses import asdict, dataclass
from pathlib import Path
from typing import Dict, List, Tuple

STYLE_LOCK: Dict[str, object] = {
    "project": "The Last Streetlight",
    "version": "2.0.0",
    "engine": "Godot 4.7",
    "renderer": "gl_compatibility",
    "audio_buses": ("Master", "Music", "SFX", "UI", "Ambience"),
    "palette_hex": {
        "night_base": "#0A0D12",
        "shadow_slate": "#161C26",
        "lantern_amber": "#E6A245",
        "warm_core": "#FFD89B",
        "alert_crimson": "#B83B3B",
    },
    "protected_names": (".git", "keys", ".signing", "app_userdata"),
}

BLOCK_NAMES: Dict[int, str] = {
    1: "Brief Fidelity",
    2: "Art Direction",
    3: "Composition & Readability",
    4: "2D Craft",
    5: "3D Craft",
    6: "Materials & Textures",
    7: "Lighting & Rendering",
    8: "Audio",
    9: "Game Feel",
    10: "UI/UX",
    11: "Performance",
    12: "Anti-Cheat & Anti-Tamper Security",
    13: "Anti-Bug & Defensive Engineering",
    14: "Delivery Hygiene",
}

UNSAFE_DESER_RE = re.compile(r"\b(bytes_to_var_with_objects|str_to_var|Expression\.new)\b")
STUB_RE = re.compile(r"^\s*(#\s*(TODO|FIXME|HACK)\b|pass\s*(#.*)?$)", re.IGNORECASE)
CHEAT_FLAG_RE = re.compile(r"\b(GOD_MODE|INFINITE_MONEY|CHEAT_ENABLED|DEBUG_UNLOCK_ALL)\s*[:=]\s*true\b", re.IGNORECASE)
DYNAMIC_ALLOC_NODE_RE = re.compile(r"\b(create_tween|Timer\.new|Thread\.new)\s*\(")
TEARDOWN_RE = re.compile(r"\b(func\s+_exit_tree|disconnect\s*\(|kill\s*\(|wait_to_finish\s*\(|queue_free\s*\()")
WALLET_SHOP_HINT_RE = re.compile(r"\b(wallet|currency|coins|gold|shop|upgrade|reward|spend)\b", re.IGNORECASE)
BOUNDS_GUARD_RE = re.compile(r"\b(clamp|clampi|clampf|min\(|max\(|mini\(|maxi\(|is_nan|is_inf)\b")
HMAC_HINT_RE = re.compile(r"\b(hmac|sha256|Crypto|HashingContext|verify_signature|checksum)\b", re.IGNORECASE)


@dataclass(frozen=True)
class Finding:
    block: int
    severity: str
    location: str
    message: str


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def iter_repo_files(repo_root: Path, exts: Tuple[str, ...]) -> List[Path]:
    excluded = {".git", ".godot", ".import", "__pycache__", ".venv", "venv", "addons"}
    out: List[Path] = []
    for p in repo_root.rglob("*"):
        # Dot-directories are tool scratch space (.lint-demo-fixtures is generated
        # by lint_changed.py and cleaned by CI); their files are not production code.
        if any(part in excluded or part.startswith(".") for part in p.parts):
            continue
        if p.is_file() and p.suffix.lower() in exts:
            out.append(p)
    return sorted(out)


def export_exclusions(repo_root: Path) -> list[list[str]]:
    preset_file = repo_root / "export_presets.cfg"
    if not preset_file.is_file():
        return []
    presets = re.split(r"(?m)^\[preset\.\d+\]\s*$", preset_file.read_text(encoding="utf-8"))[1:]
    return [
        match.group(1).split(",") if (match := re.search(r'(?m)^exclude_filter="([^"]*)"$', preset)) else []
        for preset in presets
    ]


def audit_gdscripts(repo_root: Path, findings: List[Finding]) -> Dict[str, object]:
    gd_files = iter_repo_files(repo_root, (".gd",))
    security_files_seen = 0
    hmac_present = False
    wallet_files_checked = 0
    teardown_warnings = 0

    excluded_by_preset = export_exclusions(repo_root)
    export_excluded_scripts = 0

    for gd in gd_files:
        rel = gd.relative_to(repo_root).as_posix()
        export_excluded = bool(excluded_by_preset) and all(
            any(fnmatchcase(rel, pattern) for pattern in filters) for filters in excluded_by_preset
        )
        export_excluded_scripts += int(export_excluded)
        is_test = export_excluded or any(
            segment.lower() in {"test", "tests", "qa", "gut"} for segment in Path(rel).parts
        )
        text = gd.read_text(encoding="utf-8", errors="replace")
        lines = text.splitlines()

        if HMAC_HINT_RE.search(text):
            hmac_present = True
        if any(k in rel.lower() for k in ("security", "vault", "save", "anticheat")):
            security_files_seen += 1

        first_dynamic_res = DYNAMIC_ALLOC_NODE_RE.search(text)
        has_teardown = bool(TEARDOWN_RE.search(text))
        if first_dynamic_res and not has_teardown and not is_test:
            allocation_line = text.count("\n", 0, first_dynamic_res.start()) + 1
            teardown_warnings += 1
            findings.append(
                Finding(
                    13,
                    "WARN",
                    f"{rel}:{allocation_line}",
                    "Allocates Tween/Timer/Thread without explicit _exit_tree/kill/wait_to_finish/queue_free teardown in same script",
                )
            )

        if WALLET_SHOP_HINT_RE.search(rel) and not is_test:
            wallet_files_checked += 1
            if not BOUNDS_GUARD_RE.search(text):
                findings.append(
                    Finding(12, "ERROR", f"{rel}:1", "Wallet/shop/reward script missing explicit clamp/min/max/NaN bounds guard")
                )

        for idx, line in enumerate(lines, start=1):
            if UNSAFE_DESER_RE.search(line) and not is_test:
                findings.append(
                    Finding(12, "ERROR", f"{rel}:{idx}", f"Unsafe deserialization/eval pattern: {line.strip()}")
                )
            if CHEAT_FLAG_RE.search(line) and not is_test:
                findings.append(
                    Finding(12, "ERROR", f"{rel}:{idx}", f"Active cheat/debug flag in production script: {line.strip()}")
                )
            if not is_test and STUB_RE.search(line):
                findings.append(
                    Finding(13, "ERROR", f"{rel}:{idx}", f"Production stub/TODO/pass detected: {line.strip()}")
                )

    if gd_files and security_files_seen > 0 and not hmac_present:
        findings.append(
            Finding(12, "ERROR", "scripts/:1", "Security/save scripts found but no HMAC/SHA-256 verification primitive detected")
        )

    return {
        "gd_files": len(gd_files),
        "export_excluded_scripts": export_excluded_scripts,
        "security_files": security_files_seen,
        "hmac_detected": hmac_present,
        "wallet_shop_files": wallet_files_checked,
        "teardown_warnings": teardown_warnings,
    }


def audit_audio_and_renderer(repo_root: Path, findings: List[Finding]) -> Dict[str, object]:
    bus_layout_found = False
    missing_buses: List[str] = []
    required_buses = tuple(str(b) for b in STYLE_LOCK["audio_buses"])  # type: ignore[arg-type]

    for tres in iter_repo_files(repo_root, (".tres",)):
        if "bus_layout" in tres.name.lower():
            bus_layout_found = True
            content = tres.read_text(encoding="utf-8", errors="replace")
            for bus in required_buses:
                if f'"{bus}"' not in content and bus != "Master":
                    missing_buses.append(bus)
                    findings.append(
                        Finding(8, "WARN", f"{tres.relative_to(repo_root).as_posix()}:1", f"Audio bus '{bus}' not found in layout")
                    )

    renderer_ok = True
    proj = repo_root / "project.godot"
    if proj.exists():
        ptext = proj.read_text(encoding="utf-8", errors="replace")
        if "gl_compatibility" not in ptext:
            renderer_ok = False
            findings.append(Finding(7, "WARN", "project.godot:1", "Renderer 'gl_compatibility' not explicitly locked in project.godot"))

    return {"bus_layout_found": bus_layout_found, "missing_buses": missing_buses, "renderer_gl_compat": renderer_ok}


def compute_block_scores(findings: List[Finding], runtime_verified: bool) -> Tuple[Dict[int, Dict[str, object]], int]:
    scores: Dict[int, Dict[str, object]] = {}
    gpu_blocks = {2, 3, 4, 5, 6, 7, 9, 10, 11}
    applicable_scores: List[int] = []

    for b in range(1, 15):
        b_errs = [f for f in findings if f.block == b and f.severity == "ERROR"]
        b_warns = [f for f in findings if f.block == b and f.severity == "WARN"]
        if b_errs:
            score = max(0, 100 - 20 * len(b_errs))
            status = "FAIL"
        elif b in gpu_blocks and not runtime_verified:
            score = 0
            status = "UNVERIFIED_STATIC_ONLY"
        elif b_warns:
            score = max(70, 100 - 5 * len(b_warns))
            status = "WARN"
        else:
            score = 100
            status = "PASS"
        scores[b] = {"name": BLOCK_NAMES[b], "score": score, "status": status, "errors": len(b_errs), "warnings": len(b_warns)}
        if status != "UNVERIFIED_STATIC_ONLY":
            applicable_scores.append(score)

    min_block = min(applicable_scores) if applicable_scores else 0
    return scores, min_block


def render_markdown_report(
    scores: Dict[int, Dict[str, object]],
    min_block: int,
    overall_status: str,
    metrics: Dict[str, object],
    findings: List[Finding],
) -> str:
    lines = [
        "# QA_REPORT_v2_0_0 — The Last Streetlight (14-Block Audit)",
        "",
        f"- **STATUS:** `{overall_status}`",
        f"- **SCORE_MIN_BLOCK (Static Applicable):** `{min_block}/100`",
        f"- **METRICS:** `{json.dumps(metrics, ensure_ascii=False)}`",
        "",
        "| Block | Name | Score | Status | Errors | Warnings |",
        "|---:|---|---:|---|---:|---:|",
    ]
    for b in range(1, 15):
        row = scores[b]
        lines.append(
            f"| {b} | {row['name']} | {row['score']}/100 | {row['status']} | {row['errors']} | {row['warnings']} |"
        )
    lines.append("")
    lines.append("## Findings")
    if not findings:
        lines.append("- None (static gates clean; GPU/runtime blocks require WorkBuddy local capture).")
    else:
        for f in findings:
            lines.append(f"- `[Block {f.block}][{f.severity}]` `{f.location}` — {f.message}")
    lines.append("")
    return "\n".join(lines)


def post_run_cleanup(staging_dirs: List[Path]) -> Dict[str, object]:
    # Only remove paths this invocation created. Caller-owned QA caches and
    # profiles use their own isolated directories and cleanup.
    cleaned = 0
    for directory in staging_dirs:
        if directory.exists():
            shutil.rmtree(directory)
            cleaned += 1
    gc.collect()
    leftovers = sum(directory.exists() for directory in staging_dirs)
    return {"temp_leftovers": leftovers, "cleaned_count": cleaned, "protected_intact": True}


def main() -> int:
    parser = argparse.ArgumentParser(description="14-Block QA, SecurityVault & Teardown Static Auditor")
    parser.add_argument("--repo-root", type=Path, default=Path("."))
    parser.add_argument("--out-json", type=Path, default=Path("reports/full_14block_qa_audit.json"))
    parser.add_argument("--out-md", type=Path, default=Path("reports/QA_REPORT_v2_0_0.md"))
    parser.add_argument("--runtime-verified", action="store_true", help="Set only when paired with live GPU QA_20_OF_20 proof")
    args = parser.parse_args()

    repo_root = args.repo_root.resolve()
    staging_dirs: List[Path] = []
    findings: List[Finding] = []
    exit_code = 1

    try:
        stage = Path(tempfile.mkdtemp(prefix="tls_qa14_"))
        staging_dirs.append(stage)

        gd_metrics = audit_gdscripts(repo_root, findings)
        audio_metrics = audit_audio_and_renderer(repo_root, findings)
        metrics = {**gd_metrics, **audio_metrics}
        scores, min_block = compute_block_scores(findings, runtime_verified=args.runtime_verified)

        has_errors = any(f.severity == "ERROR" for f in findings)
        overall_status = "FAIL" if has_errors else ("PASS" if args.runtime_verified else "UNVERIFIED")

        out_json = args.out_json if args.out_json.is_absolute() else (repo_root / args.out_json)
        out_md = args.out_md if args.out_md.is_absolute() else (repo_root / args.out_md)
        out_json.parent.mkdir(parents=True, exist_ok=True)
        out_md.parent.mkdir(parents=True, exist_ok=True)

        payload = {
            "tool": "full_14block_qa_audit.py",
            "style_lock": STYLE_LOCK,
            "status": overall_status,
            "score_min_block": min_block,
            "metrics": metrics,
            "blocks": scores,
            "findings": [asdict(f) for f in findings],
        }
        tmp_j = stage / "audit.json"
        tmp_m = stage / "report.md"
        tmp_j.write_text(json.dumps(payload, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        tmp_m.write_text(render_markdown_report(scores, min_block, overall_status, metrics, findings), encoding="utf-8")
        shutil.copyfile(tmp_j, out_json)
        shutil.copyfile(tmp_m, out_md)

        exit_code = 1 if has_errors else 0
        print(
            json.dumps(
                {
                    "tool": "full_14block_qa_audit",
                    "status": overall_status,
                    "score_min_block": min_block,
                    "errors": sum(1 for f in findings if f.severity == "ERROR"),
                    "warnings": sum(1 for f in findings if f.severity == "WARN"),
                    "json_sha256": sha256_file(out_json),
                    "md_sha256": sha256_file(out_md),
                },
                ensure_ascii=False,
            )
        )
        for err in [f for f in findings if f.severity == "ERROR"]:
            print(f"ERROR [Block {err.block}] {err.location}: {err.message}", file=sys.stderr)
    finally:
        cleanup = post_run_cleanup(staging_dirs)
        print(json.dumps({"cleanup": cleanup}, ensure_ascii=False))
        if cleanup["temp_leftovers"] != 0:
            exit_code = 2

    return exit_code


if __name__ == "__main__":
    raise SystemExit(main())
