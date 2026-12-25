#!/usr/bin/env python3
"""Production AdMob & signing-pin preflight / env-injection gate (public-repo safe).

Keeps tracked data/config/ads_config.json safely in test_mode=true while allowing
CI secrets or a local gitignored .env file to inject live AdMob IDs and validate
the multi-SHA256 TLS_PLAY_SIGNING_SHA256 allowlist for Play production builds.
"""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import re
import sys
import tempfile

if __package__:
    from . import prepare_rewarded_android as android
else:
    import prepare_rewarded_android as android

ROOT = Path(__file__).resolve().parents[2]
DEFAULT_CONFIG = ROOT / "data/config/ads_config.json"
HEX64_RE = re.compile(r"^[A-F0-9]{64}$")


def parse_env_file(path: Path) -> dict[str, str]:
    values: dict[str, str] = {}
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("export "):
            line = line[7:].strip()
        if "=" not in line:
            raise ValueError("Malformed line in env file")
        key, val = line.split("=", 1)
        key = key.strip()
        val = val.strip()
        if len(val) >= 2 and val[0] == val[-1] and val[0] in ("'", '"'):
            val = val[1:-1]
        if key:
            values[key] = val
    return values


def normalize_signing_pins(raw: str) -> str:
    """Normalize a comma/semicolon-separated SHA-256 fingerprint allowlist."""
    if raw is None:
        return ""
    text = raw.strip()
    if text.lower().startswith("sha256:"):
        text = text[7:]
    if not text.strip():
        return ""
    seen: list[str] = []
    for entry in re.split(r"[,;]", text):
        cleaned = re.sub(r"[\s:]+", "", entry).upper()
        if cleaned.startswith("SHA256:"):
            cleaned = cleaned[7:]
        if not cleaned:
            continue
        if not HEX64_RE.fullmatch(cleaned):
            raise ValueError("Invalid TLS_PLAY_SIGNING_SHA256 fingerprint entry")
        if cleaned not in seen:
            seen.append(cleaned)
    return ",".join(seen)


def load_effective_env(env_file: Path | None, base_env: dict[str, str] | None = None) -> dict[str, str]:
    env = dict(os.environ if base_env is None else base_env)
    if env_file is not None:
        if not env_file.is_file():
            raise ValueError(f"Env file not found: {env_file}")
        for key, value in parse_env_file(env_file).items():
            env.setdefault(key, value)
    return env


def validate_live_env(env: dict[str, str], require_signing_pin: bool = False) -> dict[str, str]:
    app_id = env.get("ADMOB_APP_ID", "").strip()
    unit_id = env.get("ADMOB_REWARDED_UNIT_ID", "").strip()
    if not app_id or not unit_id:
        raise ValueError("Missing ADMOB_APP_ID or ADMOB_REWARDED_UNIT_ID for production build")
    android.validate_config({
        "test_mode": False,
        "android_app_id": app_id,
        "android_rewarded_unit_id": unit_id,
    })
    pins = normalize_signing_pins(env.get("TLS_PLAY_SIGNING_SHA256", ""))
    if require_signing_pin and not pins:
        raise ValueError("Missing TLS_PLAY_SIGNING_SHA256 signing allowlist")
    return {
        "android_app_id": app_id,
        "android_rewarded_unit_id": unit_id,
        "signing_pins": pins,
    }


def inject_live_config(config_path: Path, env: dict[str, str], require_signing_pin: bool = False) -> str:
    live = validate_live_env(env, require_signing_pin=require_signing_pin)
    data = json.loads(config_path.read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        raise ValueError("Expected JSON object in ads_config.json")
    data["test_mode"] = False
    data["android_app_id"] = live["android_app_id"]
    data["android_rewarded_unit_id"] = live["android_rewarded_unit_id"]
    android.validate_config(data)
    with tempfile.NamedTemporaryFile("w", encoding="utf-8", dir=config_path.parent, delete=False) as handle:
        json.dump(data, handle, ensure_ascii=False, indent=2)
        handle.write("\n")
        staged = Path(handle.name)
    staged.replace(config_path)
    return live["signing_pins"]


def check_config_is_live(config_path: Path) -> None:
    data = json.loads(config_path.read_text(encoding="utf-8"))
    android.validate_config(data)
    if data["test_mode"]:
        raise ValueError("Production build blocked: ads_config.json has test_mode=true")
    if android.TEST_IDS[0].split("~")[0] in (data["android_app_id"], data["android_rewarded_unit_id"]):
        raise ValueError("Production build blocked: Google test AdMob IDs present")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--config", type=Path, default=DEFAULT_CONFIG)
    parser.add_argument("--env-file", type=Path, default=None)
    parser.add_argument("--check-env", action="store_true", help="Validate live AdMob env vars and signing pins")
    parser.add_argument("--inject", action="store_true", help="Inject validated live AdMob IDs into ads_config.json")
    parser.add_argument("--check", action="store_true", help="Fail if ads_config.json uses test_mode or demo IDs")
    parser.add_argument("--normalize-pins", action="store_true", help="Print normalized TLS_PLAY_SIGNING_SHA256")
    parser.add_argument("--require-signing-pin", action="store_true")
    args = parser.parse_args(argv)

    if not any((args.check_env, args.inject, args.check, args.normalize_pins)):
        parser.error("Specify at least one action: --check-env, --inject, --check, or --normalize-pins")

    try:
        env = load_effective_env(args.env_file) if (args.check_env or args.inject or args.normalize_pins) else {}
        if args.normalize_pins:
            print(normalize_signing_pins(env.get("TLS_PLAY_SIGNING_SHA256", "")))
        if args.check_env:
            live = validate_live_env(env, require_signing_pin=args.require_signing_pin)
            pin_count = len([p for p in live["signing_pins"].split(",") if p])
            print(f"prod_ads_preflight: env OK (signing_pins={pin_count})")
        if args.inject:
            pins = inject_live_config(args.config, env, require_signing_pin=args.require_signing_pin)
            pin_count = len([p for p in pins.split(",") if p])
            print(f"prod_ads_preflight: injected live ads config (signing_pins={pin_count})")
        if args.check:
            check_config_is_live(args.config)
            print("prod_ads_preflight: ads_config.json live check PASS")
    except (OSError, ValueError, json.JSONDecodeError) as exc:
        print(f"prod_ads_preflight: FAIL ({exc})", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
