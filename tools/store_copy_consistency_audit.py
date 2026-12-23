#!/usr/bin/env python3
"""Deterministic Store Copy, README, Manifest & Localization Auditor for The Last Streetlight."""

from __future__ import annotations

import argparse
import csv
import gc
import hashlib
import json
import re
import sys
from dataclasses import asdict, dataclass
from pathlib import Path
from typing import Dict, List, Set, Tuple
from urllib.parse import unquote

STYLE_LOCK: Dict[str, object] = {
    "project": "The Last Streetlight",
    "target_version": "2.0.0",
    "renderer": "gl_compatibility",
    "engine_version": "4.7",
    "locales": ("en", "ru"),
    "ru_headroom_ratio_max": 1.65,
    "play_limits": {
        "title": 30,
        "short_description": 80,
        "full_description": 4000,
    },
    "banned_slop_terms": (
        "epic masterpiece",
        "cinematic masterpiece",
        "ultra-detailed 8k",
        "unleash the power",
        "embark on an unforgettable journey",
        "thrilling adventure awaits",
        "dive into a world of",
        "lorem ipsum",
        "todo:",
        "tbd",
    ),
    "protected_names": (".git", "keys", ".signing", "app_userdata"),
}

PLACEHOLDER_RE = re.compile(r"%%|%(?:\d+\$)?[sdif]|{[a-zA-Z0-9_]+}")
MD_LINK_RE = re.compile(r"\[[^\]]+\]\(([^)#]+)")
SEMVER_RE = re.compile(r"(?<!\d)(\d+\.\d+\.\d+)(?!\d)")
STORE_COPY_RE = re.compile(r"\b(?:epic|cinematic masterpiece|immersive journey|unleash|dive into|thrilling adventure)\b", re.IGNORECASE)
VERSION_HEADING_RE = re.compile(r"^#{1,2} .+$", re.MULTILINE)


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


def iter_files(root: Path, patterns: Tuple[str, ...]) -> List[Path]:
    excluded = {".git", ".godot", ".import", "node_modules", "__pycache__", ".venv", "venv"}
    found: List[Path] = []
    for p in root.rglob("*"):
        if any(part in excluded for part in p.parts):
            continue
        if p.is_file() and any(p.name.lower().endswith(ext) for ext in patterns):
            found.append(p)
    return sorted(found)


def check_markdown_docs(repo_root: Path, target_version: str, findings: List[Finding]) -> Dict[str, object]:
    md_files = [
        p for p in iter_files(repo_root, (".md", ".txt"))
        if p.name.lower().startswith(("readme", "changelog", "release"))
        or any(seg in {"docs", "store", "metadata", "fastlane"} for seg in (s.lower() for s in p.parts))
    ]
    banned = tuple(str(x).lower() for x in STYLE_LOCK["banned_slop_terms"])  # type: ignore[arg-type]
    version_hits = 0
    checked_links = 0

    for md in md_files:
        rel = md.relative_to(repo_root).as_posix()
        try:
            lines = md.read_text(encoding="utf-8").splitlines()
        except UnicodeDecodeError:
            findings.append(Finding("ERROR", "encoding", f"{rel}:1", "Non-UTF-8 text file"))
            continue

        for idx, line in enumerate(lines, start=1):
            lower = line.lower()
            for term in banned:
                if term in lower:
                    findings.append(
                        Finding("ERROR", "anti_slop", f"{rel}:{idx}", f"Banned placeholder/slop phrase: '{term}'")
                    )
            if target_version in line:
                version_hits += 1

            if md.suffix.lower() == ".md":
                for m in MD_LINK_RE.finditer(line):
                    fields = m.group(1).strip().split()
                    if not fields:
                        continue
                    raw_target = unquote(fields[0].strip("<>"))
                    if raw_target.startswith(("http://", "https://", "mailto:", "tel:", "#")):
                        continue
                    checked_links += 1
                    resolved = (md.parent / raw_target).resolve()
                    if not resolved.exists():
                        findings.append(
                            Finding("ERROR", "broken_link", f"{rel}:{idx}", f"Missing relative link target: {raw_target}")
                        )

    if md_files and version_hits == 0:
        findings.append(
            Finding("ERROR", "version_sync", "README.md:1", f"Target version '{target_version}' not referenced in docs/store copy")
        )
    return {"doc_files_scanned": len(md_files), "version_hits": version_hits, "local_links_checked": checked_links}


def check_markdown_play_copy(repo_root: Path, findings: List[Finding]) -> Dict[str, int]:
    """Read the copy from the two Markdown listings used for store submission."""
    fields = ("title", "short_description", "full_description")
    lengths = {}
    paths = ("store/listing.md", "store/RELEASE_LISTING_v2_0_0.md")
    reference = {}
    for rel in paths:
        path = repo_root / rel
        if not path.is_file():
            findings.append(Finding("ERROR", "play_copy", rel, "Missing store listing"))
            continue
        copy = path.read_text(encoding="utf-8")
        for locale in ("en", "ru"):
            if rel == paths[0]:
                values = {}
                for heading, field in zip(("Title", "Short description"), fields):
                    section = re.search(rf"^## {heading}\n(.*?)(?=^## |\Z)", copy, re.M | re.S)
                    label = rf"^- \*\*{locale.upper()}(?: \([^)]*\))?:\*\* (.+)$"
                    match = re.search(label, section[1], re.M) if section else None
                    values[field] = match[1].strip().strip("`") if match else ""
                full = re.search(rf"^### {locale.upper()}\s*\n```\n(.*?)^```$", copy, re.M | re.S)
                values["full_description"] = full[1].strip() if full else ""
            else:
                headings = {
                    "en": ("App title", "Short description", "Full description"),
                    "ru": ("Название", "Краткое описание", "Полное описание"),
                }
                section = re.search(rf"^## {locale.upper()}\n(.*?)(?=^## |\Z)", copy, re.M | re.S)
                values = {}
                for heading, field in zip(headings[locale], fields):
                    match = re.search(rf"^### {heading}\n(.*?)(?=^### |\Z)", section[1], re.M | re.S) if section else None
                    values[field] = match[1].strip() if match else ""
            for field, value in values.items():
                location = f"{rel}:{locale}:{field}"
                limit = STYLE_LOCK["play_limits"][field]
                canonical = reference.setdefault((locale, field), value)
                if canonical != value:
                    findings.append(Finding("ERROR", "play_copy", location, "Submission copy differs from store/listing.md"))
                if field == "full_description" and ("Google Play Billing" not in value or
                        re.search(r"no in-app purchases|встроенных покупок нет", value, re.I)):
                    findings.append(Finding("ERROR", "play_copy", location, "Disclose optional Google Play Billing purchases"))
                lengths[location] = len(value)
                if not value or len(value) > limit:
                    findings.append(Finding("ERROR", "play_copy", location, f"Expected 1–{limit} characters, found {len(value)}"))
                for term in STORE_COPY_RE.finditer(value):
                    findings.append(Finding("ERROR", "anti_slop", location, f"Banned store phrase: '{term[0]}'"))
    return lengths


def check_play_limits(repo_root: Path, findings: List[Finding]) -> Dict[str, int]:
    limits: Dict[str, int] = STYLE_LOCK["play_limits"]  # type: ignore[assignment]
    checked = 0
    store_candidates = [
        p for p in iter_files(repo_root, (".txt", ".json"))
        if any(seg in {"store", "metadata", "fastlane", "play_store"} for seg in (s.lower() for s in p.parts))
    ]
    for path in store_candidates:
        rel = path.relative_to(repo_root).as_posix()
        stem = path.stem.lower()
        if path.suffix.lower() == ".txt":
            text = path.read_text(encoding="utf-8", errors="replace").strip()
            for key, max_len in limits.items():
                if stem == key or stem.endswith(f"_{key}"):
                    checked += 1
                    if not text:
                        findings.append(Finding("ERROR", "play_copy", f"{rel}:1", f"Empty store field '{key}'"))
                    elif len(text) > max_len:
                        findings.append(
                            Finding("ERROR", "play_copy", f"{rel}:1", f"Field '{key}' length {len(text)} exceeds limit {max_len}")
                        )
        elif path.suffix.lower() == ".json":
            try:
                data = json.loads(path.read_text(encoding="utf-8"))
            except json.JSONDecodeError as exc:
                findings.append(Finding("ERROR", "json_parse", f"{rel}:{exc.lineno}", f"Invalid JSON: {exc.msg}"))
                continue
            if isinstance(data, dict):
                for key, max_len in limits.items():
                    val = data.get(key)
                    if isinstance(val, str):
                        checked += 1
                        if len(val.strip()) == 0:
                            findings.append(Finding("ERROR", "play_copy", f"{rel}:1", f"Empty JSON store field '{key}'"))
                        elif len(val) > max_len:
                            findings.append(
                                Finding("ERROR", "play_copy", f"{rel}:1", f"JSON field '{key}' length {len(val)} > {max_len}")
                            )
    return {"store_fields_checked": checked}


def check_locale_pair(location: str, key: str, en: object, ru: object, findings: List[Finding]) -> bool:
    if not all(isinstance(value, str) and value.strip() for value in (en, ru)):
        findings.append(Finding("ERROR", "localization", location, f"Missing or empty EN/RU string for '{key}'"))
        return False
    en_tokens = [token for token in PLACEHOLDER_RE.findall(en) if token != "%%"]
    ru_tokens = [token for token in PLACEHOLDER_RE.findall(ru) if token != "%%"]
    if sorted(en_tokens) != sorted(ru_tokens) or [
        token for token in en_tokens if token.startswith("%") and "$" not in token
    ] != [token for token in ru_tokens if token.startswith("%") and "$" not in token]:
        findings.append(Finding("ERROR", "localization", location, f"Placeholder mismatch for '{key}': EN={en_tokens} RU={ru_tokens}"))
    return True


def check_locale_headroom(location: str, key: str, en: str, ru: str, findings: List[Finding]) -> bool:
    en_len, ru_len = len(en.strip()), len(ru.strip())
    limit = float(STYLE_LOCK["ru_headroom_ratio_max"])
    # This text-length heuristic is independent of the UI container layout budget.
    if en_len < 12 or ru_len / en_len <= limit:
        return False
    ratio = ru_len / en_len
    findings.append(Finding("WARN", "localization_headroom", location, f"'{key}': RU {ru_len}, EN {en_len} characters ({ratio:.2f}x, limit {limit:.2f}x)"))
    return True


def read_locale_json(path: Path) -> Dict[str, str]:
    def require_unique_keys(pairs):
        result = {}
        for key, value in pairs:
            key = key.replace("\r\n", "\n")
            if not key.strip() or key in result:
                raise ValueError(f"Empty or duplicate key: {key!r}")
            result[key] = value
        return result

    data = json.loads(path.read_text(encoding="utf-8-sig"), object_pairs_hook=require_unique_keys)
    if not isinstance(data, dict) or not data:
        raise ValueError("Expected a nonempty locale dictionary")
    return data


def check_localization(repo_root: Path, findings: List[Finding]) -> Dict[str, int]:
    for filename in ("translations.csv", "en.json", "ru.json"):
        path = repo_root / "data/i18n" / filename
        if path.is_file():
            raw = path.read_bytes()
            if raw.startswith(b"\xef\xbb\xbf") or b"\r" in raw or not raw.endswith(b"\n"):
                findings.append(Finding("ERROR", "localization", filename, "Use UTF-8 without BOM and LF line endings"))
    csv_files = [
        p for p in iter_files(repo_root, (".csv",))
        if any(seg in {"localization", "locales", "i18n", "translations", "lang"} for seg in (s.lower() for s in p.parts))
        or "local" in p.name.lower() or "translat" in p.name.lower()
    ]
    keys_checked = 0
    csv_pairs = {}
    over_budget = set()

    for csv_path in csv_files:
        rel = csv_path.relative_to(repo_root).as_posix()
        try:
            with csv_path.open("r", encoding="utf-8-sig", newline="") as fh:
                reader = csv.DictReader(fh)
                if not reader.fieldnames:
                    findings.append(Finding("ERROR", "localization", f"{rel}:1", "Empty CSV header"))
                    continue
                lower_map = {name.strip().lower(): name for name in reader.fieldnames}
                if "en" not in lower_map or "ru" not in lower_map:
                    continue
                key_col = lower_map.get("keys") or lower_map.get("key") or lower_map.get("id") or reader.fieldnames[0]
                seen_keys: Set[str] = set()
                for row_num, row in enumerate(reader, start=2):
                    key = (row.get(key_col) or "").replace("\r\n", "\n").strip()
                    location = f"{rel}:{row_num}"
                    if not key:
                        if any(value for value in row.values()):
                            findings.append(Finding("ERROR", "localization", location, "Empty locale key"))
                        continue
                    keys_checked += 1
                    if key in seen_keys:
                        findings.append(Finding("ERROR", "localization", location, f"Duplicate locale key '{key}'"))
                    seen_keys.add(key)
                    en_val = row.get(lower_map["en"])
                    ru_val = row.get(lower_map["ru"])
                    if check_locale_pair(location, key, en_val, ru_val, findings):
                        if check_locale_headroom(location, key, en_val, ru_val, findings):
                            over_budget.add(key)
                        if rel == "data/i18n/translations.csv":
                            csv_pairs[key] = (en_val, ru_val)

        except Exception as exc:
            findings.append(Finding("ERROR", "localization", f"{rel}:1", f"CSV parse failure: {exc}"))
    json_keys = 0
    for directory in ("data/i18n", "localization"):
        rel = f"{directory}/{{en,ru}}.json"
        if directory == "localization" and not any((repo_root / directory / f"{loc}.json").exists() for loc in ("en", "ru")):
            continue
        try:
            en, ru = (read_locale_json(repo_root / directory / f"{loc}.json") for loc in ("en", "ru"))
        except (OSError, ValueError) as exc:
            findings.append(Finding("ERROR", "localization", rel, str(exc)))
            continue
        for key in sorted(en.keys() ^ ru.keys()):
            findings.append(Finding("ERROR", "localization", rel, f"Missing {'EN' if key not in en else 'RU'} key '{key}'"))
        if directory == "data/i18n":
            for key in sorted((en.keys() | ru.keys()) ^ csv_pairs.keys()):
                findings.append(Finding("ERROR", "localization", rel, f"CSV and JSON key sets differ for '{key}'"))
        for key in sorted(en.keys() & ru.keys()):
            json_keys += 1
            if not check_locale_pair(rel, key, en[key], ru[key], findings):
                continue
            if directory == "data/i18n" and key in csv_pairs and csv_pairs[key] != (en[key], ru[key]):
                findings.append(Finding("ERROR", "localization", rel, f"CSV and JSON translations differ for '{key}'"))
            if directory != "data/i18n" or csv_pairs.get(key) != (en[key], ru[key]):
                if check_locale_headroom(rel, key, en[key], ru[key], findings):
                    over_budget.add(key)
    return {
        "localization_csv_files": len(csv_files),
        "localization_keys_checked": keys_checked,
        "localization_json_keys_checked": json_keys,
        "localization_keys_over_headroom": len(over_budget),
    }


def check_godot_version_metadata(repo_root: Path, target_version: str, findings: List[Finding]) -> Dict[str, object]:
    found_versions: Dict[str, str] = {}
    project_godot = repo_root / "project.godot"
    if project_godot.exists():
        for idx, line in enumerate(project_godot.read_text(encoding="utf-8", errors="replace").splitlines(), start=1):
            if line.strip().startswith("config/version="):
                m = SEMVER_RE.search(line)
                ver = m.group(1) if m else line.strip()
                found_versions["project.godot"] = ver
                if ver != target_version:
                    findings.append(
                        Finding("ERROR", "version_sync", f"project.godot:{idx}", f"config/version={ver} != {target_version}")
                    )
    presets = repo_root / "export_presets.cfg"
    if presets.exists():
        for idx, line in enumerate(presets.read_text(encoding="utf-8", errors="replace").splitlines(), start=1):
            if line.strip().startswith(("version/name=", "application/product_version=")):
                m = SEMVER_RE.search(line)
                ver = m.group(1) if m else line.strip()
                found_versions[f"export_presets.cfg:{idx}"] = ver
                if ver != target_version:
                    findings.append(
                        Finding("ERROR", "version_sync", f"export_presets.cfg:{idx}", f"{line.split('=', 1)[0]}={ver} != {target_version}")
                    )
    for prefix in ("project.godot", "export_presets.cfg:"):
        if not any(key.startswith(prefix) for key in found_versions):
            findings.append(Finding("ERROR", "version_sync", prefix.rstrip(":"), "Missing release version metadata"))
    return {"metadata_versions": found_versions}


def check_release_documents(repo_root: Path, target_version: str, findings: List[Finding]) -> None:
    paths = ("README.md", "RELEASE_NOTES.md", "store/changelog.md", "store/RELEASE_LISTING_v2_0_0.md", "docs/RELEASE_ARTIFACTS.md")
    for rel in paths:
        path = repo_root / rel
        if not path.is_file():
            findings.append(Finding("ERROR", "version_sync", rel, "Missing release document"))
            continue
        headings = VERSION_HEADING_RE.findall(path.read_text(encoding="utf-8"))
        current = next((match[1] for heading in headings if (match := SEMVER_RE.search(heading))), None)
        if current != target_version:
            findings.append(Finding("ERROR", "version_sync", rel, f"Current release heading has {current!r}, expected {target_version}"))

    rel = "store/release-manifest.json"
    try:
        manifest = json.loads((repo_root / rel).read_text(encoding="utf-8"))
        project = (repo_root / "project.godot").read_text(encoding="utf-8")
        presets = (repo_root / "export_presets.cfg").read_text(encoding="utf-8")
        expected = {
            "version": target_version,
            "android_version_code": set(re.findall(r"^version/code=(\d+)$", presets, re.M)),
            "android_package": set(re.findall(r'^package/unique_name="([^"]+)"$', presets, re.M)),
            "locales": sorted(set(re.findall(r"translations\.([a-z]{2})\.translation", project))),
            "engine_version": set(re.findall(r'^config/features=PackedStringArray\("([^"]+)"', project, re.M)),
            "renderer": set(re.findall(r'^renderer/rendering_method(?:\.mobile)?="([^"]+)"$', project, re.M)),
        }
        for field, reference in expected.items():
            actual = manifest.get(field)
            if isinstance(reference, set):
                matches = reference == {str(actual)}
            else:
                matches = reference == actual
            if not matches:
                values = sorted(reference) if isinstance(reference, set) else reference
                findings.append(Finding("ERROR", "version_sync", rel, f"{field}={actual!r}; reference {values!r}"))
    except (OSError, ValueError, AttributeError) as exc:
        findings.append(Finding("ERROR", "version_sync", rel, f"Cannot verify release manifest: {exc}"))

    rel = "RELEASE_NOTES.md"
    path = repo_root / rel
    if path.is_file():
        current_notes = re.split(r"^## v", path.read_text(encoding="utf-8"), flags=re.M)
        if len(current_notes) > 1 and re.search(r"\bno ads\b|рекламы и покупок в игре нет", current_notes[1], re.I):
            if "Yes on Android: optional rewarded ads" in (repo_root / "store/IARC_ANSWERS.md").read_text(encoding="utf-8"):
                findings.append(Finding("ERROR", "release_copy", rel, "Current notes say there are no ads; Android offers optional rewarded ads"))


def main() -> int:
    parser = argparse.ArgumentParser(description="Store copy, README, manifest & localization consistency auditor")
    parser.add_argument("--repo-root", type=Path, default=Path("."))
    parser.add_argument("--target-version", type=str, default=str(STYLE_LOCK["target_version"]))
    parser.add_argument("--out", type=Path, default=Path("reports/store_copy_audit_v2_0_0.json"))
    args = parser.parse_args()

    repo_root = args.repo_root.resolve()
    findings: List[Finding] = []
    exit_code = 1

    try:
        doc_stats = check_markdown_docs(repo_root, args.target_version, findings)
        play_stats = check_play_limits(repo_root, findings)
        markdown_lengths = check_markdown_play_copy(repo_root, findings)
        play_stats["store_fields_checked"] += len(markdown_lengths)
        loc_stats = check_localization(repo_root, findings)
        ver_stats = check_godot_version_metadata(repo_root, args.target_version, findings)
        check_release_documents(repo_root, args.target_version, findings)

        errors = [f for f in findings if f.severity == "ERROR"]
        warns = [f for f in findings if f.severity == "WARN"]
        status = "PASS" if not errors else "FAIL"
        score = 100 if not errors and not warns else (95 if not errors else max(0, 100 - 15 * len(errors)))

        out_path = args.out if args.out.is_absolute() else (repo_root / args.out)
        out_path.parent.mkdir(parents=True, exist_ok=True)

        report = {
            "tool": "store_copy_consistency_audit.py",
            "style_lock": STYLE_LOCK,
            "target_version": args.target_version,
            "status": status,
            "score_min_block": score,
            "metrics": {**doc_stats, **play_stats, **loc_stats, **ver_stats},
            "play_markdown_field_lengths": markdown_lengths,
            "error_count": len(errors),
            "warn_count": len(warns),
            "findings": [asdict(f) for f in findings],
        }
        out_path.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        digest = sha256_file(out_path)
        exit_code = 0 if status == "PASS" else 1
        print(
            json.dumps(
                {
                    "tool": "store_copy_consistency_audit",
                    "status": status,
                    "score_min_block": score,
                    "errors": len(errors),
                    "warnings": len(warns),
                    "report": str(out_path),
                    "sha256": digest,
                },
                ensure_ascii=False,
            )
        )
        for err in errors:
            print(f"ERROR [{err.category}] {err.location}: {err.message}", file=sys.stderr)
    finally:
        gc.collect()

    return exit_code


if __name__ == "__main__":
    raise SystemExit(main())
