# Press kit: Last Streetlight

Release 2.0.0 · Android versionCode 21. The older `tools/qa_sim/press_kit.py` template predates Play purchases and references missing screenshots. Regeneration would overwrite these corrections.
Spoiler ceiling: the first three districts and the lit power station; no ending text, no identity of the Architect.

## Fact sheet

- **Title:** Last Streetlight
- **Tagline:** Restore the light. Every streetlight is life.
- **Short description:** Find the relay parts. Relight the street. Listen for knocks under the asphalt.
- **Genre:** single-player first-person survival horror. Explore pitch-black streets by flashlight and push loose barrels and crates out of the way.
- **Controls:** Android touch controls or desktop keyboard and mouse. Gameplay works offline without a game account.
- **Price:** free to play. All 11 districts and 5 endings are available without purchases or ads. Android offers optional rewarded Google AdMob ads on the map and optional purchases through Google Play Billing 8.3.0 (coin packs, ad prompt removal and supporter perks). Both require internet access.
- **Engine:** Godot (MIT licence), the `gl_compatibility` renderer
- **Age rating:** an estimate of PEGI 16 / ESRB Teen; the rating is issued by IARC after the owner answers the questionnaire (`store/IARC_ANSWERS.md`)
- **Languages:** 2 (English and Russian)

## What the game holds (read from the code)

| Number | What | Read from |
|---|---|---|
| 11 | districts, relit one at a time and reached from the city map | `DistrictSceneFactory.DISTRICTS` |
| 11 | enemy types the game spawns, the final boss among them | `EnemyPool.ROSTER_BY_DISTRICT`, `FinaleDirector` |
| 5 | endings | `EndingsManager.ENDING_DATA` |
| 31 | achievements | `AchievementManager.ACHIEVEMENTS` |
| 30 | daily challenges, with 7, 30 and 100 day streak bonuses | `content/daily_challenges.json` |
| 5 | adaptive music layers (dark, lit, two threat levels, action) | `MusicManager.LAYERS` |
| 2 | languages | `data/i18n/` |

## Pictures on disk

| Picture | File | Pixels | Bytes |
|---|---|---|---|
| Icon | `store/icon-512.png` | 512 x 512 | 252749 |
| Feature graphic | `store/feature-graphic.png` | missing | - |
| Press header (art) | `store/trailer/presskit_1600x900.png` | missing | - |
| Still: first light (art) | `store/trailer/still_first_light_1920x1080.png` | missing | - |

## Review materials

- Capture current gameplay using `store/SCREENSHOT_RECIPES.md`. Check the English and Russian galleries against the release build before distribution. The missing files above are not available for download from this checkout.
- Request a Play test-track invitation and approved media from [maxzimkasky@gmail.com](mailto:maxzimkasky@gmail.com).
- [Privacy policy](https://maxxxxx55555.github.io/igra/privacy-policy.html) · [Content disclosures](IARC_ANSWERS.md) · [Trailer script](TRAILER_SCRIPT.md)
