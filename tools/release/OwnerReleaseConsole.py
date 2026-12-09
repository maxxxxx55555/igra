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
import json
import os
import re
import subprocess
import sys
import tempfile
import webbrowser
from pathlib import Path
from typing import Dict, List, Tuple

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

APP_RE = re.compile(r"^ca-app-pub-\d{16}~\d{10}$")
UNIT_RE = re.compile(r"^ca-app-pub-\d{16}/\d{10}$")
DEMO_APP = "ca-app-pub-3940256099942544~3347511713"
DEMO_UNIT = "ca-app-pub-3940256099942544/5224354917"
SKU_TABLE = [
    ("tls_supporter_lantern", "inapp_non_consumable", "$2.99", "patron_badge, remove_ad_prompts", "+500 coins once"),
    ("tls_remove_ad_prompts", "inapp_non_consumable", "$1.99", "remove_ad_prompts", "no coins"),
    ("tls_supply_drop_small", "inapp_consumable", "$0.99", "-", "+400 coins"),
    ("tls_supply_drop_large", "inapp_consumable", "$2.49", "-", "+1200 coins"),
]
EXPECTED_SKUS = {row[0]: row[1] for row in SKU_TABLE}

TEXT = {
    "en": {
        "title": "THE LAST STREETLIGHT — Owner Release Console",
        "reg": "Registration Portal",
        "ids": "Live ID Plug-in",
        "sign": "Keystore & Release",
        "play": "Open Google Play Console",
        "admob": "Open AdMob",
        "privacy": "Open Privacy Policy host",
        "copy_skus": "Copy 4-SKU table",
        "copy_safety": "Copy Data Safety answers",
        "copy_ads": "Copy app-ads.txt snippet",
        "apply": "Apply IDs & rebuild Gradle template",
        "verify": "Validate IDs and SKUs",
        "sign_btn": "Sign & verify .AAB / .APK",
        "adb": "Install on connected USB phone",
        "progress": "Registration checklist (saved locally only)",
        "log": "Console output",
    },
    "ru": {
        "title": "THE LAST STREETLIGHT — Консоль владельца",
        "reg": "Портал регистрации",
        "ids": "Подключение ID",
        "sign": "Ключ и выпуск",
        "play": "Открыть Google Play Console",
        "admob": "Открыть AdMob",
        "privacy": "Открыть хостинг политики",
        "copy_skus": "Копировать таблицу 4 SKU",
        "copy_safety": "Копировать ответы Data Safety",
        "copy_ads": "Копировать app-ads.txt",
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
    "privacy": "https://pages.github.com/",
}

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
    errors: List[str] = []
    if not APP_RE.fullmatch(app):
        errors.append("Invalid AdMob App ID format")
    if not UNIT_RE.fullmatch(unit):
        errors.append("Invalid rewarded unit ID format")
    if APP_RE.fullmatch(app) and UNIT_RE.fullmatch(unit):
        if app.split("~")[0] != unit.split("/")[0]:
            errors.append("App and unit IDs must share one publisher prefix")
        if live and (app == DEMO_APP or unit == DEMO_UNIT):
            errors.append("Demo IDs cannot be used in LIVE PRODUCTION mode")
        if not live and (app != DEMO_APP or unit != DEMO_UNIT):
            errors.append("TEST DEMO mode requires both official Google demo IDs")
    return errors


def validate_skus(config: dict) -> List[str]:
    errors: List[str] = []
    if config.get("version") != 1:
        errors.append("monetization_config version must be 1")
    products = config.get("products", [])
    if not isinstance(products, list) or len(products) != len(EXPECTED_SKUS):
        errors.append("Expected exactly 4 canonical SKUs")
        return errors
    seen = set()
    for product in products:
        sku = product.get("sku", "")
        if sku not in EXPECTED_SKUS or sku in seen:
            errors.append("Unknown or duplicate SKU: %s" % sku)
            continue
        seen.add(sku)
        if product.get("type") != EXPECTED_SKUS[sku]:
            errors.append("Wrong product type for %s" % sku)
        price = product.get("fallback_price", "")
        if not isinstance(price, str) or not re.fullmatch(r"\$\d+\.\d{2}", price):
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
    write_json_atomic(root / "data/config/monetization_config.json", iap)
    return [], [root / "data/config/ads_config.json", root / "data/config/monetization_config.json"]


def gradle_rebuild_command(root: Path = ROOT, source_zip: str = "<godot-android-source.zip>") -> List[str]:
    return [sys.executable, str(root / "tools/release/prepare_rewarded_android.py"), source_zip]


def sku_table_text() -> str:
    lines = ["SKU | Type | Price | Entitlements | Grant"]
    for row in SKU_TABLE:
        lines.append(" | ".join(row))
    return "\n".join(lines)


def safety_answers() -> str:
    return "\n".join([
        "Data safety (honest answers for this single-player game):",
        "Data collected: Purchases (optional, Google Play only); Diagnostics (Google AdMob SDK, only if a player opts into a rewarded ad).",
        "Data shared: with Google Play / Google AdMob for payment and ad delivery only.",
        "Advertising ID: No — the Android template removes AD_ID and all ACCESS_ADSERVICES_* permissions.",
        "Location, contacts, camera, microphone, storage: No.",
        "Encryption in transit: Google SDKs use TLS. Entitlements are stored in a local HMAC-authenticated vault.",
        "Full game, all districts and endings are available without paying or watching ads.",
    ])


def app_ads_txt() -> str:
    return "# Replace with your AdMob publisher ID before publishing\n" \
           "google.com, pub-XXXXXXXXXXXXXXXX, DIRECT, f08c47fec0942fa0\n"


def load_state() -> dict:
    try:
        return json.loads(STATE_FILE.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {"checks": [], "lang": "en"}


def save_state(state: dict) -> None:
    write_json_atomic(STATE_FILE, state)


def headless_self_test() -> int:
    result: Dict[str, object] = {}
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
        result["config_write_ok"] = not errors and len(written) == 2
        result["written_json_valid"] = all(
            isinstance(load_json(path), dict) for path in written)
        result["config_test_mode"] = load_json(root / "data/config/ads_config.json")["test_mode"] is True
    result["sku_validation_ok"] = not validate_skus(load_json(IAP_CONFIG))
    result["gradle_command"] = gradle_rebuild_command()[1:]
    result["sign_script_present"] = SIGN_SCRIPT.is_file()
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
        emit("[lang] " + lang)

    top = ttk.Frame(holder)
    top.pack(fill="x", pady=(0, 6))
    ttk.Button(top, text="EN / RU", command=language_toggle).pack(side="right")

    # Tab 1 — registration portal
    reg = ttk.Frame(notebook)
    notebook.add(reg, text=TEXT[lang]["reg"])
    for key in ("play", "admob", "privacy"):
        ttk.Button(reg, text=TEXT[lang][key],
                   command=lambda url=URLS[key]: webbrowser.open(url)).pack(fill="x", pady=3)
    ttk.Button(reg, text=TEXT[lang]["copy_skus"], command=lambda: copy(sku_table_text())).pack(fill="x", pady=3)
    ttk.Button(reg, text=TEXT[lang]["copy_safety"], command=lambda: copy(safety_answers())).pack(fill="x", pady=3)
    ttk.Button(reg, text=TEXT[lang]["copy_ads"], command=lambda: copy(app_ads_txt())).pack(fill="x", pady=3)
    ttk.Label(reg, text=TEXT[lang]["progress"], font=("Segoe UI", 11, "bold")).pack(anchor="w", pady=(12, 4))
    checked = set(state.get("checks", []))
    variables: List[tk.BooleanVar] = []
    for index, label in enumerate(CHECKS):
        var = tk.BooleanVar(value=index in checked)
        variables.append(var)
        ttk.Checkbutton(reg, text=label, variable=var,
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
        errors, _ = apply_ids(app_var.get().strip(), unit_var.get().strip(), live_var.get())
        if errors:
            emit("[FAIL] " + "; ".join(errors))
            return
        emit("[OK] configs updated; rebuilding Gradle template")
        command = gradle_rebuild_command()
        emit("[cmd] " + " ".join(command))
        try:
            result = subprocess.run(command, cwd=str(ROOT), capture_output=True, text=True, timeout=300)
            emit(result.stdout[-4000:] or result.stderr[-4000:] or "[gradle] empty output")
            emit("[gradle] exit=%d" % result.returncode)
        except (OSError, subprocess.SubprocessError) as error:
            emit("[FAIL] %s" % error)

    ttk.Button(ids, text=TEXT[lang]["verify"], command=verify).pack(fill="x", pady=4)
    ttk.Button(ids, text=TEXT[lang]["apply"], command=apply_all).pack(fill="x", pady=4)
    ttk.Label(ids, text=sku_table_text(), font=("Consolas", 9)).pack(anchor="w", pady=10)

    # Tab 3 — keystore vault and signing
    sign = ttk.Frame(notebook)
    notebook.add(sign, text=TEXT[lang]["sign"])
    default_keystore = r"C:\Users\Maxsim\keys\laststreetlight-release.keystore"
    ks_var = tk.StringVar(value=default_keystore)
    alias_var = tk.StringVar(value=os.environ.get("TLS_KEY_ALIAS", ""))
    store_var = tk.StringVar()
    key_var = tk.StringVar()
    aab_var = tk.StringVar(value=str(Path.home() / "Desktop/TLS_v2_release_out/android/laststreetlight.aab"))
    apk_var = tk.StringVar(value=str(Path.home() / "Desktop/TLS_v2_release_out/android/laststreetlight.apk"))
    for label, variable, mask in (
        ("Keystore", ks_var, False), ("Key alias", alias_var, False),
        ("Store password", store_var, True), ("Key password", key_var, True),
        ("AAB path", aab_var, False), ("APK path", apk_var, False),
    ):
        ttk.Label(sign, text=label).pack(anchor="w", pady=(6, 2))
        ttk.Entry(sign, textvariable=variable, show="*" if mask else "", width=70).pack(fill="x")

    def sign_now() -> None:
        env = dict(os.environ)
        env["TLS_KEY_ALIAS"] = alias_var.get().strip()
        env["TLS_STORE_PASS"] = store_var.get()
        env["TLS_KEY_PASS"] = key_var.get()
        command = ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass",
                   "-File", str(SIGN_SCRIPT), "-AabPath", aab_var.get().strip(),
                   "-ApkPath", apk_var.get().strip(), "-KeystorePath", ks_var.get().strip()]
        emit("[cmd] " + " ".join(command[:6]) + " ... (secrets passed via environment only)")
        try:
            result = subprocess.run(command, cwd=str(ROOT), env=env,
                                    capture_output=True, text=True, timeout=900)
            emit(result.stdout[-4000:] or result.stderr[-4000:])
            emit("[sign] exit=%d" % result.returncode)
        except (OSError, subprocess.SubprocessError) as error:
            emit("[FAIL] %s" % error)

    def adb_test() -> None:
        try:
            devices = subprocess.run(["adb", "devices"], capture_output=True, text=True, timeout=30)
            emit(devices.stdout)
            result = subprocess.run(["adb", "install", "-r", apk_var.get().strip()],
                                    capture_output=True, text=True, timeout=300)
            emit(result.stdout[-2000:] or result.stderr[-2000:])
        except (OSError, subprocess.SubprocessError) as error:
            emit("[FAIL] %s" % error)

    ttk.Button(sign, text=TEXT[lang]["sign_btn"], command=sign_now).pack(fill="x", pady=5)
    ttk.Button(sign, text=TEXT[lang]["adb"], command=adb_test).pack(fill="x", pady=5)
    ttk.Label(sign, text="Secrets stay in child-process environment variables only.",
              foreground=COLOR["muted"]).pack(anchor="w", pady=8)

    root.mainloop()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--headless-self-test", action="store_true")
    args = parser.parse_args()
    if args.headless_self_test:
        return headless_self_test()
    if not _tkinter_available():
        print("tkinter is unavailable in this Python interpreter", file=sys.stderr)
        return 1
    build_gui()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
