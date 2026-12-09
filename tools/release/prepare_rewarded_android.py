#!/usr/bin/env python3
"""Derive a Godot Gradle export template with the Map reward bridge."""
import argparse
import json
from pathlib import Path
import re
import shutil
import tempfile
from zipfile import ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parents[2]
NATIVE = ROOT / "android/rewarded"
DEFAULT_OUTPUT = ROOT / "build/rewarded_android_source.zip"
CONFIG = ROOT / "data/config/ads_config.json"
GRADLE = "build.gradle"
PACK_GRADLE = "assetPackInstallTime/build.gradle"
# The base module already ships the engine class cache. Godot also copies it into
# the install-time asset pack, and bundletool rejects the AAB when two modules
# carry the same entry ("Both modules 'base' and 'assetPackInstallTime' contain
# asset entry 'assets/.godot/global_script_class_cache.cfg'"). Keep the base copy.
PACK_EXCLUDE = """

android {
    sourceSets {
        main {
            assets.exclude '**/.godot/global_script_class_cache.cfg'
        }
    }
}
"""
MANIFEST = "src/main/AndroidManifest.xml"
BRIDGE = "src/main/java/com/maxsimkasky/laststreetlight/ads/MapRewardAds.java"
BILLING_BRIDGE = "src/main/java/com/maxsimkasky/laststreetlight/billing/PlayStoreBilling.java"
TEST_IDS = ("ca-app-pub-3940256099942544~3347511713", "ca-app-pub-3940256099942544/5224354917")


def config():
    data = json.loads(CONFIG.read_text(encoding="utf-8"))
    app, unit = data["android_app_id"], data["android_rewarded_unit_id"]
    if not re.fullmatch(r"ca-app-pub-\d{16}~\d{10}", app):
        raise ValueError("Invalid Android AdMob application ID")
    if not re.fullmatch(r"ca-app-pub-\d{16}/\d{10}", unit) or app.split("~")[0] != unit.split("/")[0]:
        raise ValueError("AdMob application and rewarded unit need the same publisher")
    if type(data["test_mode"]) is not bool or data["test_mode"] != ((app, unit) == TEST_IDS):
        raise ValueError("Use both Google demo IDs in test mode and both publisher IDs for live ads")
    if not data["test_mode"] and (app == TEST_IDS[0] or unit == TEST_IDS[1]):
        raise ValueError("Demo IDs cannot be mixed into a live ads build")
    return data


def insert(text, marker, content):
    if text.count(marker) != 1:
        raise ValueError(f"Unexpected Godot template, missing unique marker {marker!r}")
    return text.replace(marker, content + "\n" + marker, 1)


def prepare(source, output):
    settings = config()
    entries = (NATIVE / "manifest-entries.xml").read_text(encoding="utf-8")
    removal, metadata = entries.split("    <meta-data", 1)
    permissions = "\n".join(removal.splitlines()[1:]).rstrip()
    metadata = ("    <meta-data" + metadata.split("</rewarded>", 1)[0]).rstrip().replace(
        "@ANDROID_APP_ID@", settings["android_app_id"]
    )
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=output.parent, delete=False) as temp:
        staging = Path(temp.name)
    try:
        with ZipFile(source) as template, ZipFile(staging, "w") as patched:
            names = template.namelist()
            if any(names.count(name) != 1 for name in (GRADLE, MANIFEST)) \
                    or BRIDGE in names or BILLING_BRIDGE in names:
                raise ValueError("Expected an unmodified Godot Android source template")
            manifest = template.read(MANIFEST).decode("utf-8")
            manifest = insert(manifest, "    <application", permissions + "\n")
            manifest = insert(manifest, "    </application>", metadata)
            gradle = template.read(GRADLE).decode("utf-8").rstrip() + "\n\napply from: 'rewarded-dependencies.gradle'\n"
            replacements = {MANIFEST: manifest, GRADLE: gradle}
            if PACK_GRADLE in names:
                replacements[PACK_GRADLE] = template.read(PACK_GRADLE).decode("utf-8").rstrip() + PACK_EXCLUDE
            for item in template.infolist():
                if item.filename in replacements:
                    patched.writestr(item, replacements[item.filename])
                else:
                    with template.open(item) as old, patched.open(item, "w") as new:
                        shutil.copyfileobj(old, new)
            for source, destination in (
                (NATIVE / "MapRewardAds.java", BRIDGE),
                (NATIVE.parent / "billing/PlayStoreBilling.java", BILLING_BRIDGE),
                (NATIVE / "dependencies.gradle", "rewarded-dependencies.gradle"),
            ):
                info = ZipInfo(destination, date_time=(1980, 1, 1, 0, 0, 0))
                info.compress_type = 8
                info.external_attr = 0o644 << 16
                patched.writestr(info, source.read_bytes())
        staging.replace(output)
    finally:
        staging.unlink(missing_ok=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="Godot export templates' android_source.zip")
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    args = parser.parse_args()
    prepare(args.source, args.output)


if __name__ == "__main__":
    main()
