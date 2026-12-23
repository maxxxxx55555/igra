#!/usr/bin/env python3
"""Deterministic CI Workflow, Export Preset, AAB Gate & res:// Reference Auditor for The Last Streetlight."""

from __future__ import annotations

import argparse
import configparser
import hashlib
import json
import os
import re
import sys
import tempfile
from dataclasses import asdict, dataclass
from pathlib import Path
from typing import Dict, List

STYLE_LOCK: Dict[str, object] = {
    "project": "The Last Streetlight",
    "target_version": "2.0.0",
    "godot_version": "4.7",
    "renderer": "gl_compatibility",
    "perf_budgets": {
        "desktop_igpu": {"fps": 60, "p95_ms": 20, "draw_calls": 250, "lights": 8, "vram_mb": 512, "voices": 48},
        "mobile": {"fps": 30, "p95_ms": 33, "draw_calls": 150, "lights": 4, "vram_mb": 256, "voices": 24},
    },
    "protected_names": (".git", "keys", ".signing", "app_userdata"),
}

SECRET_LEAK_RE = re.compile(
    r"""^\s*(?:keystore/(?:release|debug)_password|(?:GODOT_)?ANDROID_(?:KEYSTORE(?:_RELEASE|_DEBUG)?_PASSWORD|KEY_PASSWORD|STORE_PASSWORD|PASSWORD))\s*[:=]\s*(.+)$""",
    re.IGNORECASE,
)
OLD_ACTION_RE = re.compile(r"uses:\s*actions/(checkout|setup-python|upload-artifact|download-artifact)@v[123]\b")
GDSCRIPT_TOKEN = re.compile(r"""(?P<string>"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')|(?P<comment>\#[^\n]*)""")
RES_REF_RE = re.compile(r"""["'](res://[^"'\r\n]*)["']""")
LOAD_START = r"\b(?:preload|load)\s*\(\s*\(*\s*"
LITERAL_LOAD_RE = re.compile(LOAD_START + r"$")
LOAD_VARIABLE_RE = re.compile(LOAD_START + r"([A-Za-z_]\w*)\s*[),]")
VARIABLE_ASSIGNMENT_RE = re.compile(r"\b([A-Za-z_]\w*)\s*(?::\s*String\s*)?:?=\s*$")
PATH_TAIL = re.compile(
    r"""\s*(?:\+|(?P<join>\.path_join\s*\())\s*(?:"([^"\r\n]*)"|'([^'\r\n]*)')(?(join)\s*\))"""
)
PATH_TOKEN = re.compile(GDSCRIPT_TOKEN.pattern + r"|(?P<base>\b[A-Za-z_]\w*)(?=" + PATH_TAIL.pattern + ")")
GODOT_VER_RE = re.compile(r"\b4\.(\d+)\b")
RESOURCE_SOURCES = {".gd", ".tscn", ".tres", ".gdshader", ".gdshaderinc", ".godot"}


def inline_secret(line: str) -> bool:
    match = SECRET_LEAK_RE.match(line)
    if not match:
        return False
    value = match.group(1).split(" #", 1)[0].strip().strip("\"'")
    return bool(value) and not value.startswith(("${{", "$", "%"))


@dataclass(frozen=True)
class Finding:
    severity: str
    category: str
    location: str
    message: str


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def audit_workflows(repo_root: Path, findings: List[Finding]) -> Dict[str, int]:
    wf_dir = repo_root / ".github" / "workflows"
    if not wf_dir.exists():
        findings.append(Finding("ERROR", "ci_workflow", ".github/workflows:1", "No .github/workflows directory found"))
        return {"workflow_files": 0}

    wf_files = sorted(list(wf_dir.glob("*.yml")) + list(wf_dir.glob("*.yaml")))
    if not wf_files:
        findings.append(Finding("ERROR", "ci_workflow", ".github/workflows:1", "No workflow files found"))
    target_minor = str(STYLE_LOCK["godot_version"]).split(".")[1]

    for wf in wf_files:
        rel = wf.relative_to(repo_root).as_posix()
        lines = wf.read_text(encoding="utf-8", errors="replace").splitlines()
        for idx, line in enumerate(lines, start=1):
            if inline_secret(line):
                findings.append(Finding("ERROR", "secret_leak", f"{rel}:{idx}", "Hardcoded keystore/signing secret in workflow"))
            if OLD_ACTION_RE.search(line):
                findings.append(Finding("WARN", "deprecated_action", f"{rel}:{idx}", f"Deprecated GitHub Action version: {line.strip()}"))
            if "godot" in line.lower():
                for m in GODOT_VER_RE.finditer(line):
                    if m.group(1) != target_minor:
                        findings.append(
                            Finding("ERROR", "engine_pin", f"{rel}:{idx}", f"Godot version 4.{m.group(1)} mismatches locked 4.{target_minor}")
                        )
            if re.search(r"\b(?:godot|\$engine)\b.*\s--export-debug\b", line, re.IGNORECASE):
                findings.append(Finding("ERROR", "android_debug", f"{rel}:{idx}", "Release workflows must use --export-release"))
    return {"workflow_files": len(wf_files)}


def audit_export_presets(repo_root: Path, target_version: str, findings: List[Finding]) -> Dict[str, object]:
    cfg = repo_root / "export_presets.cfg"
    if not cfg.exists():
        findings.append(Finding("ERROR", "export_presets", "export_presets.cfg:1", "export_presets.cfg not found in repo root"))
        return {"export_presets_found": False, "aab_preset_detected": False}

    lines = cfg.read_text(encoding="utf-8", errors="replace").splitlines()
    config = configparser.ConfigParser(interpolation=None)
    try:
        config.read_string("\n".join(lines))
    except configparser.Error:
        findings.append(Finding("ERROR", "export_presets", "export_presets.cfg:1", "Malformed Godot export preset sections"))
        return {"export_presets_found": True, "aab_preset_detected": False}

    for idx, line in enumerate(lines, start=1):
        if inline_secret(line):
            findings.append(Finding("ERROR", "secret_leak", f"export_presets.cfg:{idx}", "Hardcoded keystore password in export_presets.cfg"))

    counts = {".aab": 0, ".apk": 0}
    arm64_enabled = True
    for section in config.sections():
        if not re.fullmatch(r"preset\.\d+", section) or config[section].get("platform") != '"Android"':
            continue
        preset = config[section]
        options_name = section + ".options"
        options = config[options_name] if options_name in config else {}
        ext = Path(preset.get("export_path", "").strip('"')).suffix.lower()
        line = next(i for i, text in enumerate(lines, 1) if text.strip() == f"[{section}]")
        location = f"export_presets.cfg:{line}"
        if ext not in counts:
            findings.append(Finding("ERROR", "android_format", location, "Android preset requires an AAB or APK export path"))
            continue
        counts[ext] += 1
        if options.get("version/name") != f'"{target_version}"':
            findings.append(Finding("ERROR", "version_sync", location, f"Android version/name must equal {target_version}"))
        if preset.get("export_debug") != "false" or options.get("package/signed") != "true":
            findings.append(Finding("ERROR", "android_debug", location, "Android release preset must disable debug and enable signing"))
        if options.get("gradle_build/use_gradle_build") != "true" or options.get("gradle_build/export_format") != str(int(ext == ".aab")):
            findings.append(Finding("ERROR", "android_format", location, "Gradle export format must agree with the output extension"))
        if options.get("architectures/arm64-v8a") != "true":
            arm64_enabled = False
            findings.append(Finding("ERROR", "android_abi", location, "This release preset must enable arm64-v8a"))

    for ext, count in counts.items():
        if count != 1:
            findings.append(Finding("ERROR", "android_format", "export_presets.cfg:1", f"Expected exactly one Android {ext} release preset"))
    return {
        "export_presets_found": True,
        "aab_preset_detected": bool(counts[".aab"]),
        "apk_preset_detected": bool(counts[".apk"]),
        "arm64_enabled": arm64_enabled and all(counts.values()),
    }


def resource_files(repo_root: Path):
    for directory, folders, names in os.walk(repo_root):
        parent = Path(directory)
        folders[:] = sorted(
            name for name in folders
            if not name.startswith(".") and not (parent / name / ".gdignore").is_file()
        )
        for name in sorted(names):
            yield (parent / name).relative_to(repo_root).as_posix()


def resource_targets(source: str, is_script: bool):
    if is_script:
        # Replace comments without changing positions, so multiline calls and
        # quoted '#' characters still use their original source locations.
        source = GDSCRIPT_TOKEN.sub(
            lambda token: " " * len(token[0]) if token["comment"] else token[0], source
        )
        loaded_names = set(LOAD_VARIABLE_RE.findall(source))
        # Resolve named bases in source order as the candidate generator advances.
        bases = {}
        candidates = (
            (token, bases[token["base"]] if token["base"] else token[0][1:-1])
            for token in PATH_TOKEN.finditer(source)
            if token["base"] in bases or token[0][1:-1].startswith("res://")
        )
    else:
        candidates = ((match, match[1]) for match in RES_REF_RE.finditer(source))
    for match, uri in candidates:
        end = match.end()
        while is_script and (tail := PATH_TAIL.match(source, end)):
            part = tail[2] if tail[2] is not None else tail[3]
            if tail["join"] and not uri.endswith("/") and not part.startswith("/"):
                uri += "/"
            uri += part
            end = tail.end()
        if not uri[6:] or any(char in uri for char in "*{%") or (is_script and source[end:].lstrip().startswith("+")):
            continue
        if is_script:
            prefix = source[max(0, match.start() - 160):match.start()]
            assignment = VARIABLE_ASSIGNMENT_RE.search(prefix)
            if assignment:
                bases[assignment[1]] = uri
            # GDScript also names output files and negative QA fixtures. A
            # literal is an input here if it is loaded directly or via a name.
            if not LITERAL_LOAD_RE.search(prefix) and not (assignment and assignment[1] in loaded_names):
                continue
        yield source.count("\n", 0, match.start()) + 1, uri


def audit_res_references(repo_root: Path, findings: List[Finding]) -> Dict[str, int]:
    refs_checked = 0
    broken_refs = 0
    files = set(resource_files(repo_root))
    # Godot's CSV importer generates the en and ru Translation resources.
    for path in tuple(files):
        if path.endswith("/translations.csv"):
            files.update(str(Path(path).with_suffix(f".{locale}.translation")).replace("\\", "/") for locale in ("en", "ru"))
    for rel in sorted(files):
        if Path(rel).suffix not in RESOURCE_SOURCES or not (repo_root / rel).is_file():
            continue
        source = (repo_root / rel).read_text(encoding="utf-8", errors="replace")
        for idx, uri in resource_targets(source, rel.endswith(".gd")):
            if uri.endswith("/"):
                continue
            refs_checked += 1
            if uri.removeprefix("res://") not in files:
                broken_refs += 1
                findings.append(Finding("ERROR", "broken_res_ref", f"{rel}:{idx}", f"Missing resource target: {uri}"))
    return {"res_refs_checked": refs_checked, "broken_res_refs": broken_refs}


def write_report(path: Path, report: dict):
    # Stage beside the output for an atomic replace. Touch only files owned by this run.
    tmp = None
    try:
        with tempfile.NamedTemporaryFile(dir=path.parent, prefix=".ci-audit-", suffix=".tmp", delete=False) as handle:
            tmp = Path(handle.name)
            handle.write((json.dumps(report, indent=2, ensure_ascii=False) + "\n").encode("utf-8"))
        tmp.replace(path)
    finally:
        if tmp is not None:
            tmp.unlink(missing_ok=True)


def main() -> int:
    parser = argparse.ArgumentParser(description="CI Workflow, Export Preset & res:// Auditor")
    parser.add_argument("--repo-root", type=Path, default=Path("."))
    parser.add_argument("--target-version", type=str, default=str(STYLE_LOCK["target_version"]))
    parser.add_argument("--out", type=Path, default=Path("reports/ci_workflow_audit.json"))
    args = parser.parse_args()

    repo_root = args.repo_root.resolve()
    findings: List[Finding] = []
    exit_code = 1

    try:
        wf_stats = audit_workflows(repo_root, findings)
        preset_stats = audit_export_presets(repo_root, args.target_version, findings)
        res_stats = audit_res_references(repo_root, findings)

        errors = [f for f in findings if f.severity == "ERROR"]
        warns = [f for f in findings if f.severity == "WARN"]
        status = "PASS" if not errors else "FAIL"
        score = 100 if not errors and not warns else (95 if not errors else max(0, 100 - 15 * len(errors)))

        out_path = args.out if args.out.is_absolute() else (repo_root / args.out)
        out_path.parent.mkdir(parents=True, exist_ok=True)

        report = {
            "tool": "ci_workflow_auditor.py",
            "style_lock": STYLE_LOCK,
            "target_version": args.target_version,
            "status": status,
            "score_min_block": score,
            "metrics": {**wf_stats, **preset_stats, **res_stats},
            "error_count": len(errors),
            "warn_count": len(warns),
            "findings": [asdict(f) for f in findings],
        }
        write_report(out_path, report)

        exit_code = 0 if status == "PASS" else 1
        print(
            json.dumps(
                {
                    "tool": "ci_workflow_auditor",
                    "status": status,
                    "score_min_block": score,
                    "errors": len(errors),
                    "warnings": len(warns),
                    "report": str(out_path),
                    "sha256": sha256_file(out_path),
                },
                ensure_ascii=False,
            )
        )
        for err in errors:
            print(f"ERROR [{err.category}] {err.location}: {err.message}", file=sys.stderr)
    finally:
        if "out_path" in locals():
            leftovers = len(list(out_path.parent.glob(".ci-audit-*.tmp")))
            print(json.dumps({"cleanup": {"temp_leftovers": leftovers}}))
            if leftovers:
                exit_code = 2

    return exit_code


if __name__ == "__main__":
    raise SystemExit(main())
