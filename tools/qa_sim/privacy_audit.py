# -*- coding: utf-8 -*-
"""Privacy audit gate (Session 23): every place the game could talk to the network, an analytics service or an ad SDK is found by grep and must be listed in ROWS
with a status (ACTIVE, PLAYER-INITIATED, INACTIVE, STUB, BUILD-TIME) and the reason. A hit in a file that no row names, or a row whose file has no hit, fails.

usage: python tools/qa_sim/privacy_audit.py [--check] [--write docs/PRIVACY_AUDIT.md] [--demo]
"""
import collections
import configparser
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
SCAN = ["data/i18n/en.json", "data/i18n/ru.json", "scripts", "scenes", "addons", "android/plugins", "android/rewarded", "android/billing", "project.godot", "export_presets.cfg", "android/build/build.gradle", "android/build/AndroidManifest.xml"]
SKIP = ("scripts/tools/", "scenes/tools/", "android/build/build/")
SUFFIXES = {".gd", ".tscn", ".cfg", ".godot", ".xml", ".gradle", ".gdextension", ".java", ".kt", ".gdap"}
PATTERNS = {
    "http": r"HTTPRequest|HTTPClient",
    "socket": r"WebSocketPeer|PacketPeerUDP|StreamPeerTCP|TCPServer|UDPServer|StreamPeerTLS",
    "enet": r"ENetMultiplayerPeer|WebRTCPeer|WebRTCMultiplayerPeer",
    "upnp": r"UPNP",
    "url": r"https?://",
    "analytics": r"[Ff]irebase|[Cc]rashlytics|[Aa]nalytics|Sentry|AppsFlyer",
    "ads": r"(?i:AppLovin|AdService|AdMob|CrazyGames|com\.google\.android\.gms\.ads|com\.google\.android\.gms\.permission\.AD_ID|play-services-ads|user-messaging-platform)",
    "local connection": r"AndroidRuntime|IP\.get_local_interfaces|JavaScriptBridge",
    "integrity": r"play_integrity|PlayIntegrity",
    "billing": r"PlayStoreBilling|BillingService|com\.android\.billingclient|com\.android\.vending\.BILLING|billing:8\.\d+\.\d+|android/billing/",
    "platform": r"OS\.shell_open|OS\.execute|JavaClassWrapper",
}
# (kind, file, status, reason)
ROWS = [
    ("url", "data/i18n/en.json", "INACTIVE", "plain-text English attribution links in the credits and privacy policy URL in the offline summary"),
    ("url", "data/i18n/ru.json", "INACTIVE", "plain-text Russian attribution links in the credits and privacy policy URL in the offline summary"),
    ("analytics", "data/i18n/en.json", "INACTIVE", "disclosure sentence in Settings privacy summary stating the game has no first-party analytics"),
    ("ads", "data/i18n/en.json", "INACTIVE", "disclosure sentence in Settings privacy summary describing optional Google AdMob 24.9.0 / UMP 4.0.0"),
    ("ads", "data/i18n/ru.json", "INACTIVE", "disclosure sentence in Settings privacy summary describing optional Google AdMob 24.9.0 / UMP 4.0.0"),
    ("enet", "scripts/multiplayer/network_manager.gd", "INACTIVE", "create_server() and join_server() are called by scripts/ui/lobby_menu.gd only, and no screen opens the lobby (see LOBBY_FILES); no peer is ever made"),
    ("enet", "scripts/net/lan_network.gd", "INACTIVE", "the LAN prototype's peer; no file but the lobby reaches it (docs/A10_multiplayer_decision.md)"),
    ("upnp", "scripts/multiplayer/network_manager.gd", "INACTIVE", "enable_upnp is false by default and the code that would use it is the unreachable lobby's"),
    ("socket", "scripts/multiplayer/lan_discovery.gd", "INACTIVE", "UDP on the local network to list games, started by the unreachable lobby only"),
    ("integrity", "project.godot", "STUB", "the PlayIntegrityService autoload; no Play Integrity API call exists without a provider"),
    ("platform", "scripts/systems/integrity_guard.gd", "ACTIVE", "JavaClassWrapper reads android.os.Debug.isDebuggerConnected() on the device: a local check, nothing leaves the device"),
    ("ads", "android/rewarded/MapRewardAds.java", "PLAYER-INITIATED", "a validated Android connection and a Map tap start Google consent and a rewarded ad; the SDK may collect and share data"),
    ("ads", "android/rewarded/manifest-entries.xml", "BUILD-TIME", "registers the app ID and bridge, delays measurement and removes AD_ID"),
    ("ads", "android/rewarded/dependencies.gradle", "BUILD-TIME", "pins the Google Mobile Ads and consent libraries packaged into both Android exports"),
    ("url", "android/build/build.gradle", "BUILD-TIME", "the repositories the Gradle build downloads its libraries from; not part of the running game"),
    ("billing", "android/billing/PlayStoreBilling.java", "PLAYER-INITIATED", "Google Play Billing v8 bridge: launched only from a player tap in the optional support terminal; purchases are acknowledged after the HMAC vault commit"),
    ("billing", "android/billing/dependencies.gradle", "BUILD-TIME", "pins the Play Billing 8.3.0 library into both Android exports"),
    ("billing", "android/rewarded/dependencies.gradle", "BUILD-TIME", "declares the rewarded ad SDK dependencies; Billing 8.3.0 pin is stripped in favor of android/billing/dependencies.gradle"),
    ("billing", "android/rewarded/manifest-entries.xml", "BUILD-TIME", "declares com.android.vending.BILLING and registers the PlayStoreBilling plugin metadata"),
    ("billing", "export_presets.cfg", "BUILD-TIME", "ships the monetization config in the PCK and excludes raw Android Java sources"),
    ("billing", "project.godot", "BUILD-TIME", "registers the BillingService autoload; it opens no connection by itself"),
    ("billing", "scripts/economy/billing_service.gd", "PLAYER-INITIATED", "loads SKU metadata and owns the signed entitlement ledger; all store calls follow a player action or app start restore"),
    ("billing", "scripts/economy/shop_service.gd", "PLAYER-INITIATED", "the support terminal delegates optional SKU purchases to BillingService"),
    ("billing", "scripts/economy/map_bonuses.gd", "BUILD-TIME", "reads the signed ad-free entitlement locally to skip optional ad prompts; no network call"),
    ("billing", "scripts/ui/screens.gd", "PLAYER-INITIATED", "renders the four optional support SKUs with real store prices; purchase starts only on a player tap"),
    ("billing", "scripts/ui/settings_screen.gd", "PLAYER-INITIATED", "the Store & Privacy tab restores entitlements only when the player taps Restore Purchases"),
    ("platform", "scripts/ui/settings_screen.gd", "PLAYER-INITIATED", "OS.shell_open opens only the hardcoded static privacy policy URL when the player taps Open full policy in browser"),
    ("platform", "scripts/credits.gd", "PLAYER-INITIATED", "OS.shell_open opens only static third-party license/attribution URLs from credits when the player taps a LinkButton"),
    ("url", "scripts/ui/settings_screen.gd", "PLAYER-INITIATED", "hardcoded GitHub Pages privacy policy URL opened only on explicit player tap; full summary works offline inside the modal"),
    ("billing", "scripts/player/flashlight.gd", "PLAYER-INITIATED", "reads the signed Patron entitlement locally to tint the 2D lantern; no store call from this file"),
    ("billing", "scripts/player/player_3d.gd", "PLAYER-INITIATED", "reads the signed Patron entitlement locally to tint the 3D flashlight and refresh upgrades; no store call from this file"),
    ("billing", "scripts/ui/hud_3d.gd", "PLAYER-INITIATED", "subscribes to the signed Patron entitlement to show the patron lantern; no store call from this file"),
    ("billing", "scripts/autoload/SecurityVault.gd", "ACTIVE", "queries local PlayStoreBilling release identity and purchase receipt state and reconciles local BillingService entitlements; nothing leaves the device"),
]


def hits():
    found = collections.defaultdict(collections.Counter)
    for entry in SCAN:
        path = ROOT / entry
        files = [path] if path.is_file() else [f for f in path.rglob("*") if f.is_file() and f.suffix in SUFFIXES]
        for f in files:
            rel = f.relative_to(ROOT).as_posix()
            if rel.startswith(SKIP) or "/.godot/" in rel:
                continue
            text = f.read_text(encoding="utf-8", errors="replace")
            for kind, rx in PATTERNS.items():
                n = len(re.findall(rx, text))
                if n:
                    found[kind][rel] += n
    return found


# The only files that name the lobby: its scene and its script. A third file would be a way into it.
LOBBY_FILES = {"scenes/ui/lobby.tscn", "scripts/ui/lobby_menu.gd"}


def lobby_references():
    out = set()
    for entry in ("scripts", "scenes", "project.godot"):
        path = ROOT / entry
        for f in [path] if path.is_file() else path.rglob("*"):
            rel = f.relative_to(ROOT).as_posix()
            if f.is_file() and f.suffix in (".gd", ".tscn", ".godot") and not rel.startswith(SKIP):
                if re.search(r"lobby", f.read_text(encoding="utf-8", errors="replace"), re.I):
                    out.add(rel)
    return out - LOBBY_FILES


def findings(found, lobby=None):
    listed = {(kind, file) for kind, file, _, _ in ROWS}
    out = ["The lobby is named by %s: an INACTIVE multiplayer row is no longer true" % f for f in sorted(lobby_references() if lobby is None else lobby)]
    for kind, counter in found.items():
        for rel in counter:
            if (kind, rel) not in listed:
                out.append("UNLISTED %s hit in %s: classify it in tools/qa_sim/privacy_audit.py ROWS" % (kind, rel))
    for kind, file, _, _ in ROWS:
        if file == "android/build/build.gradle" and not (ROOT / file).is_file():
            continue
        if file not in found.get(kind, {}):
            out.append("STALE row: no %s hit in %s any more" % (kind, file))
    return out


def android_options():
    """Every Android preset must obey the same privacy rules (the release APK
    preset sits beside the original AAB preset)."""
    config = configparser.ConfigParser(interpolation=None)
    config.read(ROOT / "export_presets.cfg", encoding="utf-8")
    android = [s for s in config.sections() if config[s].get("platform") == '"Android"']
    if {config[s].get("name") for s in android} != {'"Android"', '"Release APK"'} or len(android) != 2:
        raise ValueError("Expected the Android AAB and Release APK presets")
    return [(s, config[s + ".options"]) for s in android]


def permissions():
    return sorted({key.removeprefix("permissions/") for _, options in android_options()
                   for key, value in options.items()
                   if key.startswith("permissions/") and value == "true"})


def export_findings():
    expected = {
        "permissions/access_network_state": "true",
        "permissions/internet": "true",
        "gradle_build/use_gradle_build": "true",
        "gradle_build/android_source_template": '"res://build/rewarded_android_source.zip"',
        "gradle_build/plugins_enabled": "PackedStringArray()",
    }
    problems = []
    for module in ("billing", "rewarded"):
        path = ROOT / "android" / module / "dependencies.gradle"
        source = path.read_text(encoding="utf-8") if path.is_file() else ""
        versions = re.findall(r"com\.android\.billingclient:billing:([\w.+-]+)", source)
        if module == "billing" and not re.search(r"""\bstrictly\s+["']8\.3\.0["']""", source):
            problems.append("Billing 8.3.0 must be strictly pinned")
        if versions != ["8.3.0"]:
            problems.append(f"{module}: expected exactly one Billing 8.3.0 dependency, found {versions}")
    for name, options in android_options():
        problems += ["%s: requires %s=%s" % (name, key, value)
                     for key, value in expected.items() if options.get(key) != value]
    if permissions() != ["access_network_state", "internet", "vibrate"]:
        problems.append("Unexpected Android permissions: %s" % permissions())
    for directory in ("android/plugins", "addons"):
        for path in (ROOT / directory).rglob("*"):
            if path.is_file() and path.suffix != ".uid" and re.search(r"applovin|admob|crazygames|play.services.ads", path.as_posix(), re.I):
                problems.append("Ad SDK artifact: %s" % path.relative_to(ROOT))
    native = ROOT / "android/rewarded"
    manifest = (native / "manifest-entries.xml").read_text(encoding="utf-8")
    private_ad_permissions = (
        "com.google.android.gms.permission.AD_ID",
        "android.permission.ACCESS_ADSERVICES_AD_ID",
        "android.permission.ACCESS_ADSERVICES_ATTRIBUTION",
        "android.permission.ACCESS_ADSERVICES_TOPICS",
    )
    for permission in private_ad_permissions:
        if f'android:name="{permission}" tools:node="remove"' not in manifest:
            problems.append(f"Android ad template must remove {permission}")
    if not re.search(r'android:name="com\.google\.android\.gms\.ads\.DELAY_APP_MEASUREMENT_INIT"\s+android:value="true"', manifest):
        problems.append("Android ad template must delay SDK measurement initialization")
    return problems


def table(found):
    lines = ["| Kind | File | Hits | Status | Why |", "|---|---|---|---|---|"]
    for kind, file, status, reason in ROWS:
        lines.append("| %s | `%s` | %d | %s | %s |" % (kind, file, found.get(kind, {}).get(file, 0), status, reason))
    return "\n".join(lines)


def write(path, found):
    perms = permissions()
    body = [
        "# Release privacy audit",
        "",
        "Generated by `python tools/qa_sim/privacy_audit.py --write docs/PRIVACY_AUDIT.md`; `--check` is a static gate of `tools/check.sh`: a network, analytics or ad hit in a file",
        "that no row names fails it, and so does a row whose file no longer has a hit. Searched: " + ", ".join("`%s`" % s for s in SCAN) + " (not `scripts/tools/`, not `scenes/tools/`).",
        "",
        "Patterns: " + "; ".join("%s = `%s`" % (k, v) for k, v in PATTERNS.items()) + ".",
        "",
        table(found),
        "",
        "The game has no first-party telemetry client. Google Mobile Ads and consent are optional Android services initiated from the Map. Google may process IP addresses, app interactions, diagnostics and device identifiers. Credits links are inert.",
        "",
        "Android permissions the export asks for (`export_presets.cfg`): " + ", ".join("`%s`" % p for p in perms) + ". Gameplay runs offline. Android uses ACCESS_NETWORK_STATE to check for validated internet and INTERNET for optional AdMob rewarded ads and Google consent. Vibration supports touch-control haptics.",
        "",
        "Status words: ACTIVE is a local check; PLAYER-INITIATED requires a player action and may contact the service; INACTIVE is code that no screen or build reaches; STUB is a path that has no provider and does nothing;",
        "BUILD-TIME is not in the running game. The lobby (`scenes/ui/lobby.tscn`, `scripts/ui/lobby_menu.gd`) is named by no other file of `scripts/`, `scenes/` or `project.godot`.",
        "",
        "For Android builds, run `python tools/release/prepare_rewarded_android.py /path/to/android_source.zip` against the matching Godot export template, then install the custom template when exporting. Both the APK and AAB use it.",
        "",
        "The checked-in configuration uses Google test IDs. Live serving requires the publisher’s own application and rewarded ad unit IDs, an AdMob consent message where applicable, Android device testing, and matching store disclosures.",
        "The game uses local signed reward receipts and a guarded wallet. A same-boot Android clock cross-check also uses elapsed time. There is no server-side reward verification.",
    ]
    pathlib.Path(path).write_text("\n".join(body) + "\n", encoding="utf-8", newline="\n")


def main(argv):
    if "--demo" in argv:
        bad = findings({"http": collections.Counter({"scripts/x.gd": 1})}, {"scripts/ui/main_menu.gd"})
        assert any(s.startswith("UNLISTED http") for s in bad) and any(s.startswith("STALE") for s in bad) and any("lobby" in s for s in bad)
        print("privacy_audit demo: an unlisted hit, a stale row and a way into the lobby are all found")
        return 0
    found = hits()
    problems = findings(found) + export_findings()
    for p in problems:
        print("FAIL", p)
    if "--write" in argv:
        write(argv[argv.index("--write") + 1], found)
    print("privacy_audit: %d hit file(s) in %d row(s), %d finding(s)" % (sum(len(c) for c in found.values()), len(ROWS), len(problems)))
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
