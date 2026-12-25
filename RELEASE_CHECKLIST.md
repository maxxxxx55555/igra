<!-- LOCALE TRUTH (2026-11-10): the shipped build supports exactly 2 locales (en, ru); the owner cut the other 11 on 2026-11-10. Body mentions of other (pre-cut) locale counts are historical records, not the current build. -->

# Last Streetlight · v2.0.0 release checklist

Record the commit, artifact SHA-256, device, tester and date for each pass. Leave unverified items open. See the [owner runbook](docs/MONETIZATION_GO_LIVE_GUIDE.md) for console steps and [prior checklist](https://github.com/maxxxxx55555/igra/blob/465f608213305639d1e3942a457c8dad6ad3071e/RELEASE_CHECKLIST.md) for historical evidence.

## Cycle 41 candidate (Android release / HUD / static shield)

Verified headless on Windows (`Godot 4.7.stable`, branch `cycle41/antigravity-release-hud-aab`, base `e1fd709cc4b5df00b38639827ab567e588876e86`):

- [x] Static shield (`scripts/ci/android_bug_shield.py`): `tests/hud_android_c38/check.gd` reduced `9 -> 0` blockers (total `8` remain outside this branch's ownership: `3` in `scripts/tools/_closeout_check_runner.gd`, `5` in `tests/security_anticheat_c39/combat.gd`).
- [x] 6-slot compact hotbar clearance (`scripts/ui/pubg_touch_arc_layout.gd`, `scripts/ui/hud_3d.gd`): `Slot0..5 >= 48 px`, `BtnInventory >= 56 px`, `BtnInteract >= 72 px`, `overlaps=0` across `1600x720`, `1280x720`, `800x360`, and `720x405` in RU and EN (`tests/hud_android_c38/check.tscn`: `526/526`, `hud_37_check.tscn`: `213/213`, `android_bug_shield`: `39/39` screens / `1124` controls / `0` overlaps / `0` clipped at all 3 resolutions).
- [x] Closeout (`closeout_check_scene.tscn`): `659/659` (`fails=0`) with isolated profile and temporary integrity manifest refresh (`data/integrity_manifest.json` restored untouched on this branch; refresh once after merging all parallel Cycle 41 branches).
- [x] Compile gate (`compile_gate_scene.tscn`): `COMPILE_GATE bad=0` (0 errors, 0 warnings).
- [x] Multi-SHA256 allowlist & `signingCertificateHistory` rotation support in `android/billing/PlayStoreBilling.java`, `android/rewarded/MapRewardAds.java`, and `android/rewarded/dependencies.gradle` (empty string disables pinning). Production AdMob preflight/injection gate (`tools/release/prod_ads_preflight.py`) and 16 KB ELF page-size alignment check (`tools/release/check_16kb_alignment.py`) wired into `.github/workflows/release-build.yml` (`ci_workflow_auditor.py`: `0` errors, `0` warnings). Tracked `data/config/ads_config.json` remains safely in `test_mode: true`.
- [x] Local debug/test APK smoke build succeeded (`C:\Users\Maxsim\Desktop\TLS_v2_release_out\TLS_c41_test.apk`, `159,007,287` bytes, Gradle/Android API 36, Billing `8.3.0`, `MapRewardAds` + `PlayStoreBilling` v2 plugins, `AD_ID` removed, `apksigner verify` pass, `check_16kb_alignment.py` pass on `libc++_shared.so` and `libgodot_android.so`).
- [ ] Configure GitHub Secrets `ADMOB_APP_ID`, `ADMOB_REWARDED_UNIT_ID`, `ANDROID_KEYSTORE_B64`, `ANDROID_KEYSTORE_USER`, `ANDROID_KEYSTORE_PASSWORD` and variable `TLS_PLAY_SIGNING_SHA256` (`UPLOAD_SHA256,PLAY_APP_SIGNING_SHA256`) before dispatching a production AAB build.
- [ ] After merging all Cycle 41 branches, refresh `data/integrity_manifest.json` (`python tools/gen_integrity_manifest.py && python tools/gen_integrity_manifest.py --check`) and re-run `release_export_check.py --aab` + `aab_check.py` + `check_16kb_alignment.py` on the signed Play AAB.

## Cycle 39 candidate

- [x] Compiled the ads and billing bridges with Java 21, Android API 36 and Godot 4.7. Verified the prepared template pins Play Review 2.0.2, Google Mobile Ads 24.9.0, UMP 4.0.0 and Billing 8.3.0. Checked both plugin constructors, runtime annotations and exposed methods in the R8 rules.
- [x] Exercised signed recovery, legacy promotion, guarded combat and reward replay in headless QA. Checked both languages at 1600×720, 800×360 and 720×405.
- [ ] After merging the parallel art work, regenerate the integrity manifest and run the check again before export. Use test ads until the owner supplies live IDs.
- [ ] Set the release workflow variable `TLS_PLAY_SIGNING_SHA256` to the Play app signing certificate fingerprint. An empty value disables that check. Verify a Play install and a locally signed APK separately.
- [ ] Check the signed, minified package on a device. Exercise both native plugins, review prompts, consent, cancelled ads, repeat callbacks and restored purchases. Verify that a backgrounded reload, district transition or ending resumes safely.
- [ ] Verify a legacy slot, corrupt primary, key or fuse pickup followed by death, and a relay repair followed by Retry. Confirm the backup restores play without awarding a medal.

## Automated verification (post-Cycle 37 / Cycle 38 Track A)

Verified headless on Windows (`Godot 4.7.stable`, branch `cycle38/hud-twilight-android-polish`, base `2b3eb8a619dfb7c6584ff3ee94a85c3005a217d6`):

- [x] Compile all scripts (`compile_gate_scene.tscn`): `COMPILE_GATE bad=0` (0 errors, 0 warnings).
- [x] Twilight lighting/reveal/audio-pool checks (`tests/twilight/check.tscn`): `0 failures` (fixed in merged Cycle 37 commit `23e2f9c7`).
- [x] Cycle 38 HUD/Android hardening (`tests/hud_android_c38/check.tscn`): `270/270` (`0 failures`): crosshair/hitmarker/reload outline contrast `>= 3.0:1` vs `#0a0c10` and `#c89b52`, wide-phone rain overlay full-viewport distribution (`1280x720`, `2400x1080`, `720x405`, `800x360`, `1600x720`), neutral `1.0` brightness (`DARK_0px` pure black), Android pause/resume/Back/settings-flush lifecycle, offline/no-fill localized ad fallback, 1-tap Death-to-Retry, and RU/EN mobile screens (`>= 48 px`, zero raw keys, unclipped).
- [x] Closeout (`closeout_check_scene.tscn`): `659/659`, gamefeel (`tests/gamefeel/check.tscn`): `11/11` relays & `11/11` switches, HUD 37 (`hud_37_check.tscn`): `213/213` (`overlaps=0`), mobile combat: `21/21`, phone comfort: `16/16`, retention: `32/32`, map bonuses: `40/40`, Android bug shield: `39` screens / `1124` controls / `0` blockers, `web2_qa`: `0 failures`, `web2_security`: `15/15`.
- [x] Static & release checks: `verify_release_gates.py` (`41.96 MB`, `0` broken refs, `825/825` media verified), `verify_wave2_all_gates.py`, `audit_and_patch_mobile.py` (`CLEAN`), `a11y_check.py --mutations`, `touch_target_gate.py`, `settings_consumer_check.py`, `two_finger_touch_check.py`, `ui_close_check.py`, `menu_style_unify_check.py`, `consistency_check.py --check`, `i18n_truth_gate.py`, `i18n_placeholder_fuzz.py --check`, `hardcoded_text_gate.py`, `hint_binding_check.py`, `viewport_write_guard.py`, `msaa_guard_check.py`, `scene_node_check.py`, `tscn_connections_check.py`, `export_refs_check.py`, `release_export_check.py`, `privacy_audit.py --check`, `store_answers.py --check`, `title_check.py`, `secret_scan.py`, `lighting_stage_sim.py`, `audio_loudness.py --check`, `hum_scan.py --check`, `tests/test_mobile_audio.py`, `tests/play_compliance/test_play.py`, `tests/web2_security/test_billing_export.py`, `tests/android_bug_shield/test_scanner.py`, `tools/ci/test_gates.py`, and `tools/release/test_*.py`.
- [x] Note on expected pre-merge items: `data/integrity_manifest.json` (`gen_integrity_manifest.py --check`) is expected stale on Track A until final Track A + B merge refreshes `data/`. `MapRewardAds.java` compiles cleanly against cached Android SDK 36, Godot lib, AdMob `24.9.0`, UMP `4.0.0`, and Play Services Tasks AARs; `com.google.android.play:review:2.0.2` compiles during the Gradle Android export once cached.

## Local phone test

- [ ] In the owner console apply both Google demo IDs with `test_mode=true` and rebuild the template. Choose **Build local demo APK**. Install `build/phone-test.apk` on a test phone. Keep this debug build off Play.
- [ ] Test offline single-player in RU and EN. Check saves, restore, touch controls and all five endings. Visit all 11 districts and compare their interiors and setpieces. Check warning cues for all 11 monster species.
- [ ] Check pitch-dark lighting, the starry moonlit sky, translucent wet puddles, the 88 interactive physics props and weapon and flashlight VFX on low and high graphics settings.
- [ ] Verify high-contrast crosshair outline and 3D/2D rain distribution visually on a 20:9 phone screen across dark alleys and sodium-lit wet streets.
- [ ] Verify Android OS backgrounding (Home button, lock screen, incoming call), app resume (stays paused, audio resumes cleanly without crackle/loss), gesture/hardware Back (toggles Pause / closes overlays, never exits silently mid-run), and fast Death-to-Retry on device.
- [ ] Reconnect and test optional rewarded AdMob on the map. Decline consent where offered, cancel an ad and simulate loss of connectivity. Confirm the game remains playable and only completed rewards grant coins once.

## Signed Play candidate

- [ ] Confirm package `com.maxsimkasky.laststreetlight`, version `2.0.0`, unused versionCode 21, minSdk 29 and targetSdk 36. (`release_export_check.py` passes locally; re-verify after final merge.) Both Android presets must enable arm64-v8a and `package/signed=true`.
- [ ] On the local release machine apply matching live AdMob IDs and `test_mode=false`, rebuild the template and select the registered upload key. Build and verify the signed AAB. Check its certificate against Play Console and [the release record](docs/RELEASE_ARTIFACTS.md).
- [ ] Run `python tools/qa_sim/aab_check.py build/tls.aab` with `BUNDLETOOL_JAR` set, then `python tools/qa_sim/release_export_check.py --aab build/tls.aab`. Stop on either failure. Require Billing 8.3.0, no demo publisher anywhere, no AD_ID and only the four permissions in [the listing](store/listing.md).
- [ ] Upload that exact AAB to internal testing. Check Play App Signing, device coverage, 16 KB page compatibility and the pre-launch report. Verify the current Play target API and testing requirements before promotion.
- [ ] On a Play-installed build, test the four products with a license tester. Check pending, cancelled, completed and restored purchases. Register AdMob test devices before requesting live-unit ads.
- [ ] Review the public privacy policy, support contact, Data safety, ads declaration, IARC answers, audience and regional pricing. Compare EN and RU listings, screenshots and feature graphic with the candidate.
- [ ] Archive checksums and signing evidence privately. Promote only the tested version. Monitor crashes, ANRs, purchases and reward delivery during staged rollout. Halt rollout on regressions.
