<!-- LOCALE TRUTH (2026-11-10): the shipped build supports exactly 2 locales (en, ru); the owner cut the other 11 on 2026-11-10. Body mentions of other (pre-cut) locale counts are historical records, not the current build. -->

# Last Streetlight · v2.0.0 release checklist

Record the commit, artifact SHA-256, device, tester and date for each pass. Leave unverified items open. See the [owner runbook](docs/MONETIZATION_GO_LIVE_GUIDE.md) for console steps and [prior checklist](https://github.com/maxxxxx55555/igra/blob/465f608213305639d1e3942a457c8dad6ad3071e/RELEASE_CHECKLIST.md) for historical evidence.

## Local phone test

- [ ] In the owner console apply both Google demo IDs with `test_mode=true` and rebuild the template. Choose **Build local demo APK**. Install `build/phone-test.apk` on a test phone. Keep this debug build off Play.
- [ ] Test offline single-player in RU and EN. Check saves, restore, touch controls and all five endings. Visit all 11 districts and compare their interiors and setpieces. Check warning cues for all 11 monster species.
- [ ] Check pitch-dark lighting, the starry moonlit sky, translucent wet puddles, the 88 interactive physics props and weapon and flashlight VFX on low and high graphics settings.
- [ ] Reconnect and test optional rewarded AdMob on the map. Decline consent where offered, cancel an ad and simulate loss of connectivity. Confirm the game remains playable and only completed rewards grant coins once.

## Signed Play candidate

- [ ] Confirm package `com.maxsimkasky.laststreetlight`, version `2.0.0`, unused versionCode 21, minSdk 29 and targetSdk 36. Run `python tools/qa_sim/release_export_check.py`. Both Android presets must enable arm64-v8a and `package/signed=true`.
- [ ] On the local release machine apply matching live AdMob IDs and `test_mode=false`, rebuild the template and select the registered upload key. Build and verify the signed AAB. Check its certificate against Play Console and [the release record](docs/RELEASE_ARTIFACTS.md).
- [ ] Run `python tools/qa_sim/aab_check.py build/tls.aab` with `BUNDLETOOL_JAR` set, then `python tools/qa_sim/release_export_check.py --aab build/tls.aab`. Stop on either failure. Require Billing 8.3.0, no demo publisher anywhere, no AD_ID and only the four permissions in [the listing](store/listing.md).
- [ ] Upload that exact AAB to internal testing. Check Play App Signing, device coverage, 16 KB page compatibility and the pre-launch report. Verify the current Play target API and testing requirements before promotion.
- [ ] On a Play-installed build, test the four products with a license tester. Check pending, cancelled, completed and restored purchases. Register AdMob test devices before requesting live-unit ads.
- [ ] Review the public privacy policy, support contact, Data safety, ads declaration, IARC answers, audience and regional pricing. Compare EN and RU listings, screenshots and feature graphic with the candidate.
- [ ] Archive checksums and signing evidence privately. Promote only the tested version. Monitor crashes, ANRs, purchases and reward delivery during staged rollout. Halt rollout on regressions.
