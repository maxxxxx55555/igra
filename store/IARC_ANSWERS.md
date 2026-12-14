# Content-rating and Data safety answers · 2.0.0

Source evidence from `python tools/qa_sim/store_answers.py --write store/IARC_ANSWERS.md`; `--check` is a static gate of `tools/check.sh`. Each answer below has the regular expression that backs it, the paths it was run over
and the number of hits at the commit that wrote this file. Each rule states whether its evidence must be present or absent. Review the [privacy audit](../docs/PRIVACY_AUDIT.md) alongside the final SDK disclosures.

| Form | Question | Answer | Pattern | Paths | Rule | Hits | Basis |
|---|---|---|---|---|---|---|---|
| IARC | Violence | Yes: stylized violence against creatures (shooting, melee, thrown fire), blood on a hit | `vfx_blood` | `scripts`, `scenes`, `addons` | some | 4 | the blood scene is played by the monsters' hits |
| IARC | Fear and horror | Yes: sustained horror tension, monsters in the dark | `heartbeat` | `scripts` | some | 12 | the heartbeat and breath layers play as the monsters close in |
| IARC | Sexual content or nudity | No | `\b(nude\|naked\|sex\w*\|erotic\w*\|porn\w*\|breast\w*)\b` | `data/i18n/en.json` | none | 0 | none of the English strings |
| IARC | Profanity | No | `\b(fuck\w*\|shit\w*\|bitch\w*\|asshole\|cunt\|dick\|bastard\|whore)\b` | `data/i18n/en.json` | none | 0 | none of the English strings |
| IARC | Reference to alcohol, tobacco or drugs | Yes, a reference: an item named Alcohol, an ingredient of the medkit and of the thrown fire bottle; nobody drinks it | `\balcohol\b` | `data/i18n/en.json` | some | 1 | ITEM_ALCOHOL; the recipes are in scripts/crafting/workbench_logic.gd |
| IARC | Gambling, real or simulated; loot boxes | No | `gambl\|slot machine\|roulette\|loot.?box\|\bgacha\b` | `scripts`, `scenes`, `addons`, `data/i18n/en.json` | none | 0 | daily rewards are fixed amounts |
| IARC | Users can communicate or share content with each other | No | `\bchat\b\|voip\|VoiceChat\|text_chat` | `scripts`, `scenes`, `addons` | none | 0 | no chat, no voice, no user content; Share copies text to the clipboard |
| IARC | Shares the user's location | No | `Geolocation\|get_location\|ACCESS_FINE_LOCATION\|ACCESS_COARSE_LOCATION` | `scripts`, `scenes`, `addons`, `export_presets.cfg` | none | 0 | the game has no precise location API or permission; Google may infer general location from IP address |
| IARC | Digital purchases | Yes on Android | `launchBillingFlow` | `android/billing/PlayStoreBilling.java` | some | 1 | Google Play Billing 8.3.0 handles optional coin packs, ad prompt removal and supporter benefits |
| IARC | Unrestricted internet access | No | `WebView\|OS\.shell_open\|HTTPRequest\|HTTPClient` | `scripts`, `scenes`, `addons` | none | 0 | no web view, no browser call, no HTTP client (docs/PRIVACY_AUDIT.md) |
| Data safety | Data collected or shared | Yes on Android for Google Play purchase history and when using optional Google ads and consent: IP-derived approximate location, app interactions, diagnostics and device or other identifiers | `RewardedAd\.load\|requestConsentInfoUpdate` | `export_presets.cfg`, `project.godot`, `android/plugins`, `android/build/AndroidManifest.xml`, `android/build/build.gradle`, `android/rewarded` | some | 3 | Google Mobile Ads data is handled by Google for ads, measurement and fraud prevention; gameplay progress and settings stay local |
| Data safety | Advertising ID | No | `android:name="com\.google\.android\.gms\.permission\.AD_ID" tools:node="remove"` | `export_presets.cfg`, `project.godot`, `android/plugins`, `android/build/AndroidManifest.xml`, `android/build/build.gradle`, `android/rewarded` | some | 1 | the Android template explicitly removes the merged AD_ID permission; other device identifiers may still be processed |
| Data safety | Camera, microphone, contacts or storage permissions | No | `^permissions/(?!(?:access_network_state\|internet\|vibrate)=)\w+=true` | `export_presets.cfg` | none | 0 | export_presets.cfg |
| Data safety | Contains ads | Yes on Android: optional rewarded ads on the Map | `RewardedAd\.load\|play-services-ads` | `export_presets.cfg`, `project.godot`, `android/plugins`, `android/build/AndroidManifest.xml`, `android/build/build.gradle`, `android/rewarded` | some | 2 | Google AdMob serves test ads with the checked-in IDs. We do not sell personal data. |

## Android submission checks

- Declare ads and digital purchases. The game works offline without a game account. A Play account is used for store purchases.
- Review purchase history for app functionality. At startup `scripts/economy/billing_service.gd` queries products and owned purchases. Google processes payment details. The game receives purchase tokens and status, without card numbers.
- The location question above concerns sharing between players. Review approximate location from IP separately for AdMob, along with interactions, diagnostics and identifiers. Check collection, sharing, purposes and optionality against the final SDK configuration even when ads are non-personalized.
- Verify the merged manifest before answering the Advertising ID declaration. Publish the [policy](privacy-policy.html) at the store URL and check both languages without signing in.

## Age rating: an estimate, not a rating

The questionnaire above is likely to raise: violence (against fictional creatures, with blood), fear (sustained horror tension) and a reference to alcohol (an ingredient item). It raises no sexual content, language, gambling,
user interaction or location descriptor. Android offers digital purchases. The expected results are PEGI 16 and ESRB Teen; IARC computes the real rating from the answers when the owner submits the form.
UNVERIFIABLE-HERE: the rating itself and the regional ratings; owner action: answer the questionnaire in the Play Console with the table above and keep the certificate it issues.

Target audience (Console): 16 and over; not directed to children, so the Families program is skipped.
