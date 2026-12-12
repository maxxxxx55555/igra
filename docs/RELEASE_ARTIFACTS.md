# Release artifacts (v2.0.0 gold master)

The signed Android App Bundle is built locally only; it is not attached to the
GitHub release. Its signing certificate is the same release key that signs the
APK, and the fingerprint below is what `tools/qa_sim/aab_check.py` verifies.

- Bundle: `TheLastStreetlight-v2.0.0-vc21.aab`
- Package: `com.maxsimkasky.laststreetlight`
- Version `2.0.0` (Android `versionCode 21`)
- Shipped locales `en` and `ru`
- SHA-256 fingerprint `a4a7c2c27e7892f158faa78f51076a937d318ec0f82558a2c021b2cbb5dfcc9f`
- GitHub release assets: signed APK, Windows x86_64 ZIP, Web ZIP, `SHA256SUMS.txt`.

The Google Play feature graphic is tracked separately from the binaries. The slot is `store/feature_graphic_1024x500.png` (1024 × 500, RGB PNG with no alpha). Asset delivery is pending.
