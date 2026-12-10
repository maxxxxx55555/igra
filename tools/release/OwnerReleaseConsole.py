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
        "payout": "Payout to bank card (Google Play Merchant + AdMob Payments)",
        "payout_links": "Payout setup links",
        "copy_all": "Copy 4 SKUs + app-ads.txt",
        "live_apply": "LIVE AdMob switch + rebuild Gradle template",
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
        "payout": "Выплаты на карту (Google Play Merchant + AdMob Payments)",
        "payout_links": "Ссылки на настройку выплат",
        "copy_all": "Копировать 4 SKU + app-ads.txt",
        "live_apply": "Включить LIVE AdMob и собрать Gradle",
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
    "play_merchant": "https://play.google.com/console/u/0/developers/payments",
    "admob_payments": "https://admob.google.com/home/payments/",
    "payments_profile": "https://pay.google.com/",
}

PAYOUT_LINKS = (
    ("play_merchant", "Google Play Merchant / payments profile"),
    ("admob_payments", "AdMob Payments"),
    ("payments_profile", "Google Payments center (bank card)"),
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


def payout_bundle_text() -> str:
    return "\n\n".join([
        sku_table_text(),
        app_ads_txt(),
        "Payouts: owner links a bank card in Google Play Merchant payments profile "
        "and in AdMob Payments; Google Play Billing stays the only payment path for in-app goods.",
    ])


def live_switch_and_rebuild(app: str, unit: str, root: Path = ROOT) -> Tuple[List[str], str]:
    """One-click LIVE AdMob switch plus Gradle template rebuild."""
    errors, _ = apply_ids(app.strip(), unit.strip(), True, root)
    if errors:
        return errors, ""
    command = gradle_rebuild_command(root)
    try:
        result = subprocess.run(command, cwd=str(root), capture_output=True, text=True, timeout=300)
    except (OSError, subprocess.SubprocessError) as error:
        return ["Gradle rebuild failed: %s" % error], ""
    if result.returncode != 0:
        return ["Gradle rebuild exit=%d: %s" % (result.returncode, (result.stderr or result.stdout)[-400:])], ""
    return [], (result.stdout or "").strip()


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
    result["payout_bundle_ok"] = all(sku in payout_bundle_text() for sku in EXPECTED_SKUS) and "pub-" in payout_bundle_text()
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
    payout = ttk.LabelFrame(reg, text=TEXT[lang]["payout"], padding=6)
    payout.pack(fill="x", pady=(10, 4))
    ttk.Label(payout, text=TEXT[lang]["payout_links"]).pack(anchor="w")
    for key, label in PAYOUT_LINKS:
        ttk.Button(payout, text=label,
                   command=lambda url=URLS[key]: webbrowser.open(url)).pack(fill="x", pady=2)
    ttk.Button(payout, text=TEXT[lang]["copy_all"],
               command=lambda: copy(payout_bundle_text())).pack(fill="x", pady=3)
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
<header><h1>{title}</h1></header><main><div class="grid">
<section><h2>{reg}</h2><div id="checks">{checks}</div>
<p><a href="{play}" target="_blank">{play_l}</a> &nbsp; <a href="{admob}" target="_blank">{admob_l}</a> &nbsp; <a href="{privacy}" target="_blank">{privacy_l}</a></p>
<button onclick="copyText(skuText)">{copy_skus}</button><button onclick="copyText(safetyText)">{copy_safety}</button><button onclick="copyText(adsText)">{copy_ads}</button>
<h2 style="margin-top:16px">{payout}</h2><p style="color:var(--muted)">{payout_links}</p>
<p><a href="{merchant}" target="_blank">Google Play Merchant</a> &nbsp; <a href="{admob_pay}" target="_blank">AdMob Payments</a> &nbsp; <a href="{payments}" target="_blank">Google Payments (bank card)</a></p>
<button onclick="copyText(bundleText)">{copy_all}</button>
</section>
<section><h2>{ids}</h2><label>AdMob App ID<input type="text" id="app" value="{app}"></label>
<label>Rewarded Unit ID<input type="text" id="unit" value="{unit}"></label>
<label><input type="radio" name="mode" value="demo" {demo_checked}> TEST DEMO &nbsp; <input type="radio" name="mode" value="live" {live_checked}> LIVE PRODUCTION</label>
<button onclick="post('verify')">{verify}</button><button onclick="post('apply')">{apply}</button><button onclick="liveApply()">{live_apply}</button>
</section>
<section><h2>{sign}</h2><p>{sku_table}</p><pre>{sign_cmd}\n{adb_cmd}</pre>
<p style="color:var(--muted)">Secrets stay in child-process environment variables only. No passwords are stored by this console.</p></section>
<section><h2>{log}</h2><pre id="log">Ready. Local-only console on 127.0.0.1.</pre></section>
</div></main><footer>The Last Streetlight v2.0.0 &middot; com.maxsimkasky.laststreetlight &middot; local-only</footer>
<script>
const skuText={sku_js},safetyText={safety_js},adsText={ads_js},bundleText={bundle_js};
const log=document.getElementById('log');
function show(s){{log.textContent=s}}
function esc(s){{return String(s).replace(/[&<>]/g,c=>({{'&':'&amp;','<':'&lt;','>':'&gt;'}})[c])}}
function copyText(s){{navigator.clipboard.writeText(s).then(()=>show('Copied to clipboard.'),()=>show(s))}}
async function post(action){{
 const mode=document.querySelector('input[name=mode]:checked').value;
 const body={{action:action,app:document.getElementById('app').value.trim(),unit:document.getElementById('unit').value.trim(),mode:mode}};
 const r=await fetch('/api',{{method:'POST',headers:{{'Content-Type':'application/json'}},body:JSON.stringify(body)}});
 const j=await r.json();show((j.ok?'OK: ':'ERROR: ')+j.message);
}}
function liveApply(){{
 document.querySelector('input[name=mode][value=live]').checked=true;
 post('apply');
}}
document.querySelectorAll('input[data-i]').forEach(c=>c.addEventListener('change',()=>fetch('/api',{{method:'POST',headers:{{'Content-Type':'application/json'}},body:JSON.stringify({{action:'check',i:Number(c.dataset.i),done:c.checked}})}})));
</script></body></html>""".format(
        lang=lang, title=t["title"], coal=COLOR["coal"], slate=COLOR["slate"], elev=COLOR["slate_elevated"],
        border=COLOR["border"], brass=COLOR["brass"], tungsten=COLOR["tungsten"], ink=COLOR["ink"], muted=COLOR["muted"],
        reg=t["reg"], ids=t["ids"], sign=t["sign"], log=t["log"], play=t["play"], admob=t["admob"], privacy=t["privacy"],
        play_l=TEXT[lang]["play"], admob_l=TEXT[lang]["admob"], privacy_l=TEXT[lang]["privacy"],
        copy_skus=t["copy_skus"], copy_safety=t["copy_safety"], copy_ads=t["copy_ads"], verify=t["verify"], apply=t["apply"],
        payout=t["payout"], payout_links=t["payout_links"], copy_all=t["copy_all"], live_apply=t["live_apply"],
        merchant=URLS["play_merchant"], admob_pay=URLS["admob_payments"], payments=URLS["payments_profile"],
        checks=checks, app=load_json(ADS_CONFIG).get("android_app_id", DEMO_APP),
        unit=load_json(ADS_CONFIG).get("android_rewarded_unit_id", DEMO_UNIT),
        demo_checked="" if not load_json(ADS_CONFIG).get("test_mode", True) else "checked",
        live_checked="checked" if not load_json(ADS_CONFIG).get("test_mode", True) else "",
        sku_table="<br>".join(" | ".join(row) for row in SKU_TABLE),
        sign_cmd="Sign: PowerShell -File tools/Sign-And-VerifyRelease.ps1 (env TLS_KEY_ALIAS / TLS_STORE_PASS / TLS_KEY_PASS)",
        adb_cmd="Install: adb install -r build/*.apk",
        sku_js=json.dumps(sku_table_text()), safety_js=json.dumps(safety_answers()), ads_js=json.dumps(app_ads_txt()),
        bundle_js=json.dumps(payout_bundle_text()))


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
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self) -> None:  # noqa: N802
            self._send(200, _web_page(lang, load_state()).encode("utf-8"), "text/html; charset=utf-8")

        def do_POST(self) -> None:  # noqa: N802
            try:
                n = int(self.headers.get("Content-Length", "0"))
                req = json.loads(self.rfile.read(n).decode("utf-8"))
                action = req.get("action", "")
                if action in {"verify", "apply"}:
                    appid, unitid = str(req.get("app", "")), str(req.get("unit", ""))
                    live = req.get("mode") == "live"
                    if action == "verify":
                        errs = validate_ids(appid, unitid, live)
                        errs += validate_skus(load_json(IAP_CONFIG))
                    else:
                        errs, _ = apply_ids(appid, unitid, live)
                    out = {"ok": not errs, "message": "IDs and SKUs valid" if not errs else "; ".join(errs)}
                elif action == "check":
                    checks = set(state.setdefault("checks", []))
                    i = int(req.get("i", -1))
                    if req.get("done") and 0 <= i < len(CHECKS):
                        checks.add(i)
                    else:
                        checks.discard(i)
                    save_state(state)
                    out = {"ok": True, "message": "Checklist saved locally"}
                else:
                    out = {"ok": False, "message": "Unknown action"}
            except Exception as exc:  # noqa: BLE001 - web UI must never crash the server
                out = {"ok": False, "message": str(exc)}
            self._send(200, json.dumps(out).encode("utf-8"), "application/json; charset=utf-8")

        def log_message(self, fmt: str, *args: object) -> None:
            pass

    class Server(socketserver.ThreadingTCPServer):
        allow_reuse_address = True
        daemon_threads = True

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
    args = parser.parse_args()
    if args.headless_self_test:
        return headless_self_test()
    if not _tkinter_available():
        build_web_gui()
        return 0
    build_gui()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
