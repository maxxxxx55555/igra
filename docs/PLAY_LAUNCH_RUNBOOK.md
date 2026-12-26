# Last Streetlight 2.0.0 · Play release owner checklist

**Release hold until the exact merged SHA passes all gates and Play-installed physical testing.** This is a preparation guide, not evidence of a signed artifact or a live store configuration.

## 1. Lock the release identity

- Record the merged commit, source manifest result, AAB SHA-256, package `com.maxsimkasky.laststreetlight`, versionName 2.0.0 and proposed versionCode 21. In Play Console → All app versions, confirm that code is unused or the existing artifact is byte-identical. If occupied by a different artifact, coordinate a new versionCode across both Android presets and release identity checks before rebuilding.
- Run the release gates and `python tools/gen_integrity_manifest.py --check` on the merged SHA. Use the prescribed Godot 4.7 stable, Android API 36, minSdk 29, ARM64 templates, JDK 17 and the workflow's pinned SDK/NDK. Do not change checked-in demo IDs on shared branches.
- GitHub repository → Settings → Secrets and variables → Actions: add the following names; never print or commit their values.

| Kind | Name | Source |
|---|---|---|
| Secret | `ADMOB_APP_ID` | AdMob → Apps → App settings; correct package, app ID |
| Secret | `ADMOB_REWARDED_UNIT_ID` | Same app/publisher → Rewarded ad unit |
| Secret | `ANDROID_KEYSTORE_B64` | Base64 of actual upload keystore, stored privately |
| Secret | `ANDROID_KEYSTORE_USER` | Upload key alias |
| Secret | `ANDROID_KEYSTORE_PASSWORD` | Upload key/store password as required by release workflow |
| Variable | `TLS_PLAY_SIGNING_SHA256` | Play Console → App integrity → App signing key certificate SHA-256 (not upload certificate) |

- Enable Play App Signing, match the upload certificate, then wire the distribution certificate fingerprint above. Publish applicable UMP messages; register test devices; publish the exact AdMob-provided app-ads.txt at the developer website root and check verification.
- Only in the private release build, run `python tools/release/prod_ads_preflight.py --check-env`, `--inject`, then `--check`. Rebuild the rewarded/billing Android template from the original Godot template per `tools/release/prepare_rewarded_android.py`; check production IDs and test_mode=false. Never submit the demo artifact or request live ad impressions for QA.

## 2. Verify the signed artifact before upload

Run from the repository root with an official bundletool JAR and the actual signed artifact path (no keys or passwords on the command line):

```sh
export AAB=build/tls.aab
export BUNDLETOOL_JAR=/path/to/bundletool.jar
sha256sum "$AAB"
java -jar "$BUNDLETOOL_JAR" validate --bundle="$AAB"
java -jar "$BUNDLETOOL_JAR" dump config --bundle="$AAB" | grep PAGE_ALIGNMENT_16K
java -jar "$BUNDLETOOL_JAR" dump manifest --bundle="$AAB" --module=base
jarsigner -verify -strict "$AAB"
python tools/release/check_16kb_alignment.py "$AAB"
python tools/qa_sim/aab_check.py "$AAB" --bundletool "$BUNDLETOOL_JAR" --secrets
python tools/release/check_live_privacy.py
```

Require API 36, minSdk 29, package/version match, non-debug signing, live publisher IDs, Billing 8.3.0, four expected permissions (INTERNET, ACCESS_NETWORK_STATE, VIBRATE, BILLING), no merged advertising-ID or AdServices identifier permission. Check upload certificate against Console, then the Play-installed certificate against the app-signing SHA-256. Verify 16 KB ELF alignment and generated APK alignment via `zipalign -c -P 16 -v 4`; boot on an Android device with `adb shell getconf PAGE_SIZE` = 16384. Check Play download and installed bytes separately; source tree size is not download size. Any mismatch is HOLD.

## 3. Play Console declarations and products

- App content → Privacy policy: https://maxxxxx55555.github.io/igra/privacy-policy.html; signed-out HTTP access, both locales, four SDK disclosures. In-app Settings → Purchases and privacy → Privacy Policy must remain readable offline.
- App access: full solo campaign without account/login; store features use Google Play. Ads: Yes, optional rewarded ads. Data safety: not a blanket “no collection.” Reconcile AdMob 24.9.0 (IP-derived approximate location, app interactions, diagnostics, device/account identifiers), UMP 4.0.0 consent, Billing 8.3.0 (purchase history/status/token, Google handles payment instrument) and optional Play Review 2.0.2 (rating/comment handled by Google). Document SDK purposes, collection/sharing, optionality, encryption and deletion according to the final build and vendor disclosures. See [source answers](../store/IARC_ANSWERS.md).
- Advertising ID: **No only if verified** final merged manifest removes both advertising-ID permissions and runtime/SDK configuration does not use the advertising ID. Non-personalized ads alone do not justify No. If final artifact or behavior differs, stop and reconcile declaration and code/privacy policy.
- IARC: answer fear/horror, stylized creature violence/blood, alcohol reference, digital purchases accurately; no real-world gambling, chat or multiplayer. Expected PEGI 16 is not a certificate. Target audience 16+ only if that is the publisher's actual audience; retain the issued ratings.
- Create exactly four one-time products in Monetize → Products, with one-unit purchase options and localized descriptions/prices:

| SKU | Type | Grant |
|---|---|---|
| `tls_supporter_lantern` | non-consumable | Patron badge, remove ad prompts, 500 coins once |
| `tls_remove_ad_prompts` | non-consumable | Remove optional ad prompts |
| `tls_supply_drop_small` | consumable | 400 coins |
| `tls_supply_drop_large` | consumable | 1200 coins |

- Upload the verified AAB to Internal testing only. Add internal testers **and** license testers (separate lists), register AdMob test devices and use Play test instruments. If the publisher's personal account is subject to production-access rules, complete the Console-required closed test (currently 12 continuously opted-in testers for at least 14 days); internal testing is not a substitute. Use localized copy in [listing](../store/listing.md), verify actual 1024×500 feature graphic and 512×512 icon, real game screenshots; no fabricated FPS or rating claims.

Official references: [Data safety](https://support.google.com/googleplay/android-developer/answer/10787469), [Ads SDK disclosures](https://developers.google.com/admob/android/privacy/play-data-disclosure), [Advertising ID](https://support.google.com/googleplay/android-developer/answer/6048248), [UMP](https://developers.google.com/admob/android/privacy), [16 KB](https://developer.android.com/guide/practices/page-sizes), [internal testing](https://support.google.com/googleplay/android-developer/answer/9845334), [license testing](https://support.google.com/googleplay/android-developer/answer/6062777), [production access](https://support.google.com/googleplay/android-developer/answer/14151465).

## 4. 15-minute physical smoke (per phone, per candidate)

Use fresh Play-installed profile on mid-range Adreno and Mali, 20:9, EN/RU; Android 16/16 KB where available. Capture video, device model, OS, SHA, logs and timestamps. Prepare a legitimate D11 save for the paired soak, not a modified production save. No real payment.

| Time | Action | PASS / stop condition |
|---|---|---|
| 0:00–1:00 | Airplane mode, cold launch, Play → D1 | Menu responds, D1 target ≤30 s after Play; FAIL >60 s, stalled loading or ANR; no login/SDK modal. |
| 1:00–3:00 | Walk/sprint/crouch, torch on/off, one encounter, haptics, toggle reduced flash/time; six-slot HUD in both locales | Every control reachable, ≥48dp targets, no overlap/hidden interaction, clear warnings, darkness remains black, no forced ad. |
| 3:00–4:00 | Home, lock, incoming-call interruption, return, Android Back through Settings/privacy/Map/Pause; legitimate save then force-stop and Continue | No stray audio/input, pause retained, dialogs close top-first, saved checkpoint and inventory recover; backup-only recovery on disposable profile if primary is lost. |
| 4:00–5:00 | Restore relay/fuse and see checkpoint; reconnect, open map/store, UMP options, cancel test purchase/ad | Real route lighting and saved progress; offline supply works; unavailable services do not crash, cancel grants nothing. Complete sandbox reward and all 4 SKU cases separately if network flow takes longer. |
| 5:00–15:00 | Matched D1/D11 route soak, Medium/30 default | Frame Timeline p95 ≤33 ms at default, no stalls >250 ms, ANR, crash, severe thermal throttling or sustained PSS growth. Repeat the 10-minute soak at explicit 60 FPS: p95 ≤22 ms engine gate, ≤16.7 ms for true 60 FPS. Settings remain selectable; no Android FPS claim until measured. |

Record cold/menu/D1/D5/D11/menu PSS, thermal status and actual frame-time distribution. Complete licensed sandbox purchase, pending/cancel, coin repeat, permanent restoration, consent changes and completed rewarded ad once; exact grants and no duplicates. Save the Play pre-launch report, internal feedback, and both artifact hashes. Promote the tested artifact only after all P0/P1, required gates, account requirements and phone checks close.
