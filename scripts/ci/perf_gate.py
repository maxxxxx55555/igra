#!/usr/bin/env python3

# Run scripts/ci/tools/perf_capture.tscn on the actual desktop iGPU and Android
# device with Godot 4.7 GL Compatibility. On desktop, pass the scene as the game
# argument to the windowed engine. On Android, run the current scene in the
# Godot Android editor from the same revision on a dedicated QA device. Capture
# the full engine log (the editor output or adb logcat on Android).

# Convert each log into the JSON to provide to the release workflow:
#     python scripts/ci/perf_gate.py --capture ENGINE_LOG --commit SHA --out REPORT.json
# Validate both reports from the exact release revision:
#     python scripts/ci/perf_gate.py --desktop DESKTOP.json --mobile MOBILE.json --commit SHA

# An operator supplies the measured source revision and identifies the desktop
# hardware as an iGPU. Godot's Compatibility backend only exposes an adapter
# name, so CI rejects known software adapters but relies on the operator for the
# desktop hardware classification and capture provenance.


import argparse
import sys
import json
import math
import re
from decimal import Decimal
from pathlib import Path


DESCRIPTION = "Block 11 budgets and hardware capture validation."
BUDGETS = {
    "desktop_igpu": {"fps": 60, "p95_ms": 20, "draw_calls": 250, "lights": 8,
                     "vram_mb": 512, "voices": 48},
    "mobile": {"fps": 30, "p95_ms": 33, "draw_calls": 150, "lights": 4,
               "vram_mb": 256, "voices": 24},
}
DISTRICTS = {"suburbs", "power_station"}
INTEGRAL = {"draw_calls", "lights", "voices"}
REPORT_START = "[block11] "
GODOT_ERROR = re.compile(r"\b(?:SCRIPT |USER )?ERROR:|Leaked instance:|ObjectDB.*leaked")
SOFTWARE_GPU = re.compile(r"llvmpipe|softpipe|swiftshader|lavapipe|software|warp|microsoft basic|emulator|goldfish|ranchu|gfxstream|virgl", re.I)
ANDROID_GPU = re.compile(r"\b(?:adreno|mali|powervr|xclipse|immortalis)\b", re.I)


def physical_android(report):
    model = report.get("device_model", "")
    if not isinstance(model, str) or SOFTWARE_GPU.search(model) or re.search(
            r"generic|sdk[_ ]|virtual|simulator|x86", model, re.I):
        return False
    if not ANDROID_GPU.search(report["gpu"]):
        return False
    if "physical_device" in report:
        return report["physical_device"] is True
    if model.strip().lower() in ("", "unknown", "android", "n/a", "none", "null"):
        return False
    for field in ("fps_cap", "render_scale"):
        value = report.get(field)
        if type(value) not in (int, float) or not 0 < value < math.inf:
            return False
    return True


def unique_keys(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError(f"duplicate JSON key: {key}")
        result[key] = value
    return result


def read_json(source):
    return json.loads(source, object_pairs_hook=unique_keys)


def extract_capture(log):
    if GODOT_ERROR.search(log):
        raise ValueError("engine log contains errors")
    reports = [line.split(REPORT_START, 1)[1]
               for line in log.splitlines() if REPORT_START + "{" in line]
    if len(reports) != 1:
        raise ValueError("engine log must contain exactly one completed Block 11 capture")
    capture = read_json(reports[0])
    if not isinstance(capture, dict):
        raise ValueError("capture must be a JSON object")
    return capture


def report_timing(label, fps, p95, resolution):
    floor = fps >= BUDGETS["mobile"]["fps"] and p95 <= BUDGETS["mobile"]["p95_ms"]
    target = resolution == [1600, 720] and fps >= 60 and p95 <= 22
    print(f"{label} FLOOR_30={'PASS' if floor else 'FAIL'} TARGET_60={'PASS' if target else 'FAIL'} "
          f"fps={fps} p95_ms={p95} delta_fps={Decimal(str(fps)) - 60:+} "
          f"delta_p95_ms={Decimal(str(p95)) - 22:+}")
    return target


def check_report(report, profile, commit, *, budget=True, require_60=False):
    if not isinstance(report, dict):
        return [f"{profile}: report must be a JSON object"]
    failures = []
    expected = {"schema": 1, "commit": commit, "source_commit": commit, "profile": profile, "godot": "4.7-stable",
                "renderer": "gl_compatibility"}
    for name, value in expected.items():
        if type(report.get(name)) is not type(value) or report[name] != value:
            failures.append(f"{profile}: expected {name}={value}")

    allowed_os = ("Android",) if profile == "mobile" else ("Windows", "Linux", "macOS")
    if report.get("os") not in allowed_os:
        failures.append(f"{profile}: capture must come from {' or '.join(allowed_os)}")
    gpu = report.get("gpu")
    if not isinstance(gpu, str) or not gpu.strip() or SOFTWARE_GPU.search(gpu):
        failures.append(f"{profile}: capture requires a hardware GPU")
    scope = "android" if report.get("os") == "Android" else "desktop_not_android"
    if not failures and profile == "mobile" and physical_android(report):
        scope += " PHYSICAL_ANDROID_PROVENANCE=VERIFIED"
    else:
        scope += " PHYSICAL_ANDROID_60FPS_UNVERIFIED"
    for field in ("fps_cap", "render_scale"):
        if field in report:
            scope += f" {field}={json.dumps(report[field])}"
    resolution = report.get("resolution")
    measured_size = "unknown"
    if isinstance(resolution, list) and len(resolution) == 2:
        measured_size = f"{resolution[0]}x{resolution[1]}"
    print(f"{profile} resolution={measured_size} target_resolution=1600x720 "
          f"target_fps>=60 target_p95_ms<=22 device_scope={scope}")

    districts = report.get("districts")
    if not isinstance(districts, dict) or districts.keys() != DISTRICTS:
        return failures + [f"{profile}: suburbs and power_station measurements are required"]
    for district, measured in districts.items():
        label = f"{profile}/{district}"
        if not isinstance(measured, dict):
            failures.append(f"{label}: metrics must be a JSON object")
            continue
        count = measured.get("samples")
        # Godot JSON writes Dictionary numbers as their numeric value. Require
        # complete windows and reject the dummy renderer's zero metrics.
        if type(count) is not int or count < 300:
            failures.append(f"{label}: at least 300 sampled frames are required")
        timing_valid = True
        for metric, limit in BUDGETS[profile].items():
            value = measured.get(metric)
            valid_types = (int,) if metric in INTEGRAL else (int, float)
            if (type(value) not in valid_types or value <= 0 or
                    (type(value) is float and not math.isfinite(value))):
                if metric in ("fps", "p95_ms"):
                    timing_valid = False
                failures.append(f"{label}: invalid or unavailable {metric}")
            elif budget:
                # FPS is the minimum measured throughput. A device that can
                # sustain above the intended 30–60 FPS presentation passes.
                minimum = metric == "fps"
                if (minimum and value < limit) or (not minimum and value > limit):
                    bound = ">=" if minimum else "<="
                    failures.append(f"{label}: {metric}={value} requires {bound} {limit}")
        if measured.get("mode") == "route_stress":
            disp = measured.get("net_displacement_m")
            if type(disp) not in (int, float) or not math.isfinite(disp) or disp < 25.0:
                failures.append(f"{label}: route_stress requires net_displacement_m >= 25.0 (got {disp!r})")
            if measured.get("crouch_verified") is not True:
                failures.append(f"{label}: route_stress requires crouch_verified=true")
            if measured.get("teleported") is not False:
                failures.append(f"{label}: route_stress detected teleport (teleported={measured.get('teleported')!r})")
        if timing_valid:
            target = report_timing(label, measured["fps"], measured["p95_ms"], resolution)
            if require_60 and not target:
                failures.append(f"{label}: TARGET_60 requires fps >= 60 and p95_ms <= 22 at 1600x720")
        else:
            print(f"{label} FLOOR_30=FAIL TARGET_60=FAIL invalid timing")
    return failures


def main():
    parser = argparse.ArgumentParser(description=DESCRIPTION)
    parser.add_argument("--commit", required=True, help="full SHA of the measured revision")
    parser.add_argument("--capture", type=Path, help="engine log to convert to a report")
    parser.add_argument("--out", type=Path, help="report JSON destination for --capture")
    parser.add_argument("--desktop", type=Path, help="desktop iGPU report")
    parser.add_argument("--mobile", type=Path, help="Android device report")
    parser.add_argument("--require-60", "--target-60", action="store_true",
                        help="also require 60 FPS and p95 <= 22 ms at 1600x720 in every district")
    args = parser.parse_args()
    if not re.fullmatch(r"[a-f0-9]{40}", args.commit):
        parser.error("--commit must be the full lowercase Git SHA")
    if args.capture:
        if not args.out or args.desktop or args.mobile:
            parser.error("--capture requires --out and cannot be combined with --desktop or --mobile")
        capture = extract_capture(args.capture.read_text(encoding="utf-8-sig"))
        embedded = str(capture.get("source_commit", "")).lower()
        # G8-P1-02: Strictly reject missing OR mismatched embedded source_commit.
        if not re.fullmatch(r"[a-f0-9]{40}", embedded) or embedded != args.commit:
            print(f"Block 11 FAIL: embedded source_commit={embedded!r} != --commit={args.commit}")
            return 1
        capture["commit"] = args.commit
        capture["source_commit"] = embedded
        profile = capture.get("profile")
        if profile not in ("desktop_igpu", "mobile"):
            raise ValueError("capture has an unknown profile")
        failures = check_report(capture, profile, args.commit, budget=False, require_60=args.require_60)
        if not failures:
            args.out.write_text(json.dumps(capture, allow_nan=False, indent=2) + "\n", encoding="utf-8")
    else:
        if not args.desktop or not args.mobile or args.out:
            parser.error("supply both --desktop and --mobile to run the gate")
        failures = []
        for path, profile in ((args.desktop, "desktop_igpu"), (args.mobile, "mobile")):
            capture = read_json(path.read_text(encoding="utf-8-sig"))
            failures.extend(check_report(capture, profile, args.commit, require_60=args.require_60))
    for failure in failures:
        print(f"Block 11 FAIL: {failure}")
    if not failures:
        print("Block 11 capture recorded" if args.capture else "Block 11 desktop and Android budgets passed")
    return int(bool(failures))


if __name__ == "__main__":
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8", errors="replace")
    try:
        raise SystemExit(main())
    except (OSError, ValueError) as error:
        raise SystemExit(f"Block 11 FAIL: {error}") from None
