#!/usr/bin/env python3
"""Validate the Android release presets and print the checked config SHA-256."""

import argparse
import configparser
import hashlib
import json
from pathlib import Path
import re
import sys


ROOT = Path(__file__).resolve().parents[2]
PRESETS = {
    '"Android"': ("build/tls.aab", "1"),
    '"Release APK"': ("build/tls.apk", "0"),
}
REQUIRED_EXCLUSIONS = {
    "scripts/tools/*",
    "scenes/tools/*",
    "scripts/ci/*",
    "scripts/security/attack_sim.gd",
    "scripts/stress_test.gd",
    "scenes/world/test_zone.tscn",
    "tools/*",
    "tests/*",
    "*.tmp",
    "*.bak",
    "*.pyc",
    "*.pyo",
    "staging/*",
    "*/staging/*",
    "__pycache__/*",
    "*/__pycache__/*",
    ".ruff_cache/*",
    "*/.ruff_cache/*",
    "keys/*",
    ".signing/*",
    "*.keystore",
    "*.jks",
    "*.dbg",
    "*.dSYM/*",
}


def require_options(section, expected):
    for key, value in expected.items():
        if section.get(key) != value:
            raise ValueError(f"[{section.name}] {key} is missing or invalid")


def validate(contents, version, version_code):
    config = configparser.ConfigParser(interpolation=None)
    config.optionxform = str
    try:
        config.read_string(contents.decode("utf-8"))
    except configparser.Error as exc:
        raise ValueError("invalid preset configuration syntax") from exc
    if config.defaults():
        raise ValueError("unexpected defaults in preset configuration")

    android = {}
    for name in config.sections():
        section = config[name]
        if re.fullmatch(r"preset\.\d+", name) and section.get("platform") == '"Android"':
            preset = section.get("name")
            if preset in android:
                raise ValueError(f"[{name}] duplicate Android preset name")
            android[preset] = section
    if android.keys() != PRESETS.keys():
        raise ValueError("expected exactly the Android AAB and Release APK presets")

    for preset, (path, export_format) in PRESETS.items():
        section = android[preset]
        require_options(
            section,
            {
                "runnable": "false",
                "custom_features": '""',
                "export_debug": "false",
                "export_filter": '"all_resources"',
                "script_export_mode": "2",
                "export_path": json.dumps(path),
            },
        )
        exclusions = json.loads(section.get("exclude_filter", '""'))
        if not isinstance(exclusions, str):
            raise ValueError(f"[{section.name}] invalid exclude_filter")
        missing = REQUIRED_EXCLUSIONS - {item.strip() for item in exclusions.split(",")}
        if missing:
            raise ValueError(f"[{section.name}] missing exclusions: {', '.join(sorted(missing))}")

        options = config[section.name + ".options"]
        require_options(
            options,
            {
                "architectures/arm64-v8a": "true",
                "architectures/armeabi-v7a": "false",
                "architectures/x86": "false",
                "architectures/x86_64": "false",
                "command_line/extra_args": '""',
                "version/code": str(version_code),
                "version/name": json.dumps(version),
                "package/unique_name": '"com.maxsimkasky.laststreetlight"',
                "package/signed": "true",
                "graphics/opengl_debug": "false",
                "gradle_build/min_sdk": '"29"',
                "gradle_build/target_sdk": '"36"',
                "gradle_build/use_gradle_build": "true",
                "gradle_build/android_source_template": '"res://build/rewarded_android_source.zip"',
                "gradle_build/export_format": export_format,
            },
        )
        for key, value in options.items():
            if key.startswith("keystore/") and value != '""':
                raise ValueError(f"[{options.name}] {key} must use environment-based signing")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--config", type=Path, default=ROOT / "export_presets.cfg")
    parser.add_argument("--version", default="2.0.1")
    parser.add_argument("--version-code", type=int, default=22)
    args = parser.parse_args()

    try:
        data = args.config.read_bytes()
        validate(data, args.version, args.version_code)
    except (OSError, ValueError, KeyError) as exc:
        print(f"Android export presets: FAIL ({exc})", file=sys.stderr)
        return 1
    print(f"Android export presets: PASS (SHA-256 {hashlib.sha256(data).hexdigest()})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
