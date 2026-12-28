extends RefCounted

const _CartographyScript := preload("res://scripts/systems/cartography.gd")
## Session 22 (the HUD pass, docs/HUD_PLAN.md): what the HUD shows and when. Wired into _closeout_check_runner.gd as `await Rc22Hud.run(self)`;
## CLOSEOUT_ONLY=s22 runs only these. Every state a check touches is put back. The layout check reads every HUD caption in both supported languages at the
## three Text Sizes (the game's UI scales) and holds the corner clusters inside the screen.

const FADE_WAIT_SEC: float = 4.0
const CAPTION_W: float = 174.0  # the width hud_3d.gd gives a caption
const HUD_SCENE := preload("res://scenes/ui/hud_3d.tscn")

static func run(r: Node) -> void:
	r._playing()
	UIManager.close_all_blocking()
	var hud: Node = r._main.get_node_or_null("HUD")
	if hud == null:
		r._ok(false, "HUDP0 the main scene has a HUD")
		return
	_battery_is_segments(r, hud)
	_one_map_in_play(r, hud)
	_map_charts_only_restored_light(r)
	_touch_covers_actions(r, hud)
	_touch_only_buttons(r, hud)
	await _tracker_is_on_screen(r)
	await _trailer_mode_is_clean(r)
	await _rows_are_contextual(r, hud)
	await _prompt_fades(r, hud)
	await _touch_cluster_is_clear(r)
	_joystick_fades_only_its_ring(r)
	_safe_area_slides(r, hud)
	_safe_area_survives_touch_settings(r, hud)
	await _touch_buttons_scale_clear(r)
	await _touch_labels_use_bundled_glyphs(r)
	await _combat_hud_rests(r, hud)
	await _layout_holds(r, hud)
	r._playing()

## TRLR1 alone, for the s23 group of the closeout (the mutation run of tools/qa_sim/s23_mutations.py reads it there).
static func trailer(r: Node) -> void:
	r._playing()
	UIManager.close_all_blocking()
	await _trailer_mode_is_clean(r)
	r._playing()

## HUDP2: the flashlight charge is eight whole segments (a charge of 0.31 lights three) behind seven gaps.
static func _battery_is_segments(r: Node, hud: Node) -> void:
	var whole: bool = is_equal_approx(float(hud.call("_pip_fill", 0.31)), 0.375) and is_equal_approx(float(hud.call("_pip_fill", 0.0)), 0.0) \
		and is_equal_approx(float(hud.call("_pip_fill", 1.0)), 1.0)
	var gaps: int = 0
	for child: Node in hud.get_node("TopLeft/Bat").get_children():
		if child is ColorRect and (child as ColorRect).size.x == 2.0:
			gaps += 1
	var pips := hud.get_node_or_null("TopLeft/Bat/Pips")
	if pips != null and int(pips.get("pips")) == 8:
		gaps = int(pips.get("pips")) - 1
	r._ok(whole and gaps == 7, "HUDP2 the battery is eight whole segments behind seven gaps (0.31 lights 3 of 8: %s, gaps %d)" % [whole, gaps])

## HUDSAFE1: a cut-out slides a corner control and does not resize it: the ammo counter (anchored bottom right) keeps its size and follows the right and bottom insets, the top left corner keeps its size and follows the left and top insets, and the opposite inset puts every edge back.
static func _safe_area_slides(r: Node, hud: Node) -> void:
	var ammo := hud.get_node_or_null("AmmoCounter") as Control
	var corner := hud.get_node_or_null("TopLeft") as Control
	if ammo == null or corner == null:
		r._ok(false, "HUDSAFE1 the HUD has an ammo counter and a top left corner")
		return
	var ammo0 := Rect2(ammo.offset_left, ammo.offset_top, ammo.offset_right - ammo.offset_left, ammo.offset_bottom - ammo.offset_top)
	var corner0 := Rect2(corner.offset_left, corner.offset_top, corner.offset_right - corner.offset_left, corner.offset_bottom - corner.offset_top)
	var inset := Vector4(60.0, 20.0, 30.0, 10.0)
	hud.call("_inset_controls", inset)
	var ammo1 := Rect2(ammo.offset_left, ammo.offset_top, ammo.offset_right - ammo.offset_left, ammo.offset_bottom - ammo.offset_top)
	var corner1 := Rect2(corner.offset_left, corner.offset_top, corner.offset_right - corner.offset_left, corner.offset_bottom - corner.offset_top)
	var kept: bool = ammo1.size.is_equal_approx(ammo0.size) and corner1.size.is_equal_approx(corner0.size)
	var moved: bool = ammo1.position.is_equal_approx(ammo0.position - Vector2(inset.z, inset.w)) and corner1.position.is_equal_approx(corner0.position + Vector2(inset.x, inset.y))
	hud.call("_inset_controls", -inset)
	var back: bool = is_equal_approx(ammo.offset_left, ammo0.position.x) and is_equal_approx(ammo.offset_bottom, ammo0.end.y) and is_equal_approx(corner.offset_right, corner0.end.x)
	r._ok(kept and moved and back, "HUDSAFE1 a cut-out slides the corner controls and keeps their size (kept %s, moved %s, put back %s)" % [kept, moved, back])

## Reflowing the action cluster must keep the cut-out margin when size or handedness changes.
static func _safe_area_survives_touch_settings(r: Node, hud: Node) -> void:
	var button := hud.get_node_or_null("BottomRight/BtnAttack") as Control
	if button == null:
		r._ok(false, "HUDSAFE2 the action cluster has an attack button")
		return
	var handed0: bool = bool(SettingsManager.get_setting("one_handed", false))
	var size0: float = float(SettingsManager.get_setting("button_size", 1.0))
	var before: Array[Transform2D] = []
	for left: bool in [false, true, false]:
		SettingsManager.set_setting("one_handed", left)
		for factor: float in [0.7, 1.0, 2.0]:
			SettingsManager.set_button_size(factor)
			hud.call("_apply_button_size")
			before.append(button.get_global_transform())
	var inset := Vector4(60.0, 20.0, 30.0, 10.0)
	hud.call("_inset_controls", inset)
	var bad: Array[String] = []
	var index: int = 0
	for left: bool in [false, true, false]:
		SettingsManager.set_setting("one_handed", left)
		for factor: float in [0.7, 1.0, 2.0]:
			SettingsManager.set_button_size(factor)
			hud.call("_apply_button_size")
			var drawn: Transform2D = button.get_global_transform()
			var expected: Vector2 = before[index].origin + Vector2(inset.x if left else -inset.z, -inset.w)
			var same_scale := drawn.x.is_equal_approx(before[index].x) and drawn.y.is_equal_approx(before[index].y)
			var keeps_margin := drawn.origin.is_equal_approx(expected) and same_scale
			# One-handed controls cap their size to the safe left half. A notch
			# can reduce that cap, so check the actual safe bounds after reflow.
			if left and not same_scale:
				var rect := Rect2(drawn.origin, drawn.basis_xform(button.size))
				var view: Vector2 = hud.get_viewport().get_visible_rect().size
				keeps_margin = rect.position.x >= inset.x and rect.end.x <= view.x * 0.5 \
					and rect.position.y >= inset.y and rect.end.y <= view.y - inset.w \
					and minf(rect.size.x, rect.size.y) >= UiScale.min_touch()
			if not keeps_margin:
				bad.append("left=%s size=%.1f" % [left, factor])
			index += 1
	hud.call("_inset_controls", -inset)
	index = 0
	for left: bool in [false, true, false]:
		SettingsManager.set_setting("one_handed", left)
		for factor: float in [0.7, 1.0, 2.0]:
			SettingsManager.set_button_size(factor)
			hud.call("_apply_button_size")
			if not button.get_global_transform().is_equal_approx(before[index]):
				bad.append("drift left=%s size=%.1f" % [left, factor])
			index += 1
	SettingsManager.set_setting("one_handed", handed0)
	SettingsManager.set_button_size(size0)
	hud.call("_apply_button_size")
	r._ok(bad.is_empty(), "HUDSAFE2 touch resizing and handedness keep the cut-out margin (9 layouts, problems %s)" % [bad])

## HUDP3: one map, and it tracks nothing: the HUD has no radar and UIManager no minimap; the Map is the screen of charted architecture.
static func _one_map_in_play(r: Node, hud: Node) -> void:
	r._playing()
	var no_radar: bool = hud.find_child("Radar*", true, false) == null
	var no_minimap: bool = UIManager.get("_minimap") == null and UIManager.get("_layer").find_child("Minimap", true, false) == null
	var screen: bool = UIManager.SCREENS.get(&"district_map", "") == "res://scripts/ui/district_map.gd"
	r._ok(no_radar and no_minimap and screen, "HUDP3 one map that tracks nothing: no radar (%s), no minimap (%s), the Map opens the charted architecture (%s)" % [no_radar, no_minimap, screen])

## HUDP12: the map charts only what a lit lamp or the flashlight's beam lights (the owner's rules of 2026-11-18).
static func _map_charts_only_restored_light(r: Node) -> void:
	var map := preload("res://scripts/ui/district_map.gd")
	Cartography.reset()
	var fresh: bool = Cartography.charted_cells("suburbs").is_empty()
	# every lamp and the flashlight out: a pass charts nothing, whatever the walk or the wait
	var player := r.get_tree().get_first_node_in_group(&"player")
	var beam := player.get("flashlight") as SpotLight3D if player != null else null
	var beam_on0: bool = beam != null and beam.visible
	if beam != null:
		beam.visible = false
	var held: Array[Node] = []
	for lamp: Node in r.get_tree().get_nodes_in_group(&"streetlights"):
		if bool(lamp.get("_on")):
			lamp.set("_on", false)
			held.append(lamp)
	for i: int in 4:
		Cartography.survey()
	var unlit: bool = Cartography.to_dict()["districts"].values().all(func(cells: Array) -> bool: return cells.is_empty())
	for lamp: Node in held:
		lamp.set("_on", true)
	if beam != null:
		beam.visible = beam_on0
	Cartography.from_dict({"rev": Cartography.LAYOUT_REV, "districts": {"suburbs": [0, 0, -3, 2]}})
	var kept: bool = Cartography.charted_cells("suburbs").has(Vector2i(-3, 2)) and Cartography.to_dict()["districts"]["suburbs"].size() == 4
	Cartography.from_dict({"rev": Cartography.LAYOUT_REV + 1, "districts": {"suburbs": [0, 0]}})
	var other_layout: bool = Cartography.charted_cells("suburbs").is_empty()
	Cartography.from_dict({"rev": Cartography.LAYOUT_REV, "districts": {"suburbs": ["x", 0], "nowhere": [0, 0], "park": [0, 0, 9999, 0]}})
	var forged: bool = Cartography.charted_cells("suburbs").is_empty() and Cartography.charted_cells("nowhere").is_empty() and Cartography.charted_cells("park").size() == 1
	var sb := StreetBuilder.new()
	sb.grid_spacing = 40.0
	var ring: float = 1.5 * sb.grid_spacing + CitySkyline.RING_GAP
	var block: bool = map.is_block(sb, _CartographyScript.cell_of(Vector3(ring + 3.0, 0.0, 0.0))) and not map.is_block(sb, _CartographyScript.cell_of(Vector3(40.0, 0.0, 40.0)))
	sb.free()
	Cartography.reset()
	r._ok(fresh and unlit and kept and other_layout and forged and block,
		"HUDP12 the map: a new game is uncharted (%s), no powered lamp charts nothing (%s), a save keeps its cells (%s), another layout's memory is dropped (%s), forged cells are refused (%s), blocks are told from streets (%s)" % [fresh, unlit, kept, other_layout, forged, block])

## HUDP13: every keyboard action has a visible touch button (the owner's final rules): reload, melee, UV, dodge and the
## inventory join the jump, flashlight, strobe and quick-wheel buttons, inside the screen and clear of each other.
static func _touch_covers_actions(r: Node, hud: Node) -> void:
	var names: Array[String] = ["BtnJump", "BtnFlash", "BtnStrobe", "BtnWheel", "BtnReload", "BtnMelee", "BtnUV", "BtnDodge", "BtnInventory", "BtnWorkbench"]
	var built: bool = hud.get_node_or_null("BottomRight/BtnReload") == null
	if built:
		hud.call("_add_side_buttons", InputService, true)
	var view := Rect2(Vector2.ZERO, r.get_viewport().get_visible_rect().size)
	var rects: Array[Rect2] = []
	var bad: Array[String] = []
	for button_name: String in names:
		var button := hud.get_node_or_null("BottomRight/" + button_name) as Control
		if button == null:
			bad.append(button_name + " missing")
			continue
		var rect := button.get_global_rect()
		if not view.encloses(rect):
			bad.append(button_name + " off the screen")
		for other: Rect2 in rects:
			if other.intersects(rect):
				bad.append(button_name + " overlaps")
		rects.append(rect)
	if built:
		for button_name: String in names:
			var button := hud.get_node_or_null("BottomRight/" + button_name)
			if button != null:
				button.free()
	r._ok(bad.is_empty(), "HUDP13 every action has a touch button inside the screen and apart (%d buttons): %s" % [names.size(), bad])

## HUDP5: the Map and Pause buttons are touch controls; on a keyboard the map has its key and the pause button only rests dim.
static func _touch_only_buttons(r: Node, hud: Node) -> void:
	var legacy := hud.get_node_or_null("MapButton") as Button
	var pause := hud.get_node_or_null("BtnPause") as Button
	var map := r.get_tree().get_first_node_in_group(&"progressive_map")
	var mini_button := map.get("_mini_btn") as Button if map != null else null
	var valid := legacy != null and not legacy.visible and pause != null and pause.visible and mini_button != null and mini_button.is_visible_in_tree()
	if not bool(hud.call("has_touch_ui")):
		valid = valid and is_equal_approx(pause.self_modulate.a, 0.5)
	r._ok(valid, "HUDP5 circular minimap supplies the map control and Pause stays reachable")

## HUDP4: the objective list is on the screen (it was drawn at x = -320), lets every click through, and shows when an objective changes.
static func _tracker_is_on_screen(r: Node) -> void:
	var overlay := UIManager.get("_quest_hud") as Control
	var container := overlay.get("_container") as Control if overlay != null else null
	if container == null or not container.is_visible_in_tree():
		r._ok(false, "HUDP4 the quest tracker shows its list (container %s)" % [container])
		return
	overlay.call("_refresh")
	await r.get_tree().create_timer(0.3).timeout
	var view := Rect2(Vector2.ZERO, r.get_viewport().get_visible_rect().size)
	var inside: bool = view.encloses(container.get_global_rect())
	var through: bool = _lets_clicks_through(container) and overlay.mouse_filter == Control.MOUSE_FILTER_IGNORE
	r._ok(inside and through and container.modulate.a > 0.99,
		"HUDP4 the objective list is on screen (%s, at x %d), lets every click through (%s) and shows when an objective changes (alpha %.2f)" % [inside, container.get_global_rect().position.x, through, container.modulate.a])

## TRLR1: Trailer Mode clears the screen of the objective list, the notice and the toast stack (a store frame holds the world and nothing else), and they are back when it is off.
static func _trailer_mode_is_clean(r: Node) -> void:
	var overlay := UIManager.get("_quest_hud") as Control
	var stack := r.get_tree().root.find_child("ToastStack", true, false) as Control
	# T9: there is one notice queue now (toast_manager.gd), so "the notice is hidden" and
	# "the toast stack is hidden" are the same fact. What the check has to prove is that the
	# reason still reaches that one queue while the stack is muted, and that both come back.
	var seen: Array = []
	var on_toast := func(text: String, _kind: String) -> void: seen.append(text)
	EventBus.toast_requested.connect(on_toast)
	SettingsManager.set_setting("trailer_mode", true)
	UIManager.show_notification("TRLR1")
	await r.get_tree().process_frame
	var list_hidden: bool = overlay != null and not overlay.is_visible_in_tree()
	var stack_hidden: bool = stack != null and not stack.is_visible_in_tree()
	var queued: bool = seen.has("TRLR1")
	SettingsManager.set_setting("trailer_mode", false)
	await r.get_tree().process_frame
	var back: bool = overlay != null and overlay.visible and stack != null and stack.visible
	EventBus.toast_requested.disconnect(on_toast)
	r._ok(list_hidden and stack_hidden and queued and back, "TRLR1 Trailer Mode hides the objective list (%s) and the one toast stack (%s) while the notice still reaches the queue (%s), and they are back with it off (%s)" % [list_hidden, stack_hidden, queued, back])

static func _lets_clicks_through(node: Node) -> bool:
	if node is Control and (node as Control).mouse_filter != Control.MOUSE_FILTER_IGNORE:
		return false
	for child: Node in node.get_children():
		if not _lets_clicks_through(child):
			return false
	return true

## HUDP1: health and stamina show while they matter and are gone at rest: they fade after full health and full stamina, wake on a hit, and hold a
## moment once whole. (The noise and visibility rows follow the player's own state and are read in the frames, not here.)
static func _rows_are_contextual(r: Node, hud: Node) -> void:
	var hp_row := hud.get_node("TopLeft/HP") as Control
	var stam_row := hud.get_node("TopLeft/Stam") as Control
	EventBus.player_health_changed.emit(1.0)
	EventBus.player_stamina_changed.emit(1.0)
	await r.get_tree().create_timer(FADE_WAIT_SEC).timeout
	var rest: bool = hp_row.modulate.a < 0.01 and stam_row.modulate.a < 0.01
	var rest_alphas: String = "%.2f, %.2f" % [hp_row.modulate.a, stam_row.modulate.a]
	EventBus.player_health_changed.emit(0.5)
	EventBus.player_stamina_changed.emit(0.4)
	await r.get_tree().create_timer(0.4).timeout
	var woke: bool = hp_row.modulate.a > 0.99 and stam_row.modulate.a > 0.99
	var woke_alphas: String = "%.2f, %.2f" % [hp_row.modulate.a, stam_row.modulate.a]
	EventBus.player_health_changed.emit(1.0)
	EventBus.player_stamina_changed.emit(1.0)
	await r.get_tree().create_timer(0.2).timeout
	var holds: bool = hp_row.modulate.a > 0.99
	r._ok(rest and woke and holds, "HUDP1 the health and stamina rows rest faded (alpha %s), wake on a hit (%s) and hold a moment after the value is whole (%s)" % [rest_alphas, woke_alphas, holds])

## HUDP8: the interact prompt fades in when something is in reach, and out (still there, part way, then hidden) when it is not.
static func _prompt_fades(r: Node, hud: Node) -> void:
	var prompt := hud.get("prompt") as Label
	EventBus.interact_prompt_changed.emit("Open")
	EventBus.player_interact_available.emit(true)
	await r.get_tree().create_timer(0.35).timeout
	var shown: bool = prompt.visible and prompt.self_modulate.a > 0.99
	EventBus.player_interact_available.emit(false)
	await r.get_tree().create_timer(0.1).timeout
	var leaving: bool = prompt.visible and prompt.self_modulate.a < 0.99
	await r.get_tree().create_timer(0.4).timeout
	r._ok(shown and leaving and not prompt.visible, "HUDP8 the interact prompt fades in (%s), is part way out after 0.1 s (%s, alpha %.2f) and hidden after 0.5 s (%s)" % [shown, leaving, prompt.self_modulate.a, not prompt.visible])

## HUDP9: the four touch action buttons sit inside the screen and do not overlap (the cluster's offsets were laid out from a corner it was not anchored
## at: Attack and Stealth overlapped and the side buttons sat on them). A HUD built for the check shows the touch clusters the desktop HUD hides.
static func _touch_cluster_is_clear(r: Node) -> void:
	var hud := HUD_SCENE.instantiate()
	r.get_tree().root.add_child(hud)
	(hud.get_node("BottomRight") as Control).visible = true
	await r.get_tree().process_frame
	await r.get_tree().process_frame
	var view := Rect2(Vector2.ZERO, r.get_viewport().get_visible_rect().size)
	var rects: Array[Rect2] = []
	for path: String in ["BottomRight/BtnAttack", "BottomRight/BtnSprint", "BottomRight/BtnStealth", "BottomRight/BtnInteract"]:
		rects.append((hud.get_node(path) as Control).get_global_rect())
	var clear: bool = true
	for i: int in rects.size():
		clear = clear and view.encloses(rects[i])
		for j: int in range(i + 1, rects.size()):
			clear = clear and not rects[i].intersects(rects[j])
	hud.queue_free()
	r._ok(clear, "HUDP9 the touch action buttons are on screen and clear of each other (%s)" % [rects])

## HUDP10: the joystick fades only the ring it sits in. The first-run calibration dialog hosts one in a container, which must keep its alpha while
## the thumb goes down and after it lifts (the dialog was left at the ring's rest alpha). Read that alpha from the shipped control rather than
## pinning a literal: the touch-contrast pass raised REST_ALPHA from 0.55 to 0.8, and a pinned literal silently went stale.
static func _joystick_fades_only_its_ring(r: Node) -> void:
	var joystick_script: GDScript = load("res://scripts/ui/virtual_joystick.gd")
	var rest_alpha: float = float(joystick_script.get_script_constant_map().get("REST_ALPHA", -1.0))
	var container := VBoxContainer.new()
	var ring := Panel.new()
	r.add_child(container)
	r.add_child(ring)
	ring.modulate.a = rest_alpha  # the alpha the HUD rests its ring at
	var joysticks: Array[Control] = []
	for host: Control in [container, ring]:
		var joystick := Control.new()
		joystick.set_script(joystick_script)
		joystick.size = Vector2(160.0, 160.0)
		host.add_child(joystick)
		joysticks.append(joystick)
	var touch := InputEventScreenTouch.new()
	touch.position = Vector2(80.0, 80.0)
	touch.pressed = true
	for joystick: Control in joysticks:
		joystick.call("_gui_input", touch)
		joystick.call("_process", 0.016)
	var going_down: float = container.modulate.a
	for joystick: Control in joysticks:
		joystick.call("_process", 0.2)
	var ring_down: float = ring.modulate.a
	touch.pressed = false
	for joystick: Control in joysticks:
		joystick.call("_gui_input", touch)
		joystick.call("_process", 0.2)
	var kept: bool = is_equal_approx(going_down, 1.0) and is_equal_approx(container.modulate.a, 1.0)
	var ring_wakes: bool = rest_alpha > 0.0 and rest_alpha < 1.0 and ring_down > 0.99 and is_equal_approx(ring.modulate.a, rest_alpha)
	container.queue_free()
	ring.queue_free()
	r._ok(kept and ring_wakes, "HUDP10 the joystick fades only its ring: a container keeps alpha 1 as the thumb goes down (%.2f) and lifts (%.2f), the ring goes full (%.2f) and rests (%.2f, shipped REST_ALPHA %.2f)" % [going_down, container.modulate.a, ring_down, ring.modulate.a, rest_alpha])

## HUDP11 covers the equipped-weapon arc, the hotbar, joystick, safe inset and target floors on seven landscape screens.
static func _touch_buttons_scale_clear(r: Node) -> void:
	var emulate0: bool = Input.emulate_touch_from_mouse
	var size0: float = float(SettingsManager.get_setting("button_size", 1.0))
	var layout0: int = int(SettingsManager.get_setting("hud_layout", 0))
	Input.emulate_touch_from_mouse = true
	SettingsManager.set_hud_layout(1)  # Expanded arc verifies full BtnSprint clearance; MINIMAL hides it at idle (C50-UI-26).
	var bad: Array[String] = []
	var checked := 0
	var sizes: Array[Vector2i] = [Vector2i(1280,720), Vector2i(1440,720), Vector2i(1560,720), Vector2i(2400,1080), Vector2i(1600,720), Vector2i(1680,720), Vector2i(1280,800)]
	for screen: Vector2i in sizes:
		var viewport := SubViewport.new()
		viewport.size = screen
		r.add_child(viewport)
		var hud := HUD_SCENE.instantiate()
		viewport.add_child(hud)
		await r.get_tree().process_frame
		await r.get_tree().process_frame
		if screen == Vector2i(1560,720):
			hud.call("_inset_controls", Vector4(44, 0, 24, 16))
		for factor: float in [0.8, 1.0, 1.5]:
			SettingsManager.set_button_size(factor)
			await r.get_tree().process_frame
			var attack := hud.get_node("BottomRight/BtnAttack") as Control
			attack.show()  # The equipped-weapon case is the largest live arc.
			hud.call("_apply_button_size")
			var rects: Dictionary = {}
			for name_: String in ["BtnAttack", "BtnSprint", "BtnStealth", "BtnInteract", "BtnFlash", "BtnInventory"]:
				var button := hud.find_child(name_, true, false) as Control
				if button == null or not button.is_visible_in_tree():
					bad.append(name_ + " missing")
					continue
				var rect := button.get_global_rect()
				var floor_px := 72.0 if name_ == "BtnInteract" else 56.0
				if minf(rect.size.x, rect.size.y) < floor_px:
					bad.append(name_ + " undersized")
				rects[name_] = rect
			for path: String in ["BottomLeft", "BottomCenter", "StatusBacking"]:
				var control := hud.get_node(path) as Control
				rects[path] = control.get_global_rect()
			for hidden: String in PubgTouchArcLayout.HIDDEN_CLUTTER:
				var control := hud.find_child(hidden, true, false) as Control
				if control != null and control.visible:
					bad.append(hidden + " visible")
			var names: Array = rects.keys()
			for i: int in names.size():
				if not Rect2(Vector2.ZERO, Vector2(screen)).encloses(rects[names[i]]):
					bad.append("%s outside %s at %.1f" % [names[i], screen, factor])
				for j: int in range(i + 1, names.size()):
					if (rects[names[i]] as Rect2).intersects(rects[names[j]]):
						bad.append("%s over %s at %s %.1f" % [names[i], names[j], screen, factor])
			checked += 1
		viewport.queue_free()
		await r.get_tree().process_frame
	Input.emulate_touch_from_mouse = emulate0
	SettingsManager.set_button_size(size0)
	SettingsManager.set_hud_layout(layout0)
	r._ok(checked == 21 and bad.is_empty(), "HUDP11 seven screens and three Button Sizes keep the arc, dock, joystick and stats clear (%d layouts, problems %s)" % [checked, bad.slice(0, 8)])

## Live language changes must refresh the side captions; action symbols must be supplied by the bundled font or a texture.
static func _touch_labels_use_bundled_glyphs(r: Node) -> void:
	var language0: String = LocalizationManager.current_lang
	var hud := HUD_SCENE.instantiate()
	r.get_tree().root.add_child(hud)
	await r.get_tree().process_frame
	if hud.get_node_or_null("BottomRight/BtnReload") == null:
		hud.call("_add_side_buttons", InputService, true)
	var captions := {"BtnSprint": "HUD_SPRINT", "BtnStealth": "HUD_STEALTH", "BtnStrobe": "TOUCH_STROBE", "BtnMelee": "TOUCH_MELEE", "BtnUV": "TOUCH_UV", "BtnWorkbench": "TOUCH_CRAFT"}
	var bad: Array[String] = []
	var checked: int = 0
	for language: String in ["en", "ru"]:
		LocalizationManager.set_language(language)
		await r.get_tree().process_frame
		if LocalizationManager.current_lang != language:
			bad.append("requested language was not selected: " + language)
		for button_name: String in ["BtnAttack", "BtnSprint", "BtnStealth", "BtnInteract", "BtnJump", "BtnFlash", "BtnStrobe", "BtnWheel", "BtnReload", "BtnMelee", "BtnUV", "BtnDodge", "BtnInventory", "BtnWorkbench"]:
			var button := hud.get_node("BottomRight/" + button_name) as Button
			checked += 1
			if button.text.is_empty() and button.icon == null:
				bad.append(language + " " + button_name + " has no visible label")
			if captions.has(button_name) and button.text != LocalizationManager.t(captions[button_name]):
				bad.append(language + " " + button_name + " stale caption: " + button.text)
			var font := button.get_theme_font("font")
			for index: int in button.text.length():
				if not font.has_char(button.text.unicode_at(index)):
					bad.append(language + " " + button_name + " missing glyph: " + button.text[index])
	LocalizationManager.set_language(language0)
	hud.queue_free()
	await r.get_tree().process_frame
	r._ok(checked == 28 and bad.is_empty(), "HUDP15 all fourteen touch controls use supported EN/RU captions and bundled glyphs on a live language change (%d checked): %s" % [checked, bad])

## HUDP7: the crosshair rests faded, wakes on a shot and fades five seconds after it.
static func _combat_hud_rests(r: Node, hud: Node) -> void:
	var crosshair := hud.get("_crosshair") as Control
	EventBus.crosshair_state_changed.emit(&"default")
	await r.get_tree().create_timer(0.4).timeout
	var woke: bool = crosshair.self_modulate.a > 0.99
	await r.get_tree().create_timer(5.8).timeout
	var rest: bool = crosshair.self_modulate.a < 0.01
	r._ok(woke and rest, "HUDP7 the crosshair wakes on a shot (%s) and is faded 6 s later (%s, alpha %.2f)" % [woke, rest, crosshair.self_modulate.a])

## HUDP6: every HUD caption fits its label in every supported language at the three Text Sizes, and the corner clusters stay on the screen.
static func _layout_holds(r: Node, hud: Node) -> void:
	var lang0: String = LocalizationManager.current_lang
	var size0: int = int(SettingsManager.get_setting("text_size", 1))
	var bad: Array[String] = []
	var checked: int = 0
	for lang: String in LocalizationManager.LANG_NAMES.keys():
		for size_idx: int in [0, 1, 2]:
			LocalizationManager.set_language(lang)
			SettingsManager.set_text_size(size_idx)
			await r.get_tree().process_frame
			await r.get_tree().process_frame
			var view := Rect2(Vector2.ZERO, r.get_viewport().get_visible_rect().size)
			for name_: String in ["_bat_caption", "_hp_caption", "_stam_caption", "noise_caption", "vis_caption"]:
				var label := hud.get(name_) as Label
				if label == null or label.get_minimum_size().x > CAPTION_W:  # a Label grows to its text, so the designed width is the bound
					bad.append("%s/%d %s %s" % [lang, size_idx, name_, label.get_minimum_size().x if label != null else -1.0])
			for path: String in ["TopLeft", "TopRight", "BottomCenter"]:
				var cluster := hud.get_node_or_null(path) as Control
				if cluster == null or not view.encloses(cluster.get_global_rect()):
					bad.append("%s/%d %s outside the screen" % [lang, size_idx, path])
			checked += 1
	LocalizationManager.set_language(lang0)
	SettingsManager.set_text_size(size0)
	r._ok(bad.is_empty() and checked == LocalizationManager.SUPPORTED.size() * 3, "HUDP6 the HUD holds in %d language and Text Size pairs: every caption fits its label, the corners stay on screen (%s)" % [checked, bad.slice(0, 4)])
