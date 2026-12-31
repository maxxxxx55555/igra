<!-- LOCALE TRUTH (2026-11-10): the shipped build supports exactly 2 locales (en, ru); the owner cut the other 11 on 2026-11-10. Body mentions of other (pre-cut) locale counts are historical records, not the current build. -->

# Last Streetlight · v2.0.0 release checklist

Record the commit, artifact SHA-256, device, tester and date for each pass. Leave unverified items open. See the [owner runbook](docs/MONETIZATION_GO_LIVE_GUIDE.md) for console steps and [prior checklist](https://github.com/maxxxxx55555/igra/blob/465f608213305639d1e3942a457c8dad6ad3071e/RELEASE_CHECKLIST.md) for historical evidence.

## Cycle 56 release

Branch `cycle56/blender-pbr-gold`, merging `c383eb0ad` (Blender Cycles-baked 1980s hero GLB pack + VRAM mipmaps) and `origin/cycle56/dot-c55-fixes` (`b13868126`). Single frozen `S_C56` commit with zero post-freeze tracked edits; final gate log lives outside git in `Desktop\TLS_v2_release_out\C56_GOLD_GATE_LOG.txt`.

- [x] **Step 0 (pre-merge guard & merge):** merged `origin/cycle56/dot-c55-fixes` (`b13868126`) into `cycle56/blender-pbr-gold` (`c383eb0ad`) with `data/integrity_manifest.json` regenerated; removed temporary `TLS_c56_code` worktree; preserved all Blender Cycles textures (never ran legacy `build_photo_pbr_1980s.py`).
- [x] **Step 1 (GLB kit wiring, DeadGrass fix, parallax mobile safety):** wired `PeriodGlbKit` (`MAILBOX`, `FUEL_PUMP`, `SPRUCE_PLANTER`, `VALVE_WHEEL`) into `d11_period_props.gd` with exact GLB AABBs, Layer-1 solids, `>= 2.2 m` clearances, and `24 m` chunked tiles; excluded `DeadGrass` inside Keeper's Booth/mud footprint (single decal plane) in `d1_forest_outskirts.gd`; gated 4-step height parallax on `graphics_tier >= 2` (`pbr_sets.gd` + live toggle in `d1_forest_outskirts.gd`, zero `global_shader_parameter_get` errors).
- [x] **Step 2 (byte-level APK provenance, honest `--route-stress`, 3 gate closures):** hardened `5_publish_apk_links.ps1` to extract embedded `assets/data/build_provenance.json` and verify `apksigner` cert SHA-256 directly from BOTH APKs before remote mutations; removed pre-sample teleport and verified real `InputEventAction` crouch `1.2 m` + `>= 25 m` net displacement in `perf_capture.gd` / `perf_gate.py`; aligned `TO1` timer clock domain (`ignore_time_scale = true`) in `uifx_checks.gd` preserving `>= 2.7 s` / `<= 3.5 s`.
- [ ] **Held (`G8-P0-03`):** move production tag `v2.0.0` and dispatch signed Play AAB only after Dot C56 gold audit `GO` and physical phone test.

## Cycle 55 release

Branch `cycle55/forest-1980s-10of10`, integrating Codex Step 1 (`249b7d089`) and Claude Step 2 (`d59ebc6d8`). Single frozen `S_C55` commit with zero post-freeze tracked edits.

- [x] **Step 0 (sync, photo audit, CSV fix):** extracted all 12 owner photos from `TLS_PHOTO_REFS.zip` into `C:\Users\Maxsim\Desktop\TLS_PHOTO_REFS\`, removed stray blank line at `data/i18n/translations.csv:1900`, enforced strict 1980s anachronism filter.
- [x] **Block 1 (photo PBR library):** `tools/art/build_photo_pbr_1980s.py` generated 9 seamless `1024x1024` WebP PBR sets + 4 `512x512` RGBA decals (`0.79 MiB`), exact SHA-256 logged in `assets/real_asset_credits.json`, ORM channel support added to `pbr_sets.gd`.
- [x] **Block 2 (D1 forest opening & `ТАКСОФОН`):** dense birch/alder `MultiMeshInstance3D` woods, merged single-mesh hero wooden Keeper's Booth (`keeper_booth`), wet mud threshold decal, 1980s red-enamel glazed `ТАКСОФОН` booth in `wired_payphone.gd::_build_shell()`, EM garland (`em_lit`, `0.0` blackout), EM rift (`em_rifts`), GPU `EmAshMotes` bound to `EMAnomalyDirector`.
- [x] **Block 3 (3-layer density D1–D11 & anachronism purge):** `d11_period_props.gd` (mailboxes, Cyrillic notice boards, X-braced planters, slatted bins, wet leaves, doorway mud, wall wick, D4/D6/D9/D11 accents), matte weathered `soviet_vehicles.gd` & `viewmodel_pipe.gdshader`, `photo_sage_siding`/`photo_cream_plaster`/`photo_wood_slats` wired to `skyline.gd` & `b10_setpieces.gd`, `ОПТИКА`/`ПОЧТА`/`ДЕПО` added to `soviet_signs.gd`.
- [x] **Block 4 (16 techniques, analog audio, meta-loop UI):** 4 mastered procedural 1980s SFX (`sfx_payphone_pickup_1980s`, `sfx_payphone_dialtone_1980s`, `sfx_em_bulb_pop_1980s`, `sfx_booth_creak_1980s`) credited in `real_asset_credits.json` + `LICENSES_REAL_AUDIO.md`; `workbench.gd` Kit tab polished; hostile live GLES3 self-audit passed.
- [ ] **Held (`G8-P0-03`):** move production tag `v2.0.0` and dispatch signed Play AAB only after Dot C55 gold audit `GO` and physical phone test.

## Cycle 54 release

Branch `cycle53/masterpiece-hardcore-10of10`, on top of Codex `5604da1867e2ba1e0185d2525142e335924d8ffa`. Single frozen `S_C54` commit with zero post-freeze tracked edits.

- [x] **Step 0 (sync, music audit, cleanup):** pulled Codex `5604da186`, fixed `music_audit.py` role separation (`43 KEEP, 0 RE-EDIT, 0 REPLACE`), audited all emails (zero stray emails; Play privacy policy + OFL + test fixtures preserved), removed dead unreferenced `ui_tab.ogg`, `ui_key.svg`, `ui_settings.svg`.
- [x] **Block 1 (blackout, 24-voice cap, physics, destructibles):** atomic `NearFootSpill`/`lamp_near` OFF, synchronous Frame-1 `sync_blackout_now()` (`12/12` `DARK_0px`), pooled `RainLensWipeDirector` (`0` orphans) + voice-capped `radio`/`journal`/`endings`/transactional `music_manager` + `_active_dark_pitch` sync + live `district_atmosphere` power bed, crouched curb origin (`60/60`), capsule headroom, locked dodge rejection, post-solve planar sprint noise/stamina, world-coord `district_dressing` destructibles + immediate `<= 24` shard cap.
- [x] **Block 2 (Minimal PUBG HUD, UtilityTray, UV, tutorial, UI):** synchronous `UtilityTray` rebuild + `TrayClose >= 48 px` + painted icons/counts + idempotent `set_uv_mode`, `Interactor.interaction_succeeded` + `Continue` resume + `Hand` 0-overlap, `FlashlightUpgrade` live resize + ASCII `->`, wrapped Shop disclosures `>= 16 px`, NG+ bottom safe inset, C53 `skill_button` regen preview, `>= 16 px` non-vanishing city map pins.
- [x] **Block 3 (11-district identity, vehicles, shed, grass, 16-tech):** `FirstRouteIdentity` vignettes for D4/D5/D7/D8/D9/D10/D11, clean curb-layby `RELAY_OFFSETS`, `2.45 m` `B9Fence`, `SovietVehicles` replacing `Urban_Wreck` + weathered sill dirt/roughness, dark `wood_siding` `KeeperShed`, near-faded `dead_grass`, 4-step GLES-safe tangent parallax, live `skyline` PBR bind/release, pooled `PuddleRipples`.
- [x] **Block 4 (10/10 audio, combat juice, campaign pacing):** `sfx_break_{wood,glass,metal}.ogg`, `substation_isolator.ogg`, brass `ui_back.ogg`, clearer `sfx_well_splash_fall.ogg`, `< 80 Hz` carved music, 12-species `>= 400 ms` vocal tells, anchored occluded `AtmosphereAudioRig`, sustained ending arcs, distinct Molotov/firework offhand + `110 ms` windup apex, smoothed `D6->D7` (`1.54x`) & `D10->D11` (`1.38x`), voluntary Survivor evacuation, quick starter daily.
- [x] **Block 5 (perf, provenance, store art, tests):** `is_perceptible` basis/FOV/target cache, real `>= 25 m` `--route-stress`, cached `lamp_ground`, dirty/20 Hz `planar_puddle_reflection`, mandatory `TLS_EXPORT_RECEIPT.json` pre-publish check, `store/icon-512.png`, Cyrillic-clean `1024x500` EN/RU feature graphics, hardened `c50_world` & `c50_hud`.
- [ ] **Held (`G8-P0-03`):** move production tag `v2.0.0` and dispatch signed Play AAB only after Dot final `10/10 GO` and physical phone test.

## Cycle 53 release

Branch `cycle53/masterpiece-hardcore-10of10`, branched from preserved Cycle 52 checkpoint `2f5e5e3a26cb726b266b2d5f8fae33da59799d2c`. Frozen on a single `S_C53` commit with zero post-freeze tracked edits.

- [x] **Preserved Cycle 52 baseline (58 files, zero lost work):** `2f5e5e3a2` (`HELP1` InputMap fix, `--route-stress` `WeatherSystem` API, unfocused-unlock audio resume).
- [x] **Block 1 & 4 live-playtest & hostile visual QA fixes:** uncovered watertight `SovietVehicles` (`SEDAN`, `POLICE`, `AMBULANCE`, `VAN`, zero white sheet/gaps, clean enamel paint, solid ambulance cross panel), weathered masonry `Wave2ExitGate`, brightened `NativePbrEnterableBuilder` & detailed Park shed, `NearFootSpill` + hidden FPS `human_body` legs + grounded 3-plane `dead_grass`, lit `viewmodel_pipe.gdshader` + shared `_glove_mat` on both hands, RU `ты` onboarding grammar & objective right-edge margin.
- [x] **Block 2 (16-tech graphics + destruction):** 4-step height parallax on roads/facades, wind-driven fog swirl, pooled `destructible_prop.gd` (`MAX_ACTIVE_SHARDS = 24`, `0` leaks).
- [x] **Block 3 (hardcore multi-day survival):** `HIT_CAP = 38.0` (`25.3 / 38.0 / 57.0`), tighter stamina/drain/regen/ammo, holdout surge alerts on `power_switch.gd` (`balance_sim` & `difficulty_curve --check` PASS).
- [ ] **Held (`G8-P0-03`):** move production tag `v2.0.0` and dispatch signed Play AAB only after Claude polish, Dot final `GO`, and physical phone test.

## Cycle 52 release

Branch `cycle50/real-world-5star`, base exact Dot-audited Cycle 51 SHA `4b883be31c1934a5353e31291d419f52923c5edf`. Final 51/51 closure (30 Stage A + 21 Stage B) frozen on single `S_C52` commit with zero post-freeze tracked edits.

- [x] **Stage A (30/51 items):** `NEW-P0-LINT` (`0` findings), `NEW-P0-CLOSEOUT-TO1` (`3.0 s` accessible toast), `NEW-P1-FIRST-SHOT-HIGH` (`13/13`, `4.44x`, `dim=0.0`), `P0-A3-01` (D2 swing seats `13/13`), `P1-A3-05` (`60/60` curbs + `AutoSolidBody` merged-visual fix), `P1-A3-06/07`, `W04/05/07/08/10/11/12/14/15/16` (11 unmistakably distinct thematic districts + `0.29 MiB` PBR WebP sets), `P1-04.01/06`, `P2-04.09`, `VIS-P1-04`, `PERF-P1-03/04`, `PERF-P2-05/06`, `AUD-P1-07` (hard 24-voice cap), `AUD-P2-01..04` (`project_gate` 674/674 media PASS, `241/241` credits SHA).
- [x] **Stage B (21/51 items):** `C50-UI-26` Minimal PUBG HUD (`<= 2` cells, `>= 8 px` gaps, 2-row `UtilityTray`, single Hand, live `hud_layout`, accessible Sprint), `C50-UI-01..03/05..07/10/14..17/19/20/22..24`, `NEW-P1-I18N-NGPLUS` (`Новая игра+` / `New Game+`, `0` leftovers), `P0-A3-03/04`, hardened `c50_world` & `c50_hud`, `G8-P1-02` (`export_c52_apks.ps1` end-to-end immutable provenance).
- [ ] **Held (`G8-P0-03`):** move production tag `v2.0.0` and dispatch signed Play AAB only after Dot C52 `GO` and physical phone test.

## Cycle 50 release

Branch `cycle50/real-world-5star`, base: Cycle 49 frozen `728a8876f2f225b22386ed6769a54a64991ce5ba`. 89 of 90 Dot backlog items closed (`G8-P0-03` tag/Play AAB remains intentionally held until Dot C51 `GO` and physical phone test).

- [x] **Stage A (55/90 items):** checkpoint `10c07c934` — `W01`, `P0-A3-01`, `P0-A3-02`, `W02–W17`, `P1-A3-05..07`, `VIS-P1-01..04`, `VIS-P2-01..03`, `P1-04.01..03/06/07/11`, `P2-04.09/10`, `PERF-P1-01..04`, `PERF-P2-05/06`, `AUD-P1-01..07`, `AUD-P2-01..05`, `G8-P1-01` (`241/241` SHA-256).
- [x] **Stage B (34/90 items) + 7 Visual Masterpiece Pillars:** `C50-UI-26` Minimal PUBG HUD default + `Expanded` option, `C50-UI-01..25`, `P1-04.04/05`, `P0-A3-03`/`G8-P0-01` (`persist DONE bad=0`), `P0-A3-04`/`G8-P0-02` (`themeu DONE bad=0`), `G8-P1-02`, `G8-P2-01..03`, and tier-adaptive `gl_compatibility` visual upgrades (analytic/planar puddle reflections, calibrated bloom, Fresnel cones, ACES grading, contact shadows).
- [ ] **Held (`G8-P0-03`):** move production tag `v2.0.0` and dispatch signed Play AAB only after Dot C51 `GO` and physical phone test.

## Cycle 49 release

Branch `cycle49/p3-claude-ui-final`, base: Cycle 48 `5ac09b46c`, with `cycle49/p1-codex-core` (`8427eade5`) and `cycle49/p2-ag-audio-tex` (`7a92aca5f`) merged. The last commit is the frozen one and nothing is committed after it, so the results measured on it are not in this file. They are in `C49_FINAL_GATE_LOG.txt` in the release output folder (`Desktop\TLS_v2_release_out`), next to both APKs and the pictures.

What changed, each with its check:

- [x] **Torch without the black ring:** `torch_falloff.gdshaderinc` darkens nothing any more; the spot light falls off by itself (`FLASHLIGHT_ACROSS`). `tests/c49_codex/render_contract.py`; `tests/closure_c48/first_shot.tscn` and `tests/closure_c47/world.tscn` used to ask for the ring and now prove that it is absent, before, during and after a shot and beside a fire.
- [x] **First run:** `scripts/ui/onboarding_overlay.gd`, seven pages, no way past the practice. `tests/c49_claude/lesson.tscn`: four sizes, two languages, touch and keyboard.
- [x] **Screens and touch HUD:** `tests/c49_claude/gallery.tscn` measures every screen at 1600x720, 1280x720, 800x360 and 720x405 in both languages: cut words, overlaps, type under 18, keys under 56, the middle of the menu, and the part of the rifle under the keys (12% at most).
- [x] **Strikes, creatures, healing, posts, bodies, manholes:** `tests/c49_codex/combat.tscn`, `geometry.tscn`, `shaft.tscn`, `population.py`.
- [x] **Posts:** `tests/c49_claude/posts.tscn` asks the physics what each of the 892 lamp posts stands in: nothing. Five stood in a car, a cabinet or crates.
- [x] **Healing rule:** check HP1 in `scripts/tools/_closeout_check_runner.gd` asked that half health heals by itself. It now asks for the new rule: 50 stays 50, and 20 rises slowly.
- [x] **Surfaces:** six pictures that had lost their relief in the darker set (slabs, wall, metal) were made again from the Cycle 48 pictures in the new tone.
- [x] **Credits:** they no longer say how the pictures were made, as the owner asked. The line about it in `scripts/tools/_audio_lifecycle_check.gd` now looks for the source of the models. Privacy policy, licences and store disclosures are unchanged.
- [x] **Test helper:** `tests/android_bug_shield/touch_guard.gd` scrolled lists on enlarged sheets too far, because it added screen pixels to a list that counts in its own units. No assertion changed.

Open:

- [ ] Play the test APK on a real phone: the first run, frame rate, heat, touch and sound. The light picture mode for phones was only checked on a PC.
- [ ] Run the speed test on that phone and build `mobile.json` with script 3.
- [ ] Listen to the 78 new sounds on a phone speaker and in headphones.
- [ ] If the game goes to a store that asks how its pictures were made (Steam does), answer that form truthfully. The credits do not cover it any more.
- [ ] Set the GitHub secrets and the variable that script 0 lists as missing, then start the signed Play AAB with script 4.

## Cycle 48 release

Branch `cycle48/release-gold-final`, base: Cycle 47 `aac421ca5`. This is one commit, and nothing is committed after it, so the results measured on it are not in this file. They are in `C48_FINAL_GATE_LOG.txt` in the release output folder (`Desktop\TLS_v2_release_out`), next to `desktop.json`, both APKs and the pictures.

What changed, each with its check:

- [x] **First picture of a shot:** the flare opens the dark edge of the torch beam itself (`scripts/effects/muzzle_flare.gd`), as do a burning bottle and a placed lamp (`scripts/player/player_3d.gd`). `tests/closure_c48/first_shot.tscn` fires the rifle through the weapon manager, 30 to 29 rounds, after the overlay had its turn: `torch_dim` is 0 in the first picture, and 1 without the change.
- [x] **Glossary:** `data/i18n_glossary.json` was written anew from the dictionaries (Archive, Архив; Quartermaster, Снабжение), so `i18n_placeholder_fuzz.py` ends with 0.
- [x] **Test exits:** `tests/closure_c47/world.gd` no longer starts with a `quit(1)` that raced the slow quit at its end, and `systems.gd` gives the sound mixer time before the engine goes.
- [x] **Phone results without a cable:** on Android `scripts/ci/tools/perf_capture.gd` copies its result, saves it and shows it with a button. On a PC it works as before. It is not in the game's APK.
- [x] **Release scripts:** `tools/release/ps`, with a one-page guide.

Open:

- [ ] Listen to the mix, the guns and the steps on a phone speaker and in headphones.
- [ ] Play the test APK on a real phone: first start, loading time, frame rate, heat, touch and sound.
- [ ] Run the speed test on that phone and build `mobile.json` with script 3.
- [ ] Set the GitHub secrets and the variable that script 0 lists as missing, then start the signed Play AAB with script 4.

## Cycle 47 final release candidate

Verified on Windows (`Godot 4.7.stable`, branch `cycle47/final-10of10-zero-skip`, base: Cycle 46 `a091f135d`; the code was frozen at `dfcba1252` and every line below ran on that commit). Every Godot run used its own empty profile and a limit of 180 seconds, the APK export 300. Nothing in this cycle was checked on a physical phone.

- [x] **Findings of the Cycle 46 review:** no rehearsal arc and no stray light on the first frame of the first street, by Play and by Settings, Back, Play. The onboarding buttons are 51.0 to 53.5 px high at 800x360, fresh and after a resize. One Skip at a time. The static shield accepts escaped shader paths and still blocks a missing include (`tools/ci/test_gates.py`). "Codex" and "Кодекс" are gone from everything a player reads; it is the Archive (Архив).
- [x] **Touch controls:** new marks drawn at four times their size, smoked glass discs with a thin rim, an ember press on Fire. 16 layouts (1600x720, 1280x720, 800x360, 720x405, EN and RU, two guns): no overlap, gaps of at least 8 px. Draw calls with the world, seven slots and the controls: at most 111 (limit 125). Rifle under the controls at 720x405: 11.3 % with six slots, 10.8 % with three (limit 12 %).
- [x] **One picture style:** items, quick slots, skills, trophies, notices, statistics, help, map and torch upgrades all show ray-traced still lifes (`tools/gen_item_renders.py`). Health, breath and charge are lit glass tubes. The flat pictures nothing loaded are deleted.
- [x] **Colour and light:** new film look. The torch follows the eye again (0.25 m below it, crouched too). A shot, a burning bottle and a makeshift lamp now light the ground round the beam. Beam on a plain board 2.4 m ahead, straight on to 36 degrees: 121, 100, 61, 21, 2 and 0 of 255 (Cycle 46: 107, 89, 58, 22, 2 and 0).
- [x] **Creatures:** eyes that only answer light, veined and bleeding hides, their own posture, gait and wind-up for all twelve kinds, new portraits in the Threat Files.
- [x] **Darkness:** with the torch off in streets without power 0 of 360,000 pixels are lit in 129 of 129 pairs, 43 in each quality tier; a control lamp lights at least 134,226 pixels in every pair. The empty street and each of the twelve creatures up close: 0 of 360,000, control lamp at least 140,213.
- [x] **No dead weight:** `tests/closure_c47` walks through items, recipes, skills, torch upgrades, all six settings tabs, daily challenges, New Game+ modifiers, random events, shop, quests, archive and hints: 178, 109 and 78 checks, 0 failures. Only the medals are decoration.
- [x] **Loading, same PC, both builds in turn:** median seconds from the button to a playable street, Cycle 46 -> now: Play 9.35 -> 8.77 (5 pairs), Settings, Back, Play 8.36 -> 7.79 (3), Continue 10.39 -> 10.08 (2), the very first start with an empty shader cache 14.23 -> 14.77 (3), because the new creature surfaces are built then. The longest stall behind the loading picture fell from 1.05 to 0.68 s in Play. 0 leaks in every run. The comparison also caught a slowdown of this cycle before the freeze: the hand with the torch has always carried a hidden wall collider, and with the eye at its right height that stood inside the player's body, so each step cost 13 ms. Meshes under the camera no longer get one.
- [x] **Whole visit through the real buttons:** Play, first street, save, quit, Continue: 30 of 30 steps with an empty shader cache and 30 of 30 with a full one, 0 errors, 0 leaks.
- [x] **Phones:** `tests/android_bug_shield/check.tscn` 39 of 39 at 1600x720, 800x360 and 720x405. `phone_comfort` 17 of 17 three times, its lifecycle suite 54 of 54, no leaks.
- [x] **Combat, saves, campaign:** `mobile_combat` 133 of 133, `gamefeel` 11 of 11 twice, `security_anticheat_c39` 185 of 185, `web2_security` 15 of 15, `campaign_c44` 327 of 327, `retention` 32 of 32, `map_bonuses` 49 of 49, `twilight` and `web2_qa` without failures. Closeout 659 of 659 (670 rows, 11 of them repeats) in five parts.
- [x] **Sound, measured:** `music_audit.py` 26 KEEP, 0 RE-EDIT, 0 REPLACE, no loudness, seam or hum finding. Nobody has listened to the mix yet.
- [x] **Static gates:** `headless_gate.py` 518 scripts with 0 warnings, static shield `BLOCKER=0`, `verify_release_gates.py`, `verify_wave2_all_gates.py` and 29 further Python gates green.
- [x] **Test APK:** `TLS_FINAL_10OF10_RELEASE_CANDIDATE.apk`, 153,921,905 bytes, export exit 0 after 152 s, `apksigner verify` exit 0 (this PC's debug key), 16 KB alignment PASS, arm64-v8a, 2.0.0 (21), target 36, no `AD_ID`, Google's demo ads in test mode.
- [ ] Listen to the mix, the guns and the steps on a phone speaker and in headphones.
- [ ] Play the test APK on a real phone: first start, loading time, frame rate, heat, touch and sound.
- [ ] Set the GitHub production secrets listed under Cycle 42 and dispatch the signed Play AAB.

## Cycle 46 final polish

Verified on Windows (`Godot 4.7.stable`, branch `cycle46/final-10of10-polish`, base: Cycle 45 gold master `acbd5e6f0`, with the audio and save branch `a4f9ed9cd` merged). Every Godot run used its own empty profile and a limit of 180 seconds. Nothing in this cycle was measured on a phone.

- [x] **Torch hand and sleeve:** a new sculpt with a straight wrist, the fingers round the barrel and the thumb on the switch, looked at in six poses at 1600x720, 1280x720, 800x360 and 720x405. The sleeve is matte charcoal canvas without stripes. The rifle keeps its 594 triangles.
- [x] **Icons and HUD:** 35 marks in one ash and gunmetal atlas (`tools/gen_hud_etch.py`) and 28 menu marks in the same style (`tools/gen_menu_marks.py`). 97 to 116 draw calls with the world. The round buttons cover 10.1% (three slots) and 10.8% (six slots) of the rifle at 720x405, at most 12.1% elsewhere (1280x720, three slots), and never a slot. `hud_android_c38` 622 of 622, `hud_37` 213 of 213, `a11y_check.py --mutations` 9 of 9 and 117 of 117.
- [x] **Darkness and sky:** `0 / 360,000` lit pixels in all 126 captures and in three empty streets, each High tier view paired with a control lamp. Moon, stars and the fading edge of the beam were looked at again.
- [x] **Loading, same PC and script for both builds:** a cold Play takes 17.6 to 19.4 s against 18.0 s for Cycle 45 on the same evening, Continue 4.1 to 4.2 s against 4.1 s, so nothing changed. The PC was slower than in Cycle 45, where the same build needed 11.5 to 12.8 s. A cold Play right after a visit to Settings took 26 s, and later on battery power up to 47.7 s.
- [x] **Whole visit through the real buttons:** menu, six settings tabs, privacy policy, crosshair Off, Dot and Classic, Play, torch, walk, look, weapon swap, shot, reload, pause, save, menu, Continue, Save and Quit: 30 of 30 steps on a fresh profile and again on a warm one, no error and no leaked object.
- [x] **Phones:** `tests/android_bug_shield/check.tscn` at 1600x720, 800x360 and 720x405: 39 of 39 screens each. `phone_comfort` 17 of 17 and its lifecycle suite 54 of 54.
- [x] **Combat and feel:** `mobile_combat` 132 of 132, `gamefeel` without failures. The merged equaliser had put an effect on the SFX bus, which `gamefeel` forbids; it now sits on the buses that feed it.
- [x] **Anti-cheat, saves and purchases:** `security_anticheat_c39` 185 of 185, `web2_security` 15 of 15 vectors, `save_migration_sim.py` clean.
- [x] **Campaign and extras:** `campaign_c44` 327 of 327, `retention` 32 of 32, `map_bonuses` 49 of 49, `twilight` and `web2_qa` without failures. Closeout 659 of 659 in five parts (`CLOSEOUT_ONLY=core`, `combat`, `rc16a`, `rc16b`, `final`). The stopwatch check JUICE1 (75 to 140 ms) measured 74 ms once on battery power; the whole part was run again on mains power on the same code and passed 169 of 169.
- [x] **Sound, measured:** `music_audit.py` 26 KEEP, 0 RE-EDIT, 0 REPLACE, `audio_loudness.py` no violation, `hum_scan.py` no hum in 53 files. Nobody has listened to the new mix yet.
- [x] **Static gates:** `headless_gate.py` 516 scripts with 0 warnings, static shield `BLOCKER=0`, `verify_release_gates.py`, `verify_wave2_all_gates.py` and 27 further Python gates green. `prod_ads_preflight.py --check` blocks this tree on purpose, because the tracked file holds test ad IDs.
- [x] **Test APK:** `TLS_FINAL_10OF10_PHONE_TEST.apk`, 151,762,441 bytes, SHA-256 `a34329fad364214bc751f9b736ec188de646f00dcf29ae9d8a73bdbf0ecd482a`, arm64, target SDK 36, signed with the public debug key, ads in test mode, no `AD_ID`. `apksigner verify` and `check_16kb_alignment.py` pass. Godot was ended at its 180 second limit after Gradle had finished the file, so the file was compared: it equals Gradle's own output, and all 2,815 exported game files in it are unchanged. It has not been started on a phone, and it is not for the store.
- [ ] Listen to the softened mix, the guns and the steps on a phone speaker and in headphones.
- [ ] Play the test APK on a real phone: first start, loading time, frame rate, heat, touch and sound.
- [ ] Set the GitHub production secrets listed under Cycle 42 and dispatch the signed Play AAB.

## Cycle 45 gold master

Verified on Windows (`Godot 4.7.stable`, branch `cycle45/gold-master-10of10`, base: Cycle 44 `e34b2caa5`, Antigravity `01a682e5d`, Codex `5ff2d5ce7` and the Cycle 44 listing patch). Every Godot run used its own empty profile. Nothing in this cycle was measured on a phone.

- [x] **Darkness and sky:** `0 / 360,000` lit pixels in all 126 captures (12 creatures at 4, 6.5 and 14 m, three guns dry and in rain, three quality tiers) and in three empty streets, each with a control lamp that lights at least 129,000 pixels. The moon, stars and cloud are drawn by `assets/shaders/night_sky.gdshader` and give no light to the ground.
- [x] **Touch HUD:** redrawn from one atlas (`tools/gen_hud_etch.py`), 109 to 119 draw calls with the world against 123 in Cycle 44. The rifle lies under the round buttons for 10.0% (three slots) and 11.4% (six slots) of its pixels at 720x405 (30.0% before), and never under a slot. The crosshair setting has its own checks in `tests/mobile_combat`.
- [x] **Loading, measured on the test PC with the same script for both builds, start picture and 4.5 seconds in the menu included:** Play 23.1 to 11.5-12.8 s on the first start, 15.4 to 7.8-8.6 s later, Continue 6.8 to 2.6 s. The start picture went from 4.3 to 5.2-6.0 s and from 2.3 to 4.4 s. The aim of 8 to 10 s and 4 to 6 s for Play was not reached. No object leaks.
- [x] **Phones:** `tests/android_bug_shield/check.tscn` at 1600x720, 800x360 and 720x405: 39 of 39 screens each. `hud_android_c38` 622 of 622, `hud_37` 213 of 213, `phone_comfort` 17 of 17 and its lifecycle suite 54 of 54.
- [x] **Combat:** `tests/mobile_combat` 132 of 132, with the stun guard of the Tvar, the ambush warning, the crosshair and the edge of the beam.
- [x] **Anti-cheat and purchases:** `security_anticheat_c39` 183 of 183, `web2_security` 15 of 15 vectors.
- [x] **Campaign and extras:** `campaign_c44` 327 of 327, `retention` 32 of 32, `map_bonuses` 49 of 49, `twilight`, `web2_qa` and `gamefeel` without failures. Closeout 659 of 659, run in parts of under three minutes: `CLOSEOUT_ONLY=core`, `combat`, `rc16` and `final` together make the whole run.
- [x] **Sound, measured:** `music_audit.py` 26 KEEP, 0 RE-EDIT, 0 REPLACE (10, 14 and 2 before), no loudness violation, no hum. Nobody has listened to the new mix yet.
- [x] **Static gates:** `headless_gate.py` 516 scripts with 0 warnings, static shield `BLOCKER=0`, all Python gates green. `prod_ads_preflight.py --check` blocks this tree on purpose, because the tracked file holds test ad IDs.
- [x] **Test APK:** `TLS_GOLD_MASTER_10OF10.apk`, 151,627,901 bytes, arm64, target SDK 36, signed with the public debug key, ads in test mode. `apksigner verify` and `check_16kb_alignment.py` pass. It is not for the store.
- [ ] Listen to the new music, guns and steps on a phone speaker and in headphones.
- [ ] Play the test APK on a real phone: first start, loading time, frame rate, heat, touch and sound.
- [ ] Set the GitHub production secrets listed under Cycle 42 and dispatch the signed Play AAB.

## Cycle 44 release candidate

Verified on Windows (`Godot 4.7.stable`, branch `cycle44/release-10of10-final`, base: Cycle 43 Claude `033298de0`, Antigravity `e94831589` and the salvaged Codex work tree). Every Godot run used its own empty profile.

- [x] **Progress:** any six of eight relays, City Map travel to all eleven districts, all five endings, the Hound quest, New Game+ modifiers and 30 daily challenges (`tests/campaign_c44/check.tscn`: 327 checks, 0 failures; `gamefeel` 11 districts).
- [x] **Loading:** New Game and Continue both use the staged loader, and shaders warm up after the street exists (`scripts/core/routes.gd`, `scripts/world_env_setup.gd`). Stock launch from the menu to Save and quit: exit `0`, no leaked objects.
- [x] **Darkness:** `0 / 360,000` lit pixels in 126 pictures (12 creatures at 4, 6.5 and 14 m, three guns dry and in rain, three quality tiers, fog on), with a control lamp for each. Dark street: 0 self-lit pixels (limit 1,611).
- [x] **Suburbs lamps:** all 57 are bound to what is drawn for them; the red restoration wave peaks at 0.0074 against 0.0091 at the Power Station.
- [x] **Budgets:** rifle 594 triangles, world draw calls 41 to 103 across the three tiers (118 to 179 with the touch HUD), 44.4 MB tracked of 47,185,920 bytes allowed.
- [x] **Phones:** `tests/android_bug_shield/check.tscn` at 1600x720, 800x360 and 720x405: 39 of 39 screens, no overlap, no clipping, no errors.
- [x] **Anti-cheat and purchases:** `security_anticheat_c39` 183 of 183, `web2_security` 15 of 15 vectors, interrupted saves recover, no grant when a purchase loses its connection.
- [x] **Gates:** closeout 659 of 659, `headless_gate.py` 512 scripts with 0 warnings, static shield `BLOCKER=0`, all Python gates green. `prod_ads_preflight.py --check` blocks this tree on purpose, because the tracked file holds test ad IDs.
- [ ] Merge the parallel Antigravity, Codex and Dot branches, then regenerate `data/integrity_manifest.json` and rerun the matrix.
- [ ] Build one unified test APK from the merged tree and play it on a real phone: frame rate, heat, touch, sound and first launch. Nothing in this cycle was measured on a phone.
- [ ] Set the GitHub production secrets listed under Cycle 42 and dispatch the signed Play AAB.

## Cycle 42 final RC closure (unified 3-way merge)

Verified on Windows (`Godot 4.7.stable`, branch `cycle42/rc-final-5star`, 3-way merge of `origin/cycle41/claude-visual-final-10of10` `201a5805f`, `origin/cycle41/codex-rc-anticheat-gamefeel` `b326cffc1`, and `origin/cycle41/antigravity-release-hud-aab` `64f881db3`):

- [x] **P0/P1 Privacy Policy & In-App Viewer:** `store/privacy-policy.html`, `store/privacy-policy-template.md`, `store/IARC_ANSWERS.md`, `tools/qa_sim/store_answers.py`, `tools/qa_sim/privacy_audit.py`, and `docs/PRIVACY_AUDIT.md` reconciled to **December 25, 2026 (`2026-12-25`)** covering Google Mobile Ads (Google AdMob `24.9.0`) + UMP `4.0.0`, Google Play Billing `8.3.0` (4 exact SKUs), and Google Play In-App Review `2.0.2`. Offline scrollable summary modal + **Open full policy in browser** button added in `Settings -> Purchases and privacy` (`scripts/ui/settings_screen.gd`, `data/i18n/en.json`, `ru.json`, `translations.csv`). Updated `privacy-policy.html` pushed to `origin/gh-pages` (`d6d89e9e6eb83c8f2083150dd15d49b1675ec386`, GitHub Pages API `status: "built"`); `tools/release/check_live_privacy.py` added (direct HTTPS fetch to `github.io` timed out from this host; verify externally before Play submission).
- [x] **P1 Strict-Compile Warnings (`scripts/ci/headless_gate.py`):** `19+ -> 0` warnings (`Godot 4.7.stable.official.5b4e0cb0f imported, compiled 510 GDScripts and started cleanly`, exit `0`).
- [x] **P1 Android Static Shield (`scripts/ci/android_bug_shield.py --repo .`):** `BLOCKER: 9 -> 0` (`EXISTING_AUDIT=787`, exit `0`).
- [x] **P1 Truthful Staged Cold-Entry Loader:** `scripts/boot_loading.gd`, `scripts/ui/pre_loading.gd`, `scripts/core/routes.gd`, `scripts/world/world_bootstrap.gd`, `scripts/world/district_preloader.gd`, `scripts/world/world_runtime.gd`, and `scripts/ui/ui_manager.gd` now drive monotonic progress milestones with localized EN/RU stage captions and non-blocking pulse, reaching `100%` only on ready handoff (never faking `100%` early).
- [x] **Unified Integrity Manifest & Verification Matrix:** `data/integrity_manifest.json` refreshed (`39` content / `339` runtime, `--check` PASS); `compile_gate` (`bad=0`), `closeout` (`659/659`, `fails=0`), `security_c39` (`122/122`, `failed=0`), `hud_android_c38` (`590/590`, `failures=0`), `hud_37` (`213/213`, `failures=0`), `android_bug_shield` runtime (`39/39` screens / `1130` controls / `touch_or_text=0` / `fails=0` at `1600x720`, `800x360`, `720x405`), `gamefeel` (`11/11` districts, `failures=0`), `mobile_combat` (`21/21`), `phone_comfort` (`16/16`), `retention` (`32/32`), `map_bonuses` (`42/42`), `twilight` (`0` fail), `web2_security` (`15/15`), `web2_qa` (`0` fail), plus all 26 Python compliance/release/audit suites green (`privacy_audit`, `store_answers`, `i18n_truth_gate`, `hardcoded_text_gate`, `overflow_check`, `a11y_check --mutations`, `listing_audit`, `secret_scan`, `audio_loudness`, `hum_scan`, `save_migration_sim`, `balance_sim`, `endings_sim`, `difficulty_curve`, `closure_guard`, `doc_ctrl_check`, `title_check`, `ci_workflow_auditor`, `check_android_presets`, `release_export_check`, `verify_release_gates`, `verify_wave2_all_gates`, `tools/ci/test_gates.py`, `test_android_release.py`, `test_billing_export.py`, `test_play.py`).
- [x] **Unified Test APK & Final Visual Proof (untracked in `C:\Users\Maxsim\Desktop\TLS_v2_release_out\`):** `TLS_c42_rc_test.apk` (`159,026,903` bytes / `151.66 MiB`, API 36, `minSdk 29`, `targetSdk 36`, Billing `8.3.0`, 4 allowed permissions only, `apksigner verify` v2 PASS, `check_16kb_alignment.py` PASS on 2 libs) + `C42_FINAL_RC_PROOF.jpg` (`2632x2460`, `816,960` bytes).
- [ ] Configure GitHub Secrets `ADMOB_APP_ID`, `ADMOB_REWARDED_UNIT_ID`, `ANDROID_KEYSTORE_B64`, `ANDROID_KEYSTORE_USER`, `ANDROID_KEYSTORE_PASSWORD` and variable `TLS_PLAY_SIGNING_SHA256` before dispatching a production Play AAB build.
- [ ] Run `python tools/release/check_live_privacy.py` from an external network / browser to confirm live GitHub Pages HTTP 200 text after build `d6d89e9e6`.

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
