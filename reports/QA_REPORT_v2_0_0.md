# QA_REPORT_v2_0_0 — The Last Streetlight (14-Block Audit)

- **STATUS:** `UNVERIFIED`
- **SCORE_MIN_BLOCK (Static Applicable):** `100/100`
- **METRICS:** `{"gd_files": 482, "export_excluded_scripts": 169, "security_files": 8, "hmac_detected": true, "wallet_shop_files": 0, "teardown_warnings": 0, "bus_layout_found": true, "missing_buses": [], "renderer_gl_compat": true}`

| Block | Name | Score | Status | Errors | Warnings |
|---:|---|---:|---|---:|---:|
| 1 | Brief Fidelity | 100/100 | PASS | 0 | 0 |
| 2 | Art Direction | 0/100 | UNVERIFIED_STATIC_ONLY | 0 | 0 |
| 3 | Composition & Readability | 0/100 | UNVERIFIED_STATIC_ONLY | 0 | 0 |
| 4 | 2D Craft | 0/100 | UNVERIFIED_STATIC_ONLY | 0 | 0 |
| 5 | 3D Craft | 0/100 | UNVERIFIED_STATIC_ONLY | 0 | 0 |
| 6 | Materials & Textures | 0/100 | UNVERIFIED_STATIC_ONLY | 0 | 0 |
| 7 | Lighting & Rendering | 0/100 | UNVERIFIED_STATIC_ONLY | 0 | 0 |
| 8 | Audio | 100/100 | PASS | 0 | 0 |
| 9 | Game Feel | 0/100 | UNVERIFIED_STATIC_ONLY | 0 | 0 |
| 10 | UI/UX | 0/100 | UNVERIFIED_STATIC_ONLY | 0 | 0 |
| 11 | Performance | 0/100 | UNVERIFIED_STATIC_ONLY | 0 | 0 |
| 12 | Anti-Cheat & Anti-Tamper Security | 100/100 | PASS | 0 | 0 |
| 13 | Anti-Bug & Defensive Engineering | 100/100 | PASS | 0 | 0 |
| 14 | Delivery Hygiene | 100/100 | PASS | 0 | 0 |

## Findings
- None (static gates clean; GPU/runtime blocks require WorkBuddy local capture).

## Headless and static verification

Compared with `87ea5524` on Godot `4.7.2.stable.official.ed1daf0bf`. Runtime tests used isolated profiles and a 20-second extended soak.

| Gate | Before exit | After exit | Evidence |
|---|---:|---:|---|
| Changed-file GDScript lint | 0 | 0 | 13 scripts, 0 findings |
| GDScript compile | 0 | 0 | COMPILE_GATE bad=0 |
| Integrity manifest | 1 | 0 | 38 content and 331 runtime hashes match |
| Android asset policy | 1 | 0 | Both Android presets match the Case B allowlist |
| Journal theme contrast | 2 | 0 | Embedded and standalone passed the unchanged 4.5:1 probe |
| Save integrity | 0 | 0 | 0 failures |
| Attack simulator | 0 | 0 | 0 failures |
| Map bonus | 0 | 0 | 0 failures, native bridge fixture disconnects cleanly |
| Localization | 0 | 0 | 0 failures |
| Autoload API | 0 | 0 | 0 failures |
| Web #2 regression fixture | 0 | 0 | 0 failures, including detach and reattach cases |
| Extended headless scene | 0 | 0 | 0 failures with 20-second soak |
| Full headless QA wrapper | 2 | 0 | Headless suite green |
| 14-block auditor | 0 | 0 | 0 errors, warnings 7 to 0 |

Godot's headless dummy renderer emitted four null-material diagnostics on both 87ea5524 and this branch. Both runs finished with zero scenario failures. The extended QA shutdown no longer emits ObjectDB or resource-retention diagnostics.

## Teardown and journal

- Pause feedback, consumed pickups, button hover, subtitles, fades, muzzle flashes and lamp ramps explicitly cancel their owned work. StreetProps owns the lamp ramp and cancels it on exit.
- The journal reader uses opaque shadow slate `#161C26`, warm off-white body text `#F3EBDD`, a warm-core heading `#FFD89B` and a lantern-amber border `#E6A245`. The body color pair calculates to `14.44:1` using the same luminance method as the unchanged probe.

## Android INTERNET policy — Case B

The Android AAB and Release APK presets select the same rewarded-ad Gradle template at `export_presets.cfg:40` and `:141`. The release pipeline prepares it with `tools/release/prepare_rewarded_android.py`, which adds the native `MapRewardAds` Godot plugin and applies the pinned Google Mobile Ads dependency. The GDScript bridge requests an ad only when the optional rewarded action is used. The checked-in app and unit IDs are Google's test IDs.

The source policy in `scripts/tools/_asset_check.gd:254` permits only vibration and, where the SDK wiring is present, INTERNET and ACCESS_NETWORK_STATE. It rejects other enabled preset permissions, custom permission entries and additional Gradle plugins. The rewarded manifest fragment must remove permissions rather than add them. A signed build still needs final merged-manifest verification.

## Remaining unverified

- Physical GPU rendering, visual QA, draw calls and frame budgets.
- Signed APK/AAB build, final merged manifest and artifact verification.
- Physical-device input, thermal and audio checks, and native rewarded-ad playback.
