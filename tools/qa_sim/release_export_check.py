#!/usr/bin/env python3
"""SECURITY_PATCH_SPEC C-08: static release-export config gate.

Validate both Android presets, environment-only signing, the Billing pin,
AdMob mode and removal of advertising ID permissions. The tracked configuration
may be in demo mode. An exported Play bundle must have live IDs and arm64-v8a.

With --aab <file> it also reads an exported bundle (Session 19): every packed file must be the game's. A file of the tools,
tests, docs or store art (`store/`, and `assets/store/` except for `assets/store/endings/`, which
docs/SIZE_BUDGET.md keeps as planned in-game art), a text file of the project root (opencode.json carried an API key into the
v8.0.0 bundle), or an API key pattern in a packed text file is a FAIL.

Run: python tools/qa_sim/release_export_check.py [--aab build/tls.aab] [--demo]
"""
import pathlib
import re
import sys
import tempfile
import zipfile

ROOT = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/release"))
import check_android_presets  # noqa: E402
import prepare_rewarded_android as template  # noqa: E402
import play_guard  # noqa: E402

PACKS = ("assetPackInstallTime/assets/", "base/assets/")
NOT_GAME_DIRS = ("tools/", "scripts/tools/", "scenes/tools/", "scripts/security/", "_QUARANTINE/", "tests/", "docs/", ".claude/", ".signing/",
                 ".qa_logs/", "build/", "store/", "reports/", "android/billing/", "android/rewarded/")
NOT_GAME_FILES = ("MEDIA_OPTIMIZATION_MANIFEST.json", "MOBILE_AUDIT_REPORT.json", "RELEASE_GATE_REPORT.json",
                  "WAVE2_GATE_REPORT.json", "opencode.json", "missing_keys.json", "scripts/stress_test.gd", "scenes/world/test_zone.tscn", "store/feature-graphic.png",
                  "store/icon-512.png")
STORE_KEPT = ("assets/store/endings/",)  # planned in-game art (SIZE_BUDGET)
SECURITY_KEPT = ("scripts/security/integrity_scan.gd", "scripts/security/security_log.gd")  # the two scripts the integrity guard preloads (CORRECTION_LOG 242); attack_sim.gd stays out
NOT_GAME_SUFFIXES = (".md", ".py", ".sh", ".ps1", ".env", ".pem", ".p12", ".key", ".aab", ".apk", ".jks", ".keystore")
TEXT_SUFFIXES = (".json", ".cfg", ".txt", ".csv", ".tres", ".tscn", ".gd")
API_KEY = re.compile(rb"sk-[A-Za-z0-9_-]{16,}|\"apiKey\"")


def not_game(src):
    store_art = src.startswith("assets/store/") and not src.startswith(STORE_KEPT)
    return (src.startswith(NOT_GAME_DIRS) and src not in SECURITY_KEPT) or src in NOT_GAME_FILES or src.endswith(NOT_GAME_SUFFIXES) or store_art


def aab_findings(path):
    """The packed files of a bundle that are not the game's, with the reason. An imported image ships with its .import, which names it."""
    found = []
    with zipfile.ZipFile(path) as z:
        for name in z.namelist():
            pack = next((p for p in PACKS if name.startswith(p)), None)
            if pack is None:
                continue
            rel = name[len(pack):]
            # a script ships as .gdc and .gd.remap, an imported file as its .import
            src = re.sub(r"\.gdc$", ".gd", re.sub(r"\.(remap|import)$", "", rel))
            if not_game(src):
                found.append(rel)
            elif rel.endswith(TEXT_SUFFIXES) and API_KEY.search(z.read(name)):
                found.append("%s (an API key pattern)" % rel)
    return found


def demo():
    with tempfile.TemporaryDirectory() as tmp:
        aab = pathlib.Path(tmp) / "t.aab"
        with zipfile.ZipFile(aab, "w") as z:
            for rel, body in (("opencode.json", b"{}"), ("tests/x.gdc", b""), ("scripts/ok.gdc", b""), ("scripts/security/integrity_scan.gdc", b""),
                              ("scripts/security/security_log.gd.remap", b""), ("scripts/security/attack_sim.gdc", b""), ("store/trailer/a.png.import", b""),
                              ("assets/store/v2/a.png.import", b""), ("assets/store/capsule_main_616x353.png.import", b""),
                              ("assets/store/play_icon_512.png.import", b""), ("assets/store/play_icon_512.webp.import", b""), ("assets/store/endings/e.png.import", b""),
                              ("data/i18n/en.json", b'{"k": "sk-abcdefghijklmnopqrstu"}'), ("data/items.json", b'{"name": "battery"}')):
                z.writestr(PACKS[0] + rel, body)
        got = aab_findings(aab)
    assert got == ["opencode.json", "tests/x.gdc", "scripts/security/attack_sim.gdc", "store/trailer/a.png.import", "assets/store/v2/a.png.import",
                   "assets/store/capsule_main_616x353.png.import", "assets/store/play_icon_512.png.import",
                   "assets/store/play_icon_512.webp.import", "data/i18n/en.json (an API key pattern)"], got
    print("release_export_check demo OK (a root text file, test code, the attack simulator, store images and a key pattern are found; game files, the guard's two scripts and the endings art pass)")


def main() -> int:
    if "--demo" in sys.argv:
        demo()
        return 0
    cfg_path = ROOT / "export_presets.cfg"
    if not cfg_path.exists():
        print("FAIL: export_presets.cfg missing")
        return 1
    text = cfg_path.read_text(encoding="utf-8")

    fails = []
    try:
        check_android_presets.validate(cfg_path.read_bytes(), "2.0.0", 21)
        template.billing_dependencies()
        template.rewarded_dependencies()
        template.config()
        entries = (template.NATIVE / "manifest-entries.xml").read_text(encoding="utf-8")
        template.validate_removals(entries.replace("<rewarded>",
            '<rewarded xmlns:android="http://schemas.android.com/apk/res/android" xmlns:tools="http://schemas.android.com/tools">'))
    except (OSError, KeyError, ValueError, SyntaxError) as error:
        fails.append(str(error))
    if re.search(r'^encryption_key\s*=\s*"[^"]+"', text, re.MULTILINE):
        fails.append("Remove committed PCK encryption keys")
    if re.search(r'^keystore/(?:debug|release)(?:_user|_password)?\s*=\s*"[^"]+"', text, re.MULTILINE):
        fails.append("Use environment variables for signing credentials")

    for f in fails:
        print("FAIL: " + f)

    if "--aab" in sys.argv:
        if sys.argv[-1] == "--aab":
            print("FAIL: supply --aab <file>")
            return 1
        aab = pathlib.Path(sys.argv[sys.argv.index("--aab") + 1])
        try:
            with zipfile.ZipFile(aab) as bundle:
                play_guard.check_archive(bundle)
            found = aab_findings(aab)
        except (OSError, ValueError, zipfile.BadZipFile) as error:
            print("FAIL:", error)
            return 1
        for rel in found:
            print("FAIL: %s packs a file that is not the game: %s" % (aab.name, rel))
        print("%s: %d packed file(s) that are not the game" % (aab, len(found)))
        fails.extend(found)
    else:
        print("\nNo bundle read (--aab <file> checks the packed files of an exported bundle).")

    ok = not fails
    print("\nPASS" if ok else "\nFAIL")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
