# -*- coding: utf-8 -*-
"""AF2 for Sessions 26 to 28, one launch row: undo one fix or one handler of the pass per check and see that exactly that check fails. A set runs the closeout group of its session
(s26, s27, s28) or, for the group "attack", the attack simulation; the tool name keeps the number of the pass that wrote it.

usage: python tools/qa_sim/s26_mutations.py run [--tag s26] [--audio]   applies each set, runs the s26 closeout group through proof_run --launch (one chain), restores the files byte for byte, judges;
                                                                          --audio adds the windowed audio truth gate on the unmutated tree as the last step of the same chain
       python tools/qa_sim/s26_mutations.py judge LOG0 LOG1    re-judges the two saved runs (no engine)
       python tools/qa_sim/s26_mutations.py apply N | restore  only the two halves, for a chain that runs the group itself (the tree must be clean before `apply`)
       python tools/qa_sim/s26_mutations.py --demo
A mutation is a one-line change that puts back what a fix changed or switches off what a handler does. The run is judged against two sets: every check named by a mutation of the set
must FAIL, and every other check must be ok. Two sets, because two mutations of the same function hide each other: ACHRUN1 (the marks stay) and ACHRUN2 (the counters go) both live in
reset_run_marks and need their own run. DAILY2 and DAILY3 hide each other the same way in the daily manager: with the selector's walk-past
switched off no two days share a template, so DAILY3's mutation only shows with the selector intact (launch 10 read it ok in one set with DAILY2's, CORRECTION_LOG 280); it runs with ACHRUN2. Together with the green run of the same group on the unmutated tree (check.sh --all) that is the both-ways proof of AF2.
"""
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[2]
BAK = pathlib.Path(tempfile.gettempdir()) / "tls_s26_mutations"
ACH = "scripts/systems/achievements_manager.gd"
MARKS = 'if String(key).begins_with("seen_") or String(key).begins_with("hurt_"):'
# (file, old text, new text, the check that must fail), one list per run
SETS = [
    [
        (ACH, '_check_unlock(&"ach_01", true)', "pass", "ACHSIG1"),
        (ACH, '_check_unlock(&"ach_02", true)', "pass", "ACHSIG2"),
        (ACH, '_check_unlock(&"ach_03", _all_districts_full())', "pass", "ACHSIG3"),
        (ACH, '_check_unlock(&"ach_05", 50)', '_check_unlock(&"ach_05", 51)', "ACHSIG4"),
        (ACH, '_check_unlock(&"ach_04", _all_docs_collected())', "pass", "ACHSIG5"),
        (ACH, '_check_unlock(&"ach_15", EndingsManager.get_ending() == &"dark")', '_check_unlock(&"ach_15", true)', "ACH15"),
        (ACH, MARKS, "if false:", "ACHRUN1"),
        ("scripts/systems/daily_challenge_manager.gd", 'if not (String(t.get("type", "")) in PER_RUN_TYPES and int(t.get("target", 0)) > DistrictManager.DISTRICTS.size()):', "if true:", "DAILY2"),
        ("default_bus_layout.tres", "bus/1/effect/2/enabled = true", "bus/1/effect/2/enabled = false", "AUD6"),
        ("scripts/core/game_manager.gd", "EventBus.game_over.connect(_on_player_game_over)", "EventBus.player_died.connect(_on_player_game_over)", "ACH15M"),
    ],
    [
        (ACH, MARKS, "if true:", "ACHRUN2"),
        ("scripts/systems/daily_challenge_manager.gd", 'if _progress_day != day or (_today_id != _today.id and not shortened):', 'if _progress > 0 or _progress_day != day or (_today_id != _today.id and not shortened):', "DAILY3"),
    ],
    [  # Session 27, the closeout group s27: ten files, nothing one mutation changes is read by another's check
        ("scripts/world/street_builder.gd", "const MARK_WIDTH: float = 0.16", "const MARK_WIDTH: float = 4.0", "SOV1"),
        ("scripts/world/skyline.gd", 'float(clampi(int(SettingsManager.get_setting("graphics_tier", 2)), 0, 2))', "2.0", "SOV2"),
        ("scripts/world/district_landmark.gd", "const HALO_SIZE := Vector2(31.0, 26.0)", "const HALO_SIZE := Vector2(110.0, 100.0)", "SOV3"),
        ("scripts/world/dead_grass.gd", "const PER_COURTYARD: Array[int] = [0, 8, 16]", "const PER_COURTYARD: Array[int] = [16, 16, 16]", "SOV5"),
        ("scripts/world/skyline.gd", 'const FACADE_GAIN: Array[float] = [0.0, 0.06, 0.12, 0.18]', 'const FACADE_GAIN: Array[float] = [0.0, 0.06, 0.12, 0.01]', "SOV6"),
        ("scripts/ui/main_menu.gd", "\t_install_background()\n", "\t_install_background()\n\tvar fog: ColorRect = load(\"res://scripts/ui/menu_fog.gd\").new()\n\tadd_child(fog)\n", "SOV7"),
        ("scripts/enemies/boss_3d.gd", 'EventBus.boss_phase_changed.emit(int(next) + 1)', 'EventBus.boss_phase_changed.emit(2)', "MUS1"),
        ("scripts/systems/music_manager.gd", '&"police": "res://assets/audio/music/scott_buckley_moonlight.ogg",', '&"police": ("res://" + "assets/audio/music/scott_buckley_moonlight_x.ogg"),', "MUS2"),
        ("data/i18n/en.json", '"CREDITS_MUSIC": "Music and stems · Scott Buckley, CC BY 4.0', '"CREDITS_MUSIC": "Music and stems', "CRED1"),
        ("scripts/systems/music_manager.gd", "\t_leave_boss()\n\t_run_seed = randi()", "\tpass\n\t_run_seed = randi()", "MUS3"),
        ("scripts/systems/music_manager.gd", "func _on_district_entered(district_id: StringName) -> void:\n\t_leave_boss()\n", "func _on_district_entered(district_id: StringName) -> void:\n\tpass\n", "MUS4"),
        ("scripts/ui/main_menu.gd", "\t_refresh_daily_card(vb as VBoxContainer)", "\tpass", "MENU2"),
    ],
    [  # Session 27, the closeout group s27 again: the verifier's round found two sign words cut off. SOV4's mutation (one more word) also fails SOV8's check (the run of Session 28 read a widest word of 183 px and 0 long words drawn smaller), so in set 2 it read "SOV8 failed without a mutation" (v10 R5); the two sit together here and both must fail; they mutate different functions, and SOV8's check against its own mutation alone is the line of the run of Session 27
        ("scripts/world/soviet_signs.gd", "found.assign(WORDS.get(district_id, WORDS[&\"suburbs\"]))", "found.assign(WORDS.get(district_id, WORDS[&\"suburbs\"]) + [\"\\u13a0\"])", "SOV4"),
        ("scripts/world/soviet_signs.gd", "return mini(FONT_PX, int(FONT_PX * ATLAS_W / (wide * 1.06)))", "return FONT_PX", "SOV8"),
    ],
    [  # Session 28, the closeout group s28 (D1): each fix of the difficulty pass undone in its own function or table row, so no mutation can hide another
        ("scripts/enemies/base_monster.gd", "\t\t_telegraph.warn(_deal_damage)\n", "\t\t_deal_damage()\n", "TEL1"),
        ("scripts/enemies/crawler_3d.gd", '_telegraph.cue(LEAP_WINDUP)', 'pass', "TEL2"),
        ("scripts/enemies/boss_3d.gd", "this phase never read\n\t\t\t_telegraph.warn(_perform_melee)\n", "this phase never read\n\t\t\t_perform_melee()\n", "TEL3"),
        ("scripts/components/visibility_enabler.gd", "@export var wake_m: float = 10.0", "@export var wake_m: float = 0.0", "WAKE1"),
        ("scripts/enemies/boss_3d.gd", "\t\t\t\tattack_timer = attack_cooldown * 0.5\n\t\t\t\t_telegraph.warn(_perform_melee)\n", "\t\t\t\tattack_timer = attack_cooldown * 0.5\n\t\t\t\t_perform_melee()\n", "BAT0"),
        ("scripts/pickups/item_pickup_3d.gd", "\tif not inventory.try_add(item_id, amount):\n", "\tif false:\n", "PICK1"),
        ("scripts/core/save_system.gd", "no position, a load takes the spawn.\n\treturn []\n", "no position, a load takes the spawn.\n\treturn [0.0, 0.0, 0.0]\n", "SAVE1"),
        ("scripts/world/lamp_details.gd", "_cones.visible = strength > 0.0", "_cones.visible = true", "V1A"),
        ("scripts/world/window_halos.gd", "const RENDER_PRIORITY: int = 5", "const RENDER_PRIORITY: int = 0", "V1B"),
        ("scripts/effects/vfx_burst.gd", "m.billboard_keep_scale = true", "m.billboard_keep_scale = false", "BURST1"),
        ("scripts/effects/dust_motes.gd", "quad_mat.billboard_keep_scale = true", "quad_mat.billboard_keep_scale = false", "MOTE1"),
        ("scripts/systems/endings_manager.gd", "\"color\": Color(\"#8a7338\")", "\"color\": Color(0.2, 0.1, 0.2)", "ENDC1"),
        ("scripts/world/story_props.gd", "const MAX_SCENES: int = 3", "const MAX_SCENES: int = 0", "STORY1"),
        ("scripts/systems/music_manager.gd", "turn * 0.618034", "turn * 0.0", "MUS5"),
        ("scripts/systems/music_manager.gd", "\t_layer_target[\"threat_high\"] = smoothstep(0.45, 0.85, _threat)\n", "\t_layer_target[\"threat_high\"] = 0.0\n", "MUS6"),
        ("scripts/enemies/boss_3d.gd", "\tbeam.tree_exited.connect(ring.queue_free)\n", "\tring.queue_free()\n", "TEL4"),
        ("scripts/enemies/boss_3d.gd", '_telegraph.cue(0.8)', 'pass', "TEL5"),
        ("scripts/enemies/boss_3d.gd", "const BEAM_FALL_SPEED: float = 14.0", "const BEAM_FALL_SPEED: float = 20.0", "TEL6"),
        ("scripts/enemies/enemy_roster_data.gd", '"speed": 2.8, "attack_range": 6.0, "detect_range": 8.0,', '"speed": 2.8, "attack_range": 18.0, "detect_range": 8.0,', "TEL7"),
        ("scripts/systems/settings_manager.gd", '"damage_cap": [1.0, 1.0, 1.25],', '"damage_cap": [1.0, 1.0, 1.0],', "DIF1"),
        ("scripts/systems/settings_manager.gd", '"monster_hp": [0.7, 1.0, 1.3],', '"monster_hp": [0.7, 1.0, 1.0],', "DIF2"),
        ("scripts/player/player_3d.gd", " * NewGamePlus.get_enemy_damage_multiplier()) / SettingsManager.difficulty_scale(\"player_hp\")", ") / SettingsManager.difficulty_scale(\"player_hp\")", "DIF3"),
        ("scripts/enemies/enemy_pool.gd", "\tVector3(8.0, 0.0, 8.0),\n", "\tVector3(-12.0, 0.0, -10.0),\n", "ESC1"),
        ("scripts/core/game_manager.gd", "const RESPAWN_BATTERY_FLOOR: float = 25.0", "const RESPAWN_BATTERY_FLOOR: float = 0.0", "RET1"),
    ],
    [  # Session 28, the attack simulation (S1): the game code of each fix put back, the case of scripts/tools/rc16/s28_attack_cases.gd must fail
        ("scripts/systems/integrity_guard.gd", "\t\tflag(\"speed\", \"time scale %.2f\" % Engine.time_scale)\n\t\tEngine.time_scale = 1.0\n", "\t\tflag(\"speed\", \"time scale %.2f\" % Engine.time_scale)\n\t\tpass\n", "SPD1"),
        ("scripts/systems/integrity_guard.gd", "\t\tSecurityVault.report_ram_tamper(StringName(\"above_max_\" + property_name))\n", "\t\tpass\n", "VIT1"),
        ("scripts/systems/integrity_guard.gd", "\tvar current: int = CoinWallet.guarded_balance()\n", "\tvar current: int = CoinWallet.coins\n", "ECO1"),
        ("scripts/systems/xp_manager.gd", "\t_level = maxi(1, ProgressTracker.bounded_count(data.get(\"level\"), MAX_LEVEL))\n", "\t_level = maxi(1, ProgressTracker.bounded_count(data.get(\"level\"), 9999))\n", "SAV2"),
        ("scripts/systems/daily_challenge_manager.gd", "\tif SaveSystem.daily_counted_today():\n\t\t_completed_today = true\n", "\tif false:\n\t\t_completed_today = true\n", "DLY4"),
        ("scripts/economy/rewards_manager.gd", "\tif not CoinWallet.add_once(\"ach_\" + String(achievement_id), amount):\n\t\treturn\n", "\tCoinWallet.add(amount)\n", "ACH2"),
        ("scripts/systems/settings_manager.gd", "\t_settings[\"difficulty\"] = _difficulty_index(_settings.get(\"difficulty\", 1))\n", "\tpass\n", "CFG1"),
        ("scripts/security/integrity_scan.gd", "\t\tif hash_of(path) != String(files[path]):\n", "\t\tif false:\n", "OVL1"),
    ],
    [  # Session 28, the attack simulation again: NGB1 shares a function with ECO1 and DLY5 a file with DLY4, so each goes into a run of its own
        ("scripts/systems/integrity_guard.gd", "\tif is_instance_valid(NewGamePlus) and NewGamePlus.enforce_bounds():\n", "\tif false:\n", "NGB1"),
        ("scripts/systems/daily_challenge_manager.gd", "\treturn _completed_today or SaveSystem.daily_counted_today()\n", "\treturn _completed_today\n", "DLY5"),
    ],
    [  # Session 28, the closeout group s28 again (W1): the trigger of a story scene shares a file with STORY1, which would make STORY2 fail under its mutation too
        ("scripts/world/story_props.gd", "\tarea.collision_mask = 1\n", "\tarea.collision_mask = 0\n", "STORY2"),
    ],
    [  # Session 29 (v10 R6 and F19), the closeout group s29: the placeholder close button of the screens put back, and the flicker clock back at 0 (two files, nothing one mutation changes is read by the other's check)
        ("scripts/ui/screens.gd", '"close_btn": close_btn, "title_lbl": title_lbl,', '"close_btn": close_btn if close_btn else Button.new(), "title_lbl": title_lbl,', "LEAK1"),
        ("scripts/world/streetlight_3d.gd", "var _t: float = -1.0\n", "var _t: float = 0.0\n", "LAMP2"),
    ],
    [  # Session 29 (v10 R2), the closeout group s29, the LightLimiter: the cap of eight put up by one, and the hiding of a light of no energy left out (they live in different rows of one function, nothing one changes is read by the other's check)
        ("scripts/systems/light_limiter.gd", "\t\tif i < MAX_VISIBLE - reserved:\n", "\t\tif i < MAX_VISIBLE - reserved + 1:\n", "LIMIT1"),
        ("scripts/systems/light_limiter.gd", "\t\t\tlit.append(light)\n\t\telse:\n\t\t\t_hide(light)\n", "\t\t\tlit.append(light)\n\t\telse:\n\t\t\tpass\n", "LIMIT2"),
    ],
    [  # Session 29 (v10 R2), the closeout group s29 again: the return of a light that was hidden for want of energy left out, which would hide the second mutation of the set above (the light of no energy would never be hidden, so it would never need to return)
        ("scripts/systems/light_limiter.gd", "\t\t\tif _hidden.erase(light.get_instance_id()):\n\t\t\t\tlight.visible = true\n", "\t\t\tif false:\n\t\t\t\tlight.visible = true\n", "LIMIT3"),
    ],
    [  # Session 29 (v10 M4, M6), the closeout group s29: the music probe, first half: the tense stem's curve, the phase of the boss, the wind stem and the name of the sting of a restored district (four rows of three functions and a file: nothing one changes is read by another's check)
        ("scripts/systems/music_manager.gd", "\t_layer_target[\"threat_low\"] = clampf(1.0 - absf(_threat - 0.4) / 0.4, 0.0, 1.0)\n", "\t_layer_target[\"threat_low\"] = clampf(1.0 - absf(_threat - 0.4) / 0.8, 0.0, 1.0)\n", "LAY1"),
        ("scripts/systems/music_manager.gd", "\t_boss_phase = clampi(phase, 1, BOSS_PHASES.size())\n", "\t_boss_phase = 1\n", "LAY3"),
        ("scripts/systems/music_manager.gd", "\t_layer_target[\"wind\"] = 1.0 if _weather_id == WeatherSystem.Weather.WIND else 0.0\n", "\t_layer_target[\"wind\"] = 1.0 if _weather_id == WeatherSystem.Weather.FOG else 0.0\n", "LAY6"),
        ("scripts/systems/uisfx.gd", "play_craft(\"sfx_district_restored_sting.ogg\", &\"UI\", -8.0))", "play_craft(\"sfx_district_restored_stingx.ogg\", &\"UI\", -8.0))", "ONE2"),
    ],
    [  # Session 29 (v10 M4, M6), the closeout group s29 again, second half: the fall of the hunted level, the calm delay, the swap of the two players, the death cue and the tick of the XP
        ("scripts/systems/music_manager.gd", "const THREAT_FALL: float = 0.25", "const THREAT_FALL: float = 0.1", "LAY2"),
        ("scripts/systems/music_manager.gd", "const CALM_DELAY: float = 6.0", "const CALM_DELAY: float = 3.0", "LAY4"),
        ("scripts/systems/music_manager.gd", "\tvar next: AudioStreamPlayer = _b if _active == _a else _a\n", "\tvar next: AudioStreamPlayer = _a\n", "LAY5"),
        ("scripts/systems/music_manager.gd", "EventBus.game_over.connect(_on_game_over)", "pass  # mutant: death cue disconnected", "ONE3"),
        ("scripts/systems/uisfx.gd", "_play(\"ui_xp_tick\", 1800.0, 0.03))", "_play(\"ui_xp_tickx\", 1800.0, 0.03))", "ONE4"),
    ],
    [  # Session 29 (v10 E1), the closeout group s29: the file of a monster cue and the loop of the wind layer (two files, nothing one changes is read by the other's check)
        ("scripts/enemies/base_monster.gd", 'var path := "res://assets/audio/sfx/%s.ogg" % file', 'var path := "res://assets/audio/sfx/%s.wav" % file', "SFX1"),
        ("scripts/systems/audio_manager.gd", "\t_wind.stream = _force_loop(WIND_SFX)\n", "\t_wind.stream = WIND_SFX\n", "WIND1"),
    ],
    [  # Session 29 (v10 G-RED2), the closeout group s29: the key of the saves, the manifest scan, the pack's remove and the debug surface (four files, nothing one changes is read by another's check)
        ("scripts/core/save_system.gd", "key[i] = _KEY_A[i] ^ _KEY_B[i]", "key[i] = _KEY_A[i]", "SECV9"),
        ("scripts/security/integrity_scan.gd", "\t\tif hash_of(path) != String(files[path]):\n", "\t\tif false:\n", "SECV7"),
        ("scripts/inventory/inventory_manager.gd", "if not has(item_id, amount) or index < -1 or index >= slots.size():", "if count_of(item_id) < amount or index < -1 or index >= slots.size():", "SECV2"),
        ("scripts/systems/integrity_guard.gd", "\t\tif not OS.is_debug_build():\n", "\t\tif OS.is_debug_build():\n\t\t\tCoinWallet.add(999)\n\t\tif not OS.is_debug_build():\n", "SECV8"),
    ],
    [  # Session 29 (v10 G-RED2) again: the language list. A2 (Session 30): two rows here named SECV9L and SECV2B, check ids
       # that never existed; their mutations DID work (they made the real SECV9/SECV2 checks fail), which the judge read as
       # "failed without a mutation" strays. The tool's own rule is one mutation per check (demo asserts unique ids) and both
       # checks already bite in set 13, so the two rows were dead config and are deleted (owner A2 authorization).
        ("scripts/i18n/localization_manager.gd", "\tif lang in SUPPORTED and lang != current_lang:\n", "\tif true:\n", "SECV6"),
        ("scripts/systems/endings_manager.gd", "\t\treturn &\"light\"\n", "\t\treturn &\"hope\"\n", "END5"),
        ("scripts/enemies/base_monster.gd", "if global_position.distance_to(player_ref.global_position) <= attack_range + 0.5:", "if true:", "DODGE1"),
    ],
    [  # Session 29 (v10 G-FIX2), the closeout group s29: the fixes of the nitpick rows, each put back in its own function or row (twelve files, no mutation changes what another check reads)
        ("scripts/enemies/base_monster.gd", "\tvar at := floor_point()\n", "\tvar at := global_position + Vector3(0, 0.5, 0)\n", "DROP1"),
        ("scenes/vfx/vfx_confetti.tscn", "burst_texture = ExtResource(\"2_tex\")\n", "", "CONF1"),
        ("scripts/ui/screens.gd", "\ttitle_lbl.add_theme_font_override(\"font\", ThemeProvider.heading_font())\n", "", "FONT1"),
        ("scripts/world/soviet_signs.gd", 'if widths[k] >= sign_w[i] + 1.4 and _clear(spots, sign_w, pick, sign_w[i]):', 'if widths[k] >= sign_w[i] + 1.4:', "SIGN2"),
        ("scripts/gameplay/hiding_spot.gd", "\tmi.mesh = mesh\n", "\tmi.mesh = BoxMesh.new()\n", "HIDE1"),
        ("scenes/ui/hud_3d.tscn", "size_flags_horizontal = 4\nalignment = 1\n\n[node name=\"Slot0\"", "size_flags_horizontal = 4\n\n[node name=\"Slot0\"", "QBAR1"),
        ("scripts/player/player_3d.gd", "\tif stamina <= 0.0:\n\t\t_winded = true\n", "\tif stamina <= 0.0:\n\t\t_winded = false\n", "STAM1"),
        ("scripts/player/player_3d.gd", "\t\tif now >= _flicker_next_msec:\n", "\t\tif true:\n", "FLICK1"),
        ("scripts/ui/quest_tracker_hud.gd", 'visible = shown and GameManager.is_playing() and not UIManager.is_hud_blocked()', 'visible = shown', "QUEST1"),
        ("scripts/world/district_atmosphere.gd", "&\"gas_station\": {\"gas_station_gravel_crunch\": 0.0,", "&\"gas_station\": {\"gas_station_sign_buzz\": 0.0, \"gas_station_gravel_crunch\": 0.0,", "HUM1"),
        ("scripts/enemies/monster_rig.gd", "\t\t_windup = maxf(WINDUP, windup - STRIKE)\n", "\t\t_windup = WINDUP\n", "SYNC1"),
        ("scripts/gameplay/bed.gd", "\t_Props.dress(mattress, \"bed\")\n", "\tmattress.mesh = BoxMesh.new()\n", "CUBE4"),
    ],
    [  # Session 29 (v10 G-FIX2), the closeout group s29, wave B: the quest table, a string, the tutorial, the camera, a lamp, the boss, the bus and the quest tick (nine rows of seven files, no mutation changes what another check reads)
        ("scripts/core/quest_manager.gd", "[\"q_collect_scrap\", \"Q_COLLECT_SCRAP_TITLE\", \"Q_COLLECT_SCRAP_DESC\", \"COLLECT\", \"scrap\"", "[\"q_collect_scrap\", \"Q_COLLECT_SCRAP_TITLE\", \"Q_COLLECT_SCRAP_DESC\", \"EXPLORE\", \"scrap\"", "QORD1"),
        ("data/i18n/en.json", "\"Q_KILL_TANK_TITLE\": \"Bring down the destroyers\"", "\"Q_KILL_TANK_TITLE\": \"Bring down the tanks\"", "TXT1"),
        ("scripts/ui/tutorial_system.gd", '\tWave2Flow.relay_collected.connect(_on_relay_collected)\n', '', "TUT3"),
        ("scripts/core/camera_follow_3d.gd", "const STEP_BOB_RAD_PER_M: float = 4.0\n", "const STEP_BOB_RAD_PER_M: float = 8.0\n", "BOB1"),
        ("scripts/world/streetlight_3d.gd", "sin(_t * 15.0) > 0.95", "sin(_t * 37.0) > 0.95", "LAMP3"),
        ("scripts/enemies/boss_3d.gd", '\t_hit_feedback(before - hp, src_pos, type)\n', '\tAudioManager.play_sound_3d(_HIT_SFX, global_position, -6.0)\n', "BOSSHIT1"),
        ("scripts/enemies/boss_3d.gd", "\t\t_hint_beam()\n\t\treturn\n", "\t\treturn\n", "BOSSHIT2"),
        ("default_bus_layout.tres", "bus/0/effect/0/enabled = true\n", "bus/0/effect/0/enabled = false\n", "MASTER1"),
        ("scripts/core/quest_manager.gd", "\t\t\t\t_tick(q, amount)\n", "\t\t\t\t_tick(q, 1)\n", "QTICK1"),
    ],
]
## The closeout group each set runs (CLOSEOUT_ONLY): the sets of Session 26 run `s26`, those of Session 27 `s27`, those of Session 28 `s28`, those of Session 29 `s29`.
GROUP = ["s26", "s26", "s27", "s27", "s28", "attack", "attack", "s28", "s29", "s29", "s29", "s29", "s29", "s29", "s29", "s29", "s29", "s29"]
LINE = re.compile(r"^\[(?:closeout|attack-sim)\] (ok  |OK  |FAIL) +(\S+)")
## What a group of sets runs and the log it leaves: the closeout groups run `closeout_check`, the group "attack" the attack simulation (Session 28).
RUN = {"attack": ("bash tools/qa_sim/guarded_headless res://scenes/tools/attack_sim_scene.tscn 120", ".qa_logs/attack_sim_scene.log")}


# A fix with a second guard behind it: the check only fails with both switched off, so apply() takes this edit along with the mutation of the same check.
SECOND = {
    "SAV2": ("scripts/core/save_system.gd", 'if not _bound_field(xp, "level", XpManager.MAX_LEVEL, 1.0):', 'if not _bound_field(xp, "level", 9999, 1.0):'),
    "DLY4": ("scripts/autoload/SecurityVault.gd", "or (not previous.is_empty() and day <= floori(float(previous.utc) / 86400.0)):", "or false:"),
}


def edits(index):
    for rel, old, new, check in SETS[index]:
        yield rel, old, new
        if check in SECOND:
            yield SECOND[check]


def mutated_files(index):
    """Resolve the whole set in order, including edits to the same file."""
    pending = {}
    for rel, old, new in edits(index):
        path = ROOT / rel
        raw = pending[rel] if rel in pending else path.read_bytes().decode("utf-8")
        newline = "\r\n" if "\r\n" in raw else "\n"
        text = raw.replace("\r\n", "\n")
        if text.count(old) != 1 or old == new:
            raise ValueError((rel, old[:60], text.count(old)))
        pending[rel] = text.replace(old, new).replace("\n", newline)
    return pending


def apply(index):
    pending = mutated_files(index)
    BAK.mkdir(parents=True, exist_ok=True)
    for rel, text in pending.items():
        path = ROOT / rel
        backup = BAK / rel.replace("/", "_")
        if not backup.exists():
            shutil.copy2(path, backup)
        path.write_bytes(text.encode("utf-8"))


def restore():
    for rel in sorted({e[0] for i in range(len(SETS)) for e in edits(i)}):
        path = ROOT / rel
        backup = BAK / rel.replace("/", "_")
        if backup.exists():
            shutil.copy2(backup, path)
            assert path.read_bytes() == backup.read_bytes(), rel
    shutil.rmtree(BAK, ignore_errors=True)


def parse(text):
    seen = {}
    for line in text.splitlines():
        m = LINE.match(line)
        if m and re.fullmatch(r"[A-Z][A-Z0-9.]*", m.group(2)):
            seen[m.group(2)] = "FAIL" if (m.group(1) == "FAIL" or seen.get(m.group(2)) == "FAIL") else "ok"
    return seen


def judge(index, text):
    seen = parse(text)
    expected = {m[3] for m in SETS[index]}
    rows, bad = [], 0
    for check in sorted(expected):
        state = seen.get(check, "missing")
        verdict = "BITES" if state == "FAIL" else ("NOT RUN" if state == "missing" else "VACUOUS")
        bad += verdict != "BITES"
        rows.append("set %d %-8s mutated: %s -> %s" % (index, check, state, verdict))
    stray = sorted(c for c, s in seen.items() if s == "FAIL" and c not in expected)
    bad += len(stray)
    done = [ln for ln in text.splitlines() if ln.startswith(("[closeout] DONE", "[attack-sim] DONE"))]
    rows.append("set %d failed without a mutation: %s" % (index, ", ".join(stray) or "nothing"))
    rows.append("set %d run: %s" % (index, done[-1] if done else "no DONE line"))
    return rows, bad


def verdict(texts):
    rows, bad = [], 0
    for i, t in enumerate(texts):
        r, b = judge(i, t)
        rows += r
        bad += b
    rows.append("S26 MUTATIONS verdict=%s mutations=%d bad=%d" % ("PASS" if bad == 0 else "FAIL", sum(len(s) for s in SETS), bad))
    return rows, bad


def run(tag, audio=False):
    dirty = [x for x in subprocess.run(["git", "status", "--porcelain"], cwd=ROOT, capture_output=True, text=True).stdout.splitlines() if not x.startswith("??")]
    if dirty:
        raise SystemExit("the tree has modified tracked files, commit first: %s" % dirty[:3])
    run_id = "%s_mutations" % tag
    steps = []
    for i in range(len(SETS)):
        cmd, log = RUN.get(GROUP[i], ("CLOSEOUT_ONLY=%s bash tools/qa_sim/closeout_check 400" % GROUP[i], ".qa_logs/closeout_check.log"))
        steps.append("python tools/qa_sim/s26_mutations.py apply %d; bash tools/qa_sim/guarded_headless res://scenes/tools/compile_gate_scene.tscn 120; "
                     "%s; cp %s .qa_logs/%s_set%d.log; python tools/qa_sim/s26_mutations.py restore" % (i, cmd, log, run_id, i))
    if audio:
        steps.append("bash tools/qa_sim/guarded_windowed res://scenes/tools/audio_truth_gate_scene.tscn 120")
    attach = []
    for i in range(len(SETS)):
        attach += ["--attach", ".qa_logs/%s_set%d.log" % (run_id, i)]
    if audio:
        attach += ["--attach", ".qa_logs/audio_truth_gate_scene.log"]
    try:
        subprocess.run(["bash", "tools/qa_sim/proof_run", "--launch"] + attach + [run_id, "--", "bash", "-c", "; ".join(steps)], cwd=ROOT)
    finally:
        restore()
    texts = [(ROOT / ".qa_logs" / "proofs" / ("%s.attach.%s_set%d.log" % (run_id, run_id, i))).read_text(encoding="utf-8", errors="replace") for i in range(len(SETS))]
    rows, bad = verdict(texts)
    out = "\n".join(rows)
    print(out)
    (ROOT / "docs" / "artifacts" / "rc16" / ("%s_mutations.txt" % tag)).write_text(out + "\n", encoding="utf-8", newline="\n")
    return 1 if bad else 0


def demo():
    assert len(GROUP) == len(SETS), "one closeout group per set"
    for i, s in enumerate(SETS):
        mutated_files(i)
        sample = "\n".join(["[closeout] ok   %s x" % m[3] for m in s])
        rows, bad = judge(i, sample)
        assert bad == len(s), "a run in which every mutated check is still ok is vacuous"
        broken = sample.replace("[closeout] ok   %s x" % s[0][3], "[closeout] FAIL %s x" % s[0][3]) + "\n[closeout] FAIL STRAY y"
        rows, bad = judge(i, broken)
        assert bad == len(s) - 1 + 1 and any("STRAY" in r for r in rows)
        rows, bad = judge(i, sample.replace("[closeout] ok   %s x" % s[0][3], ""))
        assert bad == len(s) and any("NOT RUN" in r for r in rows), "a check that never ran is not a check that bites"
    ids = [m[3] for s in SETS for m in s]
    assert len(set(ids)) == len(ids), "one mutation per check"
    assert set(SECOND) <= set(ids), "a second guard belongs to a mutation"
    print("s26_mutations demo: a vacuous check, a biting check and a stray failure are told apart")
    return 0


if __name__ == "__main__":
    args = sys.argv[1:]
    if "--demo" in args:
        sys.exit(demo())
    if args and args[0] == "judge":
        rows, bad = verdict([pathlib.Path(p).read_text(encoding="utf-8", errors="replace") for p in args[1:]])
        print("\n".join(rows))
        sys.exit(1 if bad else 0)
    if args and args[0] == "apply":
        apply(int(args[1]))
        print("s26_mutations: apply %s done (%d mutations)" % (args[1], len(SETS[int(args[1])])))
        sys.exit(0)
    if args and args[0] == "restore":
        restore()
        print("s26_mutations: restore done")
        sys.exit(0)
    if args and args[0] == "run":
        sys.exit(run(args[args.index("--tag") + 1] if "--tag" in args else "s26", "--audio" in args))
    sys.exit("usage: s26_mutations.py run [--tag s26] [--audio] | apply N | restore | judge LOG0 LOG1 | --demo")
