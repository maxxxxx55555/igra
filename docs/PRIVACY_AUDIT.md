# Release privacy audit

Source scan with `python tools/qa_sim/privacy_audit.py --write docs/PRIVACY_AUDIT.md`; `--check` is a static gate of `tools/check.sh`: a network, analytics or ad hit in a file
that no row names fails it, and so does a row whose file no longer has a hit. Searched: `data/i18n/en.json`, `data/i18n/ru.json`, `scripts`, `scenes`, `addons`, `android/plugins`, `android/rewarded`, `android/billing`, `project.godot`, `export_presets.cfg`, `android/build/build.gradle`, `android/build/AndroidManifest.xml` (not `scripts/tools/`, not `scenes/tools/`).

Patterns: http = `HTTPRequest|HTTPClient`; socket = `WebSocketPeer|PacketPeerUDP|StreamPeerTCP|TCPServer|UDPServer|StreamPeerTLS`; enet = `ENetMultiplayerPeer|WebRTCPeer|WebRTCMultiplayerPeer`; upnp = `UPNP`; url = `https?://`; analytics = `[Ff]irebase|[Cc]rashlytics|[Aa]nalytics|Sentry|AppsFlyer`; ads = `(?i:AppLovin|AdService|AdMob|CrazyGames|com\.google\.android\.gms\.ads|com\.google\.android\.gms\.permission\.AD_ID|play-services-ads|user-messaging-platform)`; local connection = `AndroidRuntime|IP\.get_local_interfaces|JavaScriptBridge`; integrity = `play_integrity|PlayIntegrity`; billing = `PlayStoreBilling|BillingService|com\.android\.billingclient|com\.android\.vending\.BILLING|billing:8\.\d+\.\d+|android/billing/`; platform = `OS\.shell_open|OS\.execute|JavaClassWrapper`.

| Kind | File | Hits | Status | Why |
|---|---|---|---|---|
| url | `data/i18n/en.json` | 4 | INACTIVE | plain-text English attribution links in the credits and privacy policy URL in the offline summary |
| url | `data/i18n/ru.json` | 4 | INACTIVE | plain-text Russian attribution links in the credits and privacy policy URL in the offline summary |
| analytics | `data/i18n/en.json` | 1 | INACTIVE | disclosure sentence in Settings privacy summary stating the game has no first-party analytics |
| ads | `data/i18n/en.json` | 2 | INACTIVE | disclosure sentence in Settings privacy summary describing optional Google AdMob 24.9.0 / UMP 4.0.0 |
| ads | `data/i18n/ru.json` | 2 | INACTIVE | disclosure sentence in Settings privacy summary describing optional Google AdMob 24.9.0 / UMP 4.0.0 |
| enet | `scripts/multiplayer/network_manager.gd` | 3 | INACTIVE | create_server() and join_server() are called by scripts/ui/lobby_menu.gd only, and no screen opens the lobby (see LOBBY_FILES); no peer is ever made |
| enet | `scripts/net/lan_network.gd` | 3 | INACTIVE | the LAN prototype's peer; no file but the lobby reaches it (docs/A10_multiplayer_decision.md) |
| upnp | `scripts/multiplayer/network_manager.gd` | 7 | INACTIVE | enable_upnp is false by default and the code that would use it is the unreachable lobby's |
| socket | `scripts/multiplayer/lan_discovery.gd` | 3 | INACTIVE | UDP on the local network to list games, started by the unreachable lobby only |
| integrity | `project.godot` | 2 | STUB | the PlayIntegrityService autoload; no Play Integrity API call exists without a provider |
| platform | `scripts/systems/integrity_guard.gd` | 2 | ACTIVE | JavaClassWrapper reads android.os.Debug.isDebuggerConnected() on the device: a local check, nothing leaves the device |
| ads | `android/rewarded/MapRewardAds.java` | 10 | PLAYER-INITIATED | a validated Android connection and a Map tap start Google consent and a rewarded ad; the SDK may collect and share data |
| ads | `android/rewarded/manifest-entries.xml` | 6 | BUILD-TIME | registers the app ID and bridge, delays measurement and removes AD_ID |
| ads | `android/rewarded/dependencies.gradle` | 2 | BUILD-TIME | pins the Google Mobile Ads and consent libraries packaged into both Android exports |
| url | `android/build/build.gradle` | 0 | BUILD-TIME | the repositories the Gradle build downloads its libraries from; not part of the running game |
| billing | `android/billing/PlayStoreBilling.java` | 19 | STARTUP / PLAYER-INITIATED | Google Play Billing 8.3.0 queries the catalog and owned purchases on startup. Only a player action launches checkout. Purchases are acknowledged after the HMAC vault commit |
| billing | `android/billing/dependencies.gradle` | 2 | BUILD-TIME | pins the Play Billing 8.3.0 library into both Android exports |
| billing | `android/rewarded/dependencies.gradle` | 2 | BUILD-TIME | declares the rewarded ad SDK dependencies; Billing 8.3.0 pin is stripped in favor of android/billing/dependencies.gradle |
| billing | `android/rewarded/manifest-entries.xml` | 3 | BUILD-TIME | declares com.android.vending.BILLING and registers the PlayStoreBilling plugin metadata |
| billing | `export_presets.cfg` | 8 | BUILD-TIME | ships the monetization config in the PCK and excludes raw Android Java sources |
| billing | `project.godot` | 1 | BUILD-TIME | registers the BillingService autoload; it opens no connection by itself |
| billing | `scripts/economy/billing_service.gd` | 1 | STARTUP / PLAYER-INITIATED | On Android, `_ready()` schedules `_query_store()` to fetch products and owned purchases. Manual restore and checkout also use this bridge. |
| billing | `scripts/economy/shop_service.gd` | 3 | PLAYER-INITIATED | the support terminal delegates optional SKU purchases to BillingService |
| billing | `scripts/economy/map_bonuses.gd` | 1 | ACTIVE | reads the signed ad-free entitlement locally to skip optional ad prompts; no network call |
| billing | `scripts/ui/screens.gd` | 12 | PLAYER-INITIATED | renders the four optional support SKUs with real store prices; purchase starts only on a player tap |
| billing | `scripts/ui/settings_screen.gd` | 1 | PLAYER-INITIATED | the Store & Privacy tab restores entitlements only when the player taps Restore Purchases |
| platform | `scripts/ui/settings_screen.gd` | 1 | PLAYER-INITIATED | OS.shell_open opens only the hardcoded static privacy policy URL when the player taps Open full policy in browser |
| url | `scripts/ui/settings_screen.gd` | 1 | PLAYER-INITIATED | hardcoded GitHub Pages privacy policy URL opened only on explicit player tap; full summary works offline inside the modal |
| billing | `scripts/player/flashlight.gd` | 8 | ACTIVE | reads the signed Patron entitlement locally to tint the 2D lantern; no store call from this file |
| billing | `scripts/player/player_3d.gd` | 12 | ACTIVE | reads the signed Patron entitlement locally to tint the 3D flashlight and refresh upgrades; no store call from this file |
| billing | `scripts/ui/hud_3d.gd` | 3 | ACTIVE | subscribes to the signed Patron entitlement to show the patron lantern; no store call from this file |
| billing | `scripts/autoload/SecurityVault.gd` | 5 | ACTIVE | queries local PlayStoreBilling release identity and purchase receipt state and reconciles local BillingService entitlements; nothing leaves the device |

The game has no first-party telemetry client. Google Mobile Ads and consent are optional Android services initiated from the Map. Google may process IP addresses, app interactions, diagnostics and device identifiers. Credits links are inert.

Android permissions the export asks for (`export_presets.cfg`): `access_network_state`, `internet`, `vibrate`. Gameplay runs offline. Android uses ACCESS_NETWORK_STATE to check for validated internet and INTERNET for optional AdMob rewarded ads and Google consent. Vibration supports touch-control haptics.

STARTUP can contact Google Play without opening the shop. ACTIVE is a local check; PLAYER-INITIATED requires a player action and may contact the service; INACTIVE is code that no screen or build reaches; STUB is a path that has no provider and does nothing;
BUILD-TIME is not in the running game. The lobby (`scenes/ui/lobby.tscn`, `scripts/ui/lobby_menu.gd`) is named by no other file of `scripts/`, `scenes/` or `project.godot`.

For Android builds, run `python tools/release/prepare_rewarded_android.py /path/to/android_source.zip` against the matching Godot export template, then install the custom template when exporting. Both the APK and AAB use it.

The checked-in configuration uses Google test IDs. Live serving requires the publisher’s own application and rewarded ad unit IDs, an AdMob consent message where applicable, Android device testing, and matching store disclosures.
The game uses local signed reward receipts and a guarded wallet. A same-boot Android clock cross-check also uses elapsed time. There is no server-side reward verification.


## Release review

Declare purchase history separately from optional ad and consent data. See [the form answers](../store/IARC_ANSWERS.md) and [the public policy source](../store/privacy-policy.html). Removing AD_ID does not exclude other device identifiers. Check the final manifest, SDK disclosures and consent flow against the release configuration before submission. The static scan checks source coverage only. Regenerating the table overwrites the manual startup classification.
