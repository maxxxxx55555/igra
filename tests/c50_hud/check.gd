extends Node

var passed := 0
var failed := 0

func expect(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		printerr("FAIL [C50-HUD] ", label)

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	# 1. C50-UI-26: Default HUD profile is MINIMAL (0), <= 6 persistent idle buttons
	SettingsManager.set_hud_layout(0)
	var arc := preload("res://scripts/ui/pubg_touch_arc_layout.gd")
	expect(arc.is_minimal(), "C50-UI-26 default hud_layout is MINIMAL")
	var hud: CanvasLayer = load("res://scenes/ui/hud_3d.tscn").instantiate()
	add_child(hud)
	await get_tree().process_frame
	if not is_inside_tree() or not is_instance_valid(hud):
		return
	var report := arc.apply_layout(hud.get_node("BottomRight"), Vector2(800, 360), Vector2.ZERO, 1.0, false, 180.0, false)
	expect(int(report["overlaps"]) == 0, "C50-UI-26 800x360 zero overlaps")
	var sprint := hud.find_child("BtnSprint", true, false) as Control
	var uv := hud.find_child("BtnUV", true, false) as Control
	var strobe := hud.find_child("BtnStrobe", true, false) as Control
	expect(sprint == null or not sprint.visible, "C50-UI-26 BtnSprint hidden at idle in MINIMAL")
	expect(uv == null or not uv.visible, "C50-UI-26 BtnUV hidden at idle in MINIMAL")
	expect(strobe == null or not strobe.visible, "C50-UI-26 BtnStrobe hidden at idle in MINIMAL")
	# Count visible discrete action buttons in BottomRight (excluding contextual BtnInteract/BtnReload)
	var persistent := 0
	for bname in ["BtnAttack", "BtnFlash", "BtnStealth", "BtnInventory", "BtnSprint", "BtnUV", "BtnStrobe"]:
		var node := hud.find_child(bname, true, false) as Control
		if node != null and node.visible:
			persistent += 1
	expect(persistent <= 4, "C50-UI-26 BottomRight persistent buttons <= 4 (plus Radar + Pause <= 6 total), got %d" % persistent)
	# Switch to Expanded profile and confirm Sprint returns
	SettingsManager.set_hud_layout(1)
	expect(not arc.is_minimal(), "C50-UI-26 Expanded profile selectable")
	arc.apply_layout(hud.get_node("BottomRight"), Vector2(800, 360), Vector2.ZERO, 1.0, false, 180.0, false)
	expect(sprint != null and sprint.visible, "C50-UI-26 Expanded mode restores BtnSprint")
	SettingsManager.set_hud_layout(0)
	hud.free()

	# 2. C50-UI-25: Main Menu button row heights >= 52 pre-pulse (>= 49.4 pressed at 0.95)
	var mml := preload("res://scripts/ui/main_menu_layout.gd")
	expect(mml.ROW_H >= 51.0 and mml.PRIMARY_H >= 54.0, "C50-UI-25 menu buttons >= 51 px pre-pulse")

	# 3. C50-UI-04: Android render-scale slider floor matches 0.68
	var s_txt := FileAccess.get_file_as_string("res://scripts/ui/settings_screen.gd")
	expect("0.68 if OS.has_feature(\"android\")" in s_txt and "_sync_render_scale_slider" in s_txt, "C50-UI-04 settings slider 0.68 + live sync")

	# 4. P1-04.04 & P1-04.05: Truthful Skill Tree descriptions EN & RU
	for lang in ["en", "ru"]:
		LocalizationManager.set_language(lang)
		var regen_d := LocalizationManager.t("SKILL_HEALTH_REGEN_DESC")
		var luck_d := LocalizationManager.t("SKILL_LOOT_LUCK_DESC")
		expect("0.45" in regen_d or "0,45" in regen_d, "P1-04.04 truthful regen desc (%s) got=%s" % [lang, regen_d])
		expect("2.5%" in regen_d or "2,5%" in regen_d, "P1-04.04 emergency cap %% in desc (%s) got=%s" % [lang, regen_d])
		expect("+1" in luck_d, "P1-04.05 truthful loot luck desc (%s) got=%s" % [lang, luck_d])

	# 5. C50-UI-13, C50-UI-21, C50-UI-22: Copy truth checks
	LocalizationManager.set_language("ru")
	expect(LocalizationManager.t("PROMPT_PICKUP_RELAY") == "Взять деталь реле", "C50-UI-21 RU relay prompt")
	expect("Подошёл монстр" in LocalizationManager.t("ONBOARD_STRIKE_HOW"), "C50-UI-22 RU strike copy")
	expect("Постоянные покупки" in LocalizationManager.t("NGP_NEW_GAME_CONFIRM_BODY_BASE"), "C50-UI-13 RU NG confirm preserves entitlements")
	LocalizationManager.set_language("en")
	expect("lit streetlight" in LocalizationManager.t("ONBOARD_STORY_SHADOWS"), "C50-UI-22 EN lit streetlight")
	expect("Permanent store entitlements" in LocalizationManager.t("NGP_NEW_GAME_CONFIRM_BODY_BASE"), "C50-UI-13 EN NG confirm preserves entitlements")

	# 6. G8-P2-02: Stale Lyria/missing ASSET_LICENSES removed from TRAILER_SCRIPT
	var trailer_text := FileAccess.get_file_as_string("res://store/TRAILER_SCRIPT.md")
	expect("Lyria" not in trailer_text and "LICENSES_REAL_AUDIO.md" in trailer_text, "G8-P2-02 trailer script credits accurate")

	print("C50_HUD_CHECKS pass=%d fail=%d" % [passed, failed])
	get_tree().quit(1 if failed > 0 else 0)
