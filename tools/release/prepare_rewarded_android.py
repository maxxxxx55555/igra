#!/usr/bin/env python3
"""Derive a Godot Gradle export template with the Map reward bridge."""
import argparse
import json
from pathlib import Path
import re
import shutil
import tempfile
import xml.etree.ElementTree as ET
from zipfile import ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parents[2]
NATIVE = ROOT / "android/rewarded"
BILLING = ROOT / "android/billing"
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
    return validate_config(json.loads(CONFIG.read_text(encoding="utf-8")))


def validate_config(data):
    if not isinstance(data, dict) or type(data.get("test_mode")) is not bool:
        raise ValueError("Expected a boolean test_mode")
    app, unit = data.get("android_app_id"), data.get("android_rewarded_unit_id")
    if not isinstance(app, str) or not isinstance(unit, str):
        raise ValueError("Expected AdMob ID strings")
    if not re.fullmatch(r"ca-app-pub-[0-9]{16}~[0-9]{10}", app):
        raise ValueError("Invalid Android AdMob application ID")
    if not re.fullmatch(r"ca-app-pub-[0-9]{16}/[0-9]{10}", unit) or app.split("~")[0] != unit.split("/")[0]:
        raise ValueError("AdMob application and rewarded unit need the same publisher")
    if data["test_mode"] != ((app, unit) == TEST_IDS):
        raise ValueError("Use both Google demo IDs in test mode and both publisher IDs for live ads")
    if not data["test_mode"] and (
        app.split("~")[0] in (TEST_IDS[0].split("~")[0], "ca-app-pub-" + "0"*16)
        or app.endswith("~0000000000") or unit.endswith("/0000000000")
    ):
        raise ValueError("Demo IDs cannot be mixed into a live ads build")
    return data


def insert(text, marker, content):
    if text.count(marker) != 1:
        raise ValueError(f"Unexpected Godot template, missing unique marker {marker!r}")
    return text.replace(marker, content + "\n" + marker, 1)


def billing_dependencies(folder=BILLING):
    pin = (folder / "dependencies.gradle").read_bytes()
    # Require both the direct dependency and Gradle's strict resolution constraint.
    active = re.sub(rb"/\*.*?\*/|//[^\n]*", b"", pin, flags=re.S)
    if (active.count(b"com.android.billingclient:") != 1
            or not re.search(rb"""implementation\s*\(\s*(['"])com\.android\.billingclient:billing:8\.3\.0\1\s*\)
                                \s*\{\s*version\s*\{\s*strictly\s+(['"])8\.3\.0\2\s*\}""", active, re.X)):
        raise ValueError("Expected strict Play Billing 8.3.0 dependency")
    return pin


def rewarded_dependencies():
    # The shared ads input still declares Billing. Strip just that coordinate;
    # billing-dependencies.gradle owns the pin used by both APK and AAB exports.
    text = (NATIVE / "dependencies.gradle").read_text(encoding="utf-8")
    ads = re.sub(r"""(?m)^[ \t]*implementation[ \t]+(['"])com\.android\.billingclient:billing:[^'"\s]+\1[ \t]*\r?\n""", "", text)
    if "com.android.billingclient:" in ads:
        raise ValueError("Unexpected Billing declaration in the rewarded dependencies")
    return ads


def release_properties(text):
    lines = []
    heap = False
    for line in text.splitlines():
        if re.match(r"\s*org\.gradle\.daemon(?:[=:\s]|$)", line):
            continue
        if re.match(r"\s*org\.gradle\.jvmargs[=:\s]", line):
            line, count = re.subn(r"-Xmx\d+[mMgG]", "-Xmx2048m", line)
            if not count:
                line += " -Xmx2048m"
            heap = True
        lines.append(line)
    if not heap:
        lines.append("org.gradle.jvmargs=-Xmx2048m")
    return "\n".join(lines + ["org.gradle.daemon=false", ""])


def release_wrapper(text):
    # Gradle ships both classpath and executable-JAR launchers.
    pattern = r'(org\.gradle\.wrapper\.GradleWrapperMain|gradle-wrapper\.jar")(?=\s+(?:\\\r?\n\s*)?(?:"\$@"|"\$APP_ARGS"|%\*))'
    patched, count = re.subn(pattern, r"\1 --no-daemon", text)
    if count != 1:
        raise ValueError("Unexpected Gradle launcher format")
    return patched


def bridge_source(settings):
    source = (NATIVE / "MapRewardAds.java").read_bytes()
    demo = TEST_IDS[1].encode()
    if source.count(demo) != 1:
        raise ValueError("Expected one demo unit constant in the rewarded bridge")
    # The test path compares against TEST_UNIT. An empty string cannot be
    # a valid unit, so live templates never select it or embed the demo ID.
    return source if settings["test_mode"] else source.replace(demo, b"")


def validate_removals(manifest):
    ns = "{http://schemas.android.com/apk/res/android}"
    remove = "{http://schemas.android.com/tools}node"
    root = ET.fromstring(manifest)
    for permission in ("com.google.android.gms.permission.AD_ID", "android.permission.ACCESS_ADSERVICES_AD_ID"):
        nodes = [e for e in root if e.tag.startswith("uses-permission") and e.get(ns+"name") == permission]
        if len(nodes) != 1 or nodes[0].get(remove) != "remove":
            raise ValueError("Missing or conflicting AD_ID removal: " + permission)


def prepare(source, output):
    if source.resolve() == output.resolve():
        raise ValueError("Keep the original Android source template separate")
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
                    or any(name in names for name in (BRIDGE, BILLING_BRIDGE, "godot-plugins.pro",
                                                      "rewarded-dependencies.gradle", "billing-dependencies.gradle")):
                raise ValueError("Expected an unmodified Godot Android source template")
            manifest = template.read(MANIFEST).decode("utf-8")
            manifest = insert(manifest, "    <application", permissions + "\n")
            manifest = insert(manifest, "    </application>", metadata)
            validate_removals(manifest)
            gradle = template.read(GRADLE).decode("utf-8").rstrip() + "\n\napply from: 'rewarded-dependencies.gradle'\n"
            gradle += "apply from: 'billing-dependencies.gradle'\n"
            replacements = {MANIFEST: manifest, GRADLE: gradle}
            if PACK_GRADLE in names:
                replacements[PACK_GRADLE] = template.read(PACK_GRADLE).decode("utf-8").rstrip() + PACK_EXCLUDE
            if "config.gradle" in names:
                cfg_text = template.read("config.gradle").decode("utf-8")
                cfg_text = re.sub(r"(?m)^(\s*minSdk\s*:\s*)\d+", r"\g<1>29", cfg_text)
                replacements["config.gradle"] = cfg_text
            props = "gradle.properties"
            if props in names:
                replacements[props] = release_properties(template.read(props).decode("utf-8"))
            else:
                patched.writestr(ZipInfo(props), release_properties(""))
            for wrapper in ("gradlew", "gradlew.bat"):
                if wrapper in names:
                    replacements[wrapper] = release_wrapper(template.read(wrapper).decode("utf-8"))
            for item in template.infolist():
                if item.filename in replacements:
                    patched.writestr(item, replacements[item.filename])
                else:
                    with template.open(item) as old, patched.open(item, "w") as new:
                        shutil.copyfileobj(old, new)
            for destination, contents in (
                (BRIDGE, bridge_source(settings)),
                (BILLING_BRIDGE, (BILLING / "PlayStoreBilling.java").read_bytes()),
                ("godot-plugins.pro", (NATIVE / "godot-plugins.pro").read_bytes()),
                ("rewarded-dependencies.gradle", rewarded_dependencies().encode("utf-8")),
                ("billing-dependencies.gradle", billing_dependencies()),
            ):
                info = ZipInfo(destination, date_time=(1980, 1, 1, 0, 0, 0))
                info.compress_type = 8
                info.external_attr = 0o644 << 16
                patched.writestr(info, contents)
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
