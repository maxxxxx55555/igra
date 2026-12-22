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

## Play Console graphics

The tracked `store/marketing_kit/feature_graphic_1024x500_{en,ru}.png` files decode
at **512×250**. Keep these previews in Git and generate upload files separately.

On the release station, set `STATION` to an external directory containing high-resolution
masters and 2–8 [matched gameplay captures](../store/screenshot-plan-detailed.md) per
locale. Use identical filenames in separate folders and a fresh output directory.
Run from the repository root with Python and Pillow installed.

```sh
python3 tools/release/compose_store_kit_v2.py \
  --feature-master "$STATION/feature_graphic_master.jpg" \
  --icon-master "$STATION/play_icon_master.jpg" \
  --shots-en "$STATION/en" --shots-ru "$STATION/ru" \
  --out-dir "$STATION/play"
```

For each language (`en`, `ru`), verify the decoded images under `$STATION/play` before upload.

- `feature_graphic_{lang}_1024x500.png` must be **1024×500**, 24-bit RGB without alpha.
- `screenshots_{lang}/01.png` onward must be **1920×1080**, with 2–8 matching pairs.
