"""Check release tree invariants without generating reports in the checkout."""

import csv
import json
import re
import shutil
import subprocess
import sys
from pathlib import Path

from tools import audit_and_patch_mobile as mobile
from tools import optimize_mobile_media as media
from tools import verify_release_gates as release
from tools import verify_wave2_all_gates as wave2


ROOT = Path(__file__).resolve().parents[2]
MAX_TREE_BYTES = 45 * 1024 * 1024
MAP_MARKER = re.compile(r"\b(?:register_)?(?:enemy|item|npc)_marker\w*\b", re.IGNORECASE)


def source_paths():
    entries = subprocess.check_output(
        ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"], cwd=ROOT,
    ).decode("utf-8").split("\0")
    return sorted({ROOT / entry for entry in entries if entry and (ROOT / entry).is_file()})


def verify_project_sources(paths):
    total_size = sum(path.stat().st_size for path in paths)
    if total_size > MAX_TREE_BYTES:
        raise ValueError(f"Release tree is {total_size} bytes; limit is {MAX_TREE_BYTES}")
    mapping = ROOT / "scripts/overhaul/Wave2ProgressionMap.gd"
    if MAP_MARKER.search(mapping.read_text(encoding="utf-8")):
        raise ValueError("Progression map contains enemy, NPC or item markers")
    wifi = mobile.audit_wifi_bonus_leftovers(ROOT)["wifi_hits"]
    if wifi:
        raise ValueError(f"Wi-Fi bonus reference at {wifi[0]['location']}")
    translations = ROOT / "data/i18n"
    if {p.stem for p in translations.glob("*.json")} != {"en", "ru"}:
        raise ValueError("Expected exactly the en and ru translation JSON files")
    for path in sorted((ROOT / "data").rglob("*.json")):
        try:
            json.loads(path.read_text(encoding="utf-8"))
        except json.JSONDecodeError as error:
            raise ValueError(f"{path.relative_to(ROOT)}: {error}") from error
    with (translations / "translations.csv").open(encoding="utf-8", newline="") as file:
        rows = csv.reader(file, strict=True)
        if next(rows, None) != ["keys", "en", "ru"]:
            raise ValueError("Unexpected translation CSV header")
        for row in rows:
            if len(row) != 3:
                raise ValueError(f"Unexpected translation CSV field count at line {rows.line_num}")
    for script in wave2.REQUIRED_WAVE2_SCRIPTS:
        if not (ROOT / script).is_file():
            raise ValueError(f"Missing required GDScript {script}")
    for texture in wave2.REQUIRED_TEXTURE_SETS:
        for suffix in ("albedo", "normal", "orm"):
            path = ROOT / "assets/textures/wave2" / f"{texture}_{suffix}.png"
            if not path.is_file() or path.stat().st_size <= 200:
                raise ValueError(f"Missing or empty texture {path.relative_to(ROOT)}")
    print(f"Project sources pass; release tree is {total_size}/{MAX_TREE_BYTES} bytes")


def verify_mobile_sources():
    project = mobile.patch_project_godot(ROOT / "project.godot", apply_changes=False)
    if project["status"] != "CLEAN":
        raise ValueError(f"Mobile project settings: {project['changes']}")
    presets = mobile.patch_export_presets(ROOT / "export_presets.cfg", apply_changes=False)
    if presets["status"] != "CLEAN":
        raise ValueError(f"Mobile export settings: {presets['changes']}")
    scenes = mobile.audit_tscn_collisions_and_ui(ROOT)
    assets = mobile.audit_assets_bloat(ROOT)
    for findings in (scenes["collision_findings"], scenes["ui_findings"], assets["issues"],
                     release.check_broken_res_references(ROOT), release.check_overhaul_code_hygiene(ROOT)):
        if findings:
            raise ValueError(str(findings[0]))
    if not release.check_backup_gdignore(ROOT):
        raise ValueError("Raw media backup lacks .gdignore")
    print("Mobile settings, resources and asset budgets pass")


def verify_media(paths):
    for tool in ("ffmpeg", "ffprobe"):
        if not shutil.which(tool):
            raise ValueError(f"Required CI tool unavailable: {tool}")
    count = 0
    for path in paths:
        relative = path.relative_to(ROOT)
        if set(relative.parts) & media.EXCLUDE_DIRS or relative.as_posix().startswith("store/icon-adaptive/"):
            continue
        suffix = path.suffix.lower()
        if suffix in {".wav", ".mp3", ".flac", ".ogg"}:
            result = media.optimize_audio_file(ROOT, path, apply_changes=False, rename_map={})
        elif suffix in {".png", ".jpg", ".jpeg", ".webp"}:
            result = media.optimize_texture_file(ROOT, path, apply_changes=False)
        else:
            continue
        count += 1
        if not result["pass"]:
            raise ValueError(f"Media verification failed for {relative}: {result}")
    print(f"Media budgets pass for {count} files")


if __name__ == "__main__":
    try:
        paths = source_paths()
        verify_project_sources(paths)
        verify_mobile_sources()
        verify_media(paths)
    except (OSError, ValueError, csv.Error, subprocess.SubprocessError) as error:
        sys.exit(f"ERROR: {error}")
