extends Node
## VISUAL_PASS Phase 3 items 12/13 proof: (a) the graphics-tier dropdown's
## apply path actually changes the live WorldEnvironment, not just the
## stored setting; (b) an accessibility option survives a real
## save_to_cfg() -> fresh SettingsManager -> load_from_cfg() round trip,
## the same path a real app restart uses. Headless-safe: reads Environment
## properties directly, no visual/screenshot check needed for either.

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	var bad: int = 0

	# Mutates real user://settings.cfg (SettingsManager is the live autoload,
	# not a sandboxed copy) - capture whatever was actually saved so a
	# developer running this gate locally gets their own settings back, not
	# hardcoded defaults.
	var orig_tier: int = int(SettingsManager.get_setting("graphics_tier", 2))
	var orig_hc: bool = bool(SettingsManager.get_setting("high_contrast", false))
	var orig_ts: int = int(SettingsManager.get_setting("text_size", 1))

	# --- Item 12: graphics preset switch actually applies ---
	var root: Node3D = Node3D.new()
	get_tree().root.add_child(root)
	get_tree().current_scene = root
	var WorldEnvSetupClass := preload("res://scripts/world_env_setup.gd")
	var env_setup := WorldEnvSetupClass.new()
	root.add_child(env_setup)
	await get_tree().process_frame

	SettingsManager.set_graphics_tier(0)  # Low
	await get_tree().process_frame
	var we: WorldEnvironment = root.find_child("WorldEnvironment", true, false)
	# Read the environment the setup actually applies to: the WorldEnvironment node is
	# rebuilt on some tier changes, and a cached reference reads the stale one.
	var env: Environment = env_setup.get("_env") as Environment if env_setup.get("_env") != null else we.environment
	var low_glow := env.glow_intensity
	var low_fog := env.fog_density
	var low_ssao := env.ssao_enabled

	SettingsManager.set_graphics_tier(2)  # High
	await get_tree().process_frame
	var high_glow := env.glow_intensity
	var high_fog := env.fog_density
	var high_ssao := env.ssao_enabled
	print("[settings-persist] tier=Low glow_intensity=%.2f ssao=%s" % [low_glow, low_ssao])

	# SSAO is a Forward+ effect: the compatibility renderer the game ships on keeps it off at every tier
	var screen_space := RenderingServer.get_current_rendering_method() == "forward_plus"
	# the district's bloom preset is applied after the tier, at boot and on a change of tier (GRADE1), so the glow is the district's and the tier shows in the fog
	var tier_switch_ok: bool = not is_equal_approx(low_fog, high_fog) and low_ssao == false and high_ssao == screen_space
	print("[settings-persist] item12 graphics preset switch applies to live Environment: ", tier_switch_ok)
	if not tier_switch_ok:
		bad += 1
	root.queue_free()

	# --- Item 13: accessibility option persists across a restart ---
	SettingsManager.set_high_contrast(true)
	SettingsManager.set_text_size(2)  # Large
	SettingsManager.save_to_cfg()

	var reloaded: Node = load("res://scripts/systems/settings_manager.gd").new()
	add_child(reloaded)
	var ok: bool = reloaded.load_from_cfg()
	var hc_back: Variant = reloaded.get_setting("high_contrast", false)
	var ts_back: Variant = reloaded.get_setting("text_size", 1)
	print("[settings-persist] item13 restart round-trip: load_from_cfg=%s high_contrast=%s text_size=%s" % [ok, hc_back, ts_back])
	var persist_ok: bool = ok and bool(hc_back) == true and int(ts_back) == 2
	if not persist_ok:
		bad += 1
	reloaded.queue_free()

	# --- T2 / X5 (BEAUTY_RC16): the district colour-correction LUT must survive a
	# graphics-tier change even when High Contrast is OFF. set_graphics_tier() schedules
	# _apply_high_contrast() on a 0.5 s HIGH_CONTRAST_DELAY timer; the fixed code keeps
	# adjustment_enabled true while a LUT is present instead of switching it off.
	var t2_root := Node3D.new()
	get_tree().root.add_child(t2_root)
	get_tree().current_scene = t2_root
	var t2_setup := WorldEnvSetupClass.new()
	t2_root.add_child(t2_setup)
	await get_tree().process_frame
	var t2_we: WorldEnvironment = t2_root.find_child("WorldEnvironment", true, false)
	var t2_env: Environment = t2_we.environment
	# P0-A3-03: Real LUT object identity + exact target Low-tier DARK (1.03/1.18) grade assertions.
	var lut_ref := GradientTexture1D.new()
	t2_env.adjustment_color_correction = lut_ref
	SettingsManager.set_high_contrast(false)
	SettingsManager.set_graphics_tier(0)  # Low -> schedules the 0.5 s HC re-apply timer
	await get_tree().create_timer(SettingsManager.HIGH_CONTRAST_DELAY + 0.2).timeout
	var low_c: float = t2_env.adjustment_contrast
	var low_s: float = t2_env.adjustment_saturation
	var t2_lut_on: bool = t2_env.adjustment_enabled
	var t2_lut_same: bool = t2_env.adjustment_color_correction == lut_ref
	var t2_low_grade_ok: bool = is_equal_approx(low_c, 1.03) and is_equal_approx(low_s, 1.18)
	print("[settings-persist] T2/X5 LUT survives tier change (HC off): on=%s same_ref=%s low_c=%.2f low_s=%.2f" % [t2_lut_on, t2_lut_same, low_c, low_s])
	if not (t2_lut_on and t2_lut_same and t2_low_grade_ok):
		bad += 1
	SettingsManager.set_high_contrast(true)
	var hc_on_ok: bool = t2_env.adjustment_enabled and is_equal_approx(t2_env.adjustment_contrast, 1.3) and is_equal_approx(t2_env.adjustment_saturation, 1.2)
	SettingsManager.set_high_contrast(false)
	var restored: bool = hc_on_ok and t2_env.adjustment_enabled and t2_env.adjustment_color_correction == lut_ref and is_equal_approx(t2_env.adjustment_contrast, 1.03) and is_equal_approx(t2_env.adjustment_saturation, 1.18)
	print("[settings-persist] high contrast off restores the grade, LUT stays on: ", restored)
	if not restored:
		bad += 1
	t2_root.queue_free()

	# Restore whatever was actually on disk before this probe ran.
	SettingsManager.set_graphics_tier(orig_tier)
	SettingsManager.set_high_contrast(orig_hc)
	SettingsManager.set_text_size(orig_ts)
	SettingsManager.save_to_cfg()

	print("[settings-persist] DONE bad=", bad)
	get_tree().quit(1 if bad > 0 else 0)
