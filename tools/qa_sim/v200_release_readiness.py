#!/usr/bin/env python3
"""v2.0.0 static release checks. SHA-256 covers active paths and contents."""
from __future__ import annotations

import argparse
import ast
import configparser
import csv
import fnmatch
import gc
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
from collections.abc import Iterator

EXCLUDED = {".git", ".godot", "_backup_raw_media", "build"}
PROTECTED = {".git", "_backup_raw_media"}
OPTIONS = {
    "version/name": '"2.0.0"', "version/code": "21",
    "package/unique_name": '"com.maxsimkasky.laststreetlight"',
    "package/signed": "true", "graphics/opengl_debug": "false",
    "permissions/internet": "true",
    "gradle_build/use_gradle_build": "true",
    "gradle_build/android_source_template": '"res://build/rewarded_android_source.zip"',
    "architectures/arm64-v8a": "true",
}
CONTROLS = {
    "scripts/autoload/SecurityVault.gd": (
        ".hmac_digest(", ".generate_random_bytes(", "tamper_detected.emit(", "func verify_integrity("),
    "scripts/systems/integrity_guard.gd": (
        "window_is_off(", "MAX_TIME_SCALE", "MAX_TICK_DISPLACEMENT_M", '"isDebuggerConnected"', "VITALS_SLACK"),
    "scripts/core/save_system.gd": (".hmac_digest(", 'path.contains("..")', ".write_checkpoint("),
}
LOCALE = "scripts/i18n/localization_manager.gd"
MAPS = {
    "scripts/ui/district_map.gd", "scripts/ui/city_map.gd",
    "scripts/overhaul/Wave2ProgressionMap.gd", "scripts/overhaul/Style3OrganicCityMap.gd",
    "scripts/overhaul/OrganicCityMapRenderer.gd",
}
FORBIDDEN = re.compile(r"\b(?:Expression\s*\.\s*new|str_to_var|OS\s*\.\s*execute|god_mode|noclip)\b", re.I)
MARKERS = re.compile(r"(?:enem(?:y|ies)|monsters?|items?)_?(?:map_?)?markers?|markers?_?(?:enemy|monster|item)", re.I)
REFERENCE = re.compile(r"""["']\*?res://([^"'\n]+?\.[\w]+)["']""")
COMMENTS = re.compile(r"""("(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')|\#[^\n]*""")
# Build artifacts assembled at export time. A clean checkout never contains them,
# so their reference is validated against the producer and its inputs instead.
GENERATED_REFS = {
    ("scripts/tools/_asset_check.gd", "build/rewarded_android_source.zip"): (
        "tools/release/prepare_rewarded_android.py",
        "data/config/ads_config.json",
        "android/rewarded/MapRewardAds.java",
        "android/rewarded/dependencies.gradle",
        "android/rewarded/manifest-entries.xml",
    ),
}


def raise_walk_error(error: OSError) -> None:
    raise error


def generated_ref_resolved(root: Path, source: str, target: str) -> bool:
    inputs = GENERATED_REFS.get((source, target))
    return bool(inputs) and all((root / name).is_file() for name in inputs)


def temporary(root: Path) -> Iterator[Path]:
    for base, dirs, files in os.walk(root, onerror=raise_walk_error):
        parent = Path(base)
        dirs[:] = sorted(set(dirs) - PROTECTED)
        for name in dirs.copy():
            if name in {"__pycache__", ".ruff_cache"}:
                dirs.remove(name)
                yield parent / name
        for name in sorted(files):
            if name.endswith((".tmp", ".pyc", ".pyo")):
                yield parent / name


def cleanup(root: Path) -> None:
    for path in temporary(root):
        rel = path.relative_to(root)
        if rel.is_relative_to("store") or rel.is_relative_to(".github/workflows"):
            continue
        if path.is_symlink() or path.is_file():
            path.unlink()
        else:
            shutil.rmtree(path)


def active_files(root: Path) -> Iterator[Path]:
    for base, dirs, files in os.walk(root, onerror=raise_walk_error):
        dirs[:] = sorted(set(dirs) - EXCLUDED)
        for name in sorted(files):
            if name != ".git" and not name.endswith(".translation"):
                yield Path(base) / name


def verify(root: Path, report: dict[str, object], errors: list[str]) -> None:
    cfg = configparser.ConfigParser(interpolation=None, delimiters=("=",))
    cfg.optionxform = str
    cfg.read_string((root / "export_presets.cfg").read_text(encoding="utf-8"))
    project = (root / "project.godot").read_text(encoding="utf-8")
    application = re.search(r"(?ms)^\[application\][^\n]*\n(.*?)(?=^\[|\Z)", project)
    if not application or re.findall(r"(?m)^config/version\s*=\s*(.*)$", application[1]) != ['"2.0.0"']:
        errors.append("project.godot application version")
    autoload = re.search(r"(?ms)^\[autoload\][^\n]*\n(.*?)(?=^\[|\Z)", project)
    binding = f'LocalizationManager="*res://{LOCALE}"'
    if not autoload or binding not in autoload[1].splitlines():
        errors.append("project.godot LocalizationManager binding")
    for index in (0, 3):
        section = f"preset.{index}"
        for key, expected in {"export_debug": "false", **OPTIONS}.items():
            group = section if key == "export_debug" else section + ".options"
            if cfg.get(group, key, fallback=None) != expected:
                errors.append(f"{group} {key} expected {expected}")
    filters = [
        tuple(cfg.get(s, "exclude_filter", fallback="").strip('"').split(","))
        for s in cfg.sections() if re.fullmatch(r"preset\.\d+", s)
    ]
    if not (root / "_backup_raw_media/.gdignore").is_file():
        errors.append("missing _backup_raw_media/.gdignore")
    with (root / "data/i18n/translations.csv").open(encoding="utf-8-sig", newline="") as source:
        generated = {f"data/i18n/translations.{lang}.translation"
                     for lang in next(csv.reader(source), [])[1:]}
    required = set(CONTROLS) | MAPS | {LOCALE}
    digest = hashlib.sha256()
    size = 0
    broken: set[str] = set()
    for path in active_files(root):
        rel = path.relative_to(root).as_posix()
        content = path.read_bytes()
        size += len(content)
        digest.update(os.fsencode(rel) + b"\0" + hashlib.sha256(content).digest())
        if path.suffix not in {".tscn", ".tres", ".gd", ".godot"}:
            continue
        code = COMMENTS.sub(lambda m: m[1] or "", content.decode("utf-8"))
        for target in REFERENCE.findall(code):
            if "%" in target or target in generated or (root / target).is_file():
                continue
            if not generated_ref_resolved(root, rel, target):
                broken.add(f"{rel} -> {target}")
        required.discard(rel)
        for token in CONTROLS.get(rel, ()):
            if token not in code:
                errors.append(f"{rel} missing {token}")
        if rel == LOCALE:
            decl = re.search(r"(?m)^const\s+SUPPORTED\b[^=\n]*=\s*(\[[^\]]*\])\s*$", code)
            if not decl or ast.literal_eval(decl[1]) not in (["ru", "en"], ["en", "ru"]):
                errors.append(f"{rel} SUPPORTED")
        map_name = path.stem.lower().replace("_", "")
        map_source = rel in MAPS or "districtmap" in map_name or "citymap" in map_name
        if map_source and MARKERS.search(code):
            errors.append(f"{rel} enemy/item marker")
        if rel.startswith("scripts/") and path.suffix == ".gd" and FORBIDDEN.search(code):
            if any(not any(fnmatch.fnmatchcase(rel, pat) for pat in patterns) for patterns in filters):
                errors.append(f"{rel} forbidden API or cheat")
    errors.extend(f"missing {rel}" for rel in sorted(required))
    errors.extend(sorted(broken))
    report.update(active_repo_mb=round(size / 1048576, 2), sha256=digest.hexdigest(),
                  broken_refs=len(broken))
    if size > 45 * 1048576:
        errors.append("active repository exceeds 45 MiB")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", type=Path, default=Path("."))
    root: Path = parser.parse_args().repo.resolve()
    skip_cleanup = os.environ.get("TLS_SKIP_TEMP_CLEANUP") == "1"
    errors: list[str] = []
    report: dict[str, object] = {"sha256": None, "active_repo_mb": None, "failures": errors}
    project = (root / "project.godot").is_file()
    leftovers: int | None = None
    try:
        if not project:
            raise ValueError("missing project.godot")
        if not skip_cleanup:
            cleanup(root)
        verify(root, report, errors)
    except (OSError, UnicodeError, ValueError, SyntaxError, configparser.Error, csv.Error) as exc:
        errors.append(str(exc))
    finally:
        try:
            if project:
                if not skip_cleanup:
                    cleanup(root)
                leftovers = sum(1 for _ in temporary(root))
        except OSError as exc:
            errors.append(str(exc))
        finally:
            gc.collect()
    report.update(cleanup={"temp_leftovers": leftovers, "skipped": skip_cleanup}, passed=not errors and leftovers == 0)
    print(json.dumps(report, sort_keys=True))
    return 0 if report["passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
