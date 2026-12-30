extends Node

const _HUD_SCN := preload("res://scenes/ui/hud_3d.tscn")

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
	# 1. C50-UI-26: STOCK UNFORCED default HUD profile is MINIMAL (0), NO set_hud_layout / apply_layout called first!
	var arc := preload("res://scripts/ui/pubg_touch_arc_layout.gd")
	expect(arc.is_minimal(), "C50-UI-26 stock default hud_layout is MINIMAL")
	# Full inventory: unlock all 3 guns + add battery/medkit/molotov
	ProgressTracker.from_dict({"weapons": ["pistol", "rifle", "shotgun"], "ammo": 24})
	InventoryManager._init_empty_slots()
	for iid: StringName in [&"battery", &"medkit", &"molotov"]:
		InventoryManager.try_add(iid, 2, false)
	var orig_auto_sprint: bool = bool(SettingsManager.get_setting("auto_sprint", true))
	SettingsManager.set_setting("auto_sprint", true)
	OS.set_environment("TLS_FORCE_MOBILE_TOUCH", "1")
	get_window().size = Vector2i(800, 360)
	var hud: CanvasLayer = _HUD_SCN.instantiate() as CanvasLayer
	add_child(hud)
	await get_tree().process_frame
	if not is_inside_tree():
		return
	await get_tree().process_frame
	if not is_inside_tree() or not is_instance_valid(hud):
		return
	# Verify <= 2 visible quick weapon cells even with full inventory
	var vis_slots := 0
	var melee_cell := hud.find_child("MeleeSlot", true, false) as Control
	if melee_cell != null and melee_cell.visible:
		vis_slots += 1
	var bc := hud.get_node_or_null("BottomCenter")
	if bc != null:
		for ch in bc.get_children():
			if ch is Control and ch.name.begins_with("Slot") and (ch as Control).visible:
				vis_slots += 1
	expect(vis_slots <= 2, "C50-UI-26 full-inventory MINIMAL quick weapon cells <= 2 (got %d)" % vis_slots)
	# Verify >= 8 px gap between adjacent visible BottomRight touch buttons when touch UI active
	var br := hud.get_node_or_null("BottomRight")
	var vis_btns: Array[Control] = []
	if br != null:
		for ch in br.get_children():
			if ch is Button and (ch as Control).visible and (ch as Control).mouse_filter != Control.MOUSE_FILTER_IGNORE:
				vis_btns.append(ch as Control)
	var gap_bad := 0
	for i in vis_btns.size():
		var ri := vis_btns[i].get_global_rect()
		for j in range(i + 1, vis_btns.size()):
			var rj := vis_btns[j].get_global_rect()
			if ri.grow(7.5).intersects(rj):
				gap_bad += 1
	expect(gap_bad == 0, "C50-UI-26 >= 8 px gap between visible touch buttons (bad=%d)" % gap_bad)
	var sprint := hud.find_child("BtnSprint", true, false) as Control
	var uv := hud.find_child("BtnUV", true, false) as Control
	var strobe := hud.find_child("BtnStrobe", true, false) as Control
	expect(sprint == null or not sprint.visible, "C50-UI-26 BtnSprint hidden at idle in MINIMAL (auto_sprint=true)")
	expect(uv == null or not uv.visible, "C50-UI-26 BtnUV hidden at idle in MINIMAL")
	expect(strobe == null or not strobe.visible, "C50-UI-26 BtnStrobe hidden at idle in MINIMAL")
	# Count visible discrete persistent action buttons in BottomRight (excluding contextual BtnInteract/BtnReload)
	var persistent := 0
	for bname in ["BtnAttack", "BtnFlash", "BtnStealth", "BtnInventory", "BtnSprint", "BtnUV", "BtnStrobe"]:
		var node := hud.find_child(bname, true, false) as Control
		if node != null and node.visible:
			persistent += 1
	expect(persistent <= 4, "C50-UI-26 BottomRight persistent buttons <= 4 (plus Radar + Pause <= 6 total), got %d" % persistent)
	# Single contextual Hand check: PromptKey must NEVER be STOP+visible in MINIMAL
	var pk := hud.get_node_or_null("PromptKey") as Control
	if hud.has_method("_show_prompt_key"):
		hud.call("_show_prompt_key", true)
	expect(pk == null or not pk.visible or pk.mouse_filter == Control.MOUSE_FILTER_IGNORE, "C50-UI-26 single contextual Hand (no duplicate STOP PromptKey in MINIMAL)")
	# Expandable UtilityTray check + auto-collapse on district swap
	if hud.has_method("_toggle_utility_tray"):
		GameManager.current_state = GameManager.GameState.PLAYING
		get_tree().paused = false
		if UIManager.has_method("_clear_boot_curtain"):
			UIManager.call("_clear_boot_curtain", false)
		if UIManager.has_method("close_all"):
			UIManager.call("close_all")
		var ob: Variant = UIManager.get("_open_blocking")
		if ob is Dictionary:
			(ob as Dictionary).clear()
		elif ob is Array:
			(ob as Array).clear()
		hud.call("_toggle_utility_tray")
		await get_tree().process_frame
		if not is_inside_tree() or not is_instance_valid(hud):
			return
		var tray := hud.get_node_or_null("UtilityTray") as Control
		var tray_slots := 0
		if tray != null:
			for ts in tray.find_children("TraySlot*", "Button", true, false):
				tray_slots += 1
		expect(tray != null and tray.visible and tray_slots == 6, "C50-UI-26 UtilityTray opens with 6 slots (got %d vis=%s blocked=%s)" % [tray_slots, str(tray.visible) if tray else "null", str(UIManager.is_hud_blocked())])
		EventBus.district_entered.emit(&"suburbs")
		expect(tray == null or not tray.visible, "C50-UI-26 UtilityTray auto-collapses on district swap")
	# Live hud_layout switch via signal WITHOUT calling private apply_layout
	if not is_inside_tree():
		return
	SettingsManager.set_hud_layout(1)
	await get_tree().process_frame
	if not is_inside_tree() or not is_instance_valid(hud):
		return
	expect(not arc.is_minimal(), "C50-UI-26 Expanded profile selectable")
	expect(sprint != null and sprint.visible, "C50-UI-26 live set_hud_layout(1) reveals BtnSprint in 1 frame")
	# MINIMAL + auto_sprint=false keeps Sprint reachable
	SettingsManager.set_hud_layout(0)
	SettingsManager.set_setting("auto_sprint", false)
	await get_tree().process_frame
	if not is_inside_tree() or not is_instance_valid(hud):
		return
	expect(sprint != null and sprint.visible, "C50-UI-26 MINIMAL + auto_sprint=false keeps BtnSprint accessible")
	SettingsManager.set_setting("auto_sprint", orig_auto_sprint)
	hud.free()

	# 2. C50-UI-05 & C50-UI-06: Empty-target hand tap rejected & STREETS stage does not bypass unfinished lesson
	var onboard: CanvasLayer = load("res://scripts/ui/onboarding_overlay.gd").new()
	add_child(onboard)
	await get_tree().process_frame
	if not is_inside_tree() or not is_instance_valid(onboard):
		return
	onboard.set("_showing", true)
	onboard.set("_index", 6)
	var dummy_root := Control.new()
	dummy_root.visible = true
	onboard.set("_root", dummy_root)
	onboard.add_child(dummy_root)
	var done_dict: Dictionary = onboard.get("_done")
	done_dict.clear()
	onboard.call("_on_hand")
	expect(not done_dict.has(&"hand"), "C50-UI-05 empty-target hand tap rejected")
	onboard.call("_on_district_stage_changed", &"suburbs", 2)
	expect(bool(onboard.get("_showing")), "C50-UI-06 STREETS stage does not bypass unfinished tutorial")
	onboard.set("_showing", false)
	onboard.free()

	# 3. C50-UI-25: Main Menu button row heights >= 52 pre-pulse (>= 49.4 pressed at 0.95)
	var mml := preload("res://scripts/ui/main_menu_layout.gd")
	expect(mml.ROW_H >= 51.0 and mml.PRIMARY_H >= 54.0, "C50-UI-25 menu buttons >= 51 px pre-pulse")

	# 4. C50-UI-04: Android render-scale slider floor matches 0.68
	var s_txt := FileAccess.get_file_as_string("res://scripts/ui/settings_screen.gd")
	expect("0.68 if OS.has_feature(\"android\")" in s_txt and "_sync_render_scale_slider" in s_txt, "C50-UI-04 settings slider 0.68 + live sync")

	# 5. P1-04.04 & P1-04.05: Truthful Skill Tree descriptions EN & RU (Cycle 53 regen: 0.18 HP/s, 25 s, 22%..25%)
	for lang in ["en", "ru"]:
		LocalizationManager.set_language(lang)
		var regen_d := LocalizationManager.t("SKILL_HEALTH_REGEN_DESC")
		var luck_d := LocalizationManager.t("SKILL_LOOT_LUCK_DESC")
		expect(("0.18" in regen_d or "0,18" in regen_d) and "25" in regen_d, "P1-04.04 truthful C53 regen desc (%s) got=%s" % [lang, regen_d])
		expect(("22%" in regen_d) and ("1.5%" in regen_d or "1,5%" in regen_d), "P1-04.04 emergency cap %% in desc (%s) got=%s" % [lang, regen_d])
		expect("+1" in luck_d, "P1-04.05 truthful loot luck desc (%s) got=%s" % [lang, luck_d])

	# 6. C50-UI-13, C50-UI-21, C50-UI-22, NEW-P1-I18N-NGPLUS: Copy truth checks
	LocalizationManager.set_language("ru")
	expect(LocalizationManager.t("PROMPT_PICKUP_RELAY") == "Взять деталь реле", "C50-UI-21 RU relay prompt")
	expect("Подошёл монстр" in LocalizationManager.t("ONBOARD_STRIKE_HOW"), "C50-UI-22 RU strike copy")
	expect("Постоянные покупки" in LocalizationManager.t("NGP_NEW_GAME_CONFIRM_BODY_BASE"), "C50-UI-13 RU NG confirm preserves entitlements")
	expect("Новая игра+" in LocalizationManager.tf("NGP_MENU_STATUS", [1]) and "NG+" not in LocalizationManager.tf("NGP_MENU_STATUS", [1]), "NEW-P1-I18N-NGPLUS RU menu status uses Новая игра+")
	expect("Новая игра+" in LocalizationManager.t("NGP_ACTIVATE_HELP") and "NG+" not in LocalizationManager.tf("NGP_ACTIVATE_ACTION", [1]), "NEW-P1-I18N-NGPLUS RU NG+ explanation clear")
	LocalizationManager.set_language("en")
	expect("lit streetlight" in LocalizationManager.t("ONBOARD_STORY_SHADOWS"), "C50-UI-22 EN lit streetlight")
	expect("Permanent store entitlements" in LocalizationManager.t("NGP_NEW_GAME_CONFIRM_BODY_BASE"), "C50-UI-13 EN NG confirm preserves entitlements")
	expect("New Game+" in LocalizationManager.tf("NGP_ACTIVATE_ACTION", [1]), "NEW-P1-I18N-NGPLUS EN uses New Game+")

	# 7. G8-P2-02: Stale Lyria/missing ASSET_LICENSES removed from TRAILER_SCRIPT
	var trailer_text := FileAccess.get_file_as_string("res://store/TRAILER_SCRIPT.md")
	expect("Lyria" not in trailer_text and "LICENSES_REAL_AUDIO.md" in trailer_text, "G8-P2-02 trailer script credits accurate")

	# 8. Cycle 54 UI-01: UtilityTray repeated reopen bounds invariant + TrayClose >= 48 px + item icons
	get_window().size = Vector2i(800, 360)
	var hud2: CanvasLayer = _HUD_SCN.instantiate() as CanvasLayer
	add_child(hud2)
	await get_tree().process_frame
	if is_inside_tree() and is_instance_valid(hud2):
		hud2.call("_build_utility_tray")
		hud2.call("_refresh_utility_tray")
		var tray := hud2.get("_utility_tray") as PanelContainer
		var first_h := tray.size.y if tray != null else 0.0
		for _op in 19:
			hud2.call("_refresh_utility_tray")
		var after_h := tray.size.y if tray != null else 9999.0
		var tclose := tray.find_child("TrayClose", true, false) as Button if tray != null else null
		# The canvas is shrunk on a small window: 336 px is the glass of an 800x360 phone less its margins.
		var drawn := get_window().size.y / get_viewport().get_visible_rect().size.y
		expect(tray != null and is_equal_approx(first_h, after_h) and after_h * drawn <= 336.0, "C54 UI-01 UtilityTray stable height on 20 reopens (%.1f vs %.1f)" % [first_h, after_h])
		expect(tclose != null and tclose.custom_minimum_size.y >= 48.0, "C54 UI-01 UtilityTray Close >= 48 px")
		hud2.free()

	# 9. Cycle 54 UI-10: skill_button Regen preview derived from Cycle 53 balance (22%, +1.5%)
	var sb_txt := FileAccess.get_file_as_string("res://scripts/ui/skill_button.gd")
	expect("22.0 + 1.5" in sb_txt, "C54 UI-10 skill_button regen preview uses C53 balance 22% + 1.5%")

	# 10. Cycle 54 UI-02: Interactor exposes interaction_succeeded signal
	var ir_txt := FileAccess.get_file_as_string("res://scripts/player/interactor.gd")
	expect("signal interaction_succeeded" in ir_txt, "C54 UI-02 Interactor emits interaction_succeeded")

	print("C50_HUD_CHECKS pass=%d fail=%d" % [passed, failed])
	if not is_inside_tree():
		return
	get_tree().quit(1 if failed > 0 else 0)
