extends Node

signal step_completed(step_id: String)
signal tutorial_completed()

const STEPS: Array = [
	{
		"id": "wake_up",
		"trigger": "auto",
		"text_key": "TUT_WAKE_UP",
		"position": Vector2(0, -200),
		"duration": 5.0
	},
	{
		"id": "flashlight",
		"trigger": "action",
		"action": "flashlight_toggle",
		"text_key": "TUT_FLASHLIGHT",
		"position": Vector2(0, -200),
		"duration": 0.0
	},
	{
		"id": "move",
		"trigger": "action",
		"action": "move",
		"text_key": "TUT_MOVE",
		"position": Vector2(0, -200),
		"duration": 0.0
	},
	{
		"id": "pickup",
		"trigger": "action",
		"action": "interact",
		"text_key": "TUT_PICKUP",
		"position": Vector2(0, -200),
		"duration": 0.0
	},
	{
		"id": "generator",
		"trigger": "area",
		"area_name": "GenTrigger",
		"text_key": "TUT_GENERATOR",
		"position": Vector2(0, -200),
		"duration": 0.0
	},
	{
		"id": "crouch",
		"trigger": "action",
		"action": "stealth",
		"text_key": "TUT_CROUCH",
		"position": Vector2(0, -200),
		"duration": 0.0
	},
	{
		"id": "dodge",
		"trigger": "action",
		"action": "dodge",
		"text_key": "TUT_DODGE",
		"position": Vector2(0, -200),
		"duration": 0.0
	},
	{
		"id": "attack",
		"trigger": "action",
		"action": "attack",
		"text_key": "TUT_ATTACK",
		"position": Vector2(0, -200),
		"duration": 0.0
	},
	{
		"id": "inventory",
		"trigger": "action",
		"action": "inventory_toggle",
		"text_key": "TUT_INVENTORY",
		"position": Vector2(0, -200),
		"duration": 0.0
	},
	# Квест q_secrets_1 («найди 1 секрет») активен с самого старта, но об
	# этом игроку не говорил никто: обучение ни разу не упоминало журнал, и
	# повода открыть тот экран не было. Без этой подсказки все 26 секретов
	# оставались фичей, про которую игрок не знает.
	{
		"id": "journal",
		"trigger": "auto",
		"text_key": "TUT_JOURNAL",
		"position": Vector2(0, -200),
		"duration": 5.0
	},
	{
		"id": "complete",
		"trigger": "auto",
		"text_key": "TUT_COMPLETE",
		"position": Vector2(0, -200),
		"duration": 3.0
	}
]

var _current_step: int = 0
var _hint_panel: Control = null
var resuming := false
var _step_timer: float = 0.0
var _completed_steps: Array = []
var _tutorial_active: bool = false
var _waiting_for_action: bool = false
var _skip_btn: Button

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	_load_progress()
	# Static audit 2026-09-08: "Skip" text on this permanent overlay was
	# set once and never retranslated.
	LocalizationManager.language_changed.connect(func(_l: String) -> void:
		_skip_btn.text = LocalizationManager.t("UI_SKIP")
		_set_hint_text())

	EventBus.game_started.connect(_on_game_started)
	EventBus.district_stage_changed.connect(_on_district_stage_changed)
	InputService.attack_requested.connect(_on_attack)
	InputService.dodge_requested.connect(_on_dodge)
	InputService.flashlight_requested.connect(_on_flashlight)
	InputService.interact_requested.connect(_on_interact)
	# v10 N066: an item is picked up by walking over it, which sends no interact: the hint "Pick up what you find" waited for a key
	EventBus.item_picked_up.connect(func(_id: StringName, _n: int) -> void: _check_action("interact"))

func _build_ui() -> void:
	_hint_panel = Control.new()
	_hint_panel.name = "TutorialHint"
	_hint_panel.process_mode = Node.PROCESS_MODE_ALWAYS
	_hint_panel.visible = false
	# Assigning `anchors_preset` only stores the enum - it never applied any
	# anchors/offsets, so this zero-size panel sat at (0,0) and the hint box
	# collapsed onto the HUD's HP/stamina/battery bars (seen in every
	# docs/stills/tzverify frame). set_anchors_preset() actually lays it out.
	_hint_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var bg := PanelContainer.new()
	bg.name = "HintBox"
	bg.custom_minimum_size = Vector2(500, 120)
	bg.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bg.offset_left = -250.0
	bg.offset_right = 250.0
	bg.offset_top = -200.0
	bg.offset_bottom = -80.0
	bg.theme = CraftThemeBridge.build()
	bg.add_theme_stylebox_override("panel", UnslopThemeStyler.finish_box(_make_stylebox(), UnslopThemeStyler.Finish.CARD))
	_hint_panel.add_child(bg)

	# PanelContainer stacks every direct child on top of each other - the
	# label and the Skip button need a VBox to sit one above the other.
	var box := VBoxContainer.new()
	bg.add_child(box)

	var lbl := Label.new()
	lbl.name = "HintText"
	lbl.add_theme_color_override("font_color", UnslopThemeStyler.INK)
	lbl.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
	lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 18)
	box.add_child(lbl)

	_skip_btn = Button.new()
	_skip_btn.name = "SkipButton"
	_skip_btn.text = LocalizationManager.t("UI_SKIP")
	_skip_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	_skip_btn.custom_minimum_size = Vector2(UiScale.min_touch() * 2.0, UiScale.min_touch())
	_skip_btn.pressed.connect(_skip_tutorial)
	box.add_child(_skip_btn)

	add_child(_hint_panel)
	_place_hint()
	if not get_viewport().size_changed.is_connected(_place_hint):
		get_viewport().size_changed.connect(_place_hint)

## The hint sits centred and at most 540 px wide, and always clears the backpack
## by 36 px: the box used to hang at a fixed 80 px and land on the touch cluster.
func _place_hint() -> void:
	if not is_instance_valid(_hint_panel):
		return
	var box := _hint_panel.get_node_or_null("HintBox") as Control
	if box == null:
		return
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var width: float = minf(540.0, maxf(320.0, vp.x - 48.0))
	box.custom_minimum_size = Vector2(width, 120.0)
	box.offset_left = -width * 0.5
	box.offset_right = width * 0.5
	var inset := UiScale.insets(vp)
	var clearance := inset.w + (172.0 if preload("res://scripts/ui/hud_touch_layout.gd").is_mobile() else 96.0)
	var bag := get_tree().root.find_child("BtnInventory", true, false) as Control
	if bag != null and bag.is_visible_in_tree():
		var bag_top: float = bag.get_global_rect().position.y
		clearance = maxf(clearance, vp.y - bag_top + 36.0)
	box.offset_bottom = -clearance
	box.offset_top = -clearance - maxf(120.0, box.get_combined_minimum_size().y)

func _make_stylebox() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.05, 0.07, 0.95)
	sb.border_color = Color(0.788, 0.635, 0.290)
	sb.border_width_left = 2
	sb.border_width_right = 2
	sb.border_width_top = 2
	sb.border_width_bottom = 2
	sb.corner_radius_top_left = 0
	sb.corner_radius_top_right = 0
	sb.corner_radius_bottom_left = 0
	sb.corner_radius_bottom_right = 0
	return sb

func _load_progress() -> void:
	if not FileAccess.file_exists("user://tutorial.cfg"):
		return
	var f = FileAccess.open("user://tutorial.cfg", FileAccess.READ)
	if f:
		var data = JSON.parse_string(f.get_as_text())
		if data:
			_completed_steps = data.get("completed", [])

func _save_progress() -> void:
	var f = FileAccess.open("user://tutorial.cfg", FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"completed": _completed_steps}))

func _can_present() -> bool:
	# Onboarding owns the pause while its cards are visible. The menu also
	# starts a run before the new scene (and its touch controls) exists.
	return not get_tree().paused and not UIManager.is_hud_blocked() \
		and get_tree().get_first_node_in_group(&"player") != null

func _on_game_started() -> void:
	_tutorial_active = false
	_hint_panel.hide()
	if resuming or _is_tutorial_complete():
		return
	_tutorial_active = true
	_current_step = 0
	_show_step()

## Set when a step shows and again on a language switch: the hint kept the old language until the next step.
func _set_hint_text() -> void:
	var lbl := _hint_panel.find_child("HintText", true, false) as Label
	if lbl and _current_step < STEPS.size():
		lbl.text = tr(STEPS[_current_step]["text_key"])

func _show_step() -> void:
	if not _tutorial_active:
		return
	if _current_step >= STEPS.size():
		_complete_tutorial()
		return

	var step = STEPS[_current_step]
	if step["id"] in _completed_steps:
		_current_step += 1
		_show_step()
		return

	# the light starts on ("Turn on your flashlight" would contradict the screen): this step is only for a light that is off
	var player := get_tree().get_first_node_in_group("player")
	if step["id"] == "flashlight" and player != null and bool(player.get("flashlight_enabled")):
		_completed_steps.append(step["id"])
		_current_step += 1
		_show_step()
		return
	_set_hint_text()

	_place_hint()
	_hint_panel.visible = _can_present()
	_waiting_for_action = step["trigger"] != "auto"

	if step["trigger"] == "auto":
		_step_timer = step["duration"]
	elif step["trigger"] == "area":
		# Wait for area entered signal
		var area = get_tree().root.find_child(step["area_name"], true, false)
		if area:
			area.body_entered.connect(_on_tutorial_area_entered)

func _on_attack() -> void:
	_check_action("attack")

## InputService.dodge_requested передаёт направление (dir: Vector2) — параметр
## обязателен, иначе связь падает в рантайме при первом же рывке игрока.
func _on_dodge(_dir: Vector2) -> void:
	_check_action("dodge")

func _on_flashlight() -> void:
	_check_action("flashlight_toggle")

func _on_interact() -> void:
	_check_action("interact")

func _check_action(action: String) -> void:
	if not _tutorial_active or not _waiting_for_action:
		return
	if _current_step >= STEPS.size():
		return
	var step = STEPS[_current_step]
	if step["trigger"] == "action" and step["action"] == action:
		_complete_step()

## "Start the generator" is done when a district is repaired, however the player got there (the hint waited for a trigger
## area that only the first street has, so it stayed up for the rest of the game when the player never walked into it).
func _on_district_stage_changed(_id: StringName, stage: int) -> void:
	if _tutorial_active and _current_step < STEPS.size() and STEPS[_current_step]["id"] == "generator" and stage >= 1:
		_complete_step()

func _on_tutorial_area_entered(body: Node) -> void:
	if not body.is_in_group("player"):
		return
	if _current_step >= STEPS.size():
		return
	var step = STEPS[_current_step]
	if step["trigger"] == "area":
		_complete_step()

func _complete_step() -> void:
	if _current_step >= STEPS.size():
		return
	var step = STEPS[_current_step]
	_completed_steps.append(step["id"])
	_waiting_for_action = false
	_step_timer = 0.0
	_hint_panel.visible = false
	step_completed.emit(step["id"])
	_current_step += 1
	call_deferred("_show_step")

func _process(delta: float) -> void:
	if not _tutorial_active or _current_step >= STEPS.size():
		return
	var can_present := _can_present()
	if can_present != _hint_panel.visible:
		_hint_panel.visible = can_present
		if can_present:
			_place_hint.call_deferred()
	if get_tree().paused or not GameManager.is_playing():
		return
	var step = STEPS[_current_step]
	if can_present and step["trigger"] == "auto" and _step_timer > 0.0:
		_step_timer -= delta
		if _step_timer <= 0.0:
			_complete_step()
	elif _waiting_for_action and step["trigger"] == "action" and _real_input_done(String(step["action"])):
		_check_action(String(step["action"]))

## The keys and the mouse never reached the steps: only the touch controls went through InputService's request signals (a
## keyboard's interact was the one exception), so on a desktop "Turn on your flashlight" stayed up until Skip. Interact and
## the dodge keep their signals (the player routes its double tap through InputService.request_dodge).
func _real_input_done(action: String) -> bool:
	match action:
		"move":
			return InputService.get_move_dir().length_squared() > 0.1
		"flashlight_toggle", "stealth", "attack", "inventory_toggle":
			return Input.is_action_just_pressed(action)
	return false

func _skip_tutorial() -> void:
	_tutorial_active = false
	_hint_panel.visible = false
	_complete_tutorial()

func _complete_tutorial() -> void:
	_tutorial_active = false
	_hint_panel.visible = false
	if "complete" not in _completed_steps:
		_completed_steps.append("complete")
	_save_progress()
	tutorial_completed.emit()

func _is_tutorial_complete() -> bool:
	return "complete" in _completed_steps