"""Checks shared by the owner console and external Play artifact audit."""
import json
import re
import xml.etree.ElementTree as ET

if __package__:
    from . import prepare_rewarded_android as template
else:
    import prepare_rewarded_android as template


def fingerprint(text):
    m = re.search(r"SHA-?256:\s*([0-9A-Fa-f:]{95})", text)
    return m.group(1).replace(":", "").lower() if m else ""


def recorded_signer(text):
    keys = re.findall(r"SHA-256 fingerprint `([0-9A-Fa-f]{64})`", text)
    return keys[-1].lower() if keys else ""


def check_archive(bundle, expected=None):
    names = bundle.namelist()
    if len(names) != len(set(names)):
        raise ValueError("Duplicate AAB entries")
    engine = "base/lib/arm64-v8a/libgodot_android.so"
    if engine not in names:
        raise ValueError("AAB missing arm64-v8a Godot engine")
    with bundle.open(engine) as stream:
        header = stream.read(20)
    if not header.startswith(b"\x7fELF\x02\x01\x01") or header[18:20] != b"\xb7\x00":
        raise ValueError("Expected arm64-v8a AArch64 Godot ELF")
    configs = [n for n in names if n.endswith("/assets/data/config/ads_config.json")]
    if len(configs) != 1:
        raise ValueError("Expected one packaged ads_config.json")
    ads = template.validate_config(json.loads(bundle.read(configs[0])))
    if ads["test_mode"] or (expected is not None and ads != expected):
        raise ValueError("Expected live AdMob IDs and test_mode=false matching the export")
    publisher = "3940256099942544"
    markers = [publisher.encode(codec) for codec in ("ascii", "utf-16le", "utf-16be")]
    for name in names:
        if publisher in name:
            raise ValueError("Demo AdMob publisher in entry name")
        tail = b""
        with bundle.open(name) as stream:
            while chunk := stream.read(1024 * 1024):
                data = tail + chunk
                if any(marker in data for marker in markers):
                    raise ValueError("Demo AdMob publisher found in live AAB: " + name)
                tail = data[-32:]
    return ads["android_app_id"]


def verify_manifest(xml: str, code: int, app: str) -> None:
    ns = "{http://schemas.android.com/apk/res/android}"
    doc = ET.fromstring(xml)
    if doc.tag != "manifest" or len(doc.findall("application")) != 1 or len(doc.findall("uses-sdk")) != 1:
        raise ValueError("Expected a single Android application and SDK declaration")
    if doc.get(ns+"versionCode") != str(code) or doc.get("package") != "com.maxsimkasky.laststreetlight":
        raise ValueError("AAB versionCode or package mismatch")
    if doc.get(ns+"versionName") != "2.0.0":
        raise ValueError("AAB versionName must be 2.0.0")
    sdk = doc.find("uses-sdk")
    if sdk is None or sdk.get(ns+"minSdkVersion") != "29" or sdk.get(ns+"targetSdkVersion") != "36":
        raise ValueError("AAB requires minSdk 29 and targetSdk 36")
    if doc.find("application") is None or doc.find("application").get(ns+"debuggable", "false") != "false":
        raise ValueError("Expected non-debuggable release")
    meta = {e.get(ns+"name"): e.get(ns+"value") for e in doc.findall("application/meta-data")}
    if len(meta) != len(doc.findall("application/meta-data")):
        raise ValueError("Duplicate manifest metadata")
    if meta.get("com.google.android.play.billingclient.version") != "8.3.0":
        raise ValueError("Expected Billing 8.3.0 in AAB")
    if meta.get("com.google.android.gms.ads.APPLICATION_ID") != app:
        raise ValueError("Stale AdMob App ID in AAB")
    permissions = {e.get(ns+"name") for e in doc if e.tag.startswith("uses-permission")}
    if any(name and name.endswith("AD_ID") for name in permissions):
        raise ValueError("Remove AD_ID from the merged manifest")
    if permissions != {"android.permission.INTERNET", "android.permission.ACCESS_NETWORK_STATE",
                       "android.permission.VIBRATE", "com.android.vending.BILLING"}:
        raise ValueError("Unexpected AAB permissions")
