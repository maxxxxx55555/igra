<!-- LOCALE TRUTH (2026-11-10): the shipped build supports exactly 2 locales (en, ru); the owner cut the other 11 on 2026-11-10. Body mentions of other (pre-cut) locale counts are historical records, not the current build. -->

# RELEASE NOTES — Last Streetlight

## v2.0.0 — Last Streetlight (2026-12-28)

Android version `2.0.0` · `versionCode 21`.

### Cycle 56 changes (Blender Cycles-Baked 1980s Hero GLB Pack, Dot C55 Blockers Closed, Honest Gates & Byte-Level APK Provenance)

- **Merged Blender PBR & Dot C55 Fixes (`cycle56/blender-pbr-gold` + `origin/cycle56/dot-c55-fixes`):**
  - Merged `c383eb0ad` (7 headless Blender Cycles-baked 1980s GLB hero props: `taksofon_1980s`, `soviet_sedan_1980s`, `soviet_van_1980s`, `mailbox_pochta_1980s`, `fuel_pump_1980s`, `spruce_planter_1980s`, `valve_wheel_1980s`; de-lit seamless PBR maps + VRAM mipmap `.import` profiles, `312/312` asset credits SHA-256) with `b13868126` (all Dot C55 P0/P1 blockers: Layer-1 static colliders, `24 m` spatial chunked MultiMesh tiles, atomic blackout lighting/garland/ash sync, `>= 48 px` physical `UtilityTray`, `MetaLoop` `sec`/`seen` persistence, `24`-shard pool cap, and honest real-input tests `c49_claude/lesson`, `c55_systems`, `c56_systems`, `c56_world`).
- **Integration Handoffs & Mobile Safety (`d11_period_props.gd`, `d1_forest_outskirts.gd`, `pbr_sets.gd`):**
  - Replaced procedural mailbox, fuel pump, 4-cone spruce planter, and crossbar valve meshes in `scripts/world/d11_period_props.gd` with `PeriodGlbKit` (`mailbox_pochta_1980s.glb`, `fuel_pump_1980s.glb`, `spruce_planter_1980s.glb`, `valve_wheel_1980s.glb`), updated AABBs to match exact GLB footprints, and preserved Layer-1 static colliders, `>= 2.2 m` clearances, and `24 m` spatial chunking.
  - Cleared `Props/Skyline/DeadGrass` tufts inside the Keeper's Booth & doorway mud footprint in `scripts/world/d1_forest_outskirts.gd` (single non-overlapping `ThresholdMudMM` decal plane, zero grass speckles or z-fighting).
  - Gated 4-step height parallax in `scripts/world/pbr_sets.gd` and live in `d1_forest_outskirts.gd` on `graphics_tier >= 2` (strictly bypassed on Android Low/Med / `mobile_fast`, zero `global_shader_parameter_get` runtime calls).
- **Hardened Provenance, Honest Route-Stress & Gate Fixes (`5_publish_apk_links.ps1`, `perf_capture.gd`, `perf_gate.py`, `uifx_checks.gd`):**
  - `tools/release/ps/5_publish_apk_links.ps1` now independently extracts `assets/data/build_provenance.json` (`source_commit`) and runs `apksigner verify --verbose --print-certs` directly on BOTH built APK files before any remote GitHub tag/release mutation.
  - `scripts/ci/tools/perf_capture.gd --route-stress` removes the pre-sample teleport, uses 16-ray clear-avenue steering, sends real `InputEventAction` `"run"`/`"stealth"` events verifying real `1.2 m` crouch state (`crouch_verified=true`) and `teleported=false`, and `scripts/ci/perf_gate.py` enforces those invariants strictly when `mode == "route_stress"`.
  - Aligned `TO1` timer clock domain (`ignore_time_scale = true`) in `scripts/tools/rc16/uifx_checks.gd` to match `toast_manager.gd:418`, preserving strict `>= 2.7 s` visible / `<= 3.5 s` gone thresholds.
- **Verification note:** Final frozen `S_C56` gate results, warm VRAM/FPS/p95 captures, showcase collage, and APK SHA-256 receipts are recorded outside git in `C:\Users\Maxsim\Desktop\TLS_v2_release_out\C56_GOLD_GATE_LOG.txt`.

### Cycle 55 changes (1980s Photo-Derived PBR Library, D1 Forest Opening & `ТАКСОФОН`, 3-Layer Density D1–D11, Analog Audio & Meta-Loop)

- **Block 1 — Real-Life Owner-Photo PBR Library (`tools/art/build_photo_pbr_1980s.py`, `assets/real_asset_credits.json`):**
  - Extracted 9 seamless `1024x1024` WebP PBR texture sets (`_albedo`, `_normal`, `_rough`, `_orm`) + 4 `512x512` RGBA wear decals strictly from clean, logo-free patches of owner-shot `TLS_PHOTO_REFS` (`0.79 MiB` total, 0 copyright risk, exact SHA-256 logged): `photo_wood_slats`, `photo_birch_bark`, `photo_alder_bark`, `photo_wet_brick`, `photo_mud_earth`, `photo_sage_siding`, `photo_cream_plaster`, `photo_red_enamel_metal`, `photo_cast_iron`, plus `photo_decal_mud_threshold`, `photo_decal_wet_leaves`, `photo_decal_wall_wick`, and `photo_decal_poster_1980s` (`ОБЪЯВЛЕНИЕ / ГОРСВЕТ • 1984 / ДЕПО № 3 / ТАКСОФОН`).
  - Enforced hard 1980s anachronism filter: ZERO modern logos, ZERO `"GUESS"`, ZERO `"Аутлет Внуково"`, ZERO QR codes, ZERO `"-70"`, ZERO English `"TELEPHONE"`.
  - Wired full ORM (`AO`/`Roughness`/`Metallic`) channel binding in `scripts/world/pbr_sets.gd`.
- **Block 2 — Unforgettable D1 (`suburbs`) Forest Opening (`d1_forest_outskirts.gd`, `wired_payphone.gd`, `em_ash_motes.gd`, `tree_meshes.gd`):**
  - Added dense multi-layer crooked birch & bare alder woodland (`MultiMeshInstance3D`, 2 draws, 0 X-quads, real owner-photo bark textures), root contact shadows, fallen wet leaves, and low ground mist (`ForestMistMM`, 1 draw).
  - Built hero wooden Keeper's Booth (group `&"keeper_booth"`, merged single multi-surface `ArrayMesh` for mobile/desktop budget): vertical timber slats, overhanging dark roof fascia + rafters, matte dark steel door, recessed framed windows, slatted bin w/ liner, wooden/iron park bench, X-braced planter w/ tiered winter spruce, peeling Cyrillic flyers, and wet mud/bootprint threshold decal.
  - Upgraded `wired_payphone.gd::_build_shell()` across ALL 11 districts into a detailed 1980s Soviet red-enamel glazed **`ТАКСОФОН`** booth (3×4 mullions, dusty glass, interior AMT-69 payphone box w/ rotary dial, coin slot & coiled handset cord, Cyrillic enamel headers, `0` blackout emission).
  - Added physical catenary warm-bulb EM garland trail (`garland_bulb.gdshader`, `em_lit`, 0 per-bulb lights, `0.0` in blackout), forest-edge EM Rift marker (`em_rifts`), and GPU `EmAshMotes` strictly driven by `EMAnomalyDirector.ash_visible` and `anomaly_density`.
- **Block 3 — Lifelike 3-Layer 1980s World Density Across ALL 11 Districts (`d11_period_props.gd`, `district_dressing.gd`, `soviet_vehicles.gd`, `soviet_signs.gd`, `skyline.gd`, `b10_setpieces.gd`, `street_props.gd`):**
  - Populated D1–D11 corridor-safely (`>= 1.4 m` pedestrian clearance, `60/60` curbs) with Soviet slate-blue mailboxes, wooden notice boards with peeling Cyrillic flyers, X-braced planters with dark winter evergreens, slatted bins, curb-edge wet leaves, doorway mud decals, wall-base wick stains, analog mechanical dial fuel pumps (`D6`), schoolyard benches (`D4`), red cast-iron wheel valves (`D9`/`D11`), and muted `photo_sage_siding`/`photo_cream_plaster`/`photo_wood_slats` facades.
  - Upgraded `soviet_vehicles.gd` to matte weathered oxidized Soviet automotive enamel (eliminating blinding white sedan/van flashlight blowouts) and darkened `viewmodel_pipe.gdshader` to gritty oily Soviet steel/canvas.
  - Removed stray blank CSV row at `data/i18n/translations.csv:1900` so `project_gate` passes cleanly.
- **Block 4 — 16 Techniques, 1980s Analog Horror Audio & Cohesive Meta-Loop UI:**
  - Added 4 mastered mono 48 kHz Ogg Vorbis 1980s analog SFX (`sfx_payphone_pickup_1980s.ogg`, `sfx_payphone_dialtone_1980s.ogg`, `sfx_em_bulb_pop_1980s.ogg`, `sfx_booth_creak_1980s.ogg`), logged SHA-256 in `assets/real_asset_credits.json` & `assets/audio/LICENSES_REAL_AUDIO.md`, strictly respecting `<= 24` voices and `0` hum.
  - Polished `workbench.gd` (`WORKBENCH_KIT` tab: Blackout Contracts, 3-Slot Analog Relics, Lantern Glass, District Mastery) with amber uppercase stencil rules (`>= 48 px` touch targets, `>= 16 px` text).

### Cycle 54 changes (All-in-One 10/10 Masterpiece: Atomic Blackout, 24-Voice Cap, 60/60 Curbs, First-Route 11-District Identity, 10/10 Audio & Store Art, Desktop p95 <= 20 ms)

- **Atomic Blackout, Audio Cap, Physics & Destructibles (Block 1):**
  - Unified all flashlight-off paths through `_apply_flashlight_visuals` in `player_3d.gd` (`NearFootSpill.visible = false` + `light_energy = 0.0` before any early return) and cleared `lamp_near` across all held viewmodel materials (`_body_mat`, `_glove_mat`, `_pipe_mat`, `_tape_mat`, `_sleeve_mat`) in `FirstPersonHandsRig.gd`.
  - Synchronously flushed `sync_blackout_now()` on every live monster rig (`monster_rig.gd`, `world_env_setup.gd`, `base_monster.gd`) so Frame-1 `DARK_0px` holds `12/12` (`0 / 360,000`).
  - Hard centralized `<= 24` voice admission across `RainLensWipeDirector.gd` (pooled `play_sfx`, `0` orphan children), `radio.gd`, `journal_ui.gd`, `endings_manager.gd` (graceful retry without spawning a 25th voice), and transactional `music_manager.gd` (commits deck/timer/signal/first-light cue only on admission), plus synced `_active_dark_pitch` across active bed & dark stem and live `district_atmosphere.gd` operational detail rebuild on `PowerGrid` stage transitions.
  - Fixed crouched curb origin (`cs_node.global_position.y - cap_half`), upgraded `_has_headroom()` to full standing-capsule shape clearance, rejected locked/hiding/well dodges (`_handle_dodge`), drove footstep noise/dust/run drain from post-solve planar speed, unified landing dip to `camera_follow_3d.gd` (`<= 0.08 m`), added `150 ms` supply cache lid ease, transformed `district_dressing.gd:_spawn_destructibles` footprint `Rect2` to world coords with deterministic fallback (`>= 4` per district), added grounded posts to `BARRICADE_BOARD` / `METAL_SIGN`, and enforced immediate `<= 24` in-tree shard detach cap in `destructible_prop.gd`.
- **Minimal PUBG HUD, UtilityTray, UV, Tutorial & UI Craft (Block 2):**
  - Fixed `UtilityTray` synchronous `remove_child` + `queue_free`, bounded safe-area clamp, explicit `Close >= 48 px`, painted quick-slot icons + stack counts + selected highlight, and idempotent `player_3d.set_uv_mode(bool)` switching.
  - Added `Interactor.interaction_succeeded(target, action)` so empty/failed taps never credit tutorial Hand practice, resumed unfinished practice on `Continue` even when `parts > 0`, reserved ALL visible HUD widgets + right-side `72x72` `Hand` button against overlap, added live resize refit on `FlashlightUpgrade`, dynamic wrapped Shop disclosure footer (`>= 16 px`, no clipping), positive `new_game_plus_ui.gd` bottom safe inset, Cycle 53 `skill_button.gd` regen preview (`22% + 1.5%/rank`), and `>= 16 px` non-vanishing `Style3OrganicCityMap.gd` pins.
- **11-District First-Route Identity, Vehicles, Shed, Grass & 16-Tech Completeness (Block 3):**
  - Added `FirstRouteIdentity` arrival-sightline architectural vignettes (`12–25 m`) for D4 School, D5 Hospital (with `AMBULANCE`), D7 Police (with `POLICE` cruiser), D8 Warehouses, D9 Industrial, D10 Substation, and D11 Power Station; shifted roadway `RELAY_OFFSETS` onto clean surveyed curb laybys (`0` road overlaps); set `B9Fence` bay spacing to `2.45 m`.
  - Replaced legacy rust box-cylinder `Urban_Wreck` meshes with weathered `SovietVehicles`, added lower-sill vertex-color dirt & oxidized roughness (`0.54`, clearcoat `0.12`), darkened `KeeperShed` siding (`wood_siding` normalized for `ALBEDO_SET_MEAN`), added `0–0.55 m` near fade & olive-mud blades in `dead_grass.gdshader`, upgraded `soviet_facade.gdshader` to 4 bounded GLES 3.2-safe tangent parallax reads (`18–26 m`), added live `skyline.gd:_bind_facade_pbr`, and pooled cosmetic wet-puddle step ripples (`vfx_pool.gd:PuddleRipples`, `<= 6` rings, `1` draw).
- **10/10 Audio, Combat Juice, Campaign Pacing, Perf, Provenance & Store Art (Blocks 4–5):**
  - Added original CC0-equivalent material break foley (`sfx_break_wood`, `sfx_break_glass`, `sfx_break_metal`), unique D10 `substation_isolator` cue, restrained brass `ui_back.ogg`, clearer `sfx_well_splash_fall.ogg`, `< 80 Hz` sub-buildup carve on `music_battle`/`layer_threat_high`/`music_tension`, distinct 12-species `>= 400 ms` critical attack tells, semantic anchored + wall-occluded `AtmosphereAudioRig`, sustained 30–60 s ending arcs, and fixed `music_audit.py` role separation (`43 KEEP, 0 RE-EDIT, 0 REPLACE`).
  - Added distinct offhand Molotov/firework meshes with rollback-safe `110 ms` windup apex, smoothed `D6 -> D7` (`1.54x`) & `D10 -> D11` (`1.38x`) patrol curve, added voluntary confirmed Survivor evacuation (`endings_manager.gd`), exposed quick starter daily (`daily_challenge_manager.gd`), keyed `is_perceptible` cache by camera basis/FOV/target position with frustum outside cache, upgraded `perf_capture.gd --route-stress` to real `InputService` traversal (`>= 25 m`) & embedded provenance priority, cached `lamp_ground.gd:_draw_map()`, dirty/20 Hz-throttled `planar_puddle_reflection.gd`, enforced mandatory pre-publish receipt verification in `export_c52_apks.ps1` + `5_publish_apk_links.ps1`, aligned `store/icon-512.png`, and generated Cyrillic-clean `1024x500` EN/RU feature graphics (`store/feature-graphic.png`, `store/feature-graphic-ru.png`).
  - Removed provably dead unreferenced files (`assets/audio/sfx/ui_tab.ogg`, `assets/ui/ui_key.svg`, `assets/ui/ui_settings.svg`) while preserving all legally/CI-required emails and licenses.

### Cycle 53 changes (Uncovered Watertight Soviet Cars, Lit Pipe & Gloves, Clean Feet View, 16-Tech Parallax & Destructibles, Hardcore Multi-Day Survival)

- **Owner Live-Playtest Fixes (Block 1 + Block 4 Visual QA):**
  - Replaced all `car_sedan.glb` (`covered_car`) / `mesh_car.res` spawns with an uncovered, watertight multi-surface Soviet vehicle kit (`scripts/art/soviet_vehicles.gd`: `SEDAN`, `POLICE`, `AMBULANCE`, `VAN`) with clean weathered enamel clearcoat paint, dark dusty glass, closed wheel wells, matte-black rubber tires + steel rims grounded at `y = 0.0`, bumpers, grille, headlights/taillights, mirrors, exhaust, and ambulance red cross mounted on a solid rear panel.
  - Rebuilt `Wave2ExitGate` (`Wave2GameBridge.gd`, `ProceduralDetailMeshes.gd`) in weathered light concrete masonry catching flashlight beams cleanly, brightened `NativePbrEnterableBuilder.gd` interiors/exteriors, and upgraded the Park Keeper's shed (`b10_setpieces.gd`) with plinth, corner posts, ledger rails, and overhanging slate roof rafters.
  - Fixed looking down (`-76°`) under flashlight: added `NearFootSpill` short-range wide `SpotLight3D` (strictly `0.0` / hidden when torch OFF), raised `near_field_multiplier` floor (`0.38 -> 0.56`), hid local FPS `human_body` placeholder legs in `player_3d.gd:_ready()`, and grounded `dead_grass.gdshader` / `dead_grass.gd` into 3-plane damp bowed blades with root-to-tip AO and zero glowing edges.
  - Created `assets/shaders/viewmodel_pipe.gdshader` (sharing `viewmodel_fill.gdshaderinc`, `0.0` in blackout) and shared `_glove_mat` across `PipeRightHand` and `ActionGestureHand` (`FirstPersonHandsRig.gd`) so both gloves and the rusted iron pipe render lit identically.
  - Unified RU onboarding grammar on `ты` (`ru.json`, desktop `{interact}` key hint via `ONBOARD_TRY_HAND_KEYS` in `onboarding_overlay.gd`) and increased right-edge margin on the objective tracker (`Wave2ProgressionMap.gd`, `quest_tracker_hud.gd`).
- **16-Technique Tier-Adaptive Graphics & Mobile-Safe Destruction (Block 2):** added 4-step height-parallax relief (`!mobile_fast && detail > 1.5`) in `soviet_road.gdshader` and `soviet_facade.gdshader`, wind-driven advection in `height_fog_card.gdshader`, and bounded pooled physics destruction (`scripts/world/destructible_prop.gd`: `WOOD_CRATE`, `BARRICADE_BOARD`, `GLASS_BOTTLE`, `METAL_SIGN`, `MAX_ACTIVE_SHARDS = 24`, `2.4 s` cleanup, `0` leaks, iron-pipe melee & firearm compatible, spawned cleanly via `district_dressing.gd:_spawn_destructibles()`).
- **Hardcore Multi-Day Survival Balance (Block 3):** raised `HIT_CAP = 38.0` (Easy `25.3`, Normal `38.0` / 3-hit, Hard `57.0` / 2-hit, Boss `2.6`/`2.0` hits), `BATTERY_DRAIN_PER_SEC = 0.36`, `DODGE_COST = 24.0`, `DODGE_COOLDOWN = 1.05`, stamina drain/regen `28.0 / 11.0`, emergency-only regen (`0.18/s` after `25 s` out of combat, `<= 25%` ceiling), tighter `DIFFICULTY_PRESETS` perception/pursuit/overdrive, `AMMO_PER_PICKUP = 8` (`battery: 5`), and Power-Up Holdout/Stalker Surge events on `power_switch.gd` flips (`SWITCH_SURGE_TOAST` RU/EN).
- **Cycle 52 Final Preservation:** kept all 58 Cycle 52 files intact on `2f5e5e3a2` (`HELP1` InputMap fix in `help_ui.gd`, `WeatherSystem` storm trigger in `perf_capture.gd --route-stress`, unfocused-unlock audio resume in `audio_manager.gd` and `music_manager.gd`).

### Cycle 52 changes (51/51 Closure + 11 Truly Thematic Districts + Real Minimal PUBG HUD + Full RU Translation)

- **11 Unmistakably Distinct Thematic Districts (`W12`):** generated 9 seamless 512×512 WebP PBR sets (`wood_siding`, `red_brick_school`, `mint_hospital_tile`, `slate_stone`, `corrugated_steel`, `factory_soot_brick`, `ribbed_concrete`, `concrete_slabs`, `ballast_gravel`, only `0.29 MiB` total!), extended `soviet_facade.gdshader` with per-district `arch_style` silhouettes (school brick pilasters, hospital mint clinical bands, gas-station blue/amber fascia, police slate belt, warehouse shutters, industrial soot girders, substation HV chevrons, power-station turbine ribs), and assigned distinct ground/slab/gravel road finishes (`street_builder.gd`).
- **Physics, Collisions & Traversal (`P0-A3-01`, `P1-A3-05..07`, `W04–W16`):** fixed `AntiTunnelCollisionGuard.gd` wrapping merged `EnterableBuildingBuilder` proxies (`InteriorShadowCasters` / `EnterableMergedVisual`) in invisible `118 m` `AutoSolidBody` ceilings across `hospital` & `power_station`, achieved **60/60** real active-player held-key curb crossings (CROUCH/WALK/SPRINT both directions across D1, D2, D4–D11 while walls stay solid), added solid `BoxShape3D` colliders to both D2 swing seats (`13/13` standing & crouched hits), capped manhole drop step `<= 0.21 m/tick` + smooth yaw, held hiding-spot egress shell exception & lock until clear, restored `40` full-scale parked `car_sedan.glb` vehicles + replaced D1 `GardenLot6` solid-rust car with real textured `car_sedan.glb`, cleared `0` floating upper crates (`W14`), `0` intersection paint crosses (`W15`), `0` extra civic barrels (`W05`), `0` wire-building hits (`W16`, `0 / 1,287` police).
- **Viewmodels, Lighting, Renderer & Audio (`P1-04.01/06`, `P2-04.09`, `VIS-P1-04`, `NEW-P1-FIRST-SHOT-HIGH`, `PERF-P1-03/04`, `PERF-P2-05/06`, `AUD-P1-07`, `AUD-P2-01..04`):** attached gloved right hand & forearm snugly gripping `HeldIronPipe`, removed twin `HELD` selection mark, added distinct throw/consumable gestures + real `sfx_flashlight_on.ogg` battery foley, fixed Frame-1 blackout `DARK_0px` (`monster_rig.gd` synchronous power/beam check + `BACKLIGHT` gated in `monster_sculpt.gdshader`), raised unmodified native High `first_shot` to **`13/13` (`39.54 / 8.9 = 4.44x`, `dim = 0.0`)**, unified single-authority tier MSAA/glow (`Android <= 1` `0x MSAA`/`glow = false`, High/Ultra `glow_hdr_threshold = 1.15`, dry-gated planar mirror `0.42 <-> 0.54`), cached `is_perceptible()`, added `--route-stress` mode to `perf_capture.gd`, enforced hard `<= 24` voice admission across `music_manager.gd` & `audio_manager.gd`, EQ-smoothed & gate-normalized `sfx_well_splash_fall.ogg` and `step_clank.ogg` (`241/241` credits SHA-256).
- **Minimal PUBG HUD, Tutorial, Zero Clipping & Full RU Localization (`C50-UI-26`, `C50-UI-01..24`, `NEW-P1-I18N-NGPLUS`, `NEW-P0-CLOSEOUT-TO1`):** capped default `MINIMAL` to `<= 2` quick weapon cells even with full inventory + `>= 8 px` gaps + compact 2-row expandable `UtilityTray` (6 slots, Bag, Craft, Skills, Torch+, Log, Wheel, Normal/UV/Strobe modes, physical `>= 16 px` labels) + ONE contextual right-side Hand button + live `hud_layout` 1-frame signal relayout + accessible Sprint when `auto_sprint = false`, fixed `LiveWarning` compact badge clipping (`C50-UI-15`), Torch Upgrades physical `>= 51 px` + numeric before → after stats (`C50-UI-02/03`), Quit live resize (`C50-UI-01`), Map/Radar/Settings/Inventory/Skills/Credits URLs/Help, real-target-only mandatory tutorial (`C50-UI-05/06/22/23`), full `3.0 s` accessible toast under Reduce UI Motion (`TO1`), replaced cryptic `NG+` everywhere in `ru.json` with **`Новая игра+`** (+ clear explanation) and `New Game+` in `en.json`, localized `HUD`/`UI`/`FPS`/`VSync`/`LAN` leftovers and mobile-clean hints.
- **Hardened Tests & Immutable Provenance (`P0-A3-03`, `P0-A3-04`, `G8-P1-02`):** hardened `persist`, `themeu`, `c50_world` (`35/35`), `c50_hud` (`32/32`), added tracked `tools/release/ps/export_c52_apks.ps1` stamping exact frozen `HEAD` SHA into disposable staged `data/build_provenance.json` + regenerated integrity manifest, and enforced strict `source_commit` matching across `perf_gate.py`, `2_capture_desktop_perf.ps1`, `3_build_mobile_perf_from_file.ps1`, and `5_publish_apk_links.ps1`.

### Cycle 50 changes (Real-World Overhaul + Minimal PUBG HUD + Tier-Adaptive AAA Visuals)

- **Minimal PUBG-style Mobile HUD (`C50-UI-26`):** default layout drops idle persistent buttons to `<= 6` (Attack, Torch, Crouch, Backpack/Utility Tray, Radar, Pause) plus compact weapon strip (Slot 1 Iron Pipe + active firearm), contextual Reload/Hand/consumable prompts, and `>= 51 px` pre-pulse (`>= 48 px` pressed) touch floors across `800x360`, `720x405`, and `1600x720`. Original `Expanded` layout remains selectable in Settings.
- **Real-Scale Streets & Collisions (D1–D11):** fixed 304 invisible Low-tier colliders (`W01`), added B10 landmark solids across all 11 districts (`P0-A3-01`), preserved D3 Park's curved gravel path around the 0.87 m manhole cutout (`P0-A3-02`), added curb step-up physics (`P1-A3-05`), real-scale `4.2x1.48x1.80 m` vehicles (`W08`), bounded road paint (`W15`), obstacle-aware overhead wires (`W16`), and zero road/sidewalk cargo clutter.
- **Combat, Supplies & Immersion:** added weathered 1st-person Iron Pipe viewmodel matching Slot 1 (`P1-04.01`), enforced forward melee aim cone (`P1-04.02`), unified empty-mag auto-reload (`P1-04.03`), authentic firework/Molotov flight meshes + use gestures (`P1-04.06`, `P2-04.09`), unaliased cog/3-band battery/blueprint icons (`P2-04.10`), guaranteed medkits in D7 Police & D8 Warehouses (`P1-04.11`), continuous `0.48 s` manhole drop + smooth climb with timed rung clicks (`P1-A3-06`, `AUD-P1-05`), and smooth hiding transitions (`P1-A3-07`).
- **Audio, Lighting & Performance:** added organic melee foley (`sfx_melee_whoosh`, `sfx_melee_hit_flesh`, `sfx_melee_hit_metal`), gait-strict footstep shuffle bags (`AUD-P1-02`), real material surface tags on interiors/yards (`AUD-P1-01`), spatial manhole acoustics (`AUD-P1-04`), ephemeral UI player eviction & hard voice cap (`AUD-P1-06/07`), presence-band de-essing (`AUD-P2-01..03`), `241/241` reconciled SHA-256 audio credits (`G8-P1-01`), Android `Shadows=Off` honored (`PERF-P1-01`), emergency dynamic-res rescue floor `0.55` & default 30 FPS cap (`PERF-P1-02`), Low shadowless muzzle blink (`VIS-P1-01`), shared overhead rain shelter (`VIS-P1-02`), grounded fire pools (`VIS-P1-03`), synchronous Burner blackout snap (`VIS-P1-04`), matte steel manhole ladder & mortared brick (`VIS-P2-02`), Low per-flag paving anti-repetition (`VIS-P2-03`), and differentiated 12-species monster finishes (`P1-04.07`).
- **Tier-Adaptive Visual Masterpiece (`gl_compatibility`):** kept Android Low/Med ultra-fast (zero full-screen bloom blur, zero planar mirror pass, analytic Fresnel wet streaks) while enabling half-res `0.4x` planar puddle reflections (`planar_puddle_reflection.gd`), calibrated HDR bloom (`glow_hdr_threshold = 1.25`), refined volumetric Fresnel light cones, drifting ground mist, grounded contact shadows, and ACES filmic grading on Desktop High/Ultra (`DARK_0px = 0 / 360,000` preserved).
- **UI, Tutorial, Copy & Gates:** closed `persist` (`DONE bad=0`), `themeu` (`DONE bad=0`), `C47 WorldChecks` (`79/79`, `0` warnings), `C48 First Shot` multi-frame check (`0` dark donut), truthful Skill/NG+/Torch Upgrade/Credits/Relay/Opening copy, Android render-scale slider `0.68`, embedded Bench SHA provenance (`G8-P1-02`), and `store/TRAILER_SCRIPT.md` credits (`G8-P2-02`).

### Cycle 49 changes

- **Torch:** the black ring round the beam is gone. The light melts into the dark without an edge, the hand and the torch are lit, and street lamps, windows and the sky keep their own brightness beside the beam.
- **First run:** a new player learns by doing. The story in a few lines, a tour of the real screen, and then the torch, a strike and the hand key, each done once. The street starts by itself after that. It is shown once and cannot be skipped.
- **Menu and screens:** the title and the buttons stand in the middle of the picture. Settings, pause, archive, inventory, workbench, shop, skills, maps, torch upgrades and the endings have larger type and keys, and fit phones down to 720x405.
- **Touch controls:** larger keys, joystick, bars and radar. The line about what is in reach is a key itself: "Pick up relay part", "Climb up". The row of slots always starts beside the joystick and the backpack always stands above it, so the drawn gun stays clear of the keys.
- **Strikes:** the first slot is the strike from the first second. It hits and pushes back, and an empty gun strikes instead of clicking.
- **Creatures:** more of them walk the dark districts, closer together. Those far away sleep, so they cost nothing.
- **Healing:** wounds hardly close by themselves any more, and only up to a quarter of the health. Medkits matter.
- **Streets:** no lamp post stands on a road or inside a car, a fence or a crate in any of the eleven districts, and props that could be walked through have bodies now.
- **Manholes:** a cast iron lid 85 cm wide with a shaft to match. Whoever falls in faces the ladder, with the torch on it, and climbs it, instead of being put back on the road.
- **Sound and surfaces:** 78 sounds were mastered again, drier and closer, and the walls, roads, metal and wood are darker and dirtier.
- **Speed on phones:** a phone starts in the light picture mode, with cheaper shaders and a lower inner resolution. This has not been measured on a real phone yet.

### Cycle 48 changes

- **Shots at night:** the first picture of a shot already shows the lit street. Until now the dark edge of the torch beam still lay over it and let go one picture later, when the flash was fading. A bottle that starts to burn and a lamp that is put down light the street at once in the same way.
- **Speed test for phones, without a cable:** a separate test app ("TLS Perf Bench", not part of the game) measures the first and the last district, copies the result and saves it in Downloads.
- **Release scripts:** `tools/release/ps` holds six PowerShell scripts for the way from the merge to the signed Play build.
- **One palette:** health, charge, breath, the touch stick and the photo prints in the journal use the colours of the rest of the game, and all text keeps to one set of sizes.

### Cycle 47 changes

- **Touch controls:** Fire, Reload, Flashlight, Crouch, Sprint and Interact were drawn again as one family of plain, sharp signs on dark smoked glass with a hairline rim. A pressed button clears and its rim turns bright, Fire answers in ember, and the torch is warm only while it burns. Reload has a button of its own that shows up when the magazine is not full. The joystick follows the same quiet palette, and the six quick slots and the bag show the painted item pictures.
- **Pictures:** every sign in the menus and on the screen is now a painted object in the style of the item pictures: heart, lungs, battery and rounds, the skills, the city map, statistics, help, notices, status effects and the survivor in the backpack window. The flat signs are gone from the game.
- **Health, breath and torch charge:** glass tubes with a lit liquid inside. A pale trail shows what a hit has just cost you.
- **Colour and light:** a new film look with golden lamp light, cool shadows and deeper colours in every district. The dark stays fully dark.
- **City map:** each place now has the sign of its own district. Several were mixed up before.
- **Creatures:** all twelve kinds got eyes that throw light back. They glint in the torch beam and under a street lamp and are black in the dark. The hides show veins, drawn muscle, bruises and dark wet blood. Each kind holds itself and breaks its movement in its own way, trembles before it strikes, and the Tvar rears up. All twelve portraits in the Threat Files were shot again.
- **Shots and fire at night:** a shot now lights the gun, the ground and what stands in front of you even with the torch on, and so does a burning bottle or a makeshift lamp close by. Before, the dark edge of the torch beam hid them.
- **The hand is no wall:** the hand with the torch carried a hidden collider of the street. It is gone.
- **The Architect:** what he drops is a broken length of concrete with torn bars, and what he holds up is a dented steel shutter. Both were plain blocks. While a Watcher hunts, its face stays on you.
- **Cloth:** rags, fabric, sacks and packs on the ground are woven cloth. The cleaning rag was a flat box.
- **Eye height:** you now see the street from 1.7 m above the ground. It was 2.5 m, because the height was counted from the middle of the body, so doors were too low and the creatures looked small. The torch hangs just under the eye, also when you crouch.
- **Archive:** the pause menu now says Archive (Архив) like the rest of the game.
- **Items that did little now work:** the cleaning rag wipes the rain off your view, the serum restores all health, a repair kit replaces one missing part at a power box, and a placed lamp stands on the ground and gives light for a minute. The pack says what each item does.
- **Photo mode:** it saves a real picture into the Archive under "My shots", with six filters, and can be used on a phone.
- **Random events and New Game+:** surges, outages, distress calls and accidents reach the lamps, the torch and the hearing of the creatures, and all four modifiers can be felt in the street.
- **Hints:** a manhole that knocks and a wet lens are each explained once. The Hints switch turns them off.
- **First start:** no blue spark is left over from the loading picture, only one Skip is ever on the screen, and its buttons are at least 48 pixels high on an 800x360 phone, also after the window changes.
- **Loading:** the files of the first street are read during the menu, so less is left to do after Play.

### Cycle 46 changes

- **Torch hand:** a new overhand grip. The wrist is straight, the forearm comes in from the lower right, the fingers wrap the barrel and the thumb rests on the switch. It breathes at rest, trails the eye in a turn, moves with the steps and presses the switch when the torch goes on or off.
- **Sleeve:** matte charcoal canvas with uneven folds and a dull wet sheen. The pale vertical stripes are gone.
- **Icons:** every touch button, the bag, the Archive, Pause and all 14 items a quick slot can hold were redrawn as one set in worn ash on dark glass. The guns in the slots follow the side view of their own models. The torch button turns amber only while the torch burns.
- **Menus:** district crests, help marks, statistics, notices and the five status effects were redrawn in the same style. Achievements show their painted medals.
- **Status and rounds:** the health bar is thicker and goes from olive through amber to a dull crimson. The battery is eight clear segments. The rounds in the gun are large and the reserve small, without a box behind them. "Heat" is announced only when a district is warm.
- **Sound:** harsh peaks between 2 and 8 kHz are softened, wind and steps are quieter, repeated shots vary in pitch, and the tension music now rests between phrases.
- **Saves:** a crash right after a save can no longer leave an old backup in the rotation.

### Cycle 45 gold master changes

- **Night:** a street without power is truly black. Above it stand a pale moon with a soft halo, faint stars and thin cloud, and none of them lights the ground.
- **Torch:** a narrow beam, brightest in the middle, that fades softly to black at its edge. Everything outside it stays dark. A creature 14 metres away can be read in the middle of the beam. Dust and rain catch it.
- **Materials:** damp cracked asphalt, wet dark steel, worn gloves, and creatures with their own skin, bone, cloth and char.
- **Touch controls and HUD:** new round metal buttons, joystick, radar with a compass ring, health bar with bevelled edges, battery in segments, thin noise line, small task card and ammo counter. A button answers in the same frame and never swells. The rifle keeps clear of the buttons on small 16:9 phones.
- **Crosshair:** Settings > Controls > Crosshair offers Off, Dot and Classic. Dot is the default, and the choice is saved.
- **Small phones:** the skill tree, shop, pause, settings, Archive, first-start sheet and loading screen were laid out again for 800x360 and 720x405. Long lists show that they scroll.
- **Names:** the notebook is now the Archive (Архив), the shop is Quartermaster (Снабжение), the skill tree is Fieldcraft (Выживание), and several other titles were rewritten in both languages.
- **Sound:** all music beds were recut and levelled, and three were replaced. Shots have a low thump and an echo down the street, and 48 effects were remastered.
- **The Tvar:** it can no longer be held in an endless stun, and one blast counts as one hit.
- **Ambushes:** a creature that strikes from behind or from the dark is heard first, a mark at the edge of the picture points to it, the phone buzzes, and there is time to react.
- **Loading:** the game scene loads in the background during the start picture and the main menu, and the materials of the first street are built there once. On the test PC, Play takes about 12 seconds on the very first start (23 before) and about 8 later (15 before), Continue 2.6 (6.8 before). The start picture itself stays about 2 seconds longer. The freeze of about a second when the first lamp or shot lit the street is gone.
- **First start:** the loading screen no longer counts as slow play. Before, it lowered the graphics of every fresh install by one step.
- **Store text:** the listing promised 58 daily challenges. The game has 30, and the text now says so.

### Cycle 44 release candidate changes

- **Relays:** any six of a district's eight relay parts open the fuse box, and the two left over switch off. Before, only six fixed parts counted.
- **City map:** a Travel button takes you to any open district. The bypass district is reachable, so all five endings can be played, Survivor included.
- **Hound quest:** Hounds now appear in the gas station, the warehouses and the industrial zone, so the quest can be finished.
- **New Game+:** every modifier does what its text says.
- **Daily challenges:** the pool went from 60 to 30. Each one takes 5 to 20 minutes and is offered only when the open city can satisfy it.
- **Capacity upgrades:** a second battery, stamina or health upgrade was silently lost. It now counts.
- **Status effects:** touching the trigger of the district you are already in no longer puts out a fire, breaks a combo or stops you dead.
- **Difficulty screen:** the text under Easy, Normal and Hard is visible again.
- **Finds:** photos show their picture, tapes hiss when opened, and papers stay papers, on the street and in the Journal.
- **Music:** a bed rests for 14 to 26 seconds after its loops and returns in another track or key. Long fights change track, and gunshots dip the music for a moment.
- **Small phones:** at 800x360 and 720x405 the touch buttons follow the real window size, Settings shows more rows, and the New Game+ sheet is readable.
- **Purchases:** in airplane mode the shop greys out its offers. A lost connection ends the purchase with a message and grants nothing.
- **Saves:** an interrupted write recovers from the newest valid backup of three. An edited save stays marked.
- **Continue:** it now opens with the same moving loading screen as a new game. Before, the menu froze until the street was built.
- **Loading:** shaders warm up after the whole street exists, so the picture no longer stops for seconds when the loading screen lifts.
- **Suburbs:** its street lamps were not tied to what is drawn for them. They glowed in the blackout and missed the restoration wave. Now they are dark until the power returns, and the red wave is as strong as at the Power Station.
- **Fog:** droplets take the light around them and no longer glow in total darkness.
- **Bestiary:** each creature is shown as it looks in the game, beside its facts.
- **The Architect:** its projectile is a charred ember, not a white blob.
- **Text:** English and Russian copy was read through again, and hints, New Game+ rules and creature notes were corrected.

### Cycle 42 final RC closure changes

- Merged all three Cycle 41 lanes (`cycle41/claude-visual-final-10of10`, `cycle41/codex-rc-anticheat-gamefeel`, and `cycle41/antigravity-release-hud-aab`) cleanly into `cycle42/rc-final-5star` with zero conflicts.
- Updated bilingual privacy policy (`store/privacy-policy.html`, `store/privacy-policy-template.md`, `store/IARC_ANSWERS.md`) for December 25, 2026 covering Google Mobile Ads (Google AdMob `24.9.0`), UMP `4.0.0`, Google Play Billing `8.3.0` (4 SKUs), and Google Play In-App Review `2.0.2`, published to `origin/gh-pages` (`d6d89e9e6`), and added an offline scrollable **Privacy policy** viewer + browser link in `Settings -> Purchases and privacy`.
- Replaced the fake snap-to-100% loading bar with truthful monotonic staged milestones (scene load -> district & lighting -> shader/audio warmup -> ready handoff) with localized EN/RU stage captions and non-blocking pulse animation.
- Eliminated all strict-compile GDScript warnings (`headless_gate.py`: `0` warnings across `510` scripts) and all static Android bug shield blockers (`android_bug_shield.py --repo .`: `0` blockers).
- Refreshed `data/integrity_manifest.json`, verified the unified headless + Python compliance matrix, and built local test APK `TLS_c42_rc_test.apk` (`159,026,903` bytes, `apksigner` v2 PASS, 16 KB ELF alignment PASS) plus `C42_FINAL_RC_PROOF.jpg`.

### Cycle 41 candidate changes

- Compact small-phone 6-slot quick bar keeps all six slots touch-safe (`>= 48 px`), docks the bag clear of the right thumb arc (`overlaps=0`), and widens horizontal breathing room at `800x360` and `720x405` in RU and EN.
- Android billing and rewarded-ad native bridges accept comma/semicolon-separated SHA-256 certificate allowlists and API 28+ `signingCertificateHistory` so Play App Signing and key rotation never lock out players.
- Release pipeline keeps test AdMob IDs safely checked into git while failing loudly on production builds unless live AdMob secrets are injected (`tools/release/prod_ads_preflight.py`), and enforces 16 KB ELF page-size alignment on APK/AAB native libraries (`tools/release/check_16kb_alignment.py`).
- Static bug shield lifetime guards fixed in `tests/hud_android_c38/check.gd` (`9 -> 0` blockers). Local debug/test APK smoke build verified with Android API 36, Billing `8.3.0`, and 16 KB alignment (`libc++_shared.so`, `libgodot_android.so`).

### Cycle 39 candidate changes

- Reloading stops when you switch weapons. Saves keep the rounds in each magazine and the shared reserve.
- Picking up a key or fuse records the item and its location together. Relay repairs save before you leave the district.
- A damaged save can fall back to an authenticated backup. Recovered runs cannot earn speedrun medals. Older checksum-only saves carry over the tutorial flag and play time. They cannot establish ownership of items, currency or unlocks.
- The map leaves more room for district pins on small screens. Shorter tips explain where to find notes and when to move away from a manhole.
- Rewards require a completed ad. The game remembers recent claims across restarts and rejects duplicate receipts.

### Release overview

**RU**

- В 11 тёмных районах путь освещают только фонарик и восстановленные уличные фонари. В домах можно искать детали реле. В луче видны потёртые PBR-материалы и мелкие уличные детали, а от первого лица — только предмет в руках.
- В районах 1–5 держатся сухой туман и ветер. С шестого района дождь не прекращается и временами переходит в грозу. На улице капли скапливаются на объективе при любом качестве графики. Подберите тряпку и используйте её из инвентаря или нажмите G.
- В колодцы можно спуститься за тайником. Засаду выдают два-три удара под люком: существо выбивает крышку на асфальт, и люк остаётся открытым.
- Мини-карта и полный план показывают один и тот же чертёж по мере того, как свет открывает улицы. Отметок врагов и предметов нет. Обновлены экраны из дымчатого стекла и звуки окружения с мягкими пиками громкости. Быстрые забеги отмечаются бронзой, серебром и золотом.
- Одиночная игра доступна без интернета на русском и английском языках. Сохранения зашифрованы на устройстве. На карте можно получать припасы раз в 12 часов. На Android при подключении к интернету можно по желанию посмотреть рекламу за монеты. В текущей конфигурации используются тестовые объявления.

**EN**

- Across 11 pitch-dark post-Soviet districts, only your flashlight and restored streetlamps light the way. Enter buildings for relay parts. Weathered PBR surfaces and street hardware catch the beam. Only the item in your hands occupies the first-person view.
- Under a starry, moonlit sky, translucent puddles catch the light. Bump into 88 physics-driven street props and watch the new flashlight beam and weapon effects play across wet surfaces.
- Each district has distinct interiors and setpieces. Learn the warning signs of 11 monster species and find five endings. All routes are available offline in single-player in English and Russian.
- Districts 1–5 have dry fog and wind. From District 6, the rain never lets up and storms roll through. Outdoor droplets collect on the lens at every quality setting. Pick up a Cleaning Rag, then press G or use it from inventory.
- Climb into wells to search hidden stashes. Two or three knocks warn of a manhole ambush. The creature throws the iron lid onto the asphalt and the well stays open.
- The minimap and full architectural blueprint share light-revealed streets and omit enemy and item markers. Pause and results screens use smoked glass. Environmental audio has controlled peaks. Fast runs earn bronze, silver and gold medals.
- Play solo offline in English or Russian. Saves are encrypted on your device. Claim supplies on the map every 12 hours. On Android, you can choose to watch a rewarded ad for coins when online. Optional Google Play Billing 8.3.0 purchases include coin packs, ad prompt removal and supporter perks. Purchases require a connection. The checked-in configuration uses AdMob test ads. Live rewarded ads require a player request and applicable consent checks.

## v1.0 — Финальная сборка (2026-08-09)

### Готово

#### БЛОК 1 — HUD и меню
- HUD: иконки HP/патроны/батарея/фонарик (TextureRect), плавные значения через Tween
- Главное меню: фон `menu_bg.png`, tween-появление панели
- FadeTransition: чёрный fade-out/in между экранами (CanvasLayer, автозагрузка)

#### БЛОК 2 — Геймплей-фил
- Recoil камеры при выстреле (горизонтальное + вертикальное смещение)
- Screen shake при уроне и взрывах (квадратичная кривая травмы)
- Head bob при ходьбе (амплитуда 0.03, ускорение при спринте)
- Muzzle flash (OmniLight3D + SphereMesh, 0.06 с)
- Hit spark (6 искр в точке попадания, 0.25 с)
- Footstep dust (4 частицы пыли при шаге, 0.3 с)
- Телеграф атаки врага: двойная вспышка + sfx за 0.4 с до удара

#### БЛОК 3 — UI/UX
- Settings: слайдеры Master/Music/SFX/Voice, качество графики (low/med/high), чувствительность мыши; сохранение в `user://settings.cfg`
- Tutorial: 10 шагов (движение, фонарик, interact и др.), показ один раз (`user://tutorial.cfg`)
- Pause menu: затемнение фона, tween-появление, Resume/Settings/Restart/Quit
- Damage vignette: красная кайма при HP < 30%, синусоидальный пульс

#### БЛОК 4 — Производительность
- Object pool (`ObjectPool` автозагрузка): универсальный пул для врагов/пикапов/частиц
- Light limiter (`LightLimiter` автозагрузка): не более 8 видимых OmniLight3D
- Culling (`VisibilityEnabler` компонент): VisibleOnScreenNotifier3D для врагов/пропсов
- FPS cap 60 (`run/max_fps=60` в project.godot)

#### Текстуры окружения (ФАЗА 4A)
- Дорога: `asphalt.png` (roughness 0.9)
- Тротуар: `concrete.png` (roughness 0.9)
- Стены зданий: `brick.png`, `rusty_metal.png` (через `CityStreetProps.make_wall_mesh()`)

### Требует ручного подключения
- `FadeTransition` → добавить в Autoload (Project Settings)
- `ObjectPool`, `LightLimiter` → добавить в Autoload
- `scenes/ui/hud.tscn` → инстанцировать в основную игровую сцену
- `DamageVignette` → добавить как дочерний узел HUD
- `VisibilityEnabler` → добавить к сценам врагов/пропсов
- `project.godot`: добавить `run/max_fps=60` в секцию `[application]`
- `base_monster.gd`: подключить `MonsterTelegraph` (см. `progress.md`)

### Blocked (требуют внешних ассетов)
- `assets/ui/ui_health.svg`, `ui_ammo.svg`, `ui_battery.svg`, `ui_flashlight.svg` — иконки HUD
- `assets/art/menu_bg.png` — фон главного меню
- `assets/audio/sfx/sfx_enemy_warn.wav` — звук телеграфа атаки
- `assets/textures/environment/asphalt.png`, `concrete.png`, `brick.png`, `rusty_metal.png`
