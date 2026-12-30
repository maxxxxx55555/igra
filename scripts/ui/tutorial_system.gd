extends Node

signal step_completed(step_id: String)
signal tutorial_completed()
signal hint_moved

const _TOUCH_LAYOUT := preload("res://scripts/ui/hud_touch_layout.gd")
const STEPS: Array = [
	{
		"id": "wake_up",
		"trigger": "auto",
		"text_key": "TUT_WAKE_UP",
		"duration": 5.0
	},
	{
		"id": "flashlight",
		"trigger": "action",
		"action": "flashlight_toggle",
		"text_key": "TUT_FLASHLIGHT",
		"duration": 0.0
	},
	{
		"id": "move",
		"trigger": "action",
		"action": "move",
		"text_key": "TUT_MOVE",
		"duration": 0.0
	},
	{
		"id": "pickup",
		"trigger": "action",
		"action": "relay_collected",
		"text_key": "TUT_PICKUP",
		"duration": 0.0
	},
	{
		"id": "generator",
		"trigger": "stage",
		"text_key": "TUT_GENERATOR",
		"duration": 0.0
	},
	{
		"id": "crouch",
		"trigger": "action",
		"action": "stealth",
		"text_key": "TUT_CROUCH",
		"duration": 0.0
	},
	{
		"id": "dodge",
		"trigger": "action",
		"action": "dodge",
		"text_key": "TUT_DODGE",
		"duration": 0.0
	},
	{
		"id": "attack",
		"trigger": "action",
		"action": "attack",
		"text_key": "TUT_ATTACK",
		"duration": 0.0
	},
	{
		"id": "inventory",
		"trigger": "action",
		"action": "inventory_toggle",
		"text_key": "TUT_INVENTORY",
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
		"duration": 5.0
	},
	{
		"id": "complete",
		"trigger": "auto",
		"text_key": "TUT_COMPLETE",
		"duration": 3.0
	}
]

var _current_step: int = 0
var _hint_panel: Control = null
var resuming := false
## Test scenes have no hands for the lesson: they get a Skip, and only in a debug build. A player never does.
var harness := OS.is_debug_build() and (DisplayServer.get_name() == "headless" or OS.get_environment("TLS_TUTORIAL_SKIP") == "1"):
	set(value):
		harness = value
		if is_instance_valid(_skip_btn):
			_skip_btn.visible = value
var _step_timer: float = 0.0
var _completed_steps: Array = []
var _tutorial_active: bool = false
var _waiting_for_action: bool = false
var _relay_picked_this_run: bool = false
var _skip_btn: Button
var _hint_text: Label
var _hint_box: PanelContainer
var _step_ticket := 0
var _step_pending := false
var _shots_at_step := 0
var _retry_guide := false
var _look_seen := false
var _look_hint_left := 0.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	_load_progress()
	# Static audit 2026-09-08: "Skip" text on this permanent overlay was
	# set once and never retranslated.
	LocalizationManager.language_changed.connect(func(_l: String) -> void:
		_skip_btn.text = LocalizationManager.t("UI_SKIP")
		_set_hint_text()
		_place_hint())

	EventBus.game_started.connect(_on_game_started)
	EventBus.game_state_changed.connect(_on_game_state_changed)
	EventBus.district_stage_changed.connect(_on_district_stage_changed)
	InputService.attack_requested.connect(_on_attack)
	InputService.dodge_requested.connect(_on_dodge)
	InputService.flashlight_requested.connect(_on_flashlight)
	Wave2Flow.relay_collected.connect(_on_relay_collected)
	Wave2Flow.relay_parts_changed.connect(_refresh_relay_hint)
	EventBus.ui_screen_opened.connect(_on_screen_opened)
	UniversalMobileViewport.insets_changed.connect(_place_hint)

func finish_intro(skipped: bool, practised: Array = []) -> void:
	# Resolve the decision before Onboarding releases the pause, including Back.
	for id: String in practised:
		if id not in _completed_steps:
			_completed_steps.append(id)
	if skipped:
		_skip_tutorial()
	elif _tutorial_active and _current_step == 0:
		_complete_step()

func _build_ui() -> void:
	_hint_panel = Control.new()
	_hint_panel.name = "TutorialHint"
	_hint_panel.process_mode = Node.PROCESS_MODE_ALWAYS
	_hint_panel.visible = false
	_hint_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var bg := PanelContainer.new()
	bg.name = "HintBox"
	bg.set_anchors_preset(Control.PRESET_CENTER_TOP)
	bg.theme = CraftThemeBridge.build()
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var strip := Ref3HudDirector.make_objective_card_style()
	strip.bg_color = Color(UnslopThemeStyler.COAL, 0.92)
	strip.content_margin_top = 4.0
	strip.content_margin_bottom = 4.0
	bg.add_theme_stylebox_override("panel", strip)
	_hint_panel.add_child(bg)
	_hint_box = bg

	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.add_child(box)

	var lbl := Label.new()
	lbl.name = "HintText"
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_color_override("font_color", UnslopThemeStyler.INK)
	lbl.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 18)
	box.add_child(lbl)
	_hint_text = lbl

	_skip_btn = Button.new()
	_skip_btn.name = "SkipButton"
	_skip_btn.text = LocalizationManager.t("UI_SKIP")
	_skip_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	_skip_btn.custom_minimum_size = Vector2(116.0, ceilf(UiScale.min_touch() / UISFX.PRESS_SCALE))
	InputService.guard_button(_skip_btn)
	_skip_btn.pressed.connect(_skip_tutorial)
	_skip_btn.visible = harness
	box.add_child(_skip_btn)

	# Above the HUD (20), with only the Skip button eligible for touch.
	var layer := CanvasLayer.new()
	layer.layer = 21
	add_child(layer)
	layer.add_child(_hint_panel)
	_hint_panel.visibility_changed.connect(hint_moved.emit)
	_hint_box.item_rect_changed.connect(hint_moved.emit)
	_place_hint()
	if not get_viewport().size_changed.is_connected(_place_hint):
		get_viewport().size_changed.connect(_place_hint)

## Safe top strip. The beam, relay and entire look surface below it stay clear.
func hint_rect() -> Rect2:
	if is_instance_valid(_hint_box) and _hint_box.is_visible_in_tree():
		return _hint_box.get_global_rect()
	return Rect2()


func _place_hint() -> void:
	if not is_instance_valid(_hint_box) or not is_instance_valid(_hint_text) or not is_inside_tree():
		return
	var viewport := get_viewport()
	if viewport == null:
		return
	var box := _hint_box
	var vp := viewport.get_visible_rect().size
	var inset := UiScale.insets(vp)
	# On a small screen the canvas shrinks, so the strip grows and its words stay the size they were drawn for.
	var unit := preload("res://scripts/ui/terminal_layout.gd").sheet_scale(viewport)
	var width := prompt_width(vp, inset, 636.0 * unit)
	var center := (inset.x - inset.z) * 0.5
	var compact := width / unit < 360.0
	_hint_text.add_theme_font_size_override("font_size", roundi((14.0 if compact else 17.0) * unit))
	_skip_btn.add_theme_font_size_override("font_size", roundi((14.0 if compact else 16.0) * unit))
	_skip_btn.autowrap_mode = TextServer.AUTOWRAP_OFF  # as wide as its word, which never breaks in the middle
	_skip_btn.custom_minimum_size.x = 68.0 if compact else 116.0
	_hint_text.custom_minimum_size.x = 0.0
	box.custom_minimum_size = Vector2(width, 0.0)
	box.offset_left = center - width * 0.5
	box.offset_right = center + width * 0.5
	box.offset_top = inset.y + 12.0
	box.offset_bottom = box.offset_top + 60.0

func prompt_width(view: Vector2, inset: Vector4, widest := 636.0) -> float:
	# Keep the vitals and the minimap / Pause corners free on both layouts.
	var safe_width := maxf(1.0, view.x - inset.x - inset.z)
	return minf(clampf(safe_width - 504.0, 196.0, widest), maxf(1.0, safe_width - 24.0))

func _load_progress() -> void:
	if not FileAccess.file_exists("user://tutorial.cfg"):
		return
	var f = FileAccess.open("user://tutorial.cfg", FileAccess.READ)
	if f:
		var data: Variant = JSON.parse_string(f.get_as_text())
		if data is Dictionary and data.get("completed") is Array:
			_look_seen = data.get("look_seen", false) == true
			for step: Dictionary in STEPS:
				if step.id in data.completed:
					_completed_steps.append(step.id)

func _save_progress() -> void:
	var f = FileAccess.open("user://tutorial.cfg", FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"completed": _completed_steps, "look_seen": _look_seen}))

func suspend_for_intro() -> void:
	_hint_panel.hide()


func _can_present() -> bool:
	# Onboarding owns the pause while its cards are visible. The menu also
	# starts a run before the new scene (and its touch controls) exists.
	var actor := GameManager.player
	return is_inside_tree() and GameManager.is_playing() and not get_tree().has_group(&"onboarding_open") and not get_tree().has_group(&"onboarding_tour") \
		and InputService.can_accept_touch() and is_instance_valid(actor) and actor.is_inside_tree() and not actor.is_queued_for_deletion()

func _on_game_state_changed(state: int) -> void:
	if state != GameManager.GameState.PLAYING:
		_hint_panel.hide()
	if state in [GameManager.GameState.MENU, GameManager.GameState.DEAD, GameManager.GameState.WIN]:
		_retry_guide = state == GameManager.GameState.DEAD and _tutorial_active
		if _tutorial_active and not _completed_steps.is_empty():
			_save_progress()
		_tutorial_active = false
		_waiting_for_action = false
		_step_pending = false
		_step_ticket += 1
		_step_timer = 0.0

func _on_game_started() -> void:
	_step_ticket += 1
	_step_pending = false
	_relay_picked_this_run = false
	_tutorial_active = false
	_hint_panel.hide()
	_step_timer = 0.0
	_waiting_for_action = false
	_look_hint_left = 0.0
	var retry := _retry_guide
	_retry_guide = false
	# Continue a first guide only if this profile actually started it.
	# A legacy save or later district must never replay the opening lesson.
	if _is_tutorial_complete():
		return
	if (resuming or GameManager.restored_run) and ((_completed_steps.is_empty() and not retry) or Wave2Flow.get_district_index() != 0):
		return
	_tutorial_active = true
	_relay_picked_this_run = Wave2Flow.parts_collected() > 0
	_current_step = 0
	_show_step()

## Set when a step shows and again on a language switch: the hint kept the old language until the next step.
func _set_hint_text() -> void:
	if not is_instance_valid(_hint_text) or _current_step < 0 or _current_step >= STEPS.size():
		return
	var step: Dictionary = STEPS[_current_step]
	if step.id == "move" and _touch_hints():
		_hint_text.text = tr(&"HUD_MOVE")
	elif step.id == "pickup" and _look_hint_left > 0.0:
		_hint_text.text = tr(&"HUD_SWIPE")
	else:
		_hint_text.text = LocalizationManager.t(step["text_key"])
	if step.id == "generator":
		_hint_text.text += "  ·  %d/2" % mini(Wave2Flow.parts_collected(), 2)


func _touch_hints() -> bool:
	return _TOUCH_LAYOUT.is_mobile() or InputService.is_touch_device() or Input.emulate_touch_from_mouse


func _refresh_relay_hint(_collected: int, _required: int) -> void:
	if _tutorial_active and not _step_pending:
		_set_hint_text()


func _show_step() -> void:
	if not _tutorial_active:
		return
	if _current_step >= STEPS.size():
		_complete_tutorial()
		return

	var step: Dictionary = STEPS[_current_step]
	# Accept an actual early relay acquisition, not a generic pickup or a power change.
	var stage: int = PowerGrid.get_stage(StringName(DistrictManager.current_district))
	var pickup_done: bool = step["id"] == "pickup" and _relay_picked_this_run
	var stage_done: bool = step["id"] == "generator" and stage >= DistrictData.Stage.PARTIAL
	if step["id"] == "pickup" and not pickup_done and stage == DistrictData.Stage.FULL:
		# The alternate street switch can close relay collection. Retire the optional
		# tutorial rather than certify a pickup or keep an impossible prompt active.
		_complete_tutorial()
		return
	if step["id"] in _completed_steps or pickup_done or stage_done:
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
	# Share the pickup strip. Looking is helpful, never a prerequisite for a pickup.
	_look_hint_left = 4.0 if step.id == "pickup" and _touch_hints() and not _look_seen else 0.0
	_shots_at_step = ProgressTracker.shots
	_set_hint_text()

	_place_hint()
	_hint_panel.visible = _can_present()
	_waiting_for_action = step["trigger"] != "auto"

	if step["trigger"] == "auto":
		_step_timer = step["duration"]

func _unhandled_input(event: InputEvent) -> void:
	# Match Player3D, not the simulated mouse press generated by a look touch.
	if not _tutorial_active or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if not _look_seen and event is InputEventScreenDrag and _can_present():
		var actor := GameManager.player
		if actor.get("_look_touch_index") == event.index and event.relative.length_squared() >= 4.0:
			_look_seen = true
			if _look_hint_left > 0.0:
				_look_hint_left = 0.0
				_set_hint_text()
	if event.is_action_pressed(&"attack") or event.is_action_pressed(&"melee"):
		_on_attack()

func _on_attack() -> void:
	if _waiting_at("attack") and _can_present():
		_confirm_attack.call_deferred(GameManager.player, _step_ticket)


func _confirm_attack(actor: Node, ticket: int) -> void:
	if ticket != _step_ticket or not _waiting_at("attack") or not _can_present():
		return
	if not is_instance_valid(actor) or actor != GameManager.player:
		return
	var phase: Variant = actor.get("_attack_phase")
	if ProgressTracker.shots > _shots_at_step or phase in ["windup", "active"]:
		_check_action("attack")


func _on_dodge(_dir: Vector2) -> void:
	if _waiting_at("dodge") and _can_present():
		var actor := GameManager.player
		if float(actor.get("_dodge_cooldown")) <= 0.0:
			_confirm_tutorial_dodge.call_deferred(actor, _step_ticket)


func _confirm_tutorial_dodge(actor: Node, ticket: int) -> void:
	if ticket != _step_ticket or not _waiting_at("dodge") or not _can_present():
		return
	if is_instance_valid(actor) and actor == GameManager.player and float(actor.get("_dash_timer")) > 0.0:
		_check_action("dodge")


func _on_flashlight() -> void:
	if _can_present():
		_check_action("flashlight_toggle")

func _on_relay_collected() -> void:
	_relay_picked_this_run = true
	_check_action("relay_collected")

func _on_screen_opened(screen_id: String) -> void:
	_hint_panel.hide()
	if screen_id == "inventory" and UIManager._is_open(&"inventory") and UIManager.is_live_sheet(&"inventory"):
		_check_action("inventory_toggle")

func _waiting_at(action: String) -> bool:
	if not _tutorial_active or not _waiting_for_action or _step_pending or _current_step < 0 or _current_step >= STEPS.size():
		return false
	var step: Dictionary = STEPS[_current_step]
	return step["trigger"] == "action" and step["action"] == action


func _check_action(action: String) -> void:
	if _waiting_at(action):
		_complete_step()


func _on_district_stage_changed(id: StringName, stage: int) -> void:
	if not _tutorial_active or id != StringName(DistrictManager.current_district) or stage < DistrictData.Stage.PARTIAL:
		return
	if PowerGrid.get_stage(id) < DistrictData.Stage.PARTIAL:
		return
	if _current_step >= STEPS.size():
		return
	var id_now: String = STEPS[_current_step]["id"]
	if id_now == "generator":
		_complete_step()
	elif id_now == "pickup" and stage == DistrictData.Stage.FULL and not _relay_picked_this_run:
		_complete_tutorial()

func _complete_step() -> void:
	if not _tutorial_active or _step_pending or _current_step < 0 or _current_step >= STEPS.size():
		return
	var step: Dictionary = STEPS[_current_step]
	_completed_steps.append(step["id"])
	_save_progress()
	_waiting_for_action = false
	_step_timer = 0.0
	_hint_panel.hide()
	_current_step += 1
	_step_pending = true
	_step_ticket += 1
	_show_next_step.call_deferred(_step_ticket)
	step_completed.emit(step["id"])


func _show_next_step(ticket: int) -> void:
	if ticket == _step_ticket and _tutorial_active:
		_step_pending = false
		_show_step()


func _process(delta: float) -> void:
	if not _tutorial_active or _step_pending or _current_step >= STEPS.size():
		return
	var can_present := _can_present()
	if can_present != _hint_panel.visible:
		_hint_panel.visible = can_present
		if can_present:
			_place_hint.call_deferred()
	if not can_present:
		return
	if _look_hint_left > 0.0:
		_look_hint_left = maxf(0.0, _look_hint_left - clampf(delta, 0.0, 0.1))
		if _look_hint_left <= 0.0:
			_set_hint_text()
	var step = STEPS[_current_step]
	if step["trigger"] == "auto" and _step_timer > 0.0:
		_step_timer -= clampf(delta, 0.0, 0.10) if is_finite(delta) else 0.0
		if _step_timer <= 0.0:
			_complete_step()
	elif _waiting_for_action and step["trigger"] == "action" and _real_input_done(String(step["action"])):
		_check_action(String(step["action"]))

## Poll sustained states only. Requests and actual sheet openings use their signals.
func _real_input_done(action: String) -> bool:
	match action:
		"move":
			return InputService.get_move_dir().length_squared() > 0.1
		"flashlight_toggle":
			return Input.is_action_just_pressed(action)
		"stealth":
			var player := get_tree().get_first_node_in_group(&"player")
			return InputService.is_stealth_toggled() or (player != null and player.has_method("is_sneaking") and player.call("is_sneaking"))
	return false

func _skip_tutorial() -> void:
	if not _tutorial_active and _is_tutorial_complete():
		return
	_complete_tutorial()

func _complete_tutorial() -> void:
	_step_ticket += 1
	_step_pending = false
	_waiting_for_action = false
	_step_timer = 0.0
	_tutorial_active = false
	_hint_panel.visible = false
	if "complete" not in _completed_steps:
		_completed_steps.append("complete")
	_save_progress()
	tutorial_completed.emit()

func _is_tutorial_complete() -> bool:
	return "complete" in _completed_steps
