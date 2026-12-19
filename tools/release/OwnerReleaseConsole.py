#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Nocturnal Sodium-Amber owner registration & release console (pure stdlib).

Usage:
    python tools/release/OwnerReleaseConsole.py
    python tools/release/OwnerReleaseConsole.py --headless-self-test

Secrets are never written to disk or to git: keystore passwords only travel
through the environment of the signing child process.
"""
from __future__ import annotations

import argparse
from concurrent.futures import ThreadPoolExecutor
import html
import shutil
import zipfile
import json
import os
import re
import subprocess
import sys
import tempfile
import webbrowser
from pathlib import Path
from typing import Dict, List, Tuple

if __package__:
    from . import check_android_presets, prepare_rewarded_android, play_guard
else:
    import check_android_presets
    import prepare_rewarded_android
    import play_guard

verify_manifest = play_guard.verify_manifest

ROOT = Path(__file__).resolve().parents[2]
STATE_FILE = ROOT / ".local_owner_console_state.json"
ADS_CONFIG = ROOT / "data/config/ads_config.json"
IAP_CONFIG = ROOT / "data/config/monetization_config.json"
PREPARE_SCRIPT = ROOT / "tools/release/prepare_rewarded_android.py"
SIGN_SCRIPT = ROOT / "tools/Sign-And-VerifyRelease.ps1"

COLOR = {
    "coal": "#0b0d10",
    "slate": "#14181e",
    "slate_elevated": "#1c222b",
    "border": "#2e353f",
    "brass": "#d99b38",
    "tungsten": "#f0c46c",
    "ink": "#e8ecef",
    "muted": "#8e969e",
    "alert": "#b83b3b",
    "safe": "#4e8c6f",
}

APP_RE = re.compile(r"^ca-app-pub-[0-9]{16}~[0-9]{10}$")
UNIT_RE = re.compile(r"^ca-app-pub-[0-9]{16}/[0-9]{10}$")
DEMO_APP = "ca-app-pub-3940256099942544~3347511713"
DEMO_UNIT = "ca-app-pub-3940256099942544/5224354917"
SKU_TABLE = [
    ("tls_supporter_lantern", "inapp_non_consumable", "$2.99", "patron_badge, remove_ad_prompts", "+500 coins once"),
    ("tls_remove_ad_prompts", "inapp_non_consumable", "$1.99", "remove_ad_prompts", "no coins"),
    ("tls_supply_drop_small", "inapp_consumable", "$0.99", "-", "+400 coins"),
    ("tls_supply_drop_large", "inapp_consumable", "$2.49", "-", "+1200 coins"),
]
EXPECTED_REWARDS = {
    "tls_supporter_lantern": [500, ["patron_badge", "remove_ad_prompts"]],
    "tls_remove_ad_prompts": [0, ["remove_ad_prompts"]],
    "tls_supply_drop_small": [400, []],
    "tls_supply_drop_large": [1200, []],
}
EXPECTED_SKUS = {row[0]: row[1] for row in SKU_TABLE}

TEXT = {
    "en": {
        "hint": "Enter the App ID below, then copy the line to /app-ads.txt on your developer website.",
        "launch": "Launch monetization — 3 steps in 5 minutes",
        "build": "Build and verify signed AAB",
        "title": "THE LAST STREETLIGHT — Owner Release Console",
        "reg": "Launch",
        "ids": "Live ID Plug-in",
        "sign": "Keystore & Release",
        "play": "Open Google Play Console",
        "admob": "Open AdMob",
        "privacy": "Open Privacy Policy host",
        "copy_skus": "Copy 4-SKU table",
        "copy_safety": "Copy Data Safety answers",
        "copy_ads": "Copy app-ads.txt snippet",
        "payout": "Add a bank account or eligible card for payouts",
        "payout_links": "Payout setup links",
        "copy_all": "Copy 4 SKUs + app-ads.txt",
        "live_apply": "Save live IDs and rebuild Gradle template",
        "apply": "Apply IDs & rebuild Gradle template",
        "verify": "Validate IDs and SKUs",
        "sign_btn": "Sign & verify .AAB / .APK",
        "adb": "Install on connected USB phone",
        "progress": "Registration checklist (saved locally only)",
        "log": "Console output",
    },
    "ru": {
        "hint": "Введите App ID ниже и скопируйте строку в /app-ads.txt в корне сайта разработчика.",
        "launch": "Финальный запуск монетизации — 3 шага за 5 минут",
        "build": "Собрать и проверить подписанный AAB",
        "title": "THE LAST STREETLIGHT — Консоль владельца",
        "reg": "Запуск",
        "ids": "Подключение ID",
        "sign": "Ключ и выпуск",
        "play": "Открыть Google Play Console",
        "admob": "Открыть AdMob",
        "privacy": "Открыть хостинг политики",
        "copy_skus": "Копировать таблицу 4 SKU",
        "copy_safety": "Копировать ответы Data Safety",
        "copy_ads": "Копировать app-ads.txt",
        "payout": "Укажите счёт или доступную для выплат карту",
        "payout_links": "Ссылки на настройку выплат",
        "copy_all": "Копировать 4 SKU + app-ads.txt",
        "live_apply": "Сохранить рабочие ID и пересобрать шаблон Gradle",
        "apply": "Применить ID и собрать Gradle",
        "verify": "Проверить ID и SKU",
        "sign_btn": "Подписать и проверить .AAB / .APK",
        "adb": "Установить на телефон по USB",
        "progress": "Чек-лист регистрации (только локально)",
        "log": "Вывод консоли",
    },
}

URLS = {
    "play": "https://play.google.com/console/signup",
    "admob": "https://admob.google.com/",
    "privacy": "https://maxxxxx55555.github.io/igra/privacy-policy.html",
    "play_merchant": "https://play.google.com/console/u/0/developers/payments",
    "admob_payments": "https://apps.admob.com/v2/payments",
    "payments_profile": "https://pay.google.com/",
}

PAYOUT_LINKS = (
    ("play_merchant", "Google Play Merchant / payments profile"),
    ("admob_payments", "AdMob Payments"),
    ("payments_profile", "Google Payments profile"),
)

CHECKS = [
    "Play Console developer account + payments profile",
    "Create app com.maxsimkasky.laststreetlight",
    "Create 4 in-app products from the SKU table",
    "AdMob Android app + rewarded unit",
    "GDPR / UMP consent message published",
    "Privacy policy hosted at store/privacy-policy.html",
    "app-ads.txt published on the developer site",
    "Upload signed .AAB and complete Data Safety form",
]


def validate_ids(app: str, unit: str, live: bool) -> List[str]:
    if not isinstance(app, str) or not isinstance(unit, str) or type(live) is not bool:
        return ["Expected AdMob ID strings and a boolean live mode"]
    errors: List[str] = []
    if not APP_RE.fullmatch(app):
        errors.append("Invalid AdMob App ID format")
    if not UNIT_RE.fullmatch(unit):
        errors.append("Invalid rewarded unit ID format")
    if APP_RE.fullmatch(app) and UNIT_RE.fullmatch(unit):
        if app.split("~")[0] != unit.split("/")[0]:
            errors.append("App and unit IDs must share one publisher prefix")
        if live and (app[:27] == DEMO_APP[:27] or "0"*16 in app[:27] or app.endswith("~0000000000") or unit.endswith("/0000000000")):
            errors.append("Demo IDs cannot be used in LIVE PRODUCTION mode")
        if not live and (app != DEMO_APP or unit != DEMO_UNIT):
            errors.append("TEST DEMO mode requires both official Google demo IDs")
    return errors


def validate_skus(config: dict) -> List[str]:
    errors: List[str] = []
    if not isinstance(config, dict) or type(config.get("version")) is not int or config["version"] != 1:
        return ["monetization_config version must be 1"]
    products = config.get("products", [])
    if not isinstance(products, list) or len(products) != len(EXPECTED_SKUS):
        errors.append("Expected exactly 4 canonical SKUs")
        return errors
    seen = set()
    for product in products:
        if not isinstance(product, dict) or not isinstance(product.get("sku"), str):
            errors.append("Malformed product or SKU")
            continue
        sku = product["sku"]
        if sku not in EXPECTED_SKUS or sku in seen:
            errors.append("Unknown or duplicate SKU: %s" % sku)
            continue
        seen.add(sku)
        if product.get("type") != EXPECTED_SKUS[sku]:
            errors.append("Wrong product type for %s" % sku)
        field = "grants_coins" if EXPECTED_SKUS[sku] == "inapp_consumable" else "grants_coins_once"
        other = "grants_coins_once" if field == "grants_coins" else "grants_coins"
        coins, rights = EXPECTED_REWARDS[sku]
        if (type(product.get(field)) is not int or product[field] != coins
                or other in product or product.get("entitlements") != rights):
            errors.append("Wrong coin grant or entitlements for %s" % sku)
        price = product.get("fallback_price", "")
        if not isinstance(price, str) or not re.fullmatch(r"\$\d+\.[0-9]{2}", price):
            errors.append("Bad fallback price for %s" % sku)
    if seen != set(EXPECTED_SKUS):
        errors.append("SKU set is incomplete")
    return errors


def load_json(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def write_json_atomic(path: Path, data: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile("w", encoding="utf-8", dir=path.parent, delete=False) as handle:
        json.dump(data, handle, ensure_ascii=False, indent=2)
        handle.write("\n")
        staged = Path(handle.name)
    staged.replace(path)


def apply_ids(app: str, unit: str, live: bool, root: Path = ROOT) -> Tuple[List[str], List[Path]]:
    errors = validate_ids(app, unit, live)
    if errors:
        return errors, []
    ads = load_json(root / "data/config/ads_config.json")
    iap = load_json(root / "data/config/monetization_config.json")
    errors += validate_skus(iap)
    if errors:
        return errors, []
    ads["android_app_id"] = app
    ads["android_rewarded_unit_id"] = unit
    ads["test_mode"] = not live
    write_json_atomic(root / "data/config/ads_config.json", ads)
    return [], [root / "data/config/ads_config.json"]


def _export_templates_dir() -> Path:
    if os.name == "nt":
        base = Path(os.getenv("APPDATA", str(Path.home() / "AppData/Roaming"))) / "Godot"
    elif sys.platform == "darwin":
        base = Path.home() / "Library/Application Support/Godot"
    else:
        base = Path(os.getenv("XDG_DATA_HOME", str(Path.home() / ".local/share"))) / "godot"
    return base / "export_templates"


def clean_path(value):
    # Windows Copy as path encloses the entire filename in double quotes.
    value = os.fspath(value).strip()
    if value.startswith('"') and value.endswith('"'):
        value = value[1:-1]
    return os.path.expanduser(value)


def godot_template_version(godot):
    try:
        version = subprocess.check_output(
            [godot, "--version"],
            stderr=subprocess.DEVNULL, timeout=3, encoding="utf-8", errors="replace",
        ).strip()
    except (OSError, subprocess.SubprocessError):
        version = ""
    active = re.match(r"\d+\.\d+(?:\.\d+)?\.[a-zA-Z]+\d*(?=\.|$)", version)
    return active.group() if active else ""


def _detect_android_source_zip() -> str:
    override = clean_path(os.getenv("GODOT_ANDROID_SOURCE", ""))
    if override and Path(override).is_file():
        return override

    templates = _export_templates_dir()
    versions = ["4.7.stable", "4.7.2.stable"]
    active = godot_template_version(clean_path(os.getenv("GODOT_BIN") or "godot"))
    if active:
        versions.insert(0, active)

    for name in versions:
        source = templates / name / "android_source.zip"
        if source.is_file():
            return str(source)

    # Compare patch numbers numerically so 4.7.10 sorts above 4.7.9.
    candidates = []
    for source in templates.glob("4.7.*/android_source.zip"):
        match = re.fullmatch(r"4\.7(?:\.(\d+))?\.([a-zA-Z]+)(\d*)", source.parent.name)
        if match and source.is_file():
            patch, status, revision = match.groups()
            candidates.append((int(patch or 0), status, int(revision or 0), source))
    if candidates:
        return str(max(candidates)[-1])
    return str(templates / "4.7.stable" / "android_source.zip")


def gradle_rebuild_command(root: Path = ROOT, source_zip: str = "") -> List[str]:
    source = source_zip or _detect_android_source_zip()
    return [sys.executable, str(root / "tools/release/prepare_rewarded_android.py"), source]


def sku_table_text() -> str:
    lines = ["SKU | Type | Price | Entitlements | Grant"]
    for row in SKU_TABLE:
        lines.append(" | ".join(row))
    return "\n".join(lines)


def safety_answers() -> str:
    return "\n".join([
        "Data safety (honest answers for this single-player game):",
        "Data collected: Purchase history (Google Play Billing), IP-derived approximate location, app interactions, diagnostics and device identifiers (optional Google AdMob).",
        "We do not sell personal data.",
        "Data shared: with Google Play / Google AdMob for payments, ad delivery, measurement and fraud prevention.",
        "Advertising ID: No — the Android template removes AD_ID and all ACCESS_ADSERVICES_* permissions.",
        "Precise location, contacts, camera, microphone, storage: No.",
        "Encryption in transit: Google SDKs use TLS. Entitlements are stored in a local HMAC-authenticated vault.",
        "Full game, all districts and endings are available without paying or watching ads.",
    ])


def app_ads_txt(app: str) -> str:
    if not isinstance(app, str) or not APP_RE.fullmatch(app) or app.endswith("~0000000000") or app[:27] == DEMO_APP[:27] or "0"*16 in app[:27]:
        raise ValueError("Enter a live AdMob App ID first")
    return f"google.com, {app[7:27]}, DIRECT, f08c47fec0942fa0\n"


def payout_bundle_text(app: str) -> str:
    return "\n\n".join([sku_table_text(), app_ads_txt(app),
                        "Set up eligible payment methods in Google Play Merchant and AdMob Payments."])


def rebuild(app: str, unit: str, live: bool, root: Path = ROOT) -> Tuple[List[str], str]:
    command = gradle_rebuild_command(root)
    errors = validate_ids(app, unit, live)
    if errors:
        return errors, ""
    if not Path(command[-1]).is_file():
        return ["Set GODOT_ANDROID_SOURCE to the original Godot android_source.zip"], ""
    config = root / "data/config"
    path = config / "ads_config.json"
    original = path.read_bytes()
    try:
        errors, _ = apply_ids(app, unit, live, root)
        if errors:
            return errors, ""
        result = subprocess.run(command, cwd=root, capture_output=True, text=True, timeout=300)
        if result.returncode:
            raise ValueError((result.stderr or result.stdout)[-400:] or "Template rebuild failed")
        return [], result.stdout.strip()
    except (OSError, ValueError, subprocess.SubprocessError) as exc:
        path.write_bytes(original)
        return [f"Gradle rebuild failed: {exc}"], ""


def live_switch_and_rebuild(app: str, unit: str, root: Path = ROOT) -> Tuple[List[str], str]:
    return rebuild(app.strip(), unit.strip(), True, root)


def release_code(root: Path) -> int:
    code = load_json(root / "store/release-manifest.json")["android_version_code"]
    if code != 21:
        raise ValueError("Invalid versionCode")
    check_android_presets.validate((root / "export_presets.cfg").read_bytes(), "2.0.0", code)
    return code


def build_signed_aab(keystore="", alias="", password="", root=ROOT) -> str:
    return _build_android(root, False, keystore, alias, password)


def build_test_apk(root=ROOT) -> str:
    return _build_android(root, True)


def android_tools(env, phone):
    if env.get("JAVA_HOME"):
        env["PATH"] = str(Path(clean_path(env["JAVA_HOME"])) / "bin") + os.pathsep + env.get("PATH", "")
    for tool in ("java", "javac", "keytool", "jarsigner"):
        if not shutil.which(tool, path=env.get("PATH")):
            raise ValueError(f"Missing {tool}. Install JDK 17, set JAVA_HOME and add %JAVA_HOME%\\bin to Path. Restart the console.")
    sdk = Path(clean_path(env.get("ANDROID_HOME") or env.get("ANDROID_SDK_ROOT") or
                          Path.home() / "AppData/Local/Android/Sdk"))
    aapt = "aapt.exe" if os.name == "nt" else "aapt"
    if not (sdk / "platforms/android-36/android.jar").is_file() or not any((sdk / "build-tools").glob("*/" + aapt)):
        raise ValueError("Install Android SDK Platform 36 and Build Tools in Android Studio. Set ANDROID_HOME to %LOCALAPPDATA%\\Android\\Sdk and configure Godot Editor Settings > Export > Android.")
    env["ANDROID_HOME"] = str(sdk)
    if phone:
        for name in list(env):
            if name.startswith("GODOT_ANDROID_KEYSTORE_RELEASE_") or name in ("TLS_KEY_ALIAS", "TLS_STORE_PASS", "TLS_KEY_PASS"):
                del env[name]


def _build_android(root, phone, keystore="", alias="", password=""):
    code = release_code(root)
    errors = validate_skus(load_json(root / "data/config/monetization_config.json"))
    if errors:
        raise ValueError(", ".join(errors))
    ads = load_json(root / "data/config/ads_config.json")
    app = ads.get("android_app_id")
    if ads.get("test_mode") is not phone or validate_ids(app, ads.get("android_rewarded_unit_id"), not phone):
        raise ValueError("Phone APK requires test_mode=true and both Google demo IDs" if phone else
                         "Apply live AdMob IDs and test_mode=false first")
    env = os.environ.copy()
    env["GRADLE_OPTS"] = env.get("GRADLE_OPTS", "") + " -Dorg.gradle.daemon=false"
    prefix = "GODOT_ANDROID_KEYSTORE_RELEASE_"
    if not phone:
        key = (root / clean_path(keystore or env.get(prefix+"PATH", ""))).resolve()
        alias = (alias or env.get(prefix+"USER") or env.get("TLS_KEY_ALIAS") or "").strip()
        password = password or env.get(prefix+"PASSWORD") or env.get("TLS_STORE_PASS")
        if not key.is_file() or not alias or alias.startswith("-") or not password:
            raise ValueError("Select the existing Play upload keystore (.jks or .keystore), alias and password in Keystore & Release or set GODOT_ANDROID_KEYSTORE_RELEASE_PATH, GODOT_ANDROID_KEYSTORE_RELEASE_USER and GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD.")
        env.update({prefix+"PATH": str(key), prefix+"USER": alias, prefix+"PASSWORD": password})
    android_tools(env, phone)
    if not phone:
        jar = (root / clean_path(env.get("BUNDLETOOL_JAR", ""))).resolve()
        if not jar.is_file():
            raise ValueError("Set BUNDLETOOL_JAR to the full path of the official bundletool JAR")

    def run(*args):
        # Godot can exit while a Gradle worker still owns inherited pipe handles.
        # Capture only bundletool XML and certificate details.
        stdout = subprocess.PIPE if args[0] in ("java", "keytool") else subprocess.DEVNULL
        if args[0] in ("java", "keytool", "jarsigner"):
            args = (shutil.which(args[0], path=env["PATH"]), *args[1:])
        result = subprocess.run(args, env=env, cwd=root, timeout=1200,
                                stdin=subprocess.DEVNULL, stdout=stdout, stderr=subprocess.DEVNULL,
                                text=True, encoding="utf-8", errors="replace")
        if result.returncode:
            if "-list" in args:
                raise ValueError("Cannot open upload keystore. Check the file, alias and store password.")
            raise ValueError(f"{args[0]} failed (exit {result.returncode})")
        return result.stdout

    if not phone:
        auth = ("-keystore", str(key), "-storepass:env", prefix+"PASSWORD")
        certificate = run("keytool", "-J-Duser.language=en", "-J-Duser.country=US", "-list", "-v", *auth, "-alias", alias)
        recorded = play_guard.recorded_signer((root / "docs/RELEASE_ARTIFACTS.md").read_text(encoding="utf-8"))
        if not recorded or play_guard.fingerprint(certificate) != recorded:
            raise ValueError("Upload key mismatch. Check the keystore alias and Play upload certificate SHA-256.")
    output = root / ("build/phone-test.apk" if phone else "build/tls.aab")
    if not (root / "build/rewarded_android_source.zip").is_file():
        raise ValueError("Apply IDs and rebuild the Android template first")
    with zipfile.ZipFile(root / "build/rewarded_android_source.zip") as template:
        for package, bridge in (("billing", "PlayStoreBilling.java"), ("ads", "MapRewardAds.java")):
            expected = ((root / "android/billing" / bridge).read_bytes() if package == "billing"
                        else prepare_rewarded_android.bridge_source(ads))
            member = f"src/main/java/com/maxsimkasky/laststreetlight/{package}/{bridge}"
            if template.read(member) != expected:
                raise ValueError(f"Rebuild the Android template for {bridge}")
        pin = template.read("billing-dependencies.gradle")
        if (pin != prepare_rewarded_android.billing_dependencies(root / "android/billing")
                or b"com.android.billingclient:" in template.read("rewarded-dependencies.gradle")):
            raise ValueError("Rebuild the Billing 8.3.0 template")
        if b"org.gradle.daemon=false" not in template.read("gradle.properties").splitlines():
            raise ValueError("Rebuild the Gradle template for daemon-free exports")
        prepare_rewarded_android.validate_removals(template.read(prepare_rewarded_android.MANIFEST))
        if app.encode() not in template.read("src/main/AndroidManifest.xml"):
            raise ValueError("Rebuild the AdMob template")
    # Stage a fresh Gradle install so Godot cannot reuse a previous app ID or bridge.
    with tempfile.TemporaryDirectory(dir=output.parent) as tmp:
        bundle = Path(tmp) / output.name
        project = Path(tmp) / "project"
        shutil.copytree(root, project, ignore=shutil.ignore_patterns(
            ".git", ".godot", "build", "builds", ".signing", "keys", "*.jks", "*.keystore",
            ".env*", "*.env", "*.pem", "*.pfx", ".venv", "__pycache__", ".local_owner_console_state.json"))
        # Live IDs change the runtime digest. Generate only in this isolated export.
        run(sys.executable, str(project / "tools/gen_integrity_manifest.py"))
        archive = project / "build/rewarded_android_source.zip"
        archive.parent.mkdir(exist_ok=True)
        shutil.copyfile(root / "build/rewarded_android_source.zip", archive)
        install = project / "android/build"
        install.mkdir(parents=True)
        (install / ".gdignore").touch()
        with zipfile.ZipFile(archive) as template:
            for member in template.infolist():
                target = (install / member.filename).resolve()
                if install.resolve() not in target.parents:
                    raise ValueError("Unsafe Android template path")
                template.extract(member, install)
                if target.name == "gradlew":
                    target.chmod(0o755)
        godot = clean_path(env.get("GODOT_BIN") or "godot")
        version = godot_template_version(godot)
        if not re.fullmatch(r"4\.7(?:\.\d+)?\.stable", version):
            raise ValueError("Expected a stable Godot 4.7 executable")
        (project / "android/.build_version").write_text(version, encoding="utf-8")
        # Import fonts before loading the project's custom theme, as in export_current.py.
        settings = project / "project.godot"
        original = settings.read_bytes()
        settings.write_text(re.sub(r"(?m)^theme/custom\s*=.*$", 'theme/custom=""',
                                   original.decode("utf-8")), encoding="utf-8")
        run(godot, "--headless", "--path", str(project), "--editor", "--import", "--quit")
        settings.write_bytes(original)
        if load_json(project / "data/config/ads_config.json") != ads:
            raise ValueError("AdMob settings changed during staging. Rebuild the template.")
        if phone:
            run(godot, "--headless", "--path", str(project), "--export-debug", "Release APK", str(bundle))
            with zipfile.ZipFile(bundle) as built:
                packed = json.loads(built.read("assets/data/config/ads_config.json"))
                if packed != ads or not prepare_rewarded_android.validate_config(packed)["test_mode"]:
                    raise ValueError("Phone APK failed demo configuration check")
            bundle.replace(output)
            return f"Local debug APK only, never upload: {output.resolve()}"
        run(godot, "--headless", "--path", str(project), "--export-release", "Android", str(bundle))
        with zipfile.ZipFile(bundle) as built:
            play_guard.check_archive(built, ads)
        run("jarsigner", "-verify", "-strict", *auth, str(bundle), alias)
        xml = run("java", "-jar", str(jar), "dump", "manifest", "--module=base", "--bundle="+str(bundle))
        verify_manifest(xml, code, app)
        bundle.replace(output)
    return f"Google Play upload: {output.resolve()} | Billing 8.3.0 | versionCode {code} | targetSdk 36 | 4 permissions | signature verified"


def load_state() -> dict:
    try:
        return json.loads(STATE_FILE.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {"checks": [], "lang": "en"}


def save_state(state: dict) -> None:
    write_json_atomic(STATE_FILE, state)


KIT_SCRIPT = Path(__file__).with_name("Build-PlayStoreMarketingKitV2.ps1")


def build_marketing_kit() -> str:
    shell = shutil.which("powershell") or shutil.which("pwsh")
    if not shell:
        raise ValueError("PowerShell is required for the marketing kit")
    result = subprocess.run(
        [shell, "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(KIT_SCRIPT),
         "-Python", sys.executable], cwd=ROOT, capture_output=True, text=True, errors="replace")
    if result.returncode:
        raise ValueError(result.stderr[-1500:] or f"PowerShell exit {result.returncode}")
    return result.stdout.strip()


def headless_self_test() -> int:
    result: Dict[str, object] = {}
    result["marketing_kit"] = (KIT_SCRIPT.is_file() and
                               KIT_SCRIPT.with_name("compose_store_kit_v2.py").is_file() and
                               all(KIT_SCRIPT.name in _web_page(k, {}) for k in TEXT))
    result["phone_build_action"] = all("post('phone')" in _web_page(k, {}) for k in TEXT)
    result["demo_ids_ok"] = not validate_ids(DEMO_APP, DEMO_UNIT, False)
    result["live_ids_ok"] = not validate_ids("ca-app-pub-1234567890123456~1234567890",
                                             "ca-app-pub-1234567890123456/1234567890", True)
    result["mixed_ids_rejected"] = bool(validate_ids(DEMO_APP, "ca-app-pub-1234567890123456/1234567890", True))
    result["live_demo_rejected"] = bool(validate_ids(DEMO_APP, DEMO_UNIT, True))
    with tempfile.TemporaryDirectory(prefix="tls_owner_selftest_") as tmp:
        root = Path(tmp)
        (root / "data/config").mkdir(parents=True)
        (root / "data/config/ads_config.json").write_text(
            json.dumps(load_json(ADS_CONFIG), ensure_ascii=False), encoding="utf-8")
        (root / "data/config/monetization_config.json").write_text(
            json.dumps(load_json(IAP_CONFIG), ensure_ascii=False), encoding="utf-8")
        errors, written = apply_ids(DEMO_APP, DEMO_UNIT, False, root)
        result["config_write_ok"] = not errors and written == [root / "data/config/ads_config.json"]
        result["written_json_valid"] = all(
            isinstance(load_json(path), dict) for path in written)
        result["config_test_mode"] = load_json(root / "data/config/ads_config.json")["test_mode"] is True
    result["sku_validation_ok"] = not validate_skus(load_json(IAP_CONFIG))
    result["gradle_command"] = gradle_rebuild_command()[1:]
    result["sign_script_present"] = SIGN_SCRIPT.is_file()
    sample = "ca-app-pub-1234567890123456~1234567890"
    result["app_ads"] = app_ads_txt(sample) == "google.com, pub-1234567890123456, DIRECT, f08c47fec0942fa0\n"
    result["billing_pin"] = bool(prepare_rewarded_android.billing_dependencies())
    result["versionCode"] = release_code(ROOT) > 0
    result["launch"] = all(TEXT[k]["launch"] in _web_page(k, {}) for k in TEXT)
    result["payout_bundle_ok"] = all(sku in payout_bundle_text(sample) for sku in EXPECTED_SKUS) and "pub-" in payout_bundle_text(sample)
    result["payout_links_ok"] = all(URLS.get(key, "").startswith("https://") for key, _ in PAYOUT_LINKS)
    result["live_switch_ok"] = bool(validate_ids("ca-app-pub-1234567890123456~1234567890",
                                                 "ca-app-pub-1234567890123456/1234567890", True) == [])
    result["tkinter_available"] = bool(_tkinter_available())
    print(json.dumps(result, ensure_ascii=False, indent=2))
    ok = all(value is True for key, value in result.items()
             if key not in {"gradle_command", "tkinter_available"})
    return 0 if ok else 1


def _tkinter_available() -> bool:
    try:
        import tkinter  # noqa: F401
        return True
    except Exception:
        return False


def build_gui() -> None:
    import tkinter as tk
    from tkinter import messagebox, ttk

    state = load_state()
    lang = state.get("lang", "en")
    if lang not in TEXT:
        lang = "en"
    root = tk.Tk()
    root.title(TEXT[lang]["title"])
    root.configure(bg=COLOR["coal"])
    root.geometry("1000x680")
    root.minsize(900, 600)

    style = ttk.Style()
    try:
        style.theme_use("clam")
    except tk.TclError:
        pass
    style.configure("TFrame", background=COLOR["coal"])
    style.configure("TLabel", background=COLOR["coal"], foreground=COLOR["ink"], font=("Segoe UI", 10))
    style.configure("TButton", background=COLOR["slate"], foreground=COLOR["ink"],
                    borderwidth=1, focuscolor=COLOR["brass"])
    style.map("TButton", foreground=[("active", COLOR["tungsten"])],
              background=[("active", COLOR["slate_elevated"])])
    style.configure("TNotebook", background=COLOR["coal"], borderwidth=0)
    style.configure("TNotebook.Tab", background=COLOR["slate"], foreground=COLOR["ink"], padding=(14, 6))
    style.map("TNotebook.Tab", background=[("selected", COLOR["slate_elevated"])],
              foreground=[("selected", COLOR["brass"])])
    style.configure("TEntry", fieldbackground=COLOR["slate"], foreground=COLOR["ink"])

    holder = ttk.Frame(root)
    holder.pack(fill="both", expand=True, padx=10, pady=8)
    notebook = ttk.Notebook(holder)
    notebook.pack(fill="both", expand=True)

    log = tk.Text(root, height=6, bg=COLOR["slate"], fg=COLOR["ink"],
                  insertbackground=COLOR["brass"], relief="flat")
    log.pack(fill="x", padx=10, pady=(0, 10))

    def emit(message: str) -> None:
        log.insert("end", message + "\n")
        log.see("end")

    def copy(text: str) -> None:
        root.clipboard_clear()
        root.clipboard_append(text)
        emit("[copy] %d chars" % len(text))

    def language_toggle() -> None:
        nonlocal lang
        lang = "ru" if lang == "en" else "en"
        state["lang"] = lang
        save_state(state)
        root.title(TEXT[lang]["title"])
        notebook.tab(0, text=TEXT[lang]["reg"])
        notebook.tab(1, text=TEXT[lang]["ids"])
        notebook.tab(2, text=TEXT[lang]["sign"])
        launch.configure(text=TEXT[lang]["launch"])
        hint.configure(text=TEXT[lang]["hint"])
        payout.configure(text="1 · "+TEXT[lang]["payout"])
        ads_button.configure(text=TEXT[lang]["copy_ads"])
        live_button.configure(text=TEXT[lang]["live_apply"])
        build_button.configure(text=TEXT[lang]["build"])
        emit("[lang] " + lang)

    top = ttk.Frame(holder)
    top.pack(fill="x", pady=(0, 6))
    ttk.Button(top, text="EN / RU", command=language_toggle).pack(side="right")

    # Tab 1 — registration portal
    reg = ttk.Frame(notebook)
    notebook.add(reg, text=TEXT[lang]["reg"])
    launch = ttk.LabelFrame(reg, text=TEXT[lang]["launch"], padding=10)
    launch.pack(side="left", fill="both", expand=True)
    extra = ttk.Frame(reg, padding=8)
    extra.pack(side="right", fill="both")
    for key in ("play", "admob", "privacy"):
        ttk.Button(extra, text=TEXT[lang][key],
                   command=lambda url=URLS[key]: webbrowser.open(url)).pack(fill="x", pady=2)
    ttk.Button(extra, text=TEXT[lang]["copy_skus"], command=lambda: copy(sku_table_text())).pack(fill="x")
    ttk.Button(extra, text=TEXT[lang]["copy_safety"], command=lambda: copy(safety_answers())).pack(fill="x")

    def copy_ads(bundle=False):
        try:
            app = app_var.get().strip()
            copy(payout_bundle_text(app) if bundle else app_ads_txt(app))
        except ValueError as exc:
            emit(str(exc))

    ttk.Button(extra, text=TEXT[lang]["copy_all"], command=lambda: copy_ads(True)).pack(fill="x")
    payout = ttk.Label(launch, text="1 · "+TEXT[lang]["payout"])
    payout.pack(anchor="w")
    for key, label in PAYOUT_LINKS:
        ttk.Button(launch, text=label,
                   command=lambda url=URLS[key]: webbrowser.open(url)).pack(fill="x")
    hint = ttk.Label(launch, text=TEXT[lang]["hint"], wraplength=425)
    hint.pack(anchor="w")
    ads_button = ttk.Button(launch, text=TEXT[lang]["copy_ads"], command=copy_ads)
    ads_button.pack(fill="x", pady=3)
    ttk.Label(extra, text=TEXT[lang]["progress"], font=("Segoe UI", 11, "bold")).pack(anchor="w", pady=(12, 4))
    checked = set(state.get("checks", []))
    variables: List[tk.BooleanVar] = []
    for index, label in enumerate(CHECKS):
        var = tk.BooleanVar(value=index in checked)
        variables.append(var)
        ttk.Checkbutton(extra, text=label, variable=var,
                        command=lambda: _save_checks()).pack(anchor="w")

    def _save_checks() -> None:
        state["checks"] = [i for i, var in enumerate(variables) if var.get()]
        save_state(state)

    # Tab 2 — IDs and live validator
    ids = ttk.Frame(notebook)
    notebook.add(ids, text=TEXT[lang]["ids"])
    ads = load_json(ADS_CONFIG)
    app_var = tk.StringVar(value=ads.get("android_app_id", DEMO_APP))
    unit_var = tk.StringVar(value=ads.get("android_rewarded_unit_id", DEMO_UNIT))
    live_var = tk.BooleanVar(value=not ads.get("test_mode", True))
    ttk.Label(ids, text="AdMob App ID").pack(anchor="w", pady=(8, 2))
    ttk.Entry(ids, textvariable=app_var, width=62).pack(fill="x")
    ttk.Label(ids, text="AdMob Rewarded Unit ID").pack(anchor="w", pady=(8, 2))
    ttk.Entry(ids, textvariable=unit_var, width=62).pack(fill="x")
    ttk.Checkbutton(ids, text="LIVE PRODUCTION (unchecked = TEST DEMO)", variable=live_var).pack(anchor="w", pady=6)

    def verify() -> bool:
        errors = validate_ids(app_var.get().strip(), unit_var.get().strip(), live_var.get())
        errors += validate_skus(load_json(IAP_CONFIG))
        if errors:
            emit("[FAIL] " + "; ".join(errors))
            messagebox.showerror("Validation", "\n".join(errors))
            return False
        emit("[OK] IDs and 4 SKUs validated")
        return True

    def apply_all() -> None:
        if not verify():
            return
        errors, output = rebuild(app_var.get().strip(), unit_var.get().strip(), live_var.get())
        emit("[FAIL] " + "; ".join(errors) if errors else "[OK] " + output)

    def live_switch() -> None:
        live_var.set(True)
        appid, unitid = app_var.get().strip(), unit_var.get().strip()
        errors = validate_ids(appid, unitid, True) + validate_skus(load_json(IAP_CONFIG))
        if errors:
            emit("[FAIL] " + "; ".join(errors))
            messagebox.showerror("LIVE AdMob", "\n".join(errors))
            return
        errors, output = live_switch_and_rebuild(appid, unitid)
        if errors:
            emit("[FAIL] " + "; ".join(errors))
            return
        emit("[OK] LIVE AdMob enabled; Gradle template rebuilt")
        emit(output[-2000:] if output else "[gradle] empty output")

    ttk.Button(ids, text=TEXT[lang]["verify"], command=verify).pack(fill="x", pady=4)
    ttk.Button(ids, text=TEXT[lang]["apply"], command=apply_all).pack(fill="x", pady=4)
    ttk.Button(ids, text=TEXT[lang]["live_apply"], command=live_switch).pack(fill="x", pady=4)
    ttk.Label(ids, text=sku_table_text(), font=("Consolas", 9)).pack(anchor="w", pady=10)

    # Tab 3 — keystore vault and signing
    sign = ttk.Frame(notebook)
    notebook.add(sign, text=TEXT[lang]["sign"])
    default_keystore = str(Path.home() / "keys/laststreetlight-release.keystore")
    ks_var = tk.StringVar(value=os.getenv("GODOT_ANDROID_KEYSTORE_RELEASE_PATH", default_keystore))
    alias_var = tk.StringVar(value=os.getenv("GODOT_ANDROID_KEYSTORE_RELEASE_USER") or os.getenv("TLS_KEY_ALIAS", ""))
    store_var = tk.StringVar()
    key_var = tk.StringVar()
    aab_var = tk.StringVar(value=str(Path.home() / "Desktop/TLS_v2_release_out/android/laststreetlight.aab"))
    apk_var = tk.StringVar()
    for label, variable, mask in (
        ("Keystore", ks_var, False), ("Key alias", alias_var, False),
        ("Store password", store_var, True), ("Key password", key_var, True),
        ("AAB path", aab_var, False), ("APK path", apk_var, False),
    ):
        ttk.Label(sign, text=label).pack(anchor="w", pady=(6, 2))
        ttk.Entry(sign, textvariable=variable, show="*" if mask else "", width=70).pack(fill="x")

    def sign_now() -> None:
        try:
            with zipfile.ZipFile(clean_path(aab_var.get())) as bundle:
                play_guard.check_archive(bundle, load_json(ADS_CONFIG))
            apk_path = clean_path(apk_var.get())
            if apk_path:
                with zipfile.ZipFile(apk_path) as apk:
                    settings = prepare_rewarded_android.validate_config(json.loads(apk.read("assets/data/config/ads_config.json")))
                    if settings["test_mode"] or settings != load_json(ADS_CONFIG):
                        raise ValueError("Clear the optional APK path or select a matching live release APK")
        except (OSError, KeyError, ValueError, zipfile.BadZipFile) as error:
            emit(f"[FAIL] {error}")
            return
        env = dict(os.environ)
        env["TLS_KEY_ALIAS"] = alias_var.get().strip()
        env["TLS_STORE_PASS"] = (store_var.get() or env.get("GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD")
                                 or env.get("TLS_STORE_PASS", ""))
        env["TLS_KEY_PASS"] = key_var.get() or env.get("TLS_KEY_PASS") or env["TLS_STORE_PASS"]
        command = ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass",
                   "-File", str(SIGN_SCRIPT), "-AabPath", clean_path(aab_var.get()),
                   "-KeystorePath", clean_path(ks_var.get())]
        if apk_path:
            command.extend(["-ApkPath", apk_path])
        emit("[cmd] " + " ".join(command[:6]) + " ... (secrets passed via environment only)")
        try:
            result = subprocess.run(command, cwd=str(ROOT), env=env,
                                    capture_output=True, text=True, errors="replace", timeout=900)
            emit(result.stdout[-4000:] or result.stderr[-4000:])
            emit("[sign] exit=%d" % result.returncode)
        except (OSError, subprocess.SubprocessError) as error:
            emit("[FAIL] %s" % error)

    def adb_test() -> None:
        try:
            devices = subprocess.run(["adb", "devices"], capture_output=True, text=True, timeout=30)
            emit(devices.stdout)
            result = subprocess.run(["adb", "install", "-r", clean_path(apk_var.get())],
                                    capture_output=True, text=True, timeout=300)
            emit(result.stdout[-2000:] or result.stderr[-2000:])
        except (OSError, subprocess.SubprocessError) as error:
            emit("[FAIL] %s" % error)

    ttk.Button(sign, text=TEXT[lang]["sign_btn"], command=sign_now).pack(fill="x", pady=5)
    ttk.Button(sign, text=TEXT[lang]["adb"], command=adb_test).pack(fill="x", pady=5)
    ttk.Label(sign, text="Secrets stay in child-process environment variables only.",
              foreground=COLOR["muted"]).pack(anchor="w", pady=8)

    builds = ThreadPoolExecutor(max_workers=1)

    def finish_kit(job):
        if not job.done():
            root.after(250, finish_kit, job)
            return
        kit_button.configure(state="normal")
        try:
            emit(job.result())
        except Exception as exc:
            emit(f"[FAIL] {exc}")

    def start_kit():
        kit_button.configure(state="disabled")
        emit(KIT_SCRIPT.name)
        finish_kit(builds.submit(build_marketing_kit))

    kit_button = ttk.Button(extra, text=KIT_SCRIPT.name, command=start_kit)
    kit_button.pack(fill="x", pady=4)

    def finish_build(job, phone):
        if not job.done():
            root.after(250, finish_build, job, phone)
            return
        phone_button.configure(state="normal")
        build_button.configure(state="normal")
        live_button.configure(state="normal")
        notebook.tab(1, state="normal")
        try:
            emit(job.result())
            if phone:
                apk_var.set(str(ROOT / "build/phone-test.apk"))
            else:
                aab_var.set(str(ROOT / "build/tls.aab"))
        except Exception as exc:
            emit(f"[FAIL] {exc}")

    def build_now(phone=False):
        try:
            if (app_var.get().strip(), unit_var.get().strip()) != (
                    load_json(ADS_CONFIG)["android_app_id"], load_json(ADS_CONFIG)["android_rewarded_unit_id"]):
                raise ValueError("Apply IDs first")
            emit("Building local demo APK…" if phone else "Building signed AAB…")
            job = builds.submit(build_test_apk) if phone else builds.submit(build_signed_aab, ks_var.get(), alias_var.get(), store_var.get())
            phone_button.configure(state="disabled")
            build_button.configure(state="disabled")
            live_button.configure(state="disabled")
            notebook.tab(1, state="disabled")
            root.after(250, finish_build, job, phone)
        except Exception as exc:
            emit(f"[FAIL] {exc}")

    for label, variable in (("2 · Live AdMob App ID", app_var), ("Rewarded Ad Unit ID", unit_var)):
        ttk.Label(launch, text=label).pack(anchor="w")
        ttk.Entry(launch, textvariable=variable).pack(fill="x")
    live_button = ttk.Button(launch, text=TEXT[lang]["live_apply"], command=live_switch)
    live_button.pack(fill="x", pady=5)
    ttk.Label(launch, text="3 · Billing 8.3.0 · SDK 36 · v21 · Keystore → 3").pack(anchor="w")
    build_button = ttk.Button(launch, text=TEXT[lang]["build"], command=build_now)
    build_button.pack(fill="x", pady=4)
    phone_button = ttk.Button(launch, text="Build local demo APK", command=lambda: build_now(True))
    phone_button.pack(fill="x")
    ttk.Label(launch, text="GODOT_ANDROID_SOURCE · GODOT_BIN · BUNDLETOOL_JAR").pack(anchor="w")
    root.mainloop()


def _web_page(lang: str, state: dict) -> str:
    """Zero-dependency Nocturnal Sodium-Amber fallback served on 127.0.0.1."""
    t = TEXT[lang]
    checks = "".join(
        '<label class="check"><input type="checkbox" data-i="{i}" {done}> <span>{n}. {txt}</span></label>'.format(
            i=i, done="checked" if i in state.get("checks", []) else "", n=i + 1, txt=txt)
        for i, txt in enumerate(CHECKS))
    return """<!doctype html><html lang="{lang}"><head><meta charset="utf-8">
<title>{title}</title><style>
:root{{--coal:{coal};--slate:{slate};--elev:{elev};--border:{border};--brass:{brass};--tungsten:{tungsten};--ink:{ink};--muted:{muted};}}
*{{box-sizing:border-box}}body{{margin:0;background:var(--coal);color:var(--ink);font:14px 'Segoe UI',system-ui,sans-serif}}
header{{background:var(--slate);border-bottom:1px solid var(--brass);padding:18px 26px}}
h1{{margin:0;font-size:19px;color:var(--tungsten);letter-spacing:.06em}}
main{{max-width:1080px;margin:22px auto;padding:0 18px 60px}}
.grid{{display:grid;grid-template-columns:1fr 1fr;gap:16px}}
section{{background:var(--elev);border:1px solid var(--border);border-radius:8px;padding:16px 18px}}
h2{{margin:0 0 12px;font-size:14px;color:var(--brass);text-transform:uppercase;letter-spacing:.1em}}
a{{color:var(--tungsten)}}button{{background:var(--slate);color:var(--ink);border:1px solid var(--brass);border-radius:5px;padding:8px 13px;cursor:pointer;margin:3px 4px 3px 0}}
button:hover{{background:var(--brass);color:var(--coal)}}input[type=text]{{width:100%;background:var(--coal);color:var(--ink);border:1px solid var(--border);border-radius:4px;padding:8px;margin:3px 0 9px;font:12px Consolas,monospace}}
label.check{{display:block;padding:4px 0;color:var(--muted)}}label.check span{{color:var(--ink)}}
pre{{background:var(--coal);border:1px solid var(--border);border-radius:5px;padding:10px;overflow:auto;max-height:190px;color:var(--ink);font:12px Consolas,monospace;white-space:pre-wrap}}
code{{color:var(--tungsten)}}.ok{{color:var(--safe)}}.err{{color:var(--alert)}}
footer{{text-align:center;color:var(--muted);padding:18px;font-size:12px}}
@media(max-width:760px){{.grid{{grid-template-columns:1fr}}}}
</style></head><body>
<header><h1>{title}</h1><a href="/?lang=en">EN</a> · <a href="/?lang=ru">RU</a></header><main>
<h1>{launch}</h1><p>GODOT_ANDROID_SOURCE = android_source.zip · GODOT_BIN = Godot 4.7 · BUNDLETOOL_JAR = bundletool.jar</p>
<div class="grid"><section><h2>1 · {payout}</h2>
<p><a href="{merchant}" target="_blank">Google Play Merchant</a> · <a href="{admob_pay}" target="_blank">AdMob Payments</a> · <a href="{payments}" target="_blank">Google Payments</a></p>
<p>{hint}</p><button onclick="post('ads')">{copy_ads}</button><button onclick="post('bundle')">{copy_all}</button>
<hr><h2>2 · {ids}</h2><label>Live AdMob App ID<input type="text" id="app" value="{app}"></label>
<label>Rewarded Ad Unit ID<input type="text" id="unit" value="{unit}"></label>
<label><input type="radio" name="mode" value="demo" {demo_checked}> TEST DEMO &nbsp; <input type="radio" name="mode" value="live" {live_checked}> LIVE PRODUCTION</label>
<button onclick="post('verify')">{verify}</button><button onclick="post('apply')">{apply}</button><button onclick="liveApply()">{live_apply}</button>
<hr><h2>3 · {sign}</h2><p>Billing 8.3.0 · targetSdk 36 · versionCode 21 · 4 permissions</p>
<p>Set GODOT_ANDROID_KEYSTORE_RELEASE_PATH, GODOT_ANDROID_KEYSTORE_RELEASE_USER and GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD before launch.</p>
<button onclick="post('build')">{build}</button><button onclick="post('phone')">Build local demo APK</button></section>
<div>
<section><h2>{log}</h2><pre id="log">Ready. Local-only console on 127.0.0.1.</pre></section>
<section><h2>{reg}</h2><div id="checks">{checks}</div>
<p><a href="{play}" target="_blank">{play_l}</a> &nbsp; <a href="{admob}" target="_blank">{admob_l}</a> &nbsp; <a href="{privacy}" target="_blank">{privacy_l}</a></p>
<button onclick="post('kit')">{kit_script}</button>
<button onclick="copyText(skuText)">{copy_skus}</button><button onclick="copyText(safetyText)">{copy_safety}</button>
</section></div></div></main><footer>The Last Streetlight v2.0.0 &middot; com.maxsimkasky.laststreetlight &middot; local-only</footer>
<script>
const skuText={sku_js},safetyText={safety_js};
const log=document.getElementById('log');
function show(s){{log.textContent=s}}
function esc(s){{return String(s).replace(/[&<>]/g,c=>({{'&':'&amp;','<':'&lt;','>':'&gt;'}})[c])}}
function copyText(s){{navigator.clipboard.writeText(s).then(()=>show('Copied to clipboard.'),()=>show(s))}}
async function post(action){{
 const mode=document.querySelector('input[name=mode]:checked').value;
 const body={{action:action,app:document.getElementById('app').value.trim(),unit:document.getElementById('unit').value.trim(),mode:mode}};
 show(action+"…");
 const r=await fetch('/api',{{method:'POST',headers:{{'Content-Type':'application/json'}},body:JSON.stringify(body)}});
 const j=await r.json();if(j.ok && ["ads","bundle"].includes(action)) return copyText(j.message);show((j.ok?'OK: ':'ERROR: ')+j.message);
}}
function liveApply(){{
 document.querySelector('input[name=mode][value=live]').checked=true;
 post('apply');
}}
document.querySelectorAll('input[data-i]').forEach(c=>c.addEventListener('change',()=>fetch('/api',{{method:'POST',headers:{{'Content-Type':'application/json'}},body:JSON.stringify({{action:'check',i:Number(c.dataset.i),done:c.checked}})}})));
</script></body></html>""".format(
        kit_script=KIT_SCRIPT.name, lang=lang, title=t["title"], coal=COLOR["coal"], slate=COLOR["slate"], elev=COLOR["slate_elevated"],
        border=COLOR["border"], brass=COLOR["brass"], tungsten=COLOR["tungsten"], ink=COLOR["ink"], muted=COLOR["muted"],
        reg=t["reg"], ids=t["ids"], sign=t["sign"], log=t["log"], play=URLS["play"], admob=URLS["admob"], privacy=URLS["privacy"],
        play_l=TEXT[lang]["play"], admob_l=TEXT[lang]["admob"], privacy_l=TEXT[lang]["privacy"],
        copy_skus=t["copy_skus"], copy_safety=t["copy_safety"], copy_ads=t["copy_ads"], verify=t["verify"], apply=t["apply"],
        payout=t["payout"], copy_all=t["copy_all"], live_apply=t["live_apply"],
        merchant=URLS["play_merchant"], admob_pay=URLS["admob_payments"], payments=URLS["payments_profile"],
        checks=checks, app=html.escape(load_json(ADS_CONFIG).get("android_app_id", DEMO_APP)),
        unit=html.escape(load_json(ADS_CONFIG).get("android_rewarded_unit_id", DEMO_UNIT)),
        demo_checked="" if not load_json(ADS_CONFIG).get("test_mode", True) else "checked",
        live_checked="checked" if not load_json(ADS_CONFIG).get("test_mode", True) else "",
        sku_js=json.dumps(sku_table_text()), safety_js=json.dumps(safety_answers()),
        launch=t["launch"], build=t["build"], hint=t["hint"])


def build_web_gui() -> None:
    """http.server + webbrowser fallback; binds loopback only, never exposes secrets."""
    import http.server
    import socketserver

    state = load_state()
    lang = state.get("lang", "en")
    if lang not in TEXT:
        lang = "en"

    class Handler(http.server.BaseHTTPRequestHandler):
        def _send(self, code: int, body: bytes, ctype: str) -> None:
            self.send_response(code)
            self.send_header("X-Frame-Options", "DENY")
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self) -> None:  # noqa: N802
            locale = {"/?lang=en": "en", "/?lang=ru": "ru"}.get(self.path, lang)
            self._send(200, _web_page(locale, load_state()).encode("utf-8"), "text/html; charset=utf-8")

        def do_POST(self) -> None:  # noqa: N802
            try:
                host = "127.0.0.1:%d" % self.server.server_address[1]
                if (self.path != "/api" or self.headers.get("Host") != host
                        or self.headers.get("Origin") != "http://" + host
                        or self.headers.get_content_type() != "application/json"):
                    self.send_error(403)
                    return
                n = int(self.headers.get("Content-Length", "0"))
                if not 0 < n <= 4096:
                    raise ValueError("Invalid request length")
                req = json.loads(self.rfile.read(n).decode("utf-8"))
                action = req.get("action", "")
                if action in {"verify", "apply", "ads", "bundle", "build", "phone"}:
                    appid, unitid = str(req.get("app", "")), str(req.get("unit", ""))
                    live = req.get("mode") == "live"
                    if action in {"ads", "bundle"}:
                        message = app_ads_txt(appid) if action == "ads" else payout_bundle_text(appid)
                        errs = []
                    elif action in {"build", "phone"}:
                        ads = load_json(ADS_CONFIG)
                        if live != (action == "build") or (appid, unitid) != (ads["android_app_id"], ads["android_rewarded_unit_id"]):
                            raise ValueError("Apply IDs first")
                        message = build_signed_aab() if live else build_test_apk()
                        errs = []
                    elif action == "verify":
                        errs = validate_ids(appid, unitid, live) + validate_skus(load_json(IAP_CONFIG))
                        message = "IDs and SKUs valid"
                    else:
                        errs, message = rebuild(appid, unitid, live)
                        message = message or "Gradle template rebuilt"
                    out = {"ok": not errs, "message": "; ".join(errs) if errs else message}
                elif action == "kit":
                    out = {"ok": True, "message": build_marketing_kit()}
                elif action == "check":
                    checks = set(state.setdefault("checks", []))
                    i = int(req.get("i", -1))
                    if req.get("done") and 0 <= i < len(CHECKS):
                        checks.add(i)
                    else:
                        checks.discard(i)
                    state["checks"] = sorted(checks)
                    save_state(state)
                    out = {"ok": True, "message": "Checklist saved locally"}
                else:
                    out = {"ok": False, "message": "Unknown action"}
            except Exception as exc:  # noqa: BLE001 - web UI must never crash the server
                out = {"ok": False, "message": str(exc)}
            self._send(200, json.dumps(out).encode("utf-8"), "application/json; charset=utf-8")

        def log_message(self, fmt: str, *args: object) -> None:
            pass

    class Server(socketserver.TCPServer):
        allow_reuse_address = True


    with Server(("127.0.0.1", 0), Handler) as httpd:
        url = "http://127.0.0.1:%d/" % httpd.server_address[1]
        print("Owner console (web fallback): " + url)
        webbrowser.open(url)
        try:
            httpd.serve_forever()
        except KeyboardInterrupt:
            pass
    return None


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--headless-self-test", action="store_true")
    parser.add_argument("--web", action="store_true")
    args = parser.parse_args()
    if args.headless_self_test:
        return headless_self_test()
    if args.web or not _tkinter_available() or (sys.platform.startswith("linux") and not os.getenv("DISPLAY")):
        build_web_gui()
        return 0
    build_gui()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
