#!/usr/bin/env python3
"""Master Release Gatekeeper for Samsung Galaxy A32 overhaul (blocks release on any violation)."""

from __future__ import annotations

import argparse
import configparser
import xml.etree.ElementTree as ET
import zipfile
import ast
import hashlib
import json
import os
import re
import subprocess
import sys
from fnmatch import fnmatchcase
from pathlib import Path
from typing import Any, Dict, List

EXCLUDE_DIRS = {
    ".git", ".godot", ".import", "_backup_raw_media",
    "_chat_upload_batches", "builds", "build", "export", "addons",
}
RES_REF_RE = re.compile(r'res://([A-Za-z0-9_./\-]+\.[A-Za-z0-9]+)')
STUB_RE = re.compile(r"(?m)(#\s*(TODO|FIXME|XXX)|^\s*pass\s*$)")


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def has_rewarded_template_producer(repo: Path, target: str) -> bool:
    builder = repo / "tools/release/prepare_rewarded_android.py"
    inputs = (
        builder,
        repo / "data/config/ads_config.json",
        repo / "android/rewarded/MapRewardAds.java",
        repo / "android/rewarded/dependencies.gradle",
        repo / "android/rewarded/manifest-entries.xml",
    )
    if not all(path.is_file() for path in inputs):
        return False
    try:
        script = ast.parse(builder.read_text(encoding="utf-8"))
    except (OSError, SyntaxError):
        return False
    expected_output = ast.parse(f"ROOT / {target!r}", mode="eval").body
    return any(
        isinstance(statement, ast.Assign)
        and any(isinstance(name, ast.Name) and name.id == "DEFAULT_OUTPUT" for name in statement.targets)
        and ast.dump(statement.value) == ast.dump(expected_output)
        for statement in script.body
    )


def check_broken_res_references(repo: Path) -> List[str]:
    broken: List[str] = []
    for p in sorted(repo.rglob("*")):
        if not p.is_file() or p.suffix.lower() not in {".tscn", ".tres", ".gd", ".godot"}:
            continue
        if any(part in EXCLUDE_DIRS for part in p.parts):
            continue
        text = p.read_text(encoding="utf-8", errors="replace")
        rel_src = str(p.relative_to(repo)).replace("\\", "/")
        for m in RES_REF_RE.finditer(text):
            target = m.group(1)
            if not (repo / target).exists():
                # A clean CI checkout has no Godot import cache: *.translation
                # binaries are generated from translations.csv at import time
                # and are gitignored. The CSV source is the real dependency.
                if (target.startswith("data/i18n/translations.")
                        and target.endswith(".translation")
                        and (repo / "data/i18n/translations.csv").is_file()):
                    continue
                # This QA assertion checks an export preset, not a loaded resource.
                # On a clean checkout, validate its producer and inputs instead.
                if (rel_src == "scripts/tools/_asset_check.gd"
                        and target == "build/rewarded_android_source.zip"
                        and has_rewarded_template_producer(repo, target)):
                    continue
                broken.append(f"{rel_src} -> res://{target}")
    return sorted(set(broken))


def check_overhaul_code_hygiene(repo: Path) -> List[str]:
    issues: List[str] = []
    overhaul_dir = repo / "scripts" / "overhaul"
    if not overhaul_dir.is_dir():
        return ["missing_dir:scripts/overhaul"]
    for p in sorted(overhaul_dir.rglob("*.gd")):
        txt = p.read_text(encoding="utf-8", errors="replace")
        if STUB_RE.search(txt):
            issues.append(f"stub_or_todo_found:{p.relative_to(repo)}")
    return issues


def check_backup_gdignore(repo: Path) -> bool:
    bdir = repo / "_backup_raw_media"
    if not bdir.exists():
        return True
    return (bdir / ".gdignore").is_file()


ALLOWED = {"android.permission.INTERNET", "android.permission.ACCESS_NETWORK_STATE",
           "android.permission.VIBRATE", "com.android.vending.BILLING"}
BILLING = re.compile(r"com\.android\.billingclient:billing:([\w.+-]+)")
ANDROID = "{http://schemas.android.com/apk/res/android}"
TOOLS = "{http://schemas.android.com/tools}"


def check_play(repo: Path) -> List[str]:
    errors = []
    permissions = set()

    def inspect(name: str, source: str) -> None:
        versions = BILLING.findall(source)
        if any(v != "8.3.0" for v in versions):
            errors.append(f"{name}: require Billing 8.3.0, found {versions}")
        if ".gradle" in name or "template" in name.lower():
            for sdk, minimum in (("targetSdk", 35), ("minSdk", 29)):
                for value in re.findall(rf"""\b{sdk}(?:Version)?\s*[=( :]*["']?(\d+)""", source):
                    if int(value) < minimum:
                        errors.append(f"{name}: {sdk} below {minimum}")
        if "queryPurchaseHistoryAsync" in source:
            errors.append(f"{name}: deprecated queryPurchaseHistoryAsync")
        if name.endswith(("AndroidManifest.xml", "manifest-entries.xml")):
            if name.endswith("manifest-entries.xml"):
                source = (f'<root xmlns:android="{ANDROID[1:-1]}" xmlns:tools="{TOOLS[1:-1]}">'
                          + source + '</root>')
            for node in ET.fromstring(source).iter():
                if node.tag == "uses-sdk":
                    for sdk, minimum in (("targetSdkVersion", 35), ("minSdkVersion", 29)):
                        value = node.get(ANDROID+sdk, "")
                        if value.isdigit() and int(value) < minimum:
                            errors.append(f"{name}: {sdk} below {minimum}")
                if node.tag.startswith("uses-permission") and node.get(TOOLS+"node") != "remove":
                    permissions.add(node.get(ANDROID+"name", "unknown"))
                if node.get(ANDROID+"protectionLevel") == "dangerous":
                    errors.append(f"{name}: dangerous permission")

    def relevant(name: str) -> bool:
        return (".gradle" in name or "template" in name or "gradle.properties" in name or
                name.endswith((".java", ".kt", ".kts", ".toml", ".xml", ".tmpl", ".tpl", ".in")))

    for path in repo.rglob("*"):
        name = path.relative_to(repo).as_posix()
        if name.startswith((".git/", "android/build/build/")) or not path.is_file():
            continue
        if path.suffix == ".zip" and re.search("android|template|gradle", name, re.I):
            with zipfile.ZipFile(path) as archive:
                for member in archive.infolist():
                    if relevant(member.filename.lower()):
                        inspect(name + "/" + member.filename, archive.read(member).decode(errors="replace"))
        elif relevant(name.lower()):
            inspect(name, path.read_text(encoding="utf-8", errors="replace"))

    if not (repo / "android/rewarded/manifest-entries.xml").is_file():
        errors.append("Missing Android permissions manifest")
    pin = (repo / "android/billing/dependencies.gradle").read_text(encoding="utf-8")
    if not re.search(r"""(?m)^\s*implementation\s*\(?\s*["']com\.android\.billingclient:billing:8\.3\.0["']""", pin):
        errors.append("missing Billing 8.3.0 implementation")
    if not re.search(r"""\bstrictly\s+["']8\.3\.0["']""", pin):
        errors.append("Billing 8.3.0 must be strictly pinned")
    cfg = configparser.ConfigParser(interpolation=None, delimiters=("=",))
    cfg.read(repo / "export_presets.cfg", encoding="utf-8-sig")
    presets = [key for key in cfg if cfg[key].get("platform") == '"Android"']
    if sorted(cfg[key].get("name", "") for key in presets) != ['"Android"', '"Release APK"']:
        errors.append("Expected Android and Release APK presets")
    required = {"data/config/ads_config.json", "data/integrity_manifest.json",
                "assets/ui/boot_splash_1920x1080.png", "assets/licenses/*.txt"}
    protected = set(required)
    for folder in ("pbr_trillion", "screens_v2", "onboard_v2", "shop", "maps_v2"):
        protected.update(path.relative_to(repo).as_posix() for path in
                         (repo / "assets/textures" / folder).rglob("*") if path.is_file())
    # Cycle 13 retained one card. Keep protecting any future additions.
    active_card = "assets/textures/onboard_v2/onboard_02_light_256x144.webp"
    if not (repo / active_card).is_file():
        errors.append(f"missing runtime file {active_card}")
    protected.difference_update({
        "assets/textures/onboard_v2/onboard_01_spawn_256x144.webp",
        "assets/textures/onboard_v2/onboard_03_streetlight_256x144.webp",
        "assets/textures/onboard_v2/onboard_04_district_256x144.webp",
        "assets/textures/onboard_v2/onboard_05_light_cone_1024x576.webp",
        "assets/textures/onboard_v2/onboard_06_cable_box_1024x576.webp",
        "assets/textures/onboard_v2/onboard_07_crouch_hunter_1024x576.webp",
    })
    protected.update(path.relative_to(repo).as_posix() for path in (repo / "assets/licenses").glob("*.txt"))
    for key in presets:
        includes = set(cfg[key].get("include_filter", "").strip('"').split(","))
        exclusions = cfg[key].get("exclude_filter", "").strip('"').split(",")
        for path in sorted(protected):
            if any(fnmatchcase(path.lower(), pattern.strip().lower()) for pattern in exclusions):
                errors.append(f"{key}: excluded runtime file {path}")
        if required - includes:
            errors.append(f"{key}: missing includes {sorted(required - includes)}")
        options = cfg[key+".options"]
        for option, expected in (("package/signed", "true"), ("version/code", "21"),
                                 ("version/name", '"2.0.0"'), ("package/unique_name", '"com.maxsimkasky.laststreetlight"')):
            if options.get(option) != expected:
                errors.append(f"{key}: expected {option}={expected}")
        for sdk, minimum in (("target_sdk", 36), ("min_sdk", 29)):
            if int(options.get("gradle_build/"+sdk, "0").strip('"')) != minimum:
                errors.append(f"{key}: expected {sdk}={minimum}")
        if options.get("architectures/arm64-v8a") != "true":
            errors.append(f"{key}: missing arm64-v8a")
        enabled = {"android.permission."+k.split("/", 1)[1].upper()
                   for k, v in options.items() if k.startswith("permissions/") and v == "true"}
        custom = options.get("permissions/custom_permissions", "PackedStringArray()")
        actual = permissions | enabled
        if actual != ALLOWED or custom != "PackedStringArray()" or "com.android.vending.BILLING" not in permissions:
            errors.append(f"{key}: permission mismatch {sorted(actual ^ ALLOWED)}, custom={custom}")
    for filename in ("privacy-policy.html", "privacy-policy-template.md"):
        policy = (repo / "store" / filename).read_text(encoding="utf-8").lower()
        for term in ("google play billing", "purchase tokens", "payments", "google admob",
                     "approximate location", "app interactions", "diagnostics", "identifiers",
                     "consent", "non-personalized", "токены", "покупок", "идентификаторы",
                     "неперсонализированную", "примерное местоположение"):
            if term not in policy:
                errors.append(f"{filename}: missing disclosure {term}")
    return errors


def main() -> int:
    parser = argparse.ArgumentParser(description="Verify all Samsung A32 release quality gates")
    parser.add_argument("--repo", required=True, help="Godot project root")
    parser.add_argument("--max-assets-mb", type=float, default=75.0, help="Max uncompressed repo assets MB")
    parser.add_argument("--godot", default="", help="Optional Godot binary path for headless smoke boot")
    args = parser.parse_args()

    repo = Path(args.repo).resolve()
    tools_dir = repo / "tools"
    failures: List[str] = []
    gates: Dict[str, Any] = {}

    try:
        issues = check_play(repo)
    except (OSError, ValueError, KeyError, configparser.Error, ET.ParseError, zipfile.BadZipFile) as exc:
        issues = [f"Invalid Play release inputs: {exc}"]
    gates["google_play"] = {"pass": not issues, "issues": issues}
    failures.extend(issues)

    # 1. Mobile audit gate
    audit_script = tools_dir / "audit_and_patch_mobile.py"
    p_audit = subprocess.run([sys.executable, str(audit_script), "--repo", str(repo)], capture_output=True, text=True)
    gates["audit_and_patch_mobile"] = {"exit": p_audit.returncode, "stdout": p_audit.stdout.strip()}
    if p_audit.returncode != 0:
        failures.append("audit_and_patch_mobile_failed")

    # 2. Media budget verification gate
    media_script = tools_dir / "optimize_mobile_media.py"
    p_media = subprocess.run(
        [sys.executable, str(media_script), "--repo", str(repo), "--verify-only"],
        capture_output=True, text=True,
    )
    gates["optimize_mobile_media_verify"] = {"exit": p_media.returncode, "stdout": p_media.stdout.strip()}
    if p_media.returncode != 0:
        failures.append("media_budget_gate_failed")

    # 3. Total repo size budget
    total_bytes = 0
    for p in repo.rglob("*"):
        if p.is_file() and not any(part in EXCLUDE_DIRS for part in p.parts):
            total_bytes += p.stat().st_size
    total_mb = round(total_bytes / (1024.0 * 1024.0), 2)
    gates["repo_size_budget"] = {"total_mb": total_mb, "max_mb": args.max_assets_mb, "pass": total_mb <= args.max_assets_mb}
    if total_mb > args.max_assets_mb:
        failures.append(f"repo_size_exceeded:{total_mb}MB>{args.max_assets_mb}MB")

    # 4. Broken res:// links
    broken_refs = check_broken_res_references(repo)
    gates["broken_res_references"] = {"count": len(broken_refs), "items": broken_refs[:40]}
    if broken_refs:
        failures.append(f"broken_res_references:{len(broken_refs)}")

    # 5. Overhaul code hygiene
    hygiene_issues = check_overhaul_code_hygiene(repo)
    gates["overhaul_code_hygiene"] = {"issues": hygiene_issues}
    if hygiene_issues:
        failures.append("overhaul_code_hygiene_failed")

    # 6. Backup .gdignore protection
    gdignore_ok = check_backup_gdignore(repo)
    gates["backup_gdignore"] = {"pass": gdignore_ok}
    if not gdignore_ok:
        failures.append("missing_backup_gdignore")

    # 7. Optional Godot headless smoke boot
    if args.godot:
        p_gd = subprocess.run(
            [args.godot, "--headless", "--path", str(repo), "--quit"],
            capture_output=True, text=True, timeout=90,
        )
        combined = (p_gd.stdout + "\n" + p_gd.stderr).strip()
        has_script_err = bool(re.search(r"(SCRIPT ERROR|Parse Error|Shader compilation failed|Cannot load source)", combined, re.IGNORECASE))
        gates["godot_headless_boot"] = {
            "exit": p_gd.returncode,
            "has_errors": has_script_err,
            "tail": combined[-800:],
        }
        if p_gd.returncode != 0 or has_script_err:
            failures.append("godot_headless_boot_failed")

    gate_pass = len(failures) == 0
    report = {
        "gate_pass": gate_pass,
        "failures": failures,
        "gates": gates,
    }
    if os.getenv("TLS_NO_TRACKED_REPORT_WRITE") == "1":
        print(json.dumps(report, indent=2))
        return 0 if gate_pass else 1

    out_path = repo / "RELEASE_GATE_REPORT.json"
    out_path.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(json.dumps({
        "report": str(out_path),
        "report_sha256": sha256_file(out_path),
        "gate_pass": gate_pass,
        "total_mb": total_mb,
        "failures": failures,
    }, indent=2))
    return 0 if gate_pass else 1


if __name__ == "__main__":
    sys.exit(main())
