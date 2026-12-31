extends CanvasLayer

const ITEM_ICONS := preload("res://scripts/ui/item_icons.gd")
const BAR_W: float = 190.0
const BAR_H: float = 5.0
## The bar ends here and its number takes the rest of BAR_W.
const BAR_LEN: float = 142.0
## The sign of a row sits in a cap of the same plate, this far to the left of the bar.
const BAR_CAP: float = 27.0
## The flashlight charge is eight segments (ART_UI_STYLE: "segmented scale"); the other rows are slim bars that show while they matter.
const _PIPS: int = 8
## The crosshair and the ammo counter fade this long after the last shot, hit or aim; the touch controls rest at this alpha (the joystick
## ring in virtual_joystick.gd rests at the same one) and wake to full on a press.
const _COMBAT_HOLD_SEC: float = 5.0
const _TOUCH_REST: float = 0.88
const _Sheet := _TERMINAL_LAYOUT
const _FADE := preload("res://scripts/ui/hud_fade.gd")
const _NOISE_SHOWN: float = 0.34
const _VIS_SHOWN: float = 0.15
const _BAT_LOW: float = 0.3
const _STAM_LOW := 0.2
var _fps: Label
var _next_sample := 0
@onready var _hp_row: Control = $TopLeft/HP
@onready var _stam_row: Control = $TopLeft/Stam
var _thermal_badge: Label
var _active_rows := -1
var _hp_hurt: bool = false
var _stam_low: bool = false
var _noise_loud: bool = false
var _vis_seen: bool = false
## GDD §24.1: weapon x2, battery, medkit, grenade, special item (the flashlight).
const _SLOT_ITEMS: Array = [&"pistol", &"rifle", &"battery", &"medkit", &"molotov", &"flashlight"]
## The two weapon slots and the guns each one cycles through (GDD §18: pistol, rifle, shotgun).
const _WEAPON_SLOTS: Array = [[&"pistol"], [&"rifle", &"shotgun"]]
## _SLOT_ITEMS is the default order: the player rewires the six keys in the inventory (quick_slots.gd), and the bar
## follows _slot_items.
const _QUICK_SLOTS := preload("res://scripts/ui/quick_slots.gd")

## How well the others see the player: an eye and a hairline that whitens in the light. In red it was read as health.
class _EyeGauge extends Control:
	var ratio: float = 0.0
	func _draw() -> void:
		var seen := clampf(ratio, 0.0, 1.0)
		var ink := Color("#a9b0b2", 0.62).lerp(Color("#fff1d2", 0.95), seen)
		var c := Vector2(-BAR_CAP * 0.5 + 0.5, 1.0)
		var lids := PackedVector2Array()
		for side: float in [-1.0, 1.0]:
			for i in 9:
				var t := float(i) / 8.0
				lids.append(c + Vector2(side * lerpf(-7.0, 7.0, t), side * 3.6 * sin(t * PI)))
		lids.append(lids[0])
		draw_polyline(lids, ink, 1.1, true)
		draw_circle(c, 1.9, ink, true, -1.0, true)
		draw_line(Vector2(0.0, 1.0), Vector2(size.x, 1.0), Color(0.0, 0.0, 0.0, 0.42), 2.0, true)
		if seen > 0.01:
			draw_line(Vector2(0.0, 1.0), Vector2(size.x * seen, 1.0), ink, 1.6, true)


## One row of the status: a glass tube with what is left in it, and a small still life in its cap (assets/shaders/ui_vital.gdshader). It
## reads the width of the fill beside it, so the numbers of the HUD stay the only truth; what was lost drains after it.
class _StatPlate extends Control:
	const GLASS := preload("res://assets/shaders/ui_vital.gdshader")
	var glyph: StringName
	var bar_h := 5.0
	var ink := Color.WHITE:
		set(value):
			ink = value
			_glass(&"ink", Vector3(value.r, value.g, value.b))
	var fill: TextureRect
	var still := false
	var _level := -1.0
	var _trail := 1.0
	var _hold := 0.0
	var _known := {}

	func _glass(key: StringName, value: Variant) -> void:
		if material == null:
			var glass := ShaderMaterial.new()
			glass.shader = GLASS
			material = glass
		if _known.get(key) != value:
			_known[key] = value
			(material as ShaderMaterial).set_shader_parameter(key, value)

	func _process(delta: float) -> void:
		if fill == null or not is_visible_in_tree():
			return
		var now := fill.size.x / BAR_LEN
		if _level < 0.0 or now >= _trail or still:
			_trail = now
		elif now < _level - 0.001:
			_hold = 0.35
		_level = now
		_hold -= delta
		if _hold <= 0.0 and _trail > now:
			_trail = maxf(now, _trail - delta * maxf(0.22, (_trail - now) * 2.4))
		_glass(&"level", now)
		_glass(&"trail", _trail)
		_glass(&"beat", fill.self_modulate.a)
		_glass(&"flow", 0.0 if still else 1.0)

	func fit(tall: float, wide: float) -> void:
		position = Vector2(-BAR_CAP, (bar_h - tall) * 0.5)
		size = Vector2(wide + BAR_CAP, tall)
		_glass(&"px", size)
		_glass(&"tube", Vector4(BAR_CAP, (tall - bar_h) * 0.5, BAR_LEN, bar_h))
		queue_redraw()

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color.WHITE)

var _vis_gauge: _EyeGauge
## Modal isolation: a single dim layer behind UIManager's screens (layer 10).
var _modal_backdrop: CanvasLayer
var _modal_backdrop_rect: ColorRect

var _slot_items: Array = _SLOT_ITEMS.duplicate()
var _hp: float = 1.0
var _stam: float = 1.0
var _bat: float = 1.0
var _safe_area_inset: Vector4 = Vector4.ZERO
var _vignette_default_color: Color
## Shared by the hit beat and the sustained low-HP tint (see _on_hp).
var _vignette_tween: Tween
## Whether the dense low-HP state is currently on, so entry/exit is a one-shot.
var _vignette_low: bool = false
var _enemy_hp_tween: Tween
## PHASE 1 (languages = settings): HP/Stam/Bat captions are plain Labels
## created once in _add_captions(); cached here so a live language switch
## can re-text them without re-running that function's layout math.
var _hp_caption: Label
var _stam_caption: Label
var _bat_caption: Label

@onready var hp_fill: TextureRect = $TopLeft/HP/HPF
@onready var hp_val: Label = $TopLeft/HP/HPVal
@onready var stam_fill: TextureRect = $TopLeft/Stam/StamF
@onready var stam_val: Label = $TopLeft/Stam/StamVal
@onready var bat_fill: TextureRect = $TopLeft/Bat/BatF
@onready var bat_val: Label = $TopLeft/Bat/BatVal
@onready var ammo_val: Label = $AmmoCounter/AmmoVal
@onready var prompt: Label = $PromptLabel
var _notice_serial := 0
var _upgrade_pending: StringName
var _upgrade_serial := -1
var _upgrade_district: StringName
var _upgrade_delay := 0.0
var _combat_until_ms := 0
@onready var notice: Label = $NoticeLabel
## VignetteOverlay создаётся PostProcessOverlay уже после готовности HUD,
## поэтому @onready ловил null и виньетка урона не работала — ищем лениво.
var _vignette_cache: ColorRect = null
var vignette: ColorRect:
	get:
		if is_instance_valid(_vignette_cache):
			return _vignette_cache
		_vignette_cache = get_tree().root.find_child("VignetteOverlay", true, false) as ColorRect
		return _vignette_cache
@onready var enemy_name_label: Label = $EnemyName
@onready var enemy_hp_bar: ColorRect = $EnemyHPBar

## Both HUDs follow the same cached entitlement, including restore and profile reset.
static func watch_lantern(refresh: Callable) -> void:
	if not BillingService.entitlements_changed.is_connected(refresh):
		BillingService.entitlements_changed.connect(refresh)
	refresh.call_deferred()


static func lantern_tint() -> Color:
	return ThemeProvider.COLOR_PATRON if BillingService.is_patron() else Color.WHITE


func _apply_patron_lantern() -> void:
	if not is_inside_tree():
		return
	var tint := lantern_tint()
	var flash := get_node_or_null("BottomRight/BtnFlash") as Button
	if flash != null:
		for state: StringName in [&"icon_normal_color", &"icon_hover_color", &"icon_pressed_color"]:
			flash.add_theme_color_override(state, tint)
	if tint == Color.WHITE:
		return
	var player := get_tree().get_first_node_in_group("player")
	if player == null or not "flashlight" in player:
		return
	var lamp := player.get("flashlight") as SpotLight3D
	if lamp != null:
		if player.get("_uv_on"):
			# UV restores its saved normal beam color when switched off.
			player.set("_flashlight_color", tint)
		else:
			lamp.light_color = tint


func _ready() -> void:
	ITEM_ICONS.bind_inventory_icons()
	call_deferred("_apply_borderless_style")
	watch_lantern(_apply_patron_lantern)

	process_mode = Node.PROCESS_MODE_ALWAYS
	child_entered_tree.connect(_on_child_entered)
	_apply_canonical_theme()
	_add_status_backing()
	_apply_safe_area()
	_apply_touch_visibility()
	InputService.quick_slot_requested.connect(_on_quick_slot_key)
	for fill: TextureRect in [hp_fill, stam_fill, bat_fill]:
		fill.texture = null  # they carry the width; the plate paints the light in the glass
	var player := get_tree().get_first_node_in_group("player")
	var hp_ratio := 1.0
	var stam_ratio := 1.0
	var bat_ratio := 1.0
	if player:
		var p_hp = player.get("hp")
		var p_stats = player.get("stats")
		var p_max_hp = p_stats.max_hp if (p_stats and "max_hp" in p_stats and p_stats.max_hp > 0) else 100.0
		hp_ratio = clampf(p_hp / p_max_hp, 0.0, 1.0) if (p_hp != null) else 1.0
		var p_stam: Variant = player.get("stamina")
		var max_stamina: float = float(p_stats.stamina_max) if p_stats and "stamina_max" in p_stats else 100.0
		stam_ratio = clampf(float(p_stam) / maxf(0.001, max_stamina), 0.0, 1.0) if p_stam != null else 1.0
		var p_bat: Variant = player.get("battery")
		var max_charge: float = float(player.get("battery_max")) if "battery_max" in player else 100.0
		bat_ratio = clampf(float(p_bat) / maxf(0.001, max_charge), 0.0, 1.0) if p_bat != null else 1.0
	# _hp/_stam/_bat are the HUD's own memory of the last reported values (the
	# bars' widths are painted straight from the ratios above). Leaving _hp at its
	# 1.0 default meant a run that starts already hurt - continue after death, a
	# loaded save - had a stale "full health" until the first health event, which
	# every damage comparison and the low-HP tint below read.
	_hp = hp_ratio
	_stam = stam_ratio
	_bat = bat_ratio
	hp_fill.offset_right = hp_ratio * BAR_LEN
	stam_fill.offset_right = stam_ratio * BAR_LEN
	bat_fill.offset_right = _pip_fill(bat_ratio) * BAR_LEN
	hp_val.text = str(int(hp_ratio * 100))
	stam_val.text = str(int(stam_ratio * 100))
	bat_val.text = str(int(bat_ratio * 100))
	# Цвет по умолчанию читаем отложенно — оверлея ещё нет на этом кадре.
	call_deferred("_cache_vignette_default")
	_add_captions()
	_setup_visibility_gauge()
	_setup_fps()
	_crosshair.pivot_offset = _crosshair.size * 0.5
	_hit_marker.pivot_offset = _hit_marker.size * 0.5
	_setup_reticle_materials()
	_reload_ring = Control.new()
	_reload_ring.name = "ReloadRing"
	_reload_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_reload_ring)
	_reload_ring.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_reload_ring.draw.connect(_draw_reload_arc)
	_reload_ring.hide()
	call_deferred("_setup_modal_backdrop")
	_localize_static_labels()
	LocalizationManager.language_changed.connect(_on_language_changed)
	_setup_number_fonts()
	_refresh_motion()
	EventBus.settings_changed.connect(_on_comfort)
	_setup_slot_placeholders()
	_setup_button_feedback()
	_apply_text_outlines()
	_finish_rows(hp_ratio, bat_ratio)
	EventBus.player_health_changed.connect(_on_hp)
	EventBus.player_damaged.connect(_on_player_damaged)
	if EventBus.has_signal(&"crosshair_state_changed"):
		EventBus.crosshair_state_changed.connect(_on_crosshair_state)
	EventBus.player_stamina_changed.connect(_on_stam)
	EventBus.player_battery_changed.connect(_on_bat)
	_maybe_show_touch_calibration()
	EventBus.ammo_changed.connect(_on_ammo_changed)
	EventBus.player_hiding_changed.connect(_on_player_hiding_changed)
	EventBus.player_interact_available.connect(_on_interact_available)
	EventBus.player_interact_available.connect(_pulse_interact_button)
	# Подсказка была вечно пустой строкой: текст в неё никто не писал.
	EventBus.interact_prompt_changed.connect(_set_interact_prompt)
	EventBus.inventory_weight_changed.connect(_on_weight_changed)
	# Badge counts froze at their _ready()-time snapshot: nothing refreshed
	# them on pickup/use/craft even though inventory_changed fires for all
	# three (inventory_manager.gd).
	EventBus.inventory_changed.connect(_refresh_slot_badges)
	EventBus.inventory_changed.connect(_sync_flash_actions)
	EventBus.item_picked_up.connect(_on_item_picked_up)
	EventBus.item_consumed.connect(_on_item_consumed)
	EventBus.inventory_notice.connect(_on_inventory_notice)
	HorrorTension.overdrive_triggered.connect(_on_overdrive)
	EventBus.player_detected.connect(_on_monster_spotted)
	EventBus.enemy_hp_updated.connect(_on_enemy_hp_updated)
	enemy_name_label.add_theme_font_override("font", ThemeProvider.heading_font())
	enemy_name_label.add_theme_font_size_override("font_size", 28)
	enemy_name_label.add_theme_color_override("font_color", ThemeProvider.COLOR_DANGER_TEXT)
	enemy_name_label.visible = false
	enemy_hp_bar.visible = false
	prompt.visible = false
	_setup_weight_bar()
	_setup_nv_poll()
	# Paint the real ammo/melee state on the first frame instead of leaving the
	# scene's placeholder "0 / 0" up for the first poll interval.
	_poll_weapon_state()
	_setup_status_row()
	_setup_thermal_comfort()
	_setup_enemy_resist_label()
	_setup_weapon_compare()
	_setup_quick_wheel()
	_setup_damage_indicator()
	_setup_damage_numbers()
	_setup_heal_flash()
	_setup_blackout_flash()
	_setup_context_hints()
	$BtnPause.pressed.connect(_on_pause)
	_add_map_button()
	_add_log_button()
	if has_touch_ui():
		_apply_mobile_metrics()
	# Only the director identifies joystick nodes. The hotbar can occupy the same corner.
	Ref3HudDirector.deduplicate_joystick(self, get_viewport().get_visible_rect().size, _safe_area_inset)
	_layout_status()
	_style_ref3_notice_card()
	get_viewport().size_changed.connect(_on_viewport_resized)
	UniversalMobileViewport.insets_changed.connect(_on_viewport_resized)
	EventBus.game_state_changed.connect(_on_game_state)
	EventBus.hud_visibility_changed.connect(_on_hud_visibility)
	_apply_hud_opacity_setting()
	_on_game_state(int(GameManager.current_state))

func _cache_vignette_default() -> void:
	var v := vignette
	if v != null:
		_vignette_default_color = v.color
		# The overlay does not exist on the HUD's _ready frame, so the dense
		# low-HP state has to wait for its colour: a run that starts below the
		# threshold (respawn, loaded save) gets its tint here instead of never.
		_refresh_low_hp_vignette()

## Settings' "HUD Opacity" slider dims every node in the "hud" group
## (settings_manager.gd::set_hud_opacity), and nothing in the project ever
## joined that group — the 0.5..1.0 slider did nothing at all. hud_3d itself is
## a CanvasLayer, not a CanvasItem, so the group marks its top-level Controls
## instead: set_hud_opacity() skips non-CanvasItems, and a Control's modulate
## carries down to its whole subtree. Toasts are deliberately left out — they
## carry text the player may still need at 50 % opacity (QA-AC-03).
func _apply_hud_opacity_setting() -> void:
	# The hit marker rests at alpha 0 and flashes on a hit: the opacity slider must not raise it.
	for child in get_children():
		if child is Control and child != _hit_marker:
			(child as Control).add_to_group("hud")
	# from_dict() re-applies the accessibility toggles after a config load, but
	# not the opacity slider, so the HUD paints the stored value itself.
	_apply_hud_opacity(float(SettingsManager.get_setting("hud_opacity", 1.0)))
	EventBus.settings_changed.connect(func(key: String, value: Variant) -> void:
		if key == "hud_opacity":
			_apply_hud_opacity(float(value)))

func _apply_hud_opacity(v: float) -> void:
	var a := clampf(v, 0.0, 1.0)
	for child in get_children():
		if child is Control and child != _hit_marker:
			(child as Control).modulate.a = a

func _setup_fps() -> void:
	_fps = Label.new()
	_fps.name = "FrameRate"
	_fps.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fps.add_theme_font_size_override("font_size", 14)
	_fps.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_LIGHT)
	$TopLeft.add_child(_fps)
	_fps.visible = bool(SettingsManager.get_setting("show_fps", false))
	_sample_fps()


func _sample_fps() -> void:
	if _fps.visible and Time.get_ticks_msec() >= _next_sample:
		_fps.text = "%d %s" % [Engine.get_frames_per_second(), tr(&"HUD_FPS")]
		_next_sample = Time.get_ticks_msec() + 1000


func _setup_nv_poll() -> void:
	var nv_poll := Timer.new()
	nv_poll.name = "NVPollTimer"
	nv_poll.wait_time = 0.1
	nv_poll.autostart = true
	nv_poll.timeout.connect(_poll_noise_visibility)
	nv_poll.timeout.connect(_poll_status_effects)
	nv_poll.timeout.connect(_poll_aim_target)
	nv_poll.timeout.connect(_sample_fps)
	nv_poll.timeout.connect(_poll_weapon_state)
	add_child(nv_poll)

## 3.12/6.5: полоска статусов игрока (BLEED/BURN/POISON/SLOW/STUN) — иконка 32x32
## с полоской длительности снизу, tween при появлении/исчезновении.
## glyph — запасной вариант, если PNG от арт-агента вдруг нет на диске.
##
## FEAR is deliberately absent from this table. Monsters do inflict it (the
## `roster` entry carrying [BLEED, FEAR] and base_monster.gd::_inflict_statuses
## pass it to the player, where status_effects.gd records it in `active`), but
## the effect itself is mob-only: it drives `_trigger_flee()` / State.FLEE, and
## the player has neither. On the player it is an inert timer, so drawing an
## icon would advertise an effect that does not exist - see the cross-zone note
## in the PR. DOT (BLEED/BURN/POISON) and SLOW are real on the player: the HUD
## reads the same `status_fx.active` the tick loop writes.
const _STATUS_ICONS: Dictionary = {
	EnemyRosterData.Status.BLEED: ["", Color(0.752941, 0.223529, 0.168627), "res://assets/textures/items/icon_drop.webp"],
	EnemyRosterData.Status.BURN: ["", Color(0.851, 0.408, 0.176), "res://assets/textures/items/icon_match.webp"],
	EnemyRosterData.Status.POISON: ["", Color(0.373, 0.541, 0.306), "res://assets/textures/items/icon_skull.webp"],
	EnemyRosterData.Status.SLOW: ["", Color(0.541, 0.451, 0.220), "res://assets/textures/items/icon_boot.webp"],
	EnemyRosterData.Status.STUN: ["", Color(0.788, 0.635, 0.290), "res://assets/textures/items/icon_eye.webp"],
}
const _STATUS_ICON_SIZE: float = 32.0

var _status_row: HBoxContainer = null
var _status_icons: Dictionary = {}  # {int: Control}

## The rows are drawn in canvas pixels of a monitor; a phone in the hand shows them half as large again.
func _vital_scale() -> float:
	return clampf(_TERMINAL_LAYOUT.sheet_scale(get_viewport()), 1.0, 1.5)


## Keep all six rows in one coordinate system, including after rotating or
## changing the touch scale. Debuff icons have a separate lane on the right.
func _layout_status() -> void:
	var stack: Control = $TopLeft
	# The first plate starts inside the rounded corner of a 20:9 screen, whether the phone reports the corner as a cut-out or not.
	var view := get_viewport().get_visible_rect().size
	var corner := Vector2(14.0, 6.0) * smoothstep(1.8, 2.15, view.aspect()) * minf(1.0, view.y / 720.0) if has_touch_ui() else Vector2.ZERO
	var grown := _vital_scale()
	stack.scale = Vector2.ONE * grown
	stack.position = Vector2(13.0 + BAR_CAP * grown, 16.0) + corner + Vector2(_safe_area_inset.x, _safe_area_inset.y)
	_active_rows = -1
	_fit_status_rows()
	if is_instance_valid(_status_row):
		_status_row.scale = stack.scale
		_status_row.position = stack.position + Vector2(BAR_W + 24.0, 0.0) * grown
	for label: Label in stack.find_children("*", "Label", true, false):
		label.add_theme_constant_override("outline_size", 0)
		_status_shadow(label)


## Reserve a row until its recovery fade actually ends, not merely until
## the stat reaches 100%. Stamina moves up when HP no longer needs a slot.
func _fit_status_rows() -> void:
	if not _hp_row.has_node("Plate"):
		return  # the first touch layout runs before the rows are dressed
	var hp := _hp_hurt or _hp_row.modulate.a > 0.001
	var stamina := _stam_low or _stam_row.modulate.a > 0.001
	var noise := noise_caption != null and noise_caption.modulate.a > 0.001
	var thermal := _thermal_badge != null and _thermal_badge.modulate.a > 0.001
	var seen := vis_caption != null and vis_caption.modulate.a > 0.001
	var mask := int(hp) + 2 * int(stamina) + 4 * int(noise) + 8 * int(thermal) + 16 * int(seen) + 32 * int(bat_val.visible)
	if mask == _active_rows:
		return
	_active_rows = mask
	var stack: Control = $TopLeft
	# Alpha alone leaves phantom rectangles in the accessibility tree.
	_hp_row.visible = hp
	_stam_row.visible = stamina
	if _thermal_badge != null:
		_thermal_badge.visible = thermal
	if noise_fill != null:
		noise_fill.visible = noise
	for gone: Control in [noise_caption, get_node_or_null("TopLeft/NoiseT")]:
		if gone != null:
			gone.hide()
	if _vis_gauge != null:
		_vis_gauge.visible = seen
	if vis_caption != null:
		vis_caption.hide()
	# Health on top while it matters, the charge that is always there under it, then breath. The noise and the sight of others are two
	# hairlines under the plates, drawn only while there is something to say.
	var y := 0.0
	for row: Array in [[_hp_row, hp, hp_val, true], [$TopLeft/Bat, true, bat_val, bat_val.visible], [_stam_row, stamina, stam_val, false]]:
		var line := row[0] as Control
		var plate := line.get_node("Plate") as _StatPlate
		var tall := plate.bar_h + (10.0 if row[3] else 8.0)
		if row[3]:
			tall = maxf(tall, (row[2] as Label).size.y - 2.0)
		var cap_art := line.get_node_or_null("Icon") as Control
		if cap_art != null:
			tall = maxf(tall, cap_art.size.y - 1.0)
		plate.fit(tall, BAR_W if row[3] else BAR_LEN + 6.0)
		var row_y: float = y + (tall - plate.bar_h) * 0.5
		if line == _hp_row and _bar_shake_left > 0.0:
			_bar_rest.y = row_y
		else:
			line.position.y = row_y
		if row[1]:
			y += tall + 3.0
	if _bar_shake_left <= 0.0:
		_bar_rest = _hp_row.position
	if noise and noise_fill != null:
		noise_fill.position.y = y + 1.0
	if noise:
		y += 5.0
	if _vis_gauge != null:
		_vis_gauge.position.y = y + 1.0
	if seen:
		y += 5.0
	if thermal:
		_thermal_badge.position.y = y + 1.0 - ($TopLeft/Bat as Control).position.y
		y += maxf(20.0, _thermal_badge.get_combined_minimum_size().y + 2.0)
	if is_instance_valid(_fps) and _fps.visible:
		_fps.position.y = y + 2.0
		y += _fps.get_combined_minimum_size().y + 4.0
	stack.size = Vector2(BAR_W, y)
	var backing := get_node_or_null("StatusBacking") as Control
	if backing != null:
		backing.position = stack.position - Vector2(30, 8) * stack.scale
		backing.size = (stack.size + Vector2(42, 16)) * stack.scale


func _setup_thermal_comfort() -> void:
	var badge: Label = preload("res://scripts/ui/hud_thermal_badge.gd").new()
	badge.name = "ThermalComfort"
	badge.size = Vector2(BAR_W - 20, 18)
	_thermal_badge = badge
	$TopLeft/Bat.add_child(badge)


func _setup_status_row() -> void:
	_status_row = HBoxContainer.new()
	_status_row.name = "StatusRow"
	_status_row.add_theme_constant_override("separation", 6)
	_status_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tl: Control = $TopLeft
	_status_row.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_status_row.position = Vector2(tl.offset_left, tl.offset_bottom + 8.0)
	add_child(_status_row)

func _poll_status_effects() -> void:
	var player := get_tree().get_first_node_in_group("player")
	var active: Dictionary = {}
	if player and "status_fx" in player and player.status_fx:
		active = player.status_fx.active
	for status in _STATUS_ICONS:
		var has: bool = active.has(status)
		var icon: Control = _status_icons.get(status)
		if has and icon == null:
			_status_icons[status] = _spawn_status_icon(status)
		elif not has and icon != null:
			_despawn_status_icon(status, icon)
		if has and _status_icons.has(status):
			_update_status_icon(_status_icons[status], active[status])

func _spawn_status_icon(status: int) -> Control:
	var data: Array = _STATUS_ICONS[status]
	var box := PanelContainer.new()
	box.custom_minimum_size = Vector2(_STATUS_ICON_SIZE, _STATUS_ICON_SIZE)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.026, 0.030, 0.034, 0.78)
	sb.border_color = data[1]
	sb.border_width_bottom = 2
	sb.set_corner_radius_all(4)
	box.add_theme_stylebox_override("panel", sb)
	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 2)
	box.add_child(vb)
	var icon_path: String = data[2]
	if ResourceLoader.exists(icon_path):
		var picture := ITEM_ICONS.lit(&"", 26.0, load(icon_path) as Texture2D)
		picture.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		(picture.get_child(0) as CanvasItem).self_modulate = Color(2.1, 2.0, 1.86)  # so small on the street, a dark boot needs it
		vb.add_child(picture)
	else:
		var lbl := Label.new()
		lbl.text = data[0]
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.add_theme_font_size_override("font_size", 16)
		vb.add_child(lbl)
	var bar_bg := ColorRect.new()
	bar_bg.color = Color(0.0235294, 0.0588235, 0.0745098)
	bar_bg.custom_minimum_size = Vector2(_STATUS_ICON_SIZE - 8.0, 3.0)
	vb.add_child(bar_bg)
	var bar_fill := ColorRect.new()
	bar_fill.name = "Fill"
	bar_fill.color = data[1]
	bar_fill.size = Vector2(_STATUS_ICON_SIZE - 8.0, 3.0)
	bar_bg.add_child(bar_fill)
	if _reduce_motion:
		_status_row.add_child(box)
		return box
	box.modulate.a = 0.0
	box.scale = Vector2(0.6, 0.6)
	box.pivot_offset = box.custom_minimum_size * 0.5
	_status_row.add_child(box)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(box, "modulate:a", 1.0, 0.2)
	tw.tween_property(box, "scale", Vector2.ONE, 0.2)
	return box

func _update_status_icon(icon: Control, state: Dictionary) -> void:
	var fill := icon.find_child("Fill", true, false) as ColorRect
	if fill == null:
		return
	var t: float = float(state.get("t", 0.0))
	var mx: float = maxf(float(state.get("max", 1.0)), 0.001)
	fill.size.x = (_STATUS_ICON_SIZE - 8.0) * clampf(t / mx, 0.0, 1.0)

func _despawn_status_icon(status: int, icon: Control) -> void:
	_status_icons.erase(status)
	if _reduce_motion:
		icon.queue_free()
		return
	var tw := create_tween()
	tw.tween_property(icon, "modulate:a", 0.0, 0.2)
	tw.tween_callback(icon.queue_free)

## T13: сравнение оружия при переключении. WeaponManager — узел игрока
## (player_3d.gd, оружие находят в мире) — ищем его по имени мягко,
## без него виджет просто не появляется.
func _setup_weapon_compare() -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player == null:
		return
	var wm := player.get_node_or_null("WeaponManager")
	if wm == null or not wm.has_signal("weapon_switched"):
		return
	var ui_script := load("res://scripts/ui/weapon_compare_ui.gd")
	var ui := CanvasLayer.new()
	ui.set_script(ui_script)
	add_child(ui)
	_compare = ui
	wm.weapon_switched.connect(ui.on_weapon_switched)
	ui.placed.connect(_dock_notice)

var _compare: CanvasLayer
const _NOTICE_GAP := 8.0
const _NOTICE_EDGE := 12.0
var _notice_fade: Tween


## A short, measured strip. Reserve both upper corners and the centre of the
## sight even at 360 px. A full copy of long notices remains in the event log.
func _fit_notice(card: PanelContainer) -> void:
	var vp := get_viewport().get_visible_rect().size
	var safe := _TOUCH_LAYOUT.safe_rect(vp, _safe_area_inset)
	var unit := clampf(_Sheet.sheet_scale(get_viewport()), 1.0, 1.5)
	var font_size := maxi(roundi(16.0 * unit), ceili(12.0 / _TOUCH_LAYOUT.pixel_ratio(get_viewport())))
	notice.add_theme_font_size_override("font_size", font_size)
	var line := notice.get_theme_font("font").get_string_size(notice.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var width := minf(388.0 * unit, maxf(150.0, safe.size.x - 528.0))
	card.custom_minimum_size = Vector2(minf(width, ceilf(line.x + 42.0)), 0.0)
	card.reset_size()
	_dock_notice()


func _dock_notice() -> void:
	var card := get_node_or_null("Ref3NoticeCard") as PanelContainer
	if card == null or not is_instance_valid(notice) or not is_inside_tree():
		return
	var other: Rect2 = _compare.card_rect() if is_instance_valid(_compare) else Rect2()
	if card.visible and other.has_area() and _compare.says(notice.text):
		notice.text = ""
		card.hide()
		return
	var vp := get_viewport().get_visible_rect().size
	var safe := _TOUCH_LAYOUT.safe_rect(vp, _safe_area_inset)
	var hint := TutorialSystem.hint_rect()
	var top := safe.position.y + _NOTICE_EDGE
	if hint.has_area():
		top = maxf(top, hint.end.y + _NOTICE_GAP)
	var limit := vp.y * 0.5 - 40.0
	if other.has_area():
		limit = minf(limit, other.position.y - _NOTICE_GAP)
	card.position = Vector2(safe.get_center().x - card.size.x * 0.5, top).round()
	# If another panel occupies both lanes, let it finish first. The original
	# timer still retires the message, so stale notices never play back.
	card.visible = not notice.text.is_empty() and top + card.size.y <= limit


func _draw_notice_tick(card: PanelContainer) -> void:
	var c := Vector2(14.0, roundf(card.size.y * 0.5))
	card.draw_colored_polygon(PackedVector2Array([c + Vector2.UP * 5, c + Vector2.RIGHT * 4,
		c + Vector2.DOWN * 5, c + Vector2.LEFT * 4]), ThemeProvider.COLOR_SODIUM)


## 3.15: damage direction indicator. `scripts/effects/damage_indicator.gd` and
## `scenes/effects/damage_indicator.tscn` were both committed and complete
## (pointer texture, screen-space direction math, its own ember shader) and
## player_3d.gd already emits EventBus.player_damage_direction from the real
## hit path — but no scene anywhere instantiated the indicator, so the pointer
## never rendered. This is the missing instance link only; the effect itself is
## unchanged.
var _damage_indicator: CanvasLayer = null

func _setup_damage_indicator() -> void:
	if _damage_indicator != null:
		return
	var indicator_scene: PackedScene = load("res://scenes/effects/damage_indicator.tscn")
	if indicator_scene == null:
		return
	_damage_indicator = indicator_scene.instantiate() as CanvasLayer
	if _damage_indicator == null:
		return
	add_child(_damage_indicator)

## A nested CanvasLayer keeps drawing even when the HUD layer it hangs under is
## hidden, so the indicator mirrors the HUD's own visibility instead.
func _sync_damage_indicator_visibility() -> void:
	if _damage_indicator != null and is_instance_valid(_damage_indicator):
		_damage_indicator.visible = visible
	if _number_layer != null:
		_number_layer.visible = visible

## T15: колесо быстрых слотов (удержание + аналоговый выбор из 6).
var _quick_wheel: Control = null

func _on_touch_wheel_pressed() -> void:
	if is_instance_valid(_quick_wheel):
		_quick_wheel.open()

func _on_touch_wheel_released() -> void:
	if is_instance_valid(_quick_wheel):
		_quick_wheel.close(true)

func _setup_quick_wheel() -> void:
	var wheel_script := load("res://scripts/ui/quick_wheel_ui.gd")
	_quick_wheel = Control.new()
	_quick_wheel.set_script(wheel_script)
	add_child(_quick_wheel)

func _setup_weight_bar() -> void:
	var w := $WeightBar
	if not w:
		return
	var inv := get_tree().root.get_node_or_null("InventoryManager")
	if inv and inv.has_method("weight_ratio"):
		var ratio: float = inv.weight_ratio()
		w.value = ratio * 100.0
		_set_weight_color(w, ratio)
	var poll := Timer.new()
	poll.name = "WeightPollTimer"
	poll.wait_time = 0.2
	poll.autostart = true
	poll.timeout.connect(_poll_weight)
	add_child(poll)

## Бары шум/заметность (спека 3.10/3.11). Заполняются по игроку.
## get_node_or_null, а не $: при отсутствии ноды $ роняет весь _ready() HUD-а
## ("Node not found: TopLeft/NoiseLabel"), и вместе с ним гаснут HP/батарея.
## Ниже по коду все обращения и так закрыты проверками `if noise_fill:`.
@onready var noise_fill: ColorRect = get_node_or_null("TopLeft/NoiseF") as ColorRect
@onready var noise_caption: Label = get_node_or_null("TopLeft/NoiseLabel") as Label
@onready var vis_fill: ColorRect = get_node_or_null("TopLeft/VisibilityF") as ColorRect
@onready var vis_caption: Label = get_node_or_null("TopLeft/VisibilityLabel") as Label

func _poll_noise_visibility() -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player == null:
		if noise_fill:
			noise_fill.visible = false
		if vis_fill:
			vis_fill.visible = false
		return
	var noise: float = 0.0
	if player.has_method("get_noise_level"):
		noise = float(player.get_noise_level())
	elif "noise_level" in player:
		noise = float(player.noise_level)
	_noise_shown = move_toward(_noise_shown, clampf(noise, 0.0, 1.0), GLIDE_PER_TICK)
	noise = _noise_shown
	var vis: float = 1.0
	if "visibility" in player:
		vis = float(player.visibility)
	_vis_shown = move_toward(_vis_shown, clampf(vis, 0.0, 1.0), GLIDE_PER_TICK)
	vis = _vis_shown
	if noise_fill:
		noise_fill.size.x = noise * BAR_W
		noise_fill.color = _pick_noise_color(noise)
	if _vis_gauge != null and is_instance_valid(_vis_gauge):
		_vis_gauge.ratio = vis  # slate calm -> amber alert -> muted rust in a chase
		_vis_gauge.queue_redraw()
	var loud := noise >= _NOISE_SHOWN
	if loud != _noise_loud:
		_noise_loud = loud
		_FADE.show_for([noise_caption, get_node_or_null("TopLeft/NoiseT"), noise_fill], 1.5, 0.0, loud)
	var seen := vis >= _VIS_SHOWN
	if seen != _vis_seen:
		_vis_seen = seen
		_FADE.show_for([vis_caption, _vis_gauge], 1.5, 0.0, seen)

## The noise row stays, but subdued: a calm slate line warming to brass, with
## no ember-red treatment. Visibility moved to the theme's vector gauge above.
const GLIDE_PER_TICK: float = 0.15  # of a full bar, per 0.1 s poll
const _NOISE_CALM := Color(0.322, 0.427, 0.478, 0.78)
const _NOISE_WARN := Color(0.831, 0.663, 0.306, 0.86)
var _noise_shown: float = 0.0
var _vis_shown: float = 0.0

func _pick_noise_color(v: float) -> Color:
	return _NOISE_CALM.lerp(_NOISE_WARN, clampf(v, 0.0, 1.0))

## 3.6 Спека: прицел меняет цвет по наведению на врага
## YAGNI: не делаем RayCast-tick, а слушаем EventBus.
## WAVE 6 P4: crosshair_state_changed раньше не слал никто и никогда -
## прицел был статичным ColorRect на одном and том же цвете всю игру.
## Теперь настоящая TextureRect-иконка (crosshair_64.png), а "hit" —
## не персистентное состояние, а отдельная вспышка hitmarker_64.png.
@onready var _crosshair: TextureRect = $Crosshair
@onready var _hit_marker: TextureRect = $HitMarker
var _hit_tween: Tween
var _crosshair_mat: ShaderMaterial
var _hit_marker_mat: ShaderMaterial

const _RETICLE_OUTLINE_SHADER := preload("res://assets/shaders/ui_reticle_outline.gdshader")
const CROSSHAIR_OUTLINE_COLOR := Color(0.0235294, 0.0588235, 0.0745098, 0.95)
const CROSSHAIR_OUTLINE_PX: float = 1.5
const RELOAD_OUTLINE_WIDTH: float = 6.0
const RELOAD_ARC_WIDTH: float = 3.0

const _CROSSHAIR_NAMES: Dictionary = {
	"default": Color(0.97, 0.94, 0.86, 0.96),   # warm white, hipfire (outlined for sodium)
	"aim": Color(0.96, 0.85, 0.50, 0.98),       # lit sodium brass, aiming down sights
	"enemy": Color(0.96, 0.36, 0.28, 0.98),     # ember alert
	"disabled": Color(0.74, 0.70, 0.62, 0.88),  # muted weathered brass (empty mag)
}

static func _srgb_to_linear_channel(c: float) -> float:
	return c / 12.92 if c <= 0.04045 else pow((c + 0.055) / 1.055, 2.4)

static func relative_luminance(col: Color) -> float:
	return 0.2126 * _srgb_to_linear_channel(col.r) + 0.7152 * _srgb_to_linear_channel(col.g) + 0.0722 * _srgb_to_linear_channel(col.b)

static func blend_over(fg: Color, bg: Color) -> Color:
	var a := clampf(fg.a, 0.0, 1.0)
	return Color(lerpf(bg.r, fg.r, a), lerpf(bg.g, fg.g, a), lerpf(bg.b, fg.b, a), 1.0)

static func wcag_contrast(a: Color, b: Color) -> float:
	var la := relative_luminance(a)
	var lb := relative_luminance(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)

func _setup_reticle_materials() -> void:
	if _crosshair != null:
		_crosshair_mat = ShaderMaterial.new()
		_crosshair_mat.shader = _RETICLE_OUTLINE_SHADER
		_crosshair_mat.set_shader_parameter(&"outline_color", CROSSHAIR_OUTLINE_COLOR)
		_crosshair_mat.set_shader_parameter(&"fg_color", _CROSSHAIR_NAMES["default"])
		_crosshair_mat.set_shader_parameter(&"outline_px", CROSSHAIR_OUTLINE_PX)
		_crosshair_mat.set_shader_parameter(&"use_fg_override", true)
		_crosshair_mat.set_shader_parameter(&"rect_px", _crosshair.size)
		_crosshair.material = _crosshair_mat
		_apply_crosshair_style()
		_crosshair.modulate = _CROSSHAIR_NAMES["default"]
	if _hit_marker != null:
		_hit_marker_mat = ShaderMaterial.new()
		_hit_marker_mat.shader = _RETICLE_OUTLINE_SHADER
		_hit_marker_mat.set_shader_parameter(&"outline_color", CROSSHAIR_OUTLINE_COLOR)
		_hit_marker_mat.set_shader_parameter(&"outline_px", CROSSHAIR_OUTLINE_PX)
		_hit_marker_mat.set_shader_parameter(&"use_fg_override", false)
		_hit_marker.material = _hit_marker_mat


enum CrosshairStyle { OFF, DOT, CLASSIC }

## Settings, Controls: no crosshair, a point, or thin arms. The arc of a reload and the mark of a hit are news and stay in every style.
func _apply_crosshair_style() -> void:
	var style := int(SettingsManager.get_setting("crosshair_style", CrosshairStyle.DOT))
	_crosshair.visible = style != CrosshairStyle.OFF
	_crosshair_mat.set_shader_parameter(&"style", clampi(style, CrosshairStyle.DOT, CrosshairStyle.CLASSIC))


var _reticle_held := false

## With a gun in the hands the crosshair and the count of its rounds are always there; without one they only answer to a fight.
func _hold_reticle(held: bool) -> void:
	if held == _reticle_held:
		return
	_reticle_held = held
	_FADE.settle([_crosshair, ammo_val, _reserve], 1.0 if held else 0.0, "self_modulate:a")


var _reticle_weapon: WeaponBase
var _reload_progress := -1.0
var _reload_ring: Control
var _base_scale := 1.0


## Use the same clock as the chamber, including tactical reloads and interruptions.
func _track_reticle(weapon: WeaponBase) -> void:
	var loading := is_instance_valid(weapon) and weapon.is_reloading()
	var progress := clampf(weapon.get_reload_progress(), 0.0, 1.0) if loading else -1.0
	if progress != _reload_progress:
		if progress >= 0.0 and _reload_progress < 0.0:
			_wake_combat()
		_reload_progress = progress
		_reload_ring.visible = loading
		_reload_ring.queue_redraw()
	var scale_up := 0.0
	if not _quiet and not loading and is_instance_valid(weapon):
		scale_up = (0.62 if weapon.pellets > 1 else 0.38) * weapon._bloom * weapon._bloom
	_crosshair.scale = Vector2.ONE * (_base_scale + scale_up)
	_crosshair_mat.set_shader_parameter(&"zoom", _crosshair.scale.x)


func _draw_reload_arc() -> void:
	if _reload_progress < 0.0:
		return
	var radius := maxf(22.0, _crosshair.size.x * 0.45)
	_reload_ring.draw_arc(Vector2.ZERO, radius, 0.0, TAU, 48, CROSSHAIR_OUTLINE_COLOR, RELOAD_OUTLINE_WIDTH, true)
	_reload_ring.draw_arc(Vector2.ZERO, radius, -PI * 0.5, TAU * _reload_progress - PI * 0.5, 48, ThemeProvider.COLOR_SODIUM, RELOAD_ARC_WIDTH, true)


func _update_crosshair(state: StringName) -> void:
	if state in [&"hit", &"critical"]:
		_flash_hit_marker(state == &"critical")
		return
	if _crosshair == null:
		return
	if _CROSSHAIR_NAMES.has(state):
		var col: Color = _CROSSHAIR_NAMES[state]
		_crosshair.modulate = col
		if _crosshair_mat != null:
			_crosshair_mat.set_shader_parameter(&"fg_color", col)
	_base_scale = 0.7 if state == &"aim" else 1.0
	_track_reticle(_reticle_weapon)


func _clear_marker() -> void:
	if _hit_tween != null and _hit_tween.is_valid():
		_hit_tween.kill()
	_hit_marker.modulate.a = 0.0


func _flash_hit_marker(critical: bool = false) -> void:
	if _hit_marker == null:
		return
	_clear_marker()
	if _quiet or not bool(SettingsManager.get_setting("hitmarkers", true)):
		return
	_hit_marker.modulate = ThemeProvider.COLOR_SODIUM if critical else ThemeProvider.COLOR_TEXT_LIGHT
	_hit_marker.scale = Vector2.ONE * (1.32 if critical else 1.0)
	_hit_tween = create_tween()
	_hit_tween.tween_property(_hit_marker, "modulate:a", 0.0, 0.30 if critical else 0.19)


## Last state the bus reported, so the empty-magazine override below can be
## lifted again the moment ammo comes back.
var _crosshair_state: StringName = &"default"
## -1 = no ammo_changed has arrived yet, so nothing overrides the crosshair.
var _ammo_current: int = -1

## Triggered по сигналу EventBus.crosshair_state_changed.
## Caller: игрок или система взаимодействия.
func _on_crosshair_state(state: StringName) -> void:
	_wake_combat()
	# "hit" is a one-shot marker flash, not a persistent colour state - it must
	# keep working even with an empty magazine.
	if state in [&"hit", &"critical"]:
		_update_crosshair(state)
		return
	_crosshair_state = state
	_apply_crosshair_state()

## 3.6: the state table has a "disabled" colour documented as "недоступно", but
## nothing could ever reach it. An empty magazine is the one such condition the
## HUD can see for itself (EventBus.ammo_changed, already connected here), so it
## overrides the bus-reported state until a reload refills. "enemy" comes from
## the aim scan below - the bus itself only ever reports "default" (on fire) and
## the one-shot "hit" (enemy damaged).
func _apply_crosshair_state() -> void:
	if _ammo_current == 0:
		_update_crosshair(&"disabled")
	elif _aiming_at_enemy:
		_update_crosshair(&"enemy")
	else:
		_update_crosshair(_crosshair_state)

## The "enemy" colour had no producer anywhere in the project: the weapon emits
## "default" on fire, an enemy emits "hit" when hurt, and nothing ever said what
## the crosshair was pointed at. The HUD resolves the missing state itself, over
## the cone weapon_base.gd::_apply_auto_aim uses (12 deg), so the crosshair
## lights up on exactly the target auto-aim would help with. Runs on the
## existing 0.1 s NV poll.
const _AIM_CONE_DEG: float = 12.0
const _AIM_RANGE: float = 40.0
var _aiming_at_enemy: bool = false

func _poll_aim_target() -> void:
	if not GameManager.is_playing() or UIManager.is_hud_blocked():
		_set_aiming_at_enemy(false)
		return
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null:
		_set_aiming_at_enemy(false)
		return
	var from: Vector3 = cam.global_position
	var forward: Vector3 = -cam.global_transform.basis.z
	var min_dot: float = cos(deg_to_rad(_AIM_CONE_DEG))
	var best: Node3D = null
	var best_dot: float = min_dot
	for e in get_tree().get_nodes_in_group("enemies"):
		if not (e is Node3D) or not is_instance_valid(e) or not ("monster_id" in e):
			continue
		if "ai_state" in e and int(e.ai_state) == BaseMonster.State.DEAD:
			continue
		if e.has_method("is_perceptible") and not e.is_perceptible():
			continue
		var to_enemy: Vector3 = (e as Node3D).global_position - from
		var dist: float = to_enemy.length()
		if dist > _AIM_RANGE or dist < 0.01:
			continue
		var dot: float = forward.dot(to_enemy / dist)
		if dot > best_dot:
			best_dot = dot
			best = e
	var target: Node3D = best if (best != null and _has_clear_shot(cam, best)) else null
	_set_aiming_at_enemy(target != null)
	if target != null:
		_show_enemy_bar(StringName(target.get("monster_id")), _hp_ratio_of(target), target)

## One raycast for the single best candidate rather than one per enemy per tick:
## the crosshair must not light up on a monster standing behind a wall. The ray
## starts at the camera, which sits inside the player's own capsule, so that
## body is excluded; whatever it does hit has to belong to an enemy.
func _has_clear_shot(cam: Camera3D, enemy: Node3D) -> bool:
	var space := cam.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(cam.global_position, enemy.global_position + Vector3(0, 1.0, 0))
	var player := get_tree().get_first_node_in_group("player")
	var exclude_rids: Array[RID] = []
	if player is CollisionObject3D:
		exclude_rids.append((player as CollisionObject3D).get_rid())
	query.exclude = exclude_rids
	var result := space.intersect_ray(query)
	if result.is_empty():
		return false
	var collider: Object = result.get("collider")
	return collider is Node3D and (collider as Node3D).is_in_group("enemies")

func _set_aiming_at_enemy(on: bool) -> void:
	if on == _aiming_at_enemy:
		return
	_aiming_at_enemy = on
	if on:
		_wake_combat()
	_apply_crosshair_state()


func _poll_weight() -> void:
	var w := $WeightBar
	if not w:
		return
	var inv := get_tree().root.get_node_or_null("InventoryManager")
	if inv and inv.has_method("weight_ratio"):
		var ratio: float = inv.weight_ratio()
		w.value = ratio * 100.0
		_set_weight_color(w, ratio)

## RELEASE CONVERGENCE STEP 4: a headless_suite language-switch scenario
## (mid scene-reload) intermittently fired this while the HUD was detached
## from the tree - get_tree() returning null then crashed on .root. Same
## root cause as world_env_setup.gd's _on_district_stage_changed guard
## below; the fix is the same shape: no-op when not attached, there is
## nothing meaningful to update on a detached node anyway.
func _on_weight_changed(weight: float) -> void:
	if not is_inside_tree():
		return
	var w := $WeightBar
	if not w:
		return
	var ratio := weight
	var inv := get_tree().root.get_node_or_null("InventoryManager")
	if inv and inv.has_method("weight_ratio"):
		ratio = inv.weight_ratio()
	w.value = clampf(ratio * 100.0, 0.0, 100.0)
	_set_weight_color(w, ratio)

func _set_weight_color(w: Control, ratio: float) -> void:
	if ratio < 0.5:
		w.modulate = Color(0.373, 0.541, 0.306)
	elif ratio < 0.8:
		w.modulate = Color(0.788, 0.635, 0.290)
	else:
		w.modulate = Color(0.752941, 0.223529, 0.168627)

func _on_game_state(state: int) -> void:
	visible = state == GameManager.GameState.PLAYING or state == GameManager.GameState.PAUSED
	if visible:
		# HUD лежит на layer 20, а все экраны UIManager — на layer 10, поэтому
		# бары и кнопка паузы рисовались ПОВЕРХ меню паузы и «Кодекса».
		# UIManager уже сообщает, когда открыт блокирующий экран, — слушаем его.
		visible = not UIManager.is_hud_blocked()
	_sync_damage_indicator_visibility()

## UIManager emits this whenever a blocking screen (map, pause, settings,
## inventory, death, win) opens or closes. Unslop pass: isolate the HUD root,
## toasts and touch clusters with the theme helper, and dim the world behind
## the modal with the theme's rgba(4,9,12,0.84) backdrop.
func _on_hud_visibility(v: bool) -> void:
	if not is_inside_tree():
		return  # the route that took this world away hides the HUD of the next one
	var show_hud: bool = v and not UIManager.is_hud_blocked()
	if not v:
		InputService.attack_held = false  # an overlay can swallow the button's release
	UnslopVisualTheme.set_modal_isolated(_modal_hud_nodes(), not show_hud)
	visible = show_hud
	# The isolation pass restores every hidden modal node when the modal closes,
	# and that included the phone control clusters. On a desktop rig the HUD
	# must keep them hidden: only has_touch_ui() may ever turn them on.
	for path: String in ["BottomLeft", "BottomRight"]:
		var cluster := get_node_or_null(path) as CanvasItem
		if cluster != null:
			cluster.visible = has_touch_ui()
	_sync_damage_indicator_visibility()
	if _modal_backdrop_rect != null:
		# Only a real blocking screen dims the world; trailer mode / photo mode
		# also hide the HUD but must not put a plate over the scene.
		_modal_backdrop_rect.visible = not show_hud and UIManager.is_hud_blocked()

func _modal_hud_nodes() -> Array:
	var nodes: Array = [self]
	for path: String in ["BottomLeft", "BottomRight", "BottomCenter"]:
		var n := get_node_or_null(path)
		if n != null and (n is CanvasItem or n is CanvasLayer):
			nodes.append(n)
	var toast := get_tree().root.get_node_or_null("ToastManager") if is_inside_tree() else null
	# A log deliberately opened from Pause must stay readable over the modal.
	if toast != null and (toast is CanvasItem or toast is CanvasLayer) \
			and (not toast.has_method(&"is_log_open") or not bool(toast.call("is_log_open"))):
		nodes.append(toast)
	return nodes

func _setup_modal_backdrop() -> void:
	if _modal_backdrop != null and is_instance_valid(_modal_backdrop):
		return
	_modal_backdrop = CanvasLayer.new()
	_modal_backdrop.name = "UnslopModalBackdrop"
	_modal_backdrop.layer = 9  # below UIManager screens (10), above the world
	_modal_backdrop_rect = ColorRect.new()
	_modal_backdrop_rect.color = UnslopVisualTheme.COL_BG_MODAL_BACKDROP
	_modal_backdrop_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_modal_backdrop_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_modal_backdrop_rect.visible = false
	_modal_backdrop.add_child(_modal_backdrop_rect)
	add_child(_modal_backdrop)
	# A modal may already be open when this deferred setup runs, and Trailer Mode keeps the picture clear.
	_on_hud_visibility(not UIManager.is_hud_blocked() and not bool(SettingsManager.get_setting("trailer_mode", false)))

## The bridge adds a second centered objective line to this HUD. The tracker
## (quest_tracker_hud.gd) is the single owned line, so hide the duplicate
## as soon as it is parented here.
func _on_child_entered(node: Node) -> void:
	if node.name == &"Wave2Objective" and node is Control:
		(node as Control).visible = false

## The visibility row: a minimal theme vector eye + 3 px line instead of the
## old 220 px red bar. The legacy ColorRects stay for fade bookkeeping only.
func _setup_visibility_gauge() -> void:
	var parent := get_node_or_null("TopLeft") as Control
	if parent == null or _vis_gauge != null:
		return
	var track := get_node_or_null("TopLeft/VisibilityT") as Control
	if track != null:
		track.visible = false
	if vis_fill != null:
		vis_fill.visible = false
	_vis_gauge = _EyeGauge.new()
	_vis_gauge.name = "VisibilityGauge"
	_vis_gauge.custom_minimum_size = Vector2(BAR_LEN, 2.0)
	_vis_gauge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(_vis_gauge)

func has_touch_ui() -> bool:
	return DisplayServer.is_touchscreen_available() or _TOUCH_LAYOUT.is_mobile() \
		or Input.emulate_touch_from_mouse \
		or (OS.is_debug_build() and OS.get_environment("TLS_FORCE_MOBILE_TOUCH") == "1")

## GDD V.1 3.7: the prompt said what the interaction does ("Open", "Search",
## "Repair") but never which button does it. The key is read from the project's
## own "interact" action, so a rebound control shows the player's own binding;
## touch builds already get an on-screen button (_pulse_interact_button) and
## take no key prefix. The action is bound by physical keycode in project.godot,
## so keycode == KEY_NONE is the normal case here, not an edge one.
func _interact_key_hint() -> String:
	if has_touch_ui() or not InputMap.has_action(&"interact"):
		return ""
	for ev in InputMap.action_get_events(&"interact"):
		if ev is InputEventKey:
			var key := ev as InputEventKey
			var code: int = key.keycode if key.keycode != KEY_NONE else key.physical_keycode
			if code != KEY_NONE:
				return "[%s] " % OS.get_keycode_string(code)
	return ""

func _apply_touch_visibility() -> void:
	if not has_touch_ui():
		for path in ["BottomLeft", "BottomRight"]:
			var n := get_node_or_null(path) as CanvasItem
			if n != null:
				n.visible = false
		($BtnPause as Button).self_modulate.a = 0.5  # Esc pauses on a keyboard, the button only rests there
		return
	# The desktop branch above hides the clusters, so the switch back to the
	# phone HUD has to turn them on again.
	for path: String in ["BottomLeft", "BottomRight"]:
		var n := get_node_or_null(path) as CanvasItem
		if n != null:
			n.visible = true
	_apply_button_size()
	EventBus.settings_changed.connect(func(key: String, _value: Variant) -> void:
		if key in ["button_size", "one_handed", "hud_layout", "auto_sprint"]:
			_show_slots()
			_sync_flash_actions()
			_apply_mobile_metrics()
			if _PUBG_TOUCH.is_minimal() and _prompt_key != null:
				_prompt_key.hide()
				_prompt_key.mouse_filter = Control.MOUSE_FILTER_IGNORE
			elif not _PUBG_TOUCH.is_minimal() and _interact_live:
				_show_prompt_key(true)
			if not _PUBG_TOUCH.is_minimal() and _utility_tray != null:
				_utility_tray.hide())
	_install_joystick()

const _TOUCH_LAYOUT := preload("res://scripts/ui/hud_touch_layout.gd")
const _TERMINAL_LAYOUT := preload("res://scripts/ui/terminal_layout.gd")
const _PUBG_TOUCH := preload("res://scripts/ui/pubg_touch_arc_layout.gd")
var _pubg_layout_report: Dictionary = {}

func _apply_button_size() -> void:
	var factor := clampf(float(SettingsManager.get_setting("button_size", 1.0)), UiScale.min_touch() / TOUCH_BTN.x, 2.0)
	_place_action_cluster(factor)
	_light_flash_key()

## The torch on its key burns amber while the one in the hand does, and is plain steel when that is off.
func _light_flash_key() -> void:
	var key := get_node_or_null("BottomRight/BtnFlash") as Button
	var player := GameManager.player
	if key != null and has_touch_ui():
		var burns: bool = is_instance_valid(player) and "flashlight_enabled" in player and bool(player.flashlight_enabled)
		key.icon = _PUBG_TOUCH.face(&"BtnFlashOn" if burns else &"BtnFlash")

## A phone rotation (or the windowed touch audit) must rebuild absolute arcs,
## not just scale the old corner cluster.
func _on_viewport_resized() -> void:
	_apply_safe_area()
	var vp: Vector2 = get_viewport().get_visible_rect().size
	if has_touch_ui():
		_apply_mobile_metrics()
	Ref3HudDirector.deduplicate_joystick(self, vp, _safe_area_inset)
	_layout_status()
	var card := get_node_or_null("Ref3NoticeCard") as PanelContainer
	if card != null:
		_fit_notice(card)


## Convert screen pixels to HUD units after viewport stretch and the player's touch-size setting.
func _apply_mobile_metrics() -> void:
	var ratio := _TOUCH_LAYOUT.pixel_ratio(get_viewport())
	for control: Control in find_children("*", "Control", true, false):
		if not (control is Button or control is Label):
			continue
		var factor: float = $BottomRight.scale.x if $BottomRight.is_ancestor_of(control) else 1.0
		if $BottomCenter.is_ancestor_of(control):
			factor = 1.0 / minf(1.0, ratio)
		elif $TopLeft.is_ancestor_of(control):
			factor = _vital_scale()
		var baseline: int = control.get_meta(&"hud_font_base", control.get_theme_font_size("font_size"))
		control.set_meta(&"hud_font_base", baseline)
		control.add_theme_font_size_override("font_size", maxi(baseline, ceili(12.0 / (ratio * factor))))
	for value: Label in [bat_val, hp_val, stam_val]:
		_seat_value(value)
	var target := Vector2.ONE * _TOUCH_LAYOUT.pause_extent(get_viewport())
	var pause_button := $BtnPause as Button
	pause_button.custom_minimum_size = target
	pause_button.offset_right = -16.0 - _safe_area_inset.z
	pause_button.offset_left = pause_button.offset_right - target.x
	pause_button.offset_bottom = pause_button.offset_top + target.y
	var map_button := get_node_or_null("MapButton") as Button
	if map_button != null:
		map_button.custom_minimum_size = target
		map_button.size = Vector2(UiScale.min_touch() * 1.5, UiScale.min_touch()).max(target)
	_apply_button_size()

## Rebuild from absolute geometry for either hand. Never scale a scaled parent.
func _place_action_cluster(factor: float) -> void:
	if not has_touch_ui():
		_TOUCH_LAYOUT.arrange($BottomRight, 420.0, factor)
		return
	var vp := get_viewport().get_visible_rect().size
	for path: String in ["BottomLeft", "BottomRight"]:
		var cluster := get_node_or_null(path) as Control
		if cluster != null:
			cluster.clip_contents = false
			cluster.pivot_offset = Vector2.ZERO
			cluster.scale = Vector2.ONE

	var touch_cluster := get_node_or_null("BottomRight") as Control
	if touch_cluster == null:
		return
	var usable := _TOUCH_LAYOUT.safe_rect(vp, _safe_area_inset)
	var bottom_left := get_node_or_null("BottomLeft") as Control
	if bottom_left != null:
		var joy_side: float = _PUBG_TOUCH.joystick_side(usable.size, get_viewport())
		bottom_left.offset_left = _safe_area_inset.x
		bottom_left.offset_right = _safe_area_inset.x + joy_side
		bottom_left.offset_bottom = -_safe_area_inset.w
		bottom_left.offset_top = -_safe_area_inset.w - joy_side
	Ref3HudDirector.deduplicate_joystick(self, vp, _safe_area_inset)
	var joystick_end := (bottom_left.get_global_rect().end.x - usable.position.x) if bottom_left != null else 0.0
	_pubg_layout_report = _PUBG_TOUCH.apply_layout(touch_cluster, usable.size, usable.position, factor, _one_handed(), joystick_end)
	# The strike has a place of its own from the first second, gun or no gun; its picture says which of the two it is.
	var strike := touch_cluster.get_node_or_null("BtnAttack") as Button
	if strike != null:
		strike.icon = _PUBG_TOUCH.face(&"BtnAttack" if _weapon_present else &"BtnMelee")
	Wave2ComfortableHud.fit_hotbar(self, vp, _safe_area_inset)
	_sync_hotbar_spacing()
	call_deferred("_sync_hotbar_spacing")
	# The module styles every control it places. Mark them so the older Wave 2
	# skin does not overwrite the new tactical boxes on the next rest pass.
	for button_name: String in ["BtnAttack", "BtnSprint", "BtnStealth", "BtnInteract", "BtnJump", "BtnFlash",
			"BtnStrobe", "BtnWheel", "BtnReload", "BtnMelee", "BtnUV", "BtnDodge", "BtnInventory", "BtnWorkbench", "MapButton"]:
		var button := find_child(button_name, true, false) as Button
		if button != null:
			button.set_meta("_wave2_touch_style", true)

	_place_map_button_in_arc()
	_place_ammo_above_row(vp)
	_tidy_touch_captions()
	_park_interact(not _interact_live)
	var log_btn := get_node_or_null("LogToggle") as Control
	if log_btn != null and has_touch_ui():
		log_btn.visible = not _PUBG_TOUCH.is_minimal()
	if _interact_live:
		_place_prompt_key()
	_layout_status()

## Wave 3: the shared plate/icon cache must not keep textures alive after the
## HUD is gone (the touch audit swaps the HUD on every aspect change).
func _sync_hotbar_spacing() -> void:
	if is_inside_tree() and has_touch_ui():
		_PUBG_TOUCH.apply_bar_spacing(self, _pubg_layout_report)


func _exit_tree() -> void:
	_PUBG_TOUCH.clear_cache()


func _place_map_button_in_arc() -> void:
	var btn := get_node_or_null("MapButton") as Button
	if btn != null:
		btn.position = UiScale.log_map_row(get_viewport().get_visible_rect().size) + Vector2(UiScale.min_touch() * 1.5 + 8.0, 0.0)
		btn.hide()


## The magazine reads just above the weapon slots, clear of the thumb that fires.
func _place_ammo_above_row(vp: Vector2) -> void:
	var ammo := get_node_or_null("AmmoCounter") as Control
	var row: Rect2 = _pubg_layout_report.get("bar", Rect2())
	if ammo == null or not row.has_area():
		return
	var caption := ammo.get_node("AmmoCaption") as Label
	var line := ceilf(caption.get_combined_minimum_size().y) if caption.visible else 0.0
	caption.size.y = line
	ammo_val.position.y = line
	ammo_val.size.y = ceilf(ammo_val.get_combined_minimum_size().y)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var half: float = (ammo.offset_right - ammo.offset_left) * 0.5
	ammo.offset_bottom = row.position.y - 6.0 - vp.y
	ammo.offset_top = ammo.offset_bottom - line - ammo_val.size.y
	ammo.offset_left = row.get_center().x - half - vp.x
	ammo.offset_right = ammo.offset_left + half * 2.0
	_seat_rounds()


func _tidy_touch_captions() -> void:
	var arc_names: Array[String] = ["BtnSprint", "BtnStealth", "BtnInteract", "BtnJump", "BtnReload", "BtnMelee", "BtnUV", "BtnDodge"]
	for button_name: String in arc_names:
		var button := find_child(button_name, true, false) as Button
		if button != null and not button.text.is_empty():
			button.add_theme_font_size_override("font_size", 13)
			button.clip_text = true
			button.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	for button_name: String in ["BtnStrobe", "BtnWheel", "BtnInventory", "BtnWorkbench"]:
		var button := find_child(button_name, true, false) as Button
		if button != null and not button.text.is_empty():
			button.add_theme_font_size_override("font_size", 12)
			button.clip_text = true
			button.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	var map_button := get_node_or_null("MapButton") as Button
	if map_button != null and not map_button.text.is_empty():
		map_button.add_theme_font_size_override("font_size", 14)
		map_button.clip_text = true
		map_button.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING


func _one_handed() -> bool:
	return bool(SettingsManager.get_setting("one_handed", false))

## JoystickRing в сцене был просто нарисованным кольцом — двигать им игрока было
## нельзя. Вешаем на него virtual_joystick.gd, который пишет в InputService;
## отдельный джойстик из main_3d.gd больше не создаётся (было два кольца).
func _install_joystick() -> void:
	var ring := get_node_or_null("BottomLeft/JoystickRing") as Control
	if ring == null or ring.get_script() != null or ring.has_node("JoystickInput"):
		return
	ring.custom_minimum_size = Vector2.ZERO
	var js: Script = load("res://scripts/ui/virtual_joystick.gd")
	if js == null:
		return
	var joy := Control.new()
	joy.name = "JoystickInput"
	joy.set_script(js)
	joy.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	joy.mouse_filter = Control.MOUSE_FILTER_STOP
	ring.add_child(joy)

## THEME UNIFICATION P0: hud_3d.tscn's root is a CanvasLayer, not a
## Control, so it has no .theme property of its own and can't inherit one
## from an ancestor Window either (confirmed empirically: Window.theme
## does not propagate to Controls added later in this engine build/
## context, only Control-to-Control ancestry does). 19 individual leaf
## nodes used to hardcode theme = data/ui/theme_main.tres directly (a
## separate, rounded-corner, pre-chamfer-canon theme) - setting the real
## theme once on each top-level Control child here reaches every one of
## them via normal Control ancestry, same coverage as before.
func _apply_canonical_theme() -> void:
	var t := CraftThemeBridge.build()
	for child in get_children():
		if child is Control:
			(child as Control).theme = t

func _add_status_backing() -> void:
	var top_left := get_node_or_null("TopLeft") as Control
	if top_left == null or get_node_or_null("StatusBacking") != null:
		return
	var backing := Panel.new()
	backing.name = "StatusBacking"
	backing.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backing.add_theme_stylebox_override("panel", StyleBoxEmpty.new())  # every row brings its own plate: this is only the ground they take
	backing.position = Vector2(8.0, 8.0)
	add_child(backing)
	move_child(backing, top_left.get_index())

func _apply_safe_area() -> void:
	_inset_controls(UiScale.insets(get_viewport().get_visible_rect().size) - _safe_area_inset)

## Slides each edge of the corner controls by the inset of the side its anchor is on (an offset counts from its anchor): a fixed control keeps its size, a stretched one gives up the margin.
func _inset_controls(inset: Vector4) -> void:
	if inset == Vector4.ZERO:
		return
	_safe_area_inset += inset
	for path in ["TopLeft", "TopRight", "BtnPause", "AmmoCounter", "BottomLeft", "BottomRight", "BottomCenter"]:
		var ctrl := get_node_or_null(path) as Control
		if ctrl != null:
			ctrl.offset_left += lerpf(inset.x, -inset.z, ctrl.anchor_left)
			ctrl.offset_right += lerpf(inset.x, -inset.z, ctrl.anchor_right)
			ctrl.offset_top += lerpf(inset.y, -inset.w, ctrl.anchor_top)
			ctrl.offset_bottom += lerpf(inset.y, -inset.w, ctrl.anchor_bottom)
	var backing := get_node_or_null("StatusBacking") as Control
	if backing != null:
		backing.position += Vector2(inset.x, inset.y)

## Noise/visibility/ammo captions and the sprint/stealth touch
## buttons were hardcoded raw text (mixed Russian/English) in the .tscn
## with no code path ever overriding .text - permanently stuck in that
## exact mixed-language state in every locale.
func _on_language_changed(_language: String) -> void:
	_localize_static_labels()
	if _hp_caption:
		_hp_caption.text = LocalizationManager.t("HUD_HP")
	if _stam_caption:
		_stam_caption.text = LocalizationManager.t("HUD_STAMINA")
	if _bat_caption:
		_bat_caption.text = LocalizationManager.t("HUD_BATTERY")

func _localize_static_labels() -> void:
	var log_toggle := get_node_or_null("LogToggle") as Button
	if log_toggle != null:
		_name_log_button()
	if noise_caption != null:
		noise_caption.text = LocalizationManager.t("HUD_NOISE")
	if vis_caption != null:
		vis_caption.text = LocalizationManager.t("HUD_VISIBILITY")
	_apply_ammo_caption()
	var map_button := get_node_or_null("MapButton") as Button
	if map_button != null:
		map_button.text = LocalizationManager.t("MAP_TITLE")
	var captions := {"BtnSprint": "HUD_SPRINT", "BtnStealth": "HUD_STEALTH", "BtnStrobe": "TOUCH_STROBE", "BtnMelee": "TOUCH_MELEE", "BtnUV": "TOUCH_UV", "BtnWorkbench": "TOUCH_CRAFT"}
	var tips := {"BtnAttack": "KEY_ATTACK", "BtnSprint": "KEY_RUN", "BtnStealth": "KEY_STEALTH", "BtnInteract": "PROMPT_INTERACT", "BtnJump": "KEY_JUMP", "BtnFlash": "TOUCH_FLASH_BTN", "BtnStrobe": "TOUCH_STROBE", "BtnWheel": "INV_QUICK_ACCESS", "BtnReload": "KEY_RELOAD", "BtnMelee": "TOUCH_MELEE", "BtnUV": "TOUCH_UV", "BtnDodge": "TUT_DODGE", "BtnInventory": "KEY_INVENTORY", "BtnWorkbench": "TOUCH_CRAFT"}
	for button_name: String in tips:
		var button := get_node_or_null("BottomRight/" + button_name) as Button
		if button == null:
			continue
		button.tooltip_text = LocalizationManager.t(tips[button_name])
		if button_name == "BtnFlash":
			button.tooltip_text += "\n2× " + LocalizationManager.tf("HUD_OVERDRIVE_COST", [int(SettingsManager.difficulty_scale("overdrive_cost"))])
		if captions.has(button_name):
			button.text = LocalizationManager.t(captions[button_name])
	# Action pictograms are textures: the bundled UI font does not contain the old sword/arrow/ring glyphs.
	var attack := get_node_or_null("BottomRight/BtnAttack") as Button
	if attack != null:
		attack.text = ""
		attack.icon = preload("res://assets/textures/ui/btn_action_128.png")
		attack.add_theme_constant_override("icon_max_width", 48)
		attack.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_apply_button_size()

## The number stands beside the end of its bar, on the same line.
func _seat_value(value: Label) -> void:
	value.size = Vector2(BAR_W - BAR_LEN - 10.0, value.get_combined_minimum_size().y)
	value.position = Vector2(BAR_LEN + 10.0, (_bar_h(value.get_parent()) - value.size.y) * 0.5)


func _add_captions() -> void:
	var data := [
		[LocalizationManager.t("HUD_BATTERY"), $TopLeft/Bat, &"charge", Color("#d99b38")],
		[LocalizationManager.t("HUD_HP"), $TopLeft/HP, &"health", HP_WELL],
		[LocalizationManager.t("HUD_STAMINA"), $TopLeft/Stam, &"breath", Color("#7fc4d9")]
	]
	var outline_col := Color(0.0235294, 0.0588235, 0.0745098, 1.0)
	for d in data:
		# The sign in the cap says it in every language; the words stay for the reader of the screen and for the checks.
		var lbl := Label.new()
		lbl.text = d[0]
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lbl.add_theme_color_override("font_color", ThemeProvider.COLOR_CAPTION_WHITE)
		lbl.add_theme_font_size_override("font_size", 14)
		lbl.add_theme_color_override("font_outline_color", outline_col)
		lbl.add_theme_constant_override("outline_size", 2)
		lbl.hide()
		d[1].add_child(lbl)
		var bar: Control = d[1]
		var tall := _bar_h(bar)
		bar.size = Vector2(BAR_W, tall)
		var plate := _StatPlate.new()
		plate.name = "Plate"
		plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
		plate.glyph = d[2]
		plate.ink = d[3]
		plate.bar_h = tall
		plate.still = _reduce_motion
		plate.fill = {&"charge": bat_fill, &"health": hp_fill, &"breath": stam_fill}[d[2]]
		bar.add_child(plate)
		bar.move_child(plate, 0)
		for child: Node in bar.get_children():
			if child is ColorRect:
				child.hide()  # the plate cuts the channel
			elif child is TextureRect and String(child.name).ends_with("F"):
				var control := child as Control
				var width := control.size.x
				control.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
				control.scale = Vector2.ONE
				control.size = Vector2(width, tall)
				control.modulate = d[3]
		var icon := bar.get_node_or_null("Icon") as TextureRect
		if icon == null:
			icon = TextureRect.new()
			icon.name = "Icon"
			bar.add_child(icon)
		icon.texture = PubgTouchArcLayout.face(StringName("Vital_" + String(d[2])))
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		icon.modulate = Color.WHITE
		var side: float = {&"health": 25.0, &"charge": 23.0, &"breath": 21.0}[d[2]]
		icon.size = Vector2.ONE * side
		icon.position = Vector2(-BAR_CAP * 0.5 + 0.5, tall * 0.5) - icon.size * 0.5
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		match d[2]:
			&"charge": _bat_caption = lbl
			&"health": _hp_caption = lbl
			&"breath": _stam_caption = lbl
	for val: Label in [hp_val, stam_val, bat_val]:
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		val.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		val.add_theme_font_size_override("font_size", 16)
		_seat_value(val)
	_layout_extra_rows()


const HP_WELL := Color("#a83b2e")
const HP_WORN := ThemeProvider.COLOR_DANGER
const HP_LOW := ThemeProvider.COLOR_DANGER_TEXT

## Blood: deep while there is plenty, thinner and hotter towards its end; the number and the beat say it without colour.
func _ink_health() -> void:
	var ink := HP_LOW.lerp(HP_WORN, smoothstep(_LOW_HP, 0.45, _hp)).lerp(HP_WELL, smoothstep(0.45, 0.65, _hp))
	hp_fill.modulate = ink
	var plate := _hp_row.get_node_or_null("Plate") as _StatPlate
	if plate != null and plate.ink != ink:
		plate.ink = ink


func _layout_extra_rows() -> void:
	for caption: Label in [vis_caption, noise_caption]:
		if caption == null:
			continue
		caption.add_theme_font_size_override("font_size", 12)
		caption.add_theme_color_override("font_color", UnslopThemeStyler.MUTED)
		caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		caption.hide()
	if noise_fill != null:
		noise_fill.position = Vector2.ZERO
		noise_fill.size = Vector2(0.0, 2.0)


## Whole segments: a charge of 0.31 lights three of eight.
func _pip_fill(ratio: float) -> float:
	return ceilf(clampf(ratio, 0.0, 1.0) * _PIPS) / float(_PIPS)

## The seven separators of the segmented charge scale used to be seven
## ColorRect children, and every one of them was its own draw call. One
## control draws the whole set with a single draw_multiline.
class _BatteryPips extends Control:
	var pips: int = 8
	var bar_w: float = 220.0
	var bar_h: float = 10.0
	func _draw() -> void:
		var strokes := PackedVector2Array()
		for i in range(1, pips):
			var x: float = bar_w * float(i) / float(pips) - 1.0
			strokes.append(Vector2(x + bar_h * 0.15, 0.6))
			strokes.append(Vector2(x - bar_h * 0.15, bar_h - 0.6))
		draw_multiline(strokes, Color(ThemeProvider.COLOR_BG_DARK, 0.86), 1.3, true)

## A hairline on a monitor. On a phone in the hand the same line would be half as thick, and the health has to be read at a glance.
func _bar_h(row: Node) -> float:
	if not has_touch_ui():
		return 3.0
	return 12.0 if row == _hp_row else 9.0 if row == $TopLeft/Bat else 6.0


func _add_battery_pips() -> void:
	var row := $TopLeft/Bat as Control
	if row == null or row.get_node_or_null("Pips") != null:
		return
	var pips := _BatteryPips.new()
	pips.name = "Pips"
	pips.pips = _PIPS
	pips.bar_w = BAR_LEN
	pips.bar_h = _bar_h(row)
	pips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pips.position = Vector2.ZERO
	pips.size = Vector2(BAR_LEN, _bar_h(row))
	row.add_child(pips)

## The calm start (docs/HUD_PLAN.md rows 1 to 5): the battery's value shows only when low, the stamina value never, and the rows that
## carry no news begin faded.
func _finish_rows(hp_ratio: float, bat_ratio: float) -> void:
	_add_battery_pips()
	_ink_health()
	bat_val.visible = bat_ratio <= _BAT_LOW
	stam_val.visible = false
	_hp_hurt = hp_ratio < 0.999
	_stam_low = _stam < 0.999
	if not _stam_low:
		_FADE.settle([_stam_row])
	_FADE.settle([noise_caption, get_node_or_null("TopLeft/NoiseT"), noise_fill, vis_caption, _vis_gauge])
	if not _hp_hurt:
		_FADE.settle([$TopLeft/HP])
	_FADE.settle(_combat_items(), 0.0, "self_modulate:a")

func _combat_items() -> Array:
	var caption := get_node_or_null("AmmoCounter/AmmoCaption")
	return [caption] if _reticle_held else [_crosshair, caption, ammo_val, _reserve]

## The combat HUD shows on a shot, a hit, a change of ammunition or an enemy in the aim, and fades five seconds after the last of them.
func _wake_combat() -> void:
	_combat_until_ms = Time.get_ticks_msec() + int(_COMBAT_HOLD_SEC * 1000)
	_FADE.show_for(_combat_items(), _COMBAT_HOLD_SEC, 0.0, false, "self_modulate:a")

func _status_shadow(label: Label) -> void:
	label.add_theme_color_override("font_shadow_color", Color(ThemeProvider.COLOR_BG_DARK, 0.96))
	label.add_theme_constant_override("shadow_offset_x", 0)
	label.add_theme_constant_override("shadow_offset_y", 2)


func _setup_number_fonts() -> void:
	for value: Label in [hp_val, stam_val, bat_val, ammo_val]:
		value.add_theme_font_override("font", ThemeProvider.mono_font())
		value.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_LIGHT)
		_status_shadow(value)
	var caption := $AmmoCounter/AmmoCaption as Label
	caption.add_theme_font_size_override("font_size", 14)
	caption.add_theme_color_override("font_color", ThemeProvider.COLOR_SODIUM)
	_status_shadow(caption)
	ammo_val.add_theme_font_size_override("font_size", 32)

func _apply_text_outlines() -> void:
	var outline_col := Color(0.0235294, 0.0588235, 0.0745098, 1.0)
	for lbl in [hp_val, stam_val, bat_val, prompt, notice]:
		if lbl:
			lbl.add_theme_color_override("font_outline_color", outline_col)
			lbl.add_theme_constant_override("outline_size", 2)
	_outline_recursive(self, outline_col)
	_style_interact_prompt()
	_repair_meter = _RepairMeter.new()
	add_child(_repair_meter)
	_repair_meter.set_anchors_preset(Control.PRESET_CENTER)
	_repair_meter.position = get_viewport().get_visible_rect().size * 0.5 + Vector2(-74.0, 36.0)
	_repair_meter.size = Vector2(148.0, 10.0)
	_repair_meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_repair_meter.hide()
	GameplayDirector.repair_changed.connect(_repair_meter.update_repair)

var _repair_meter: _RepairMeter

# The two gaps mark the spark checks. Let the meter expire if the player turns away.
class _RepairMeter extends Control:
	var progress := 0.0
	var pending := false
	var remaining := 0.0

	func update_repair(value: float, spark: bool) -> void:
		progress = clampf(value, 0.0, 1.0)
		pending = spark
		remaining = 1.2 if spark else 0.35
		show()
		queue_redraw()

	func _process(delta: float) -> void:
		if visible:
			remaining -= delta
			if remaining <= 0.0:
				hide()

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), ThemeProvider.COLOR_BG_DARK)
		var ink := ThemeProvider.COLOR_DANGER_TEXT if pending else ThemeProvider.COLOR_SODIUM
		for i in 3:
			var x := 3.0 + 48.0 * i
			draw_rect(Rect2(x, 2, 46, 6), ThemeProvider.COLOR_IRON)
			var fraction := clampf(progress * 3.0 - i, 0.0, 1.0)
			if fraction > 0.0:
				draw_rect(Rect2(x, 2, 46.0 * fraction, 6), ink)

func _style_interact_prompt() -> void:
	# Keep the backing on the Label itself so the existing fade and hide
	# animate the complete prompt together, including the keyboard binding.
	var pill := StyleBoxFlat.new()
	pill.bg_color = Color(ThemeProvider.COLOR_BG_DARK, 0.93)
	pill.border_color = Color(ThemeProvider.COLOR_SODIUM, 0.38)
	pill.set_border_width_all(1)
	pill.set_corner_radius_all(3)
	pill.content_margin_left = 20.0
	pill.content_margin_right = 20.0
	pill.content_margin_top = 10.0
	pill.content_margin_bottom = 10.0
	prompt.add_theme_stylebox_override("normal", pill)
	prompt.add_theme_font_size_override("font_size", 18)
	prompt.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_LIGHT)
	prompt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE

## On glass the sentence itself is a key (Cycle 49): the open hand of the key on the right and what it will do, wide enough for any thumb.
## Both send the same request, both come and go together.
var _prompt_key: Button

func _add_prompt_key() -> void:
	_prompt_key = Button.new()
	_prompt_key.name = "PromptKey"
	_prompt_key.focus_mode = Control.FOCUS_ACCESSIBILITY
	_prompt_key.icon = _PUBG_TOUCH.face(&"BtnInteract")
	_prompt_key.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_prompt_key.add_theme_font_override("font", ThemeProvider.heading_font())
	for state: String in ["font_color", "font_hover_color", "font_focus_color", "font_hover_pressed_color"]:
		_prompt_key.add_theme_color_override(state, ThemeProvider.COLOR_TEXT_LIGHT)
	_prompt_key.add_theme_color_override("font_pressed_color", ThemeProvider.COLOR_SODIUM)
	_prompt_key.set_meta("_wave2_touch_style", true)
	InputService.guard_button(_prompt_key, true)
	_prompt_key.button_down.connect(_request_interact)
	_prompt_key.pressed.connect(_on_btn_pressed.bind(_prompt_key))
	_prompt_key.hide()
	add_child(_prompt_key)


func _request_interact() -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player != null and player.has_method(&"trigger_primary_interact"):
		player.call(&"trigger_primary_interact")
	else:
		InputService.request_interact()


## The lesson of the first run points at the live controls: where each stands now, in canvas units. What is not on this screen is left out.
func tour_rects() -> Dictionary:
	var out := {}
	var at := {&"battery": "TopLeft/Bat", &"health": "TopLeft/HP", &"slots": "BottomCenter", &"pause": "BtnPause", &"log": "LogToggle"}
	if has_touch_ui():
		at.merge({&"move": "BottomLeft/JoystickRing", &"torch": "BottomRight/BtnFlash", &"attack": "BottomRight/BtnAttack", &"hand": "BottomRight/BtnInteract",
			&"prompt": "PromptKey", &"crouch": "BottomRight/BtnStealth", &"sprint": "BottomRight/BtnSprint", &"bag": "BottomRight/BtnInventory"})
	for id: StringName in at:
		var item := get_node_or_null(NodePath(at[id])) as Control
		if item == null or not item.is_visible_in_tree() or (item is BaseButton and item.self_modulate.a < 0.05):
			continue
		var box := item.get_global_rect()
		var plate := item.get_node_or_null(^"Plate") as Control
		if plate != null:  # a row of the status is a line of no height; its glass is what the eye sees
			box = plate.get_global_transform() * Rect2(Vector2.ZERO, plate.size)
		out[id] = box
	var map := get_tree().get_first_node_in_group(&"progressive_map")
	for pair: Array in [[&"map", &"_mini_btn"], [&"goal", &"_docked_quest"]]:
		var item := map.get(pair[1]) as Control if map != null else null
		if is_instance_valid(item) and item.is_visible_in_tree():
			var box := item.get_global_rect()
			for part: Node in item.find_children("*", "Control", true, false):
				if (part as Control).is_visible_in_tree():
					box = box.merge((part as Control).get_global_rect())
			out[pair[0]] = box
	return out


## The health row and the hand rest out of sight until they are news. The lesson shows them.
func tour_show(on: bool) -> void:
	_FADE.settle([_hp_row], 1.0 if on or _hp_hurt else 0.0)
	_fit_status_rows()
	_FADE.settle([get_node_or_null("BottomRight/BtnInteract")], 1.0 if on or _interact_live else 0.0, "self_modulate:a")


func _show_prompt_key(on: bool) -> void:
	if _prompt_key == null:
		return
	# C50-UI-26: In MINIMAL, keep ONE contextual right-side Hand button (BtnInteract) and show
	# clean non-tappable object name/hint near reticle — no duplicate giant STOP PromptKey button!
	if _PUBG_TOUCH.is_minimal():
		_prompt_key.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_prompt_key.hide()
		prompt.visible = on
		return
	_prompt_key.mouse_filter = Control.MOUSE_FILTER_STOP if on else Control.MOUSE_FILTER_IGNORE
	if on:
		_place_prompt_key()
		_prompt_key.show()
		_pop_in(_prompt_key, 1.0)
	else:
		_FADE.fade_to(_prompt_key, 0.0, 0.16, "self_modulate:a", true)


## The scanner has no name for the way out of a well or a cupboard, though the same key opens it.
func _prompt_words() -> String:
	var player := get_tree().get_first_node_in_group("player")
	if is_instance_valid(player):
		if bool(player.get_meta(&"inside_well", false)):
			return LocalizationManager.t("WELL_CLIMB")
		if player.get("_in_hiding") == true:
			return LocalizationManager.t("PROMPT_LEAVE_HIDE")
	return prompt.text if not prompt.text.is_empty() else LocalizationManager.t("PROMPT_INTERACT")


## In the middle over the slots: between the stick and the arc, clear of the sight above it.
func _place_prompt_key() -> void:
	if _prompt_key == null or not has_touch_ui() or not is_inside_tree():
		return
	var view := get_viewport().get_visible_rect().size
	var unit: float = _TERMINAL_LAYOUT.sheet_scale(get_viewport())
	var tall := maxf(56.0, ceilf(48.0 * unit))
	var plate := StyleBoxFlat.new()
	plate.bg_color = Color(ThemeProvider.COLOR_BG_DARK, 0.86)
	plate.border_color = Color(ThemeProvider.COLOR_SODIUM, 0.78)
	plate.set_border_width_all(2)
	plate.set_corner_radius_all(floori(tall * 0.5))
	plate.corner_detail = 12
	plate.content_margin_left = 6.0
	plate.content_margin_right = tall * 0.42
	plate.content_margin_top = 4.0
	plate.content_margin_bottom = 4.0
	var lit := plate.duplicate() as StyleBoxFlat
	lit.bg_color = ThemeProvider.COLOR_BG_PANEL.lerp(ThemeProvider.COLOR_SODIUM, 0.30)
	lit.border_color = ThemeProvider.COLOR_SODIUM
	for state: StringName in [&"normal", &"hover", &"focus", &"disabled"]:
		_prompt_key.add_theme_stylebox_override(state, plate)
	for state: StringName in [&"pressed", &"hover_pressed"]:
		_prompt_key.add_theme_stylebox_override(state, lit)
	_prompt_key.add_theme_constant_override("icon_max_width", roundi(tall - 8.0))
	_prompt_key.add_theme_constant_override("h_separation", roundi(tall * 0.12))
	_prompt_key.text = _prompt_words()
	_prompt_key.accessibility_name = _prompt_key.text
	var row: Rect2 = _pubg_layout_report.get("bar", Rect2())
	var stick := get_node_or_null("BottomLeft") as Control
	var rects: Dictionary = _pubg_layout_report.get("rects", {})
	var from := stick.get_global_rect().end.x + 12.0 if stick != null and not _one_handed() else _safe_area_inset.x + 12.0
	var to := view.x - _safe_area_inset.z - 12.0
	for key: String in rects:
		var area: Rect2 = rects[key]
		if key == "BtnInventory":
			continue
		if _one_handed():
			from = maxf(from, area.end.x + 12.0)
		else:
			to = minf(to, area.position.x - 12.0)
	var step := 20.0
	while step > 13.0:
		_prompt_key.add_theme_font_size_override("font_size", ThemeProvider.size_step(step * unit * 0.8))
		if _prompt_key.get_combined_minimum_size().x <= to - from:
			break
		step -= 1.0
	var wide := maxf(_prompt_key.get_combined_minimum_size().x, tall * 2.6)
	_prompt_key.size = Vector2(wide, tall)
	var over := 6.0
	for path: String in ["AmmoCounter"]:
		var count := get_node_or_null(path) as Control
		if count != null and _weapon_present:
			over = count.offset_bottom - count.offset_top + 14.0
	if rects.has("BtnInventory"):  # the bag stands over the first cell of the row
		over = maxf(over, row.position.y - (rects["BtnInventory"] as Rect2).position.y + 10.0)
	var floor_y := row.position.y if row.has_area() else view.y - 80.0
	_prompt_key.position = Vector2(clampf(view.x * 0.5 - wide * 0.5, from, maxf(from, to - wide)), floor_y - over - 6.0 - tall).round()


func _set_interact_prompt(text: String) -> void:
	prompt.text = _interact_key_hint() + text
	if _interact_live:
		_place_prompt_key()
	var half := ceilf(prompt.get_combined_minimum_size().x * 0.5)
	prompt.offset_left = -half
	prompt.offset_right = half

## Every label used to carry a font shadow next to its outline. The shadow is a
## second draw pass per label, and the HUD shows a dozen of them: the hard
## outline alone separates the text from a lit road, so the soft drop shadow
## went away with the draw call it cost.
func _outline_recursive(node: Node, oc: Color) -> void:
	if node is Label:
		node.add_theme_color_override("font_outline_color", oc)
		node.add_theme_constant_override("outline_size", 4 if node == notice or node == prompt else 2)  # the two lines that float over a lit road get the outline of the toast (S26)
	for c in node.get_children():
		_outline_recursive(c, oc)

## GDD.md:213 (S03): noise indicator is an ember-vignette pulse at the
## screen edge, not a number. Reuses the same sin-pulse idiom the low-
## battery fill above already does. Same 0..1 noise scale as the noise bar
## (_poll_noise_visibility): RUN 0.8, WALK 0.4, STEALTH 0.3.
## Gated by reduce_flash (a11y_probe_scene already proves that toggle
## suppresses juice like this).
const _VIGNETTE_BG_DEEP := Color(0.0235294, 0.0588235, 0.0745098)
const _VIGNETTE_EMBER := Color(0.752941, 0.223529, 0.168627)
const _VIGNETTE_PULSE_RATE: float = 0.006  # radians per ms (~1 s period)
## Cached for the per-frame vignette; re-fetched only after the player is freed.
var _vignette_player: Node = null
var _reduce_motion := false
var _quiet := false
var _interact_active := false
var _fill_targets: Dictionary[TextureRect, float] = {}


func _refresh_motion() -> void:
	_reduce_motion = bool(SettingsManager.get_setting("reduce_ui_motion", false))
	for plate: Node in $TopLeft.find_children("Plate", "", true, false):
		plate.set("still", _reduce_motion)
	_quiet = _reduce_motion or bool(SettingsManager.get_setting("reduce_flash", false))
	_refresh_alarm_ink()


func _on_comfort(key: String, _value: Variant) -> void:
	if key == "show_fps":
		_fps.visible = bool(_value)
		_next_sample = 0
		_sample_fps()
		_active_rows = -1
		_fit_status_rows()
	if key == "hitmarkers" and not bool(_value):
		_clear_marker()
	if key == "crosshair_style":
		_apply_crosshair_style()
	if key == "difficulty":
		_refresh_flash_cost()
		_localize_static_labels()
	if key not in ["reduce_flash", "reduce_ui_motion"]:
		return
	_refresh_motion()
	if _interact_active:
		_pulse_interact_button(true)
	if not _quiet:
		return
	# A setting changed while a cue was playing. Stop that cue immediately;
	# never undo a disabled flash or leave a bar halfway to its new value.
	for tween: Tween in [_hit_tween, _vignette_tween, _heal_tween, _blackout_tween]:
		if tween != null and tween.is_valid():
			tween.kill()
	if is_instance_valid(_hit_marker):
		_hit_marker.modulate.a = 0.0
	if is_instance_valid(vignette):
		vignette.color.a = _sustained_vignette_alpha()
	for flash: ColorRect in [_heal_flash, _blackout_flash]:
		if is_instance_valid(flash):
			flash.color.a = 0.0
			flash.hide()
	if _reduce_motion:
		_tween_fill(hp_fill, _hp)
		_tween_fill(stam_fill, _stam)
		_tween_fill(bat_fill, _pip_fill(_bat))
		if _bar_shake_left > 0.0:
			(hp_fill.get_parent() as Control).position = _bar_rest
			_bar_shake_left = 0.0


func _refresh_alarm_ink() -> void:
	hp_val.add_theme_color_override("font_color", ThemeProvider.COLOR_DANGER_TEXT if _hp < _LOW_HP else ThemeProvider.COLOR_TEXT_LIGHT)
	bat_val.add_theme_color_override("font_color", ThemeProvider.COLOR_SODIUM if _bat <= _BAT_LOW else ThemeProvider.COLOR_TEXT_LIGHT)
	hp_fill.self_modulate.a = 1.0
	bat_fill.self_modulate.a = 1.0
	stam_fill.self_modulate.a = 1.0
	_stam_caption.add_theme_color_override("font_color", ThemeProvider.COLOR_SODIUM if _stam <= _STAM_LOW else ThemeProvider.COLOR_CAPTION_WHITE)


func queue_upgrade_notice(id: StringName) -> void:
	_upgrade_pending = &""
	if _hints_shown.has(id) or not _hints_on():
		return
	if id == &"suburbs" and PowerGrid.get_stage(id) == DistrictData.Stage.FULL:
		_upgrade_pending = id
	elif id in [&"hospital", &"warehouses"] and (ShopService.is_owned(&"upgrade_flashlight_brightness") or ShopService.is_owned(&"upgrade_backpack_slots")):
		_upgrade_pending = id
	_upgrade_delay = 3.0


func _upgrade_message(id: StringName) -> String:
	if id == &"suburbs":
		return Wave2ProgressionMap.first_upgrade_choice()
	var beam := ShopService.is_owned(&"upgrade_flashlight_brightness")
	var pack := ShopService.is_owned(&"upgrade_backpack_slots")
	if id == &"hospital":
		if beam:
			return LocalizationManager.t("HUD_WARD_BEAM")
		if pack:
			return LocalizationManager.t("HUD_WARD_PACK")
	elif id == &"warehouses":
		if pack:
			return LocalizationManager.t("HUD_DEPOT_PACK")
		if beam:
			return LocalizationManager.t("HUD_DEPOT_BEAM")
	return ""


func _tick_upgrade_notice(delta: float) -> void:
	if not is_instance_valid(notice):
		return
	var district := StringName(DistrictManager.current_district)
	var quiet := visible and _hints_on() and not UIManager.is_hud_blocked() and not MusicManager.is_in_combat() \
		and not _aiming_at_enemy and Time.get_ticks_msec() >= _combat_until_ms
	if district == &"suburbs" and PowerGrid.get_stage(district) != DistrictData.Stage.FULL:
		quiet = false
		_upgrade_pending = &""
	if _upgrade_serial == _notice_serial and (not quiet or district != _upgrade_district):
		notice.text = ""
		var card: PanelContainer = get_node_or_null("Ref3NoticeCard") as PanelContainer
		if card != null:
			card.hide()
		_upgrade_serial = -1
	if _upgrade_pending == &"" or district != _upgrade_pending or not quiet:
		return
	_upgrade_delay -= delta
	if _upgrade_delay > 0.0 or not notice.text.is_empty():
		return
	var banner := get_tree().get_first_node_in_group(&"district_banner") as Control
	if banner != null and banner.is_visible_in_tree():
		return
	_upgrade_pending = &""
	var msg := _upgrade_message(district)
	if not msg.is_empty():
		_hints_shown[district] = true
		_show_notice(msg, true)
		_upgrade_serial = _notice_serial
		_upgrade_district = district


func _process(delta: float) -> void:
	if _upgrade_pending != &"" or _upgrade_serial == _notice_serial:
		_tick_upgrade_notice(delta)
	if is_instance_valid(_reticle_weapon) or _reload_progress >= 0.0 or _crosshair.scale.x != _base_scale:
		_track_reticle(_reticle_weapon)
	_step_fills(delta)
	_fit_status_rows()
	if is_instance_valid(_flash_cost) and _flash_wait != _cooldown_seconds():
		_refresh_flash_cost()
	# One slow, small luminance change on the existing fills. The reading
	# stays fully legible, including when the battery has no lit segments.
	if not _quiet and (_hp < _LOW_HP or _bat <= _BAT_LOW or _stam <= _STAM_LOW):
		var seconds := Time.get_ticks_msec() * 0.001
		if _hp < _LOW_HP:
			var beat := fmod(seconds, 1.08)
			var first := smoothstep(0.0, 0.12, absf(beat - 0.14))
			var echo := smoothstep(0.0, 0.10, absf(beat - 0.36))
			hp_fill.self_modulate.a = 1.0 - 0.16 * first * (0.4 + 0.6 * echo)
		if _bat <= _BAT_LOW:
			bat_fill.self_modulate.a = 0.92 + 0.08 * sin(seconds * 3.6)
		if _stam <= _STAM_LOW:
			stam_fill.self_modulate.a = 0.90 + 0.10 * sin(seconds * 3.6)
	_process_noise_vignette(delta)
	_process_enemy_bar(delta)
	_process_bar_shake(delta)
	_process_numbers(delta)

## Floating damage numbers: twelve Labels in a CanvasLayer of their own, reused. A monster that takes a hit shows the
## damage above its head; the number rises 40 px and fades in 0.6 s (it stays level under Reduce UI Motion). A visible
## Label is one in use. The layer follows the HUD's visibility like the damage indicator's (nested layers ignore it).
const _NUMBER_POOL: int = 12
const _NUMBER_RISE_PX: float = 40.0
const _NUMBER_SEC: float = 0.6
const _NUMBER_BIG_HIT: float = 15.0
const _NUMBER_HEAD := Vector3(0.0, 2.0, 0.0)
const _NUMBER_BONE := ThemeProvider.COLOR_TEXT
const _NUMBER_BRASS := ThemeProvider.COLOR_AMBER
const _NUMBER_OUTLINE := ThemeProvider.COLOR_BG_DARK
const _NUMBER_FONT_PX: int = 22
const _NUMBER_OUTLINE_PX: int = 4
var _number_layer: CanvasLayer = null
var _numbers: Array[Label] = []

func _setup_damage_numbers() -> void:
	_number_layer = CanvasLayer.new()
	_number_layer.name = "DamageNumbers"
	_number_layer.layer = layer - 1
	add_child(_number_layer)
	for i in _NUMBER_POOL:
		var label := Label.new()
		label.visible = false
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.add_theme_font_size_override("font_size", _NUMBER_FONT_PX)
		label.add_theme_color_override("font_outline_color", _NUMBER_OUTLINE)
		label.add_theme_constant_override("outline_size", _NUMBER_OUTLINE_PX)
		_number_layer.add_child(label)
		_numbers.append(label)
	if EventBus.has_signal(&"enemy_damaged"):
		EventBus.connect(&"enemy_damaged", _on_enemy_damaged)

func _on_enemy_damaged(monster: Node3D, amount: float) -> void:
	if not is_instance_valid(monster) or roundi(amount) < 1:
		return
	# Blind fire and DoT on a hidden target must not reveal its position (the owner's rules): only a monster the
	# player can currently perceive gets a number, and _process_numbers drops it the moment that stops being true.
	if not _monster_perceptible(monster):
		return
	for label in _numbers:
		if label.visible:
			continue
		label.text = str(roundi(amount))
		label.add_theme_color_override("font_color", _NUMBER_BRASS if amount > _NUMBER_BIG_HIT else _NUMBER_BONE)
		label.set_meta(&"monster", monster)
		label.set_meta(&"anchor", monster.global_position + _NUMBER_HEAD)
		label.set_meta(&"age", 0.0)
		label.visible = true
		_place_number(label)
		return

func _process_numbers(delta: float) -> void:
	for label in _numbers:
		if not label.visible:
			continue
		# get_meta can return a freed monster: assigning that to a typed Node3D local
		# raises "previously freed", and passing it to _monster_perceptible raises before
		# its own guard runs. Read it untyped, validate, then type it.
		var held: Variant = label.get_meta(&"monster", null)
		var monster: Node3D = held if is_instance_valid(held) else null
		if not _monster_perceptible(monster):
			label.visible = false
			continue
		label.set_meta(&"anchor", monster.global_position + _NUMBER_HEAD)
		var age: float = float(label.get_meta(&"age")) + delta
		label.visible = age < _NUMBER_SEC
		label.set_meta(&"age", age)
		if label.visible:
			_place_number(label)

## Over the monster's head on screen: out of sight (alpha 0) while the point is behind the camera.
func _place_number(label: Label) -> void:
	var camera := get_viewport().get_camera_3d()
	var anchor: Vector3 = label.get_meta(&"anchor")
	var age: float = float(label.get_meta(&"age"))
	if camera == null or camera.is_position_behind(anchor):
		label.modulate.a = 0.0
		return
	var rise: float = 0.0 if bool(SettingsManager.get_setting("reduce_ui_motion", false)) else _NUMBER_RISE_PX * age / _NUMBER_SEC
	label.modulate.a = 1.0 - age / _NUMBER_SEC
	label.position = camera.unproject_position(anchor) - Vector2(label.get_minimum_size().x / 2.0, rise)

## The health bar's row shakes for a moment when the player is hit, the amplitude running down with the time left, and ends
## on its exact place. Reduce Screen Shake keeps it still.
const _BAR_SHAKE_PX: float = 4.0
const _BAR_SHAKE_SEC: float = 0.2
var _bar_shake_left: float = 0.0
var _bar_rest: Vector2 = Vector2.ZERO

func _on_player_damaged(_amount: float) -> void:
	if _reduce_motion or bool(SettingsManager.get_setting("reduce_screen_shake", false)):
		return
	if _bar_shake_left <= 0.0:
		_bar_rest = (hp_fill.get_parent() as Control).position
	_bar_shake_left = _BAR_SHAKE_SEC

func _process_bar_shake(delta: float) -> void:
	if _bar_shake_left <= 0.0:
		return
	_bar_shake_left = maxf(_bar_shake_left - delta, 0.0)
	var amp: float = _BAR_SHAKE_PX * _bar_shake_left / _BAR_SHAKE_SEC
	(hp_fill.get_parent() as Control).position = _bar_rest + Vector2(randf_range(-amp, amp), randf_range(-amp, amp))

func _process_noise_vignette(_delta: float) -> void:
	var v := vignette
	if v == null:
		return
	var pulse := 0.0
	if not is_instance_valid(_vignette_player):
		_vignette_player = get_tree().get_first_node_in_group("player")
	var player := _vignette_player
	if not _quiet and player != null and player.has_method("get_noise_level"):
		var noise_ratio: float = clampf(float(player.get_noise_level()), 0.0, 1.0)
		pulse = (sin(Time.get_ticks_msec() * _VIGNETTE_PULSE_RATE) * 0.5 + 0.5) * noise_ratio
	# Only the tint pulses; alpha stays with the damage/low-HP tweens.
	var c := Color(_VIGNETTE_BG_DEEP, v.color.a).lerp(Color(_VIGNETTE_EMBER, v.color.a), pulse)
	if not v.color.is_equal_approx(c):
		v.color = c

## player_detected всегда шлёт StringName (см. event_bus.gd) — ветка на TYPE_INT
## никогда не выполнялась, а "ember #" + id было мусором, который игрок видел
## на каждой встрече с монстром в любой локали. Имя берём из тех же i18n-
## ключей, что уже наполнены для энциклопедии (MONSTER_SHADOW и т.д.).
func _on_monster_spotted(monster_id: StringName) -> void:
	# a monster charging out of the dark is not named: _show_enemy_bar gates on is_perceptible (the owner's rules);
	# audible cues are unaffected, they come from the monster itself
	_show_enemy_bar(monster_id, -1.0)

func _on_enemy_hp_updated(monster_id: StringName, ratio: float) -> void:
	_show_enemy_bar(monster_id, ratio)

## The shared visibility predicate (BaseMonster.is_perceptible): camera frustum, clear line of sight, and the
## flashlight beam or a rendered light pool. Every enemy telemetry path in this file asks it.
func _monster_perceptible(monster: Node3D) -> bool:
	return is_instance_valid(monster) and monster.is_inside_tree() and monster.has_method("is_perceptible") and monster.is_perceptible()

func _resolve_monster(monster_id: StringName) -> Node3D:
	var match_instance: Node3D = null
	for e: Node in get_tree().get_nodes_in_group("enemies"):
		if e is Node3D and is_instance_valid(e) and e.get("monster_id") == monster_id:
			# Species-only events cannot identify which of two instances changed.
			if match_instance != null:
				return null
			match_instance = e as Node3D
	return match_instance

## The enemy name/HP readout lives here, fed by three producers: the "spotted"
## event, a damage report, and - in the build that actually ships - the aim scan
## above, because EventBus.enemy_hp_updated still has no emitter (see the PR's
## cross-zone request). Each handler used to build its own tween and restart its
## own 2 s fade, so two producers could fight over the same nodes; the hold
## timer below is now the single owner of the fade-out and aiming at a living
## enemy simply keeps refreshing it.
const _ENEMY_BAR_HOLD: float = 5.0
var _enemy_bar_hold: float = 0.0
var _enemy_bar_id: String = ""
## The instance behind the held bar: the hold re-checks its perceptibility every frame, so stepping out of the
## light or behind a wall hides the readout at once instead of holding it for the full 5 s.
var _enemy_bar_monster: Node3D = null

## GDD 6.4 / 25.2: "DamageType: HUD-визуализация матрицы (система уже работает -
## UI нет)". The matrix itself is `resistances` on the roster entry, the player's
## own attack is canon-melee (BLUNT - player_3d.gd:1003), so the readout names
## how melee fares against the enemy being aimed at. The full six-type matrix
## belongs to the enemy encyclopedia (V.3.16), not to a HUD line - see the PR.
const _ROSTER := preload("res://data/balance/enemy_stats.tres")
const _PLAYER_DAMAGE_TYPE: int = EnemyRosterData.DamageType.BLUNT
## Multipliers inside this band are "normal": the line stays hidden rather than
## printing a half-true "x1.0" badge.
const _RESIST_NEUTRAL_BAND: float = 0.05
var _resist_label: Label = null

func _setup_enemy_resist_label() -> void:
	_resist_label = Label.new()
	_resist_label.name = "EnemyResist"
	_resist_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_resist_label.offset_left = -200.0
	_resist_label.offset_top = 120.0
	_resist_label.offset_right = 200.0
	_resist_label.offset_bottom = 144.0
	_resist_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_resist_label.add_theme_font_size_override("font_size", 18)
	_resist_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_resist_label.visible = false
	add_child(_resist_label)

## Same table base_monster.gd reads for its own resistances (it hands the very
## same monster_id to get_entry_for_ai), so the HUD cannot disagree with the
## damage the enemy actually takes. Returns 1.0 when the id is unknown.
func _enemy_resist_multiplier(monster_id: StringName) -> float:
	var entry: Dictionary = _ROSTER.get_entry_for_ai(monster_id)
	if not entry.has("resistances"):
		return 1.0
	var res: Dictionary = entry["resistances"]
	return float(res.get(_PLAYER_DAMAGE_TYPE, 1.0))

func _update_enemy_resist(monster_id: StringName) -> void:
	if _resist_label == null:
		return
	var mult: float = _enemy_resist_multiplier(monster_id)
	if absf(mult - 1.0) <= _RESIST_NEUTRAL_BAND:
		_resist_label.visible = false
		_resist_label.text = ""
		return
	if mult <= 0.0:
		_resist_label.text = LocalizationManager.t("HUD_ENEMY_RESIST_IMMUNE")
		_resist_label.add_theme_color_override("font_color", ThemeProvider.COLOR_DANGER)
	elif mult > 1.0:
		_resist_label.text = LocalizationManager.tf("HUD_ENEMY_RESIST_WEAK", [mult])
		_resist_label.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)
	else:
		_resist_label.text = LocalizationManager.tf("HUD_ENEMY_RESIST_HARD", [mult])
		_resist_label.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_DIM)
	_resist_label.visible = true

func _show_enemy_bar(monster_id: StringName, ratio: float, monster: Node3D = null) -> void:
	# Single gate for all three producers (spotted, damage report, aim scan): a target the player cannot
	# currently perceive gets no readout, and one already on screen loses it the same frame.
	if monster == null:
		monster = _resolve_monster(monster_id)
		if monster == null:
			return
	if not _monster_perceptible(monster):
		_hide_enemy_bar()
		return
	var same_instance: bool = is_instance_valid(_enemy_bar_monster) and _enemy_bar_monster == monster
	_enemy_bar_monster = monster
	_enemy_bar_hold = _ENEMY_BAR_HOLD
	if ratio < 0.0:
		ratio = _hp_ratio_of(monster)
	if ratio >= 0.0:
		enemy_hp_bar.scale.x = clampf(ratio, 0.0, 1.0)
	# Fresh target: (re)name the readout and fade it in once. Repeated ticks for
	# the same enemy only move the bar, so the fade cannot thrash at 10 Hz.
	if same_instance and String(monster_id) == _enemy_bar_id and enemy_hp_bar.visible:
		return
	_enemy_bar_id = String(monster_id)
	# C04: routes through the same arachnophobia name-swap the encyclopedia
	# uses, so the "spotted" label never shows "Crawler" with the toggle on.
	var key := "MONSTER_" + String(LocalizationManager._display_monster_id(monster_id)).to_upper()
	enemy_name_label.text = LocalizationManager.t(key)
	enemy_name_label.visible = true
	enemy_hp_bar.visible = true
	_update_enemy_resist(monster_id)
	if _enemy_hp_tween and _enemy_hp_tween.is_valid():
		_enemy_hp_tween.kill()
	if _reduce_motion:
		enemy_name_label.modulate.a = 1.0
		enemy_hp_bar.modulate.a = 1.0
		if _resist_label != null:
			_resist_label.modulate.a = 1.0
		return
	_enemy_hp_tween = create_tween()
	_enemy_hp_tween.tween_property(enemy_name_label, "modulate:a", 1.0, 0.3).from(0.0)
	_enemy_hp_tween.parallel().tween_property(enemy_hp_bar, "modulate:a", 1.0, 0.3).from(0.0)
	if _resist_label != null and _resist_label.visible:
		_enemy_hp_tween.parallel().tween_property(_resist_label, "modulate:a", 1.0, 0.3).from(0.0)

func _process_enemy_bar(delta: float) -> void:
	if _enemy_bar_hold <= 0.0:
		return
	if not is_instance_valid(_enemy_bar_monster) or not _monster_perceptible(_enemy_bar_monster):
		_hide_enemy_bar()
		return
	_enemy_bar_hold -= delta
	if _enemy_bar_hold > 0.0:
		return
	_hide_enemy_bar(true)

## Immediate hide (perceptibility lost) or the held fade-out (fade = true). Either way the hold and the tracked
## instance end here, so the next show starts a fresh fade-in.
func _hide_enemy_bar(fade: bool = false) -> void:
	_enemy_bar_hold = 0.0
	_enemy_bar_id = ""
	_enemy_bar_monster = null
	if _enemy_hp_tween and _enemy_hp_tween.is_valid():
		_enemy_hp_tween.kill()
	if not fade or _reduce_motion:
		enemy_name_label.visible = false
		enemy_hp_bar.visible = false
		if _resist_label != null:
			_resist_label.visible = false
		return
	_enemy_hp_tween = create_tween()
	_enemy_hp_tween.tween_property(enemy_name_label, "modulate:a", 0.0, 0.3)
	_enemy_hp_tween.parallel().tween_property(enemy_hp_bar, "modulate:a", 0.0, 0.3)
	if _resist_label != null and _resist_label.visible:
		_enemy_hp_tween.parallel().tween_property(_resist_label, "modulate:a", 0.0, 0.3)
	_enemy_hp_tween.tween_callback(func() -> void:
		if is_instance_valid(enemy_name_label):
			enemy_name_label.visible = false
		if is_instance_valid(enemy_hp_bar):
			enemy_hp_bar.visible = false
		if _resist_label != null and is_instance_valid(_resist_label):
			_resist_label.visible = false)

## -1 means "this enemy does not publish a health pool", which _show_enemy_bar
## reads as "leave the bar as it is" rather than as a full or empty pool.
func _hp_ratio_of(enemy: Node3D) -> float:
	if not ("hp" in enemy) or not ("max_hp" in enemy):
		return -1.0
	return clampf(float(enemy.get("hp")) / maxf(float(enemy.get("max_hp")), 0.001), 0.0, 1.0)



## GAMEFEEL_SPEC.md (`player_healed`): "soft green flash on HUD, no shake",
## cap "flash <= 120ms", toggle reduce_flash. EventBus.player_healed exists but
## has no emitter on it (player_3d.gd::heal() restores hp and stays quiet), so
## the HUD keys off the signal the consume path does send: inventory_manager.gd
## emits EventBus.item_consumed with _effect_name() == &"HEAL" for every
## healing consumable.
var _heal_flash: ColorRect = null
var _heal_tween: Tween

func _setup_heal_flash() -> void:
	_heal_flash = ColorRect.new()
	_heal_flash.name = "HealFlash"
	_heal_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_heal_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_heal_flash.color = Color(0.373, 0.541, 0.306, 0.0)
	_heal_flash.visible = false
	add_child(_heal_flash)

func _on_item_consumed(_item_id: StringName, effect: String, _value: float) -> void:
	# inventory_manager emits this *before* the effect is applied, so _hp here is
	# the pre-heal value: at full health the medkit is wasted and a green "you
	# were healed" flash would be a lie.
	if effect == "HEAL" and _hp < 1.0:
		_flash_heal()

## 50 + 70 ms = the 120 ms the spec allows, and a full-rect tint, so it goes
## through the same reduce_flash gate as the damage beat above (GAMEFEEL_SPEC.md
## §2 lists full-screen flash ColorRects). No shake, no strobe: one pulse.
func _flash_heal() -> void:
	if _heal_flash == null or not is_instance_valid(_heal_flash):
		return
	if _quiet:
		return
	_heal_flash.visible = true
	# Same one-owner rule as the vignette: two medkits in quick succession used to
	# leave two tweens on color:a, and the older one's completion callback hid the
	# rect in the middle of the newer pulse.
	if _heal_tween != null and _heal_tween.is_valid():
		_heal_tween.kill()
	_heal_tween = create_tween()
	_heal_tween.tween_property(_heal_flash, "color:a", 0.28, 0.05)
	_heal_tween.tween_property(_heal_flash, "color:a", 0.0, 0.07)
	_heal_tween.tween_callback(func() -> void:
		if is_instance_valid(_heal_flash):
			_heal_flash.visible = false)

## GAMEFEEL_SPEC.md (`district_blackout` / `light_disrupted`): "screen flash to
## black transition", "flash <= 120ms per pulse, no repeated strobe", and the
## spec marks reduce_flash on this row as a *hard* requirement - it is the one
## beat in the table called out as a real photosensitivity risk. So with the
## toggle on the flash is skipped outright, never shortened into something that
## still pulses. The blackout event names a district and the player only sees
## their own lights die, so the beat filters on where they are standing
## (DistrictManager.current_district is the authoritative field).
var _blackout_flash: ColorRect = null
var _blackout_tween: Tween

func _setup_blackout_flash() -> void:
	_blackout_flash = ColorRect.new()
	_blackout_flash.name = "BlackoutFlash"
	_blackout_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_blackout_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_blackout_flash.color = Color(0.0, 0.0, 0.0, 0.0)
	_blackout_flash.visible = false
	add_child(_blackout_flash)
	EventBus.district_blackout.connect(_on_district_blackout)
	EventBus.light_disrupted.connect(_pulse_blackout_flash)

func _on_district_blackout(district_id: StringName) -> void:
	if StringName(DistrictManager.current_district) != district_id:
		return
	_pulse_blackout_flash()
	_hint_light_source()

## 50 + 70 ms = the 120 ms the spec allows, one pulse per event, and a full-rect
## tint, so it goes through the same reduce_flash gate as the damage and heal
## beats above.
func _pulse_blackout_flash() -> void:
	if _blackout_flash == null or not is_instance_valid(_blackout_flash):
		return
	if _quiet:
		return
	_blackout_flash.visible = true
	if _blackout_tween != null and _blackout_tween.is_valid():
		_blackout_tween.kill()
	_blackout_tween = create_tween()
	_blackout_tween.tween_property(_blackout_flash, "color:a", 0.55, 0.05)
	_blackout_tween.tween_property(_blackout_flash, "color:a", 0.0, 0.07)
	_blackout_tween.tween_callback(func() -> void:
		if is_instance_valid(_blackout_flash):
			_blackout_flash.visible = false)

## GDD V.1 3.8: contextual hints. The sheet's example line is exactly the
## situation this covers - the player is in the dark with no light of their own,
## either because the district they stand in just lost power or because they
## walked into one that already has none. The "hints" toggle from
## settings_screen.gd (and the NG+ Keeper's Pact knob built on the same setting)
## is the switch such a hint is expected to honour, and the notice label the
## tracker already uses for messages is the surface for it.
var _flashlight_on: bool = true

func _setup_context_hints() -> void:
	EventBus.flashlight_state_changed.connect(func(on: bool) -> void:
		_flashlight_on = on)
	EventBus.district_entered.connect(func(id: StringName) -> void:
		if PowerGrid.get_stage(id) == DistrictData.Stage.DARK:
			_hint_light_source())
	var hint_timer := Timer.new()
	hint_timer.wait_time = 1.0
	hint_timer.autostart = true
	hint_timer.timeout.connect(_poll_context_hints)
	add_child(hint_timer)
	# A load can restore a run that already had the flashlight switched off, and
	# no state_changed fires for it - read the field once so the hint is not
	# skipped for someone who is genuinely standing in the dark.
	var player := get_tree().get_first_node_in_group("player")
	if player != null and "flashlight_enabled" in player:
		_flashlight_on = bool(player.flashlight_enabled)

## More hints (GDD V.1 3.8), each shown once a run: the light is fading, the player is badly hurt, the player is loud.
const _HINT_BATTERY: float = 0.25
const _HINT_NOISE: float = 0.8
const _HINT_LENS: float = 0.55
var _hints_shown: Dictionary = {}

## The Hints switch in Settings and the Keeper's Pact modifier both turn every hint off.
func _hints_on() -> bool:
	return bool(SettingsManager.get_setting("hints", true)) and NewGamePlus.are_hints_enabled()

func _poll_context_hints() -> void:
	if not _hints_on() or UIManager.is_hud_blocked():
		return
	var banner := get_tree().get_first_node_in_group(&"district_banner") as Control
	if banner != null and banner.visible:  # a tip waits until the name of the district is gone
		return
	var player := get_tree().get_first_node_in_group("player")
	if _bat < _HINT_BATTERY and _flashlight_on:
		_hint_once("battery", "HUD_HINT_BATTERY", &"battery")
	elif _hp < _LOW_HP:
		_hint_once("hp", "HUD_HINT_HP", &"medkit")
	elif player != null and float(player.get_noise_level()) > _HINT_NOISE:
		_hint_once("noise", "HUD_HINT_NOISE")
	elif _says(get_tree().get_first_node_in_group(&"manhole_ambush_directors"), &"has_knocked") > 0.0:
		_hint_once("manhole", "HINT_MANHOLE_AMBUSH")
	elif _says(get_tree().get_first_node_in_group(&"lens_wiper"), &"wetness") > _HINT_LENS:
		_hint_once("lens", "HUD_HINT_LENS", &"rag_cloth")

func _says(director: Node, what: StringName) -> float:
	return float(director.get(what)) if director != null else 0.0

## The player rewires the six slots, so a key hint names the live one; a phone has no number keys and is told to tap.
func _hint_once(id: String, key: String, item: StringName = &"") -> void:
	var slot := _slot_items.find(item) + 1
	if _hints_shown.has(id) or (item != &"" and slot == 0):
		return
	_hints_shown[id] = true
	if item == &"":
		_show_notice(LocalizationManager.t(key))
	else:
		_show_notice(LocalizationManager.t(key + "_TOUCH") if has_touch_ui() else LocalizationManager.tf(key, [slot]))

func _hint_light_source() -> void:
	if not _hints_on():
		return
	if _flashlight_on:
		return
	_show_notice(LocalizationManager.t("HUD_HINT_DARK"))

## Peak of the screen-wide ember beat, and the HP below which the vignette stays
## dense. Named because docs/GAMEFEEL_SPEC.md §1 measures full-screen beats by
## alpha and ramp length - this is the documented exceedance the lead still has
## to rule on (see the PR).
const _VIGNETTE_BEAT_PEAK: float = 0.8
const _LOW_HP: float = 0.3

## Vignette ownership: one handler, one tween.
##
## The ember beat used to be a *second* handler on this same signal, connected
## after _on_hp and guarded by `ratio < _hp` - but _on_hp had already written _hp
## by the time it ran, so that comparison was never true and the beat never
## played at all. The sustained low-HP state had the mirror problem: it animated
## only downward, so healing back above the threshold left the dense tint on
## screen for the rest of the run. Both are driven from here now, with the
## previous value in hand, and the alpha they settle on is always recomputed from
## the current HP.
func _on_hp(ratio: float) -> void:
	var took_damage: bool = ratio < _hp
	var crossed := (_hp < _LOW_HP) != (ratio < _LOW_HP)
	_hp = ratio
	if crossed:
		_refresh_alarm_ink()
	_tween_fill(hp_fill, ratio)
	_ink_health()
	hp_val.text = str(int(ratio * 100))
	var hurt := ratio < 0.999
	if hurt != _hp_hurt:
		_hp_hurt = hurt
		_FADE.show_for([$TopLeft/HP], 3.0, 0.0, hurt)
	# This is a full-screen beat (VignetteOverlay is a full-rect ColorRect), so it
	# honours reduce_flash - the same toggle that already silences the noise
	# vignette pulse below, and the one GAMEFEEL_SPEC.md §2 lists for full-screen
	# flash ColorRects. The sustained low-HP state below stays: legibility, not a
	# flash.
	if took_damage and not _quiet:
		_animate_vignette(_VIGNETTE_BEAT_PEAK, 0.25)
	_refresh_low_hp_vignette()

func _sustained_vignette_alpha() -> float:
	return maxf(_vignette_default_color.a, 0.6) if _hp < _LOW_HP else _vignette_default_color.a

## The single tween for both animations on vignette.color:a - a newer beat kills
## the older one instead of the two racing to write the same property.
func _animate_vignette(peak: float, settle_time: float) -> void:
	var v := vignette
	if v == null:
		return
	if _vignette_tween != null and _vignette_tween.is_valid():
		_vignette_tween.kill()
	if _quiet:
		v.color.a = _sustained_vignette_alpha()
		return
	_vignette_tween = create_tween()
	_vignette_tween.tween_property(v, "color:a", peak, 0.15)
	_vignette_tween.tween_property(v, "color:a", _sustained_vignette_alpha(), settle_time)

## Entering the dense state pulses once; leaving it relaxes without a spike.
func _refresh_low_hp_vignette() -> void:
	var low: bool = _hp < _LOW_HP
	if low == _vignette_low:
		return
	_vignette_low = low
	_animate_vignette(_VIGNETTE_BEAT_PEAK if low else _vignette_default_color.a, 0.15)

## GDD 5.3: under 5 stamina (the price of the cheapest swing; stamina_max is 100) the attack button is grey.
const ATTACK_MIN_STAMINA: float = 0.05
const ATTACK_GREY := Color(0.5, 0.5, 0.5, 1.0)

func _on_stam(ratio: float) -> void:
	var crossed := (_stam <= _STAM_LOW) != (ratio <= _STAM_LOW)
	_stam = ratio
	if crossed:
		_refresh_alarm_ink()
	_tween_fill(stam_fill, ratio)
	stam_val.text = str(int(ratio * 100))
	var low := ratio < 0.999
	if low != _stam_low:
		_stam_low = low
		_FADE.show_for([$TopLeft/Stam], 1.5, 0.0, low)
	var attack := get_node_or_null("BottomRight/BtnAttack") as CanvasItem
	if attack != null:
		attack.modulate = ATTACK_GREY if ratio < ATTACK_MIN_STAMINA else Color.WHITE

func _on_bat(ratio: float) -> void:
	var crossed := (_bat <= _BAT_LOW) != (ratio <= _BAT_LOW)
	var next := _pip_fill(ratio)
	if not is_equal_approx(next, _pip_fill(_bat)):
		_tween_fill(bat_fill, next)
	_bat = ratio
	_refresh_flash_cost()
	if crossed:
		_refresh_alarm_ink()
	bat_val.text = str(int(ratio * 100))
	bat_val.visible = ratio <= _BAT_LOW

## FINAL HARDENING PASS (BLOCKER 3): one-time touch calibration on first
## touch-device launch - drag the joystick, tap interact, feel the haptic
## pulse. has_touch_ui() already gates every other touch-only setup here.
func _maybe_show_touch_calibration() -> void:
	# Option B clean HUD: never cover live gameplay with duplicate top-left calibration joystick.
	SettingsManager.set_setting("touch_calibration_done", true)

## S04 (GDD §7): inside a hiding spot visibility is 0, and the view dims to say so.
var _hide_overlay: ColorRect = null

func _on_player_hiding_changed(hiding: bool) -> void:
	if _hide_overlay == null:
		_hide_overlay = ColorRect.new()
		_hide_overlay.name = "HideOverlay"
		_hide_overlay.color = Color(ThemeProvider.COLOR_BG_DARK, 0.55)
		_hide_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_hide_overlay)
		_hide_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var caption := Label.new()
		caption.name = "HideCaption"
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		caption.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_DIM)
		_hide_overlay.add_child(caption)
		caption.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE)
	var line := _hide_overlay.get_node("HideCaption") as Label
	line.text = LocalizationManager.t("HUD_HIDDEN")
	line.add_theme_font_size_override("font_size", roundi(16.0 * maxf(1.0, _Sheet.sheet_scale(get_viewport()) * 0.7)))
	# Above the slots and the magazine, which hold the bottom centre on touch.
	var foot := -160.0
	if has_touch_ui() and is_instance_valid(ammo_val):
		foot = minf(foot, (ammo_val.get_parent() as Control).offset_top - 8.0)
	line.offset_bottom = foot
	line.offset_top = foot - line.get_combined_minimum_size().y
	_hide_overlay.visible = hiding

func _on_ammo_changed(current: int, reserve: int) -> void:
	ammo_val.text = str(current)
	if _reserve != null:
		_reserve.text = "/ %d" % reserve
	if current != _ammo_current:
		_wake_combat()
	_ammo_current = current
	_apply_crosshair_state()
	_refresh_slot_badges()

## V.1 3.13: this widget never had a live source. WeaponManager/WeaponBase are
## committed but no scene instantiates either (weapon_pickup.gd:31-34 says so
## itself) and GDD §5 is melee-only canon, so EventBus.ammo_changed never fires
## in a real run and the counter sat on the scene's default "0 / 0" - a number
## that was simply false. The HUD now does what weapon_compare_ui.gd already
## does for the same missing manager: look for it softly on the player. With a
## weapon attached the counter mirrors its live magazine; without one (the
## shipping build) it reports melee mode instead of inventing ammunition.
var _weapon_present: bool = false

func _poll_weapon_state() -> void:
	var player := get_tree().get_first_node_in_group("player")
	var weapon: Node = _find_player_weapon(player)
	_reticle_weapon = weapon as WeaponBase
	var present: bool = weapon != null and is_instance_valid(weapon)
	_hold_reticle(present)
	var weapons := _weapon_manager()
	if weapons != null and not weapons.weapon_switched.is_connected(_refresh_hands):
		weapons.weapon_switched.connect(_refresh_hands)
	_mark_equipped(_QUICK_SLOTS.held_item(player))
	if present and "current_ammo" in weapon and "max_ammo" in weapon:
		var rounds := int(weapon.get("current_ammo"))
		var left := float(rounds) / maxi(1, int(weapon.get("max_ammo")))
		if (left <= 0.25) != _rounds_low:
			_rounds_low = left <= 0.25
			ammo_val.add_theme_color_override("font_color", HP_LOW if _rounds_low else _ROUNDS_INK)
		_on_ammo_changed(rounds, ProgressTracker.ammo)
	elif _ammo_current >= 0:
		# The weapon went away mid-run; drop the stale reading rather than
		# leaving the crosshair greyed by an empty magazine that no longer exists.
		_ammo_current = -1
		_apply_crosshair_state()
	# The same attack request drives an unarmed strike. Equipment changes
	# only the ammo readout and release a held attack when unequipping.
	_sync_flash_actions()
	_refresh_action_labels(player)
	if present != _weapon_present:
		if not present:
			InputService.attack_held = false
			_combat_until_ms = 0  # the hold the gun's own ammo reading started; an enemy in sight brings the button back
		_weapon_present = present
		_apply_ammo_caption()
		if has_touch_ui():
			_apply_button_size()  # the key of the strike shows a round, or the iron in the hand
	_sync_context_buttons(player)

## Interact is on screen while something answers it, and lingers for a moment, so a target at the edge of reach does not blink under the
## thumb. The attack never leaves (Cycle 49): a player who has not met a gun yet has to see what they can hit with.
const _INTERACT_LINGER_MS: int = 250
var _interact_live := false
var _interact_until: int = 0
var _attack_live := true
var _context_ready := false

func _sync_context_buttons(player: Node) -> void:
	if not has_touch_ui():
		return
	var now := Time.get_ticks_msec()
	if _interact_reachable(player):
		_interact_until = now + _INTERACT_LINGER_MS
	_set_interact_live(now < _interact_until)
	_set_attack_live(true)
	_sync_reload_button(player)
	_context_ready = true

## The signal alone is not enough: a HUD built while something is already in reach never hears it, and a
## shelter or a well answers Interact (to climb out) with nothing in the scanner's cone.
func _interact_reachable(player: Node) -> bool:
	if _interact_active:
		return true
	if not is_instance_valid(player):
		return false
	if player.get("_in_hiding") == true or bool(player.get_meta(&"inside_well", false)):
		return true
	var scan := player.get_node_or_null(^"Interactor") as Interactor
	return scan != null and scan.current_target() != null

func _set_interact_live(on: bool) -> void:
	var btn := get_node_or_null("BottomRight/BtnInteract") as Button
	if btn == null or on == _interact_live:
		return
	_interact_live = on
	_park_interact(not on)
	_show_prompt_key(on)
	if on:
		_pop_in(btn, 1.0)
	else:
		_FADE.fade_to(btn, 0.0, 0.16, "self_modulate:a")

## A parked button keeps its place in the layout but takes no finger, focus or screen-reader stop.
func _park_interact(parked: bool) -> void:
	var btn := get_node_or_null("BottomRight/BtnInteract") as Button
	if btn == null or not has_touch_ui():
		return
	btn.mouse_filter = Control.MOUSE_FILTER_IGNORE if parked else Control.MOUSE_FILTER_STOP
	btn.focus_mode = Control.FOCUS_NONE if parked else Control.FOCUS_ACCESSIBILITY

func _set_attack_live(on: bool) -> void:
	var btn := get_node_or_null("BottomRight/BtnAttack") as Button
	if btn == null or on == _attack_live:
		return
	_attack_live = on
	if on:
		btn.show()
		_pop_in(btn, _TOUCH_REST)
	elif _context_ready:
		_FADE.fade_to(btn, 0.0, 0.2, "self_modulate:a", true)
	else:
		btn.hide()  # the first frame of a run starts calm

## The key of the magazine is there while a drawn gun can take rounds, and waits, dimmed, while it takes them.
func _sync_reload_button(player: Node) -> void:
	var btn := get_node_or_null("BottomRight/BtnReload") as Button
	if btn == null:
		return
	var hands := player.get_node_or_null(^"WeaponManager") as WeaponManager if is_instance_valid(player) else null
	var gun := hands.get_current_weapon() as WeaponBase if hands != null and hands.has_weapon_equipped() else null
	var loading := gun != null and gun.is_reloading()
	var on := gun != null and (loading or (gun.current_ammo < gun.max_ammo and hands.reserve() > 0))
	btn.disabled = loading
	if on == btn.visible:
		return
	btn.visible = on
	if on:
		_pop_in(btn, _TOUCH_REST)

func _pop_in(btn: Button, alpha: float) -> void:
	btn.self_modulate.a = 0.0
	_FADE.fade_to(btn, alpha, 0.12, "self_modulate:a")
	btn.scale = Vector2.ONE

## Inventory notifications cover crafting; the existing slow poll covers
## checkpoint restoration, which can replace the craft flags silently.
func _sync_flash_actions() -> void:
	if not is_inside_tree() or not has_touch_ui():
		return
	var minimal := _PUBG_TOUCH.is_minimal()
	var uv := get_node_or_null("BottomRight/BtnUV") as Button
	var strobe := get_node_or_null("BottomRight/BtnStrobe") as Button
	if uv != null and strobe != null:
		var want_uv := (not minimal) and ProgressTracker.has_crafted("uv_flashlight")
		var want_strobe := (not minimal) and ProgressTracker.has_crafted("strobe_flashlight")
		if uv.visible != want_uv or strobe.visible != want_strobe:
			_apply_button_size()

## Soft discovery, the same shape weapon_compare_ui.gd uses for the very same
## manager: a WeaponManager child that can name its current weapon, or a bare
## WeaponBase attached straight to the player.
func _find_player_weapon(player: Node) -> Node:
	if player == null or not is_instance_valid(player):
		return null
	var manager := player.get_node_or_null("WeaponManager")
	if manager != null and manager.has_method("get_current_weapon"):
		return manager.call("get_current_weapon")
	for child in player.get_children():
		if child is WeaponBase:
			return child
	return null

const _ROUNDS_INK := Color("#e6dfd1")
var _reserve: Label
var _rounds_low := false

## The count has two voices and no plate: the magazine large, what the bag still holds small and quiet behind it. A soft shadow keeps both
## readable over a lamp on a wet street.
func _seat_rounds() -> void:
	if _reserve == null:
		_reserve = Label.new()
		_reserve.name = "AmmoReserve"
		_reserve.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_reserve.add_theme_font_override("font", ThemeProvider.mono_font())
		_reserve.add_theme_font_size_override("font_size", 18)
		_reserve.add_theme_color_override("font_color", Color(ThemeProvider.COLOR_CAPTION_WHITE, 0.82))
		ammo_val.get_parent().add_child(_reserve)
		var heavy := FontVariation.new()
		heavy.base_font = ThemeProvider.mono_font()
		heavy.variation_embolden = 0.7
		ammo_val.add_theme_font_override("font", heavy)
		for label: Label in [ammo_val, _reserve]:
			_status_shadow(label)
			label.add_theme_constant_override("outline_size", 0)
			label.add_theme_constant_override("shadow_outline_size", 6)
			label.minimum_size_changed.connect(_seat_rounds)
		ammo_val.add_theme_color_override("font_color", _ROUNDS_INK)
	_reserve.visible = _weapon_present
	var big := ammo_val.get_minimum_size().x
	var small := _reserve.get_minimum_size().x
	var room: float = ammo_val.get_parent_control().size.x
	var first := (room - big - 7.0 - small) * (0.5 if has_touch_ui() else 1.0)
	ammo_val.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	ammo_val.position.x = first
	ammo_val.size.x = big
	var rise := ammo_val.get_theme_font("font").get_ascent(ammo_val.get_theme_font_size("font_size")) - _reserve.get_theme_font("font").get_ascent(_reserve.get_theme_font_size("font_size"))
	_reserve.position = Vector2(first + big + 7.0, ammo_val.position.y + rise)
	_reserve.size = _reserve.get_minimum_size()


func _apply_ammo_caption() -> void:
	var caption := get_node_or_null("AmmoCounter/AmmoCaption") as Label
	if caption != null:
		caption.text = LocalizationManager.t("HUD_AMMO" if _weapon_present else "HUD_MELEE")
		caption.visible = false  # the count over the gun in the hands says what it counts
	if ammo_val != null:
		ammo_val.visible = _weapon_present
		_seat_rounds()

func _tween_fill(cr: TextureRect, ratio: float) -> void:
	var target: float = clampf(ratio, 0.0, 1.0) * BAR_LEN
	if _reduce_motion or target <= 0.0 or is_equal_approx(cr.offset_right, target):
		_fill_targets.erase(cr)
		cr.offset_right = target
	else:
		_fill_targets[cr] = target

# Continuous stamina changes retarget the same response without restarting a tween.
func _step_fills(delta: float) -> void:
	if _fill_targets.is_empty():
		return
	var blend := 1.0 - exp(-24.0 * delta)
	for bar: TextureRect in _fill_targets.keys():
		var target: float = _fill_targets[bar]
		var edge := lerpf(bar.offset_right, target, blend)
		if absf(edge - target) < 0.25:
			edge = target
			_fill_targets.erase(bar)
		bar.offset_right = edge

## The touch Pause button pauses the way Escape does (ui_manager.gd _unhandled_input); it used to open the menu over a
## world that kept running while the player could not act.
func _on_pause() -> void:
	if GameManager.is_playing():
		UIManager.open(&"pause")
		GameManager.pause_game()

func _setup_button_feedback() -> void:
	for b in [$BtnPause, $BottomRight/BtnAttack, $BottomRight/BtnSprint, $BottomRight/BtnStealth, $BottomRight/BtnInteract]:
		if b:
			b.pressed.connect(_on_btn_pressed.bind(b))
	_wire_action_buttons()

func _wire_action_buttons() -> void:
	var isv := get_node_or_null("/root/InputService")
	if not isv:
		return
	var attack := $BottomRight/BtnAttack
	var sprint := $BottomRight/BtnSprint
	var stealth := $BottomRight/BtnStealth
	var interact := $BottomRight/BtnInteract
	if attack:
		attack.button_down.connect(func() -> void:
			isv.request_attack()
			isv.attack_held = true)
		attack.button_up.connect(func() -> void: isv.attack_held = false)
	if sprint:
		# One-Handed Mode: Sprint latches on a press (the thumb that sprints is the one that walks), and a second press lets go
		sprint.button_down.connect(func() -> void:
			isv.set_joy_run_held(not isv.is_joy_run_held() if _one_handed() else true))
		sprint.button_up.connect(func() -> void:
			if not _one_handed():
				isv.set_joy_run_held(false))
	if stealth:
		stealth.button_down.connect(func() -> void:
			isv.set_joy_stealth_toggled(not isv.is_stealth_toggled()))
	if interact:
		interact.button_down.connect(_request_interact)
	if has_touch_ui():
		_add_prompt_key()
	_add_side_buttons(isv)

## The look of a press is the lit face of the key itself (PubgTouchArcLayout.etch); nothing changes size under the thumb.
func _on_btn_pressed(btn: Button) -> void:
	if btn.name in [&"BtnAttack", &"BtnInteract", &"BtnReload"]:
		return  # Their confirmed actions own the tactile feedback.
	if OS.has_feature("mobile") and SettingsManager != null and SettingsManager.haptics_enabled():
		Input.vibrate_handheld(15)

## GOLD MASTER v4: BtnInteract arrives with a slow brass pulse while something is
## in reach — the touch-only equivalent of the PC prompt label appearing.
var _interact_pulse: Tween = null
## The brass takes the light and the gunmetal stays cold: a lift of the warm end, not a yellow wash over the key.
const _INTERACT_GLOW := Color(1.30, 1.10, 0.80)
func _pulse_interact_button(on: bool) -> void:
	_interact_active = on
	var btn := get_node_or_null("BottomRight/BtnInteract") as Button
	if btn == null:
		return
	if _interact_pulse != null and _interact_pulse.is_valid():
		_interact_pulse.kill()
	if is_inside_tree():
		_sync_context_buttons(get_tree().get_first_node_in_group("player"))
	if not on or _quiet:
		btn.modulate = Color.WHITE
		return
	_interact_pulse = create_tween().set_loops()
	_interact_pulse.tween_property(btn, "modulate", _INTERACT_GLOW, 0.5)
	_interact_pulse.tween_property(btn, "modulate", Color.WHITE, 0.5)

## Кнопки-«спутники» правого кластера. Раньше они позиционировались абсолютными
## пикселями от 1920x1080 и на телефоне уезжали за экран — теперь якорятся к
## правому нижнему углу, а размер берётся из TOUCH_BTN (палец ~48-64 px).
const TOUCH_BTN: Vector2 = Vector2(64, 64)

## force builds them on a keyboard too: the HUD check lays them out without a touch screen.
func _add_side_buttons(isv: Node, force: bool = false) -> void:
	if not has_touch_ui() and not force:
		return
	var anchored := func(node: Control, from_right: float, from_bottom: float) -> void:
		node.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		node.offset_left = -from_right - node.custom_minimum_size.x
		node.offset_right = -from_right
		node.offset_top = -from_bottom - node.custom_minimum_size.y
		node.offset_bottom = -from_bottom
	var mk := func(nm: String, label: String, cb: Callable, on_release: bool = false) -> Button:
		var b := Button.new()
		b.name = nm
		b.text = label
		b.custom_minimum_size = TOUCH_BTN
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 22)
		_style_touch_button(b)
		# Opening a sheet on touch-down hides the owner before the finger
		# releases, leaving its next press swallowed by the old grab.
		if on_release:
			b.pressed.connect(cb)
		else:
			b.button_down.connect(cb)
		b.pressed.connect(_on_btn_pressed.bind(b))
		$BottomRight.add_child(b)  # in the cluster, so Button Size grows them with it
		return b
	var jump := mk.call("BtnJump", "", func() -> void: isv.request_jump()) as Button
	jump.icon = preload("res://assets/textures/ui/btn_jump_128.png")
	anchored.call(jump, 48.0, 232.0)
	var flash := mk.call("BtnFlash", "", func() -> void: isv.request_flashlight()) as Button
	flash.icon = preload("res://assets/ui/ui_flashlight.svg")
	anchored.call(flash, 124.0, 232.0)
	_flash_cost = _action_label(flash, &"OverdriveCost")
	_refresh_flash_cost()
	# Стробоскоп (GDD §3.1) — отдельная кнопка, на ПК это клавиша C.
	# Приседание уже висит на BtnStealth в сцене — второй кнопки не нужно.
	var strobe := mk.call("BtnStrobe", LocalizationManager.t("TOUCH_STROBE"), func() -> void: _request_strobe()) as Button
	strobe.add_theme_font_size_override("font_size", 16)
	anchored.call(strobe, 200.0, 232.0)
	_strobe_cost = _action_label(strobe, &"StrobeCost")
	# T15: колесо быстрых слотов — держать, вести пальцем, отпустить.
	var wheel := mk.call("BtnWheel", "", _on_touch_wheel_pressed) as Button
	wheel.icon = preload("res://assets/textures/ui/btn_special_hold_128.png")
	anchored.call(wheel, 276.0, 232.0)
	wheel.button_up.connect(_on_touch_wheel_released)
	# the owner's final rules: every action the keyboard has gets a visible button (reload, melee, UV, dodge besides its gesture,
	# the inventory); an action button sends the action itself, so the player's own handler runs as for a key
	var send := func(action: StringName) -> Callable:
		return func() -> void:
			for down: bool in [true, false]:
				var ev := InputEventAction.new()
				ev.action = action
				ev.pressed = down
				Input.parse_input_event(ev)
	var reload := mk.call("BtnReload", "", send.call(&"reload")) as Button
	reload.icon = preload("res://assets/ui/ui_ammo.svg")
	anchored.call(reload, 48.0, 308.0)
	var melee := mk.call("BtnMelee", LocalizationManager.t("TOUCH_MELEE"), send.call(&"melee")) as Button
	melee.add_theme_font_size_override("font_size", 16)
	anchored.call(melee, 124.0, 308.0)
	var uv := mk.call("BtnUV", LocalizationManager.t("TOUCH_UV"), send.call(&"uv_toggle")) as Button
	anchored.call(uv, 200.0, 308.0)
	_uv_cost = _action_label(uv, &"UVDrain")
	var dodge := mk.call("BtnDodge", "", func() -> void: isv.request_dodge(isv.get_move_dir())) as Button
	dodge.icon = preload("res://assets/textures/ui/btn_dodge_128.png")
	anchored.call(dodge, 276.0, 308.0)
	var bag := mk.call("BtnInventory", "", _toggle_utility_tray, true) as Button
	bag.icon = preload("res://assets/ui/ui_backpack.svg")
	anchored.call(bag, 352.0, 232.0)
	var bench := mk.call("BtnWorkbench", LocalizationManager.t("TOUCH_CRAFT"), send.call(&"workbench")) as Button
	bench.add_theme_font_size_override("font_size", 16)
	anchored.call(bench, 352.0, 308.0)
	for icon_button: Button in [reload, dodge, bag, flash, jump, wheel]:
		icon_button.add_theme_constant_override("icon_max_width", 36)  # a 128 px icon must not grow the button past its slot
		icon_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_localize_static_labels()
	_rest_touch_controls()

## Wave 2: one bronze-iron skin for every touch action. Semi-transparent
## #0f1314 fill, a 2 px bronze edge, parchment glyphs, and a sodium wake on
## press. It is applied by node name as well as at creation so the scene's
## four original buttons get the same treatment as the generated cluster.
func _style_touch_button(button: Button) -> void:
	if button == null or button.has_meta("_wave2_touch_style"):
		return
	button.set_meta("_wave2_touch_style", true)
	var base := StyleBoxFlat.new()
	base.bg_color = Color(ThemeProvider.COLOR_BG_PANEL, 0.78)
	base.border_color = ThemeProvider.COLOR_BORDER
	base.set_border_width_all(1)
	base.set_corner_radius_all(2)
	base.set_content_margin_all(6)
	var hover := base.duplicate() as StyleBoxFlat
	hover.bg_color = Color(ThemeProvider.COLOR_IRON, 0.92)
	hover.border_color = ThemeProvider.COLOR_AMBER
	var pressed := base.duplicate() as StyleBoxFlat
	pressed.bg_color = ThemeProvider.COLOR_BG_PANEL.lerp(ThemeProvider.COLOR_SODIUM, 0.18)
	pressed.border_color = ThemeProvider.COLOR_SODIUM
	for state: StringName in [&"normal", &"hover", &"focus", &"disabled"]:
		button.add_theme_stylebox_override(state, hover if state == &"hover" or state == &"focus" else base)
	button.add_theme_stylebox_override(&"pressed", pressed)
	button.add_theme_stylebox_override(&"hover_pressed", pressed)
	button.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_LIGHT)
	button.add_theme_color_override("font_hover_color", ThemeProvider.COLOR_TEXT_LIGHT)
	button.add_theme_color_override("font_pressed_color", ThemeProvider.COLOR_SODIUM)


## The touch controls rest see-through and wake to full for 0.4 s on a press; the joystick ring wakes from virtual_joystick.gd and stays full
## under the thumb (docs/HUD_PLAN.md rows 18 and 23).
func _rest_touch_controls() -> void:
	var buttons: Array = []
	for button_name: String in ["BtnAttack", "BtnSprint", "BtnStealth", "BtnInteract", "BtnJump", "BtnFlash", "BtnStrobe", "BtnWheel",
			"BtnReload", "BtnMelee", "BtnUV", "BtnDodge", "BtnInventory", "BtnWorkbench", "MapButton"]:
		var button := get_node_or_null("BottomRight/" + button_name) as Button
		if button == null:
			button = get_node_or_null(button_name) as Button
		if button == null:
			continue
		_style_touch_button(button)
		buttons.append(button)
		button.button_down.connect(func() -> void: _FADE.show_for([button], 0.4, _TOUCH_REST, false, "self_modulate:a"))
	_FADE.settle(buttons, _TOUCH_REST, "self_modulate:a")
	if has_touch_ui() and not _interact_live:
		($BottomRight/BtnInteract as Button).self_modulate.a = 0.0
	_FADE.settle([get_node_or_null("BottomLeft/JoystickRing")], _TOUCH_REST)

func _request_strobe() -> void:
	var p := get_tree().get_first_node_in_group("player")
	if p != null and p.has_method("trigger_strobe"):
		p.call("trigger_strobe")

func _setup_slot_placeholders() -> void:
	_slot_items = _QUICK_SLOTS.read()
	EventBus.settings_changed.connect(_on_quick_slots_changed)
	EventBus.flashlight_state_changed.connect(_refresh_hands)
	_add_melee_cell()
	var order := _slot_items
	var inv := get_tree().root.get_node_or_null("InventoryManager")
	for i in 6:
		var slot := get_node("BottomCenter/Slot" + str(i))
		if not slot:
			continue
		for child in slot.get_children():
			child.queue_free()
		# The cell itself draws nothing: what lies in it is the mark (scripts/ui/quick_slots.gd frames the one in the hands).
		var border := Control.new()
		border.name = "Border"
		border.size = Vector2(54, 54)
		border.position = Vector2(-1, -1)
		border.mouse_filter = Control.MOUSE_FILTER_PASS
		slot.add_child(border)
		var icon_parent := Control.new()
		icon_parent.name = "IconParent"
		icon_parent.size = Vector2(48, 48)
		icon_parent.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.add_child(icon_parent)
		var item_id: StringName = order[i] if i < order.size() else &""
		var badge := Label.new()
		badge.name = "Badge"
		badge.text = "0"
		# Slot 0 is the flashlight - a tool, not an item, so its stack count is
		# forever zero. A permanent "0" next to a slot that works reads as broken;
		# the badge only means something for the five item slots.
		badge.visible = item_id != &"flashlight"
		badge.add_theme_color_override("font_color", _ROUNDS_INK)
		badge.add_theme_font_override("font", ThemeProvider.mono_font())
		badge.add_theme_font_size_override("font_size", 12)
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		badge.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		badge.offset_left = 2.0
		badge.offset_top = -16.0
		badge.offset_right = -4.0
		badge.offset_bottom = 0.0
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.add_child(badge)
		if inv and item_id != &"":
			var cnt: int = inv.count_of(item_id)
			if cnt > 0:
				badge.text = str(cnt)
		var si := i
		slot.gui_input.connect(func(event: InputEvent):
			# Real touch and real mouse both activate; the emulated mouse a touch generates (DEVICE_ID_EMULATION)
			# is ignored so one tap never fires the slot twice.
			if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT \
					and event.device != InputEvent.DEVICE_ID_EMULATION:
				_use_quick_slot(si)
			elif event is InputEventScreenTouch and event.pressed and event.device != InputEvent.DEVICE_ID_EMULATION:
				_use_quick_slot(si)
		)
	_apply_slot_bindings()

var _melee_cell: Panel

## The first cell of the bar is the iron the player starts with (Cycle 49). It is no seventh binding: the keys and the taps of the six keep
## their numbers. A tap puts the gun away; with the iron already in the hand it strikes.
func _add_melee_cell() -> void:
	if is_instance_valid(_melee_cell):
		return
	var cell := Panel.new()
	_melee_cell = cell
	cell.name = "MeleeSlot"
	cell.custom_minimum_size = Vector2(48.0, 48.0)
	cell.tooltip_text = LocalizationManager.t("HUD_MELEE")
	cell.accessibility_name = cell.tooltip_text
	cell.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	var holder := Control.new()
	holder.name = "IconParent"
	holder.size = Vector2(48.0, 48.0)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cell.add_child(holder)
	var art := Control.new()
	art.name = "Art"
	art.position = Vector2(5.0, 3.0)
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(art)
	_QUICK_SLOTS.draw_mark(art, &"melee")
	cell.gui_input.connect(func(event: InputEvent) -> void:
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		if (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT) or (event is InputEventScreenTouch and event.pressed):
			_use_melee_cell())
	$BottomCenter.add_child(cell)
	$BottomCenter.move_child(cell, 0)


func _use_melee_cell() -> void:
	_QUICK_SLOTS.pulse(_melee_cell, _reduce_motion)
	if has_touch_ui() and OS.has_feature("mobile") and SettingsManager.haptics_enabled():
		Input.vibrate_handheld(12)
	var weapons := _weapon_manager()
	if weapons == null or not weapons.has_weapon_equipped():
		InputService.request_attack()
		return
	var player := get_tree().get_first_node_in_group("player")
	if player.has_method(&"equip_melee_slot"):
		player.call(&"equip_melee_slot")
	else:
		weapons.holster()


## Draws every slot for the item it is bound to: the icon, the brass border of the special slot (the flashlight), the badge.
func _apply_slot_bindings() -> void:
	_throw_labels.clear()
	if not has_touch_ui():
		_flash_cost = null
	for i in _slot_items.size():
		var slot := get_node_or_null("BottomCenter/Slot" + str(i))
		var icon_parent: Control = slot.get_node_or_null("IconParent") as Control if slot else null
		if icon_parent == null:
			continue
		for child in icon_parent.get_children():
			icon_parent.remove_child(child)
			child.queue_free()
		var item_id: StringName = _slot_items[i]
		var art := Control.new()  # _refresh_slot_badges() draws the item into it
		art.name = "Art"
		art.position = Vector2(5.0, 3.0)
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon_parent.add_child(art)
		if item_id in [&"molotov", &"firework"]:
			var timer := _action_label(icon_parent, &"ThrowCooldown")
			timer.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			timer.offset_left = 3
			_throw_labels[timer] = item_id
		elif item_id == &"flashlight" and not has_touch_ui():
			_flash_cost = _action_label(icon_parent, &"OverdriveCost")
			_refresh_flash_cost()
	_refresh_slot_badges()
	_mark_equipped(_equipped, true)

var _equipped: StringName
var _no_frame: StyleBoxEmpty  # the bar paints the plates of all its cells at once


## The picture, the count and the lit frame of the bar follow the hands in the same frame.
func _refresh_hands(_change: Variant = null) -> void:
	if is_inside_tree():
		if _change == null or _change is WeaponBase:
			_reticle_weapon = _change as WeaponBase
			_track_reticle(_reticle_weapon)
		_refresh_slot_badges()
		_light_flash_key()
		_mark_equipped(_QUICK_SLOTS.held_item(get_tree().get_first_node_in_group("player")))

func _mark_equipped(item: StringName, refresh: bool = false) -> void:
	if not refresh and _equipped == item:
		return
	_equipped = item
	if _no_frame == null:
		return
	$BottomCenter.queue_redraw()
	_melee_cell.set_meta(_QUICK_SLOTS.HELD, _weapon_group_of(item).is_empty())
	for index in _slot_items.size():
		var slot := get_node_or_null("BottomCenter/Slot" + str(index)) as Panel
		if slot == null:
			continue
		var selected: bool = item != &"" and (_slot_items[index] == item or _weapon_group_of(_slot_items[index]).has(item))
		slot.add_theme_stylebox_override("panel", _no_frame)
		slot.set_meta(_QUICK_SLOTS.HELD, selected)
		var art := slot.get_node_or_null("IconParent") as CanvasItem
		if art != null:
			art.modulate = Color(1.10, 1.0, 0.82) if selected else Color(1.0, 1.0, 1.0, 0.90)
		if selected and not refresh:
			_QUICK_SLOTS.pulse(slot, _reduce_motion)


func _on_quick_slots_changed(key: String, _value: Variant) -> void:
	if key == _QUICK_SLOTS.KEY:
		_slot_items = _QUICK_SLOTS.read()
		_apply_slot_bindings()

## C9: the keys and the taps both name a slot of the six, whether it is on the bar or not: the bar hides slots, it does not renumber them (the key 4 is the medkit with or without the pistol found).
func _on_quick_slot_key(index: int) -> void:
	_use_quick_slot(index)

func _weapon_manager() -> WeaponManager:
	var player := get_tree().get_first_node_in_group("player")
	return player.get_node_or_null("WeaponManager") as WeaponManager if player != null else null

## The guns a weapon id cycles through (_WEAPON_SLOTS); empty for anything that is not a gun.
func _weapon_group_of(item_id: StringName) -> Array:
	for group in _WEAPON_SLOTS:
		if group.has(item_id):
			return group
	return []

## V.1 3.2: the bar's six slots follow an item order (_slot_items), but
## InventoryManager::use_item() takes an *inventory slot* index. The two were
## conflated, so pressing the medkit consumed whatever happened to sit in that
## inventory slot - the icon, the badge and the effect could all disagree.
## Resolve the pressed slot's item to the inventory stack that actually holds
## it, the same way _refresh_slot_badges() counts it.
func _use_quick_slot(index: int) -> void:
	if index < 0 or index >= _slot_items.size():
		return
	var item_id: StringName = _slot_items[index]
	var group: Array = _weapon_group_of(item_id)
	_QUICK_SLOTS.pulse(get_node_or_null("BottomCenter/Slot" + str(index)) as Control, _reduce_motion)
	if has_touch_ui() and OS.has_feature("mobile") and SettingsManager.haptics_enabled():
		Input.vibrate_handheld(12)
	if not group.is_empty():
		var weapons := _weapon_manager()
		if weapons != null:
			weapons.cycle(group)
		return
	# Slot 0 is the flashlight: it is a tool, not an inventory item (no
	# "flashlight" entry exists in ItemDatabase, so its stack count is forever
	# zero), and toggling the light is what the icon promises.
	if item_id == &"flashlight":
		InputService.request_flashlight()
		return
	var inv := get_tree().root.get_node_or_null("InventoryManager")
	if inv == null or not inv.has_method("use_item") or not ("slots" in inv):
		return
	var inv_slots: Array = inv.slots
	for i in inv_slots.size():
		var s = inv_slots[i]
		if s != null and s.get("item_id") == item_id:
			inv.use_item(i)
			return

func _refresh_slot_badges() -> void:
	var inv := get_tree().root.get_node_or_null("InventoryManager")
	if not inv:
		return
	_show_slots()
	var player := get_tree().get_first_node_in_group("player")
	var held: StringName = _QUICK_SLOTS.held_item(player)
	for i in _slot_items.size():
		var slot := get_node_or_null("BottomCenter/Slot" + str(i))
		var badge: Label = slot.get_node_or_null("Badge") if slot else null
		if not badge:
			continue
		var shown: StringName = _QUICK_SLOTS.shown_item(_slot_items[i], held)
		var art := slot.get_node_or_null("IconParent/Art") as Control
		if art != null and art.get_meta(&"item", &"") != shown:
			for child in art.get_children():
				child.queue_free()
			_QUICK_SLOTS.draw_mark(art, shown)
			art.set_meta(&"item", shown)
		badge.text = _QUICK_SLOTS.count_text(shown, player)
		badge.visible = shown != &"flashlight"

## C8: only the slots of QuickSlots.visible_slots() are on the bar. The glyph grows and fades in over _SLOT_REVEAL_SEC (not with Reduce Flash); the first call, the bar being built, is silent.
const _SLOT_REVEAL_SEC: float = 0.25
var _slots_shown: bool = false
var _slot_count := -1

var _utility_tray: PanelContainer

func _toggle_utility_tray() -> void:
	if not _PUBG_TOUCH.is_minimal():
		if GameManager.is_playing() and not UIManager.is_hud_blocked():
			UIManager.toggle(&"inventory")
		return
	if _utility_tray == null:
		_build_utility_tray()
	if _utility_tray.visible:
		_utility_tray.hide()
	elif GameManager.is_playing() and not UIManager.is_hud_blocked():
		_refresh_utility_tray()
		_utility_tray.show()

func _build_utility_tray() -> void:
	_utility_tray = PanelContainer.new()
	_utility_tray.name = "UtilityTray"
	_utility_tray.z_index = 20
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(ThemeProvider.COLOR_BG_PANEL, 0.94)
	sb.border_color = Color(ThemeProvider.COLOR_SODIUM, 0.72)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(10)
	_utility_tray.add_theme_stylebox_override("panel", sb)
	var col := VBoxContainer.new()
	col.name = "Col"
	col.add_theme_constant_override("separation", 8)
	_utility_tray.add_child(col)
	_utility_tray.hide()
	add_child(_utility_tray)
	EventBus.game_state_changed.connect(func(_s: int) -> void:
		if _utility_tray != null:
			_utility_tray.hide())
	EventBus.district_entered.connect(func(_d: StringName) -> void:
		if _utility_tray != null:
			_utility_tray.hide())

func _refresh_utility_tray() -> void:
	if _utility_tray == null:
		return
	var col := _utility_tray.get_node_or_null("Col") as VBoxContainer
	if col == null:
		return
	# UI-01: Synchronously remove_child BEFORE queue_free so repeated opens never stack heights!
	for c in col.get_children():
		col.remove_child(c)
		c.queue_free()
	var is_ru := LocalizationManager.current_lang == "ru"
	var u_sc := _TERMINAL_LAYOUT.sheet_scale(get_viewport())
	var vp := get_viewport().get_visible_rect().size
	var inset := UiScale.insets(vp)
	var safe_w := maxf(240.0, vp.x - inset.x - inset.z - 24.0)
	var safe_h := maxf(180.0, vp.y - inset.y - inset.w - 24.0)
	var btn_h := ceilf(48.0 * u_sc)  # 48 px on the glass, however far the canvas is shrunk
	var gap := maxf(8.0, ceilf(8.0 * u_sc))
	var font_px := maxi(16, ceili(16.0 * u_sc))
	col.add_theme_constant_override("separation", roundi(gap))
	# Explicit header row with title + Close >= 48 px button.
	var hdr := HBoxContainer.new()
	hdr.name = "TrayHeader"
	hdr.add_theme_constant_override("separation", roundi(gap))
	var htitle := Label.new()
	htitle.text = LocalizationManager.t("HUD_UTILITY_TRAY")
	htitle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	htitle.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	htitle.add_theme_font_size_override("font_size", font_px)
	htitle.add_theme_color_override("font_color", ThemeProvider.COLOR_SODIUM)
	hdr.add_child(htitle)
	var close_btn := Button.new()
	close_btn.name = "TrayClose"
	close_btn.text = "X"
	close_btn.custom_minimum_size = Vector2(btn_h, btn_h)
	close_btn.add_theme_font_size_override("font_size", font_px)
	close_btn.pressed.connect(func() -> void: _utility_tray.hide())
	hdr.add_child(close_btn)
	col.add_child(hdr)
	var row_slots := HBoxContainer.new()
	row_slots.name = "TraySlots"
	row_slots.add_theme_constant_override("separation", roundi(gap))
	col.add_child(row_slots)
	var pl_cur := get_tree().get_first_node_in_group("player")
	var held_item: StringName = _QUICK_SLOTS.held_item(pl_cur)
	for i in _slot_items.size():
		var item_id: StringName = _slot_items[i]
		var b := Button.new()
		b.name = "TraySlot" + str(i)
		b.custom_minimum_size = Vector2(btn_h, btn_h)
		b.clip_contents = true
		b.add_theme_font_size_override("font_size", font_px)
		var owned := _QUICK_SLOTS.owns(item_id)
		var count := InventoryManager.count_of(item_id)
		var is_sel := item_id == held_item and held_item != &""
		b.disabled = not owned
		b.text = ""
		b.tooltip_text = LocalizationManager.t(String(item_id))
		var sb_slot := StyleBoxFlat.new()
		sb_slot.bg_color = Color(ThemeProvider.COLOR_SODIUM, 0.24) if is_sel else Color(0.10, 0.12, 0.15, 0.92)
		sb_slot.border_color = ThemeProvider.COLOR_SODIUM if is_sel else Color(0.45, 0.50, 0.58, 0.65 if owned else 0.28)
		sb_slot.set_border_width_all(2 if is_sel else 1)
		sb_slot.set_corner_radius_all(4)
		b.add_theme_stylebox_override("normal", sb_slot)
		b.add_theme_stylebox_override("disabled", sb_slot)
		var icon_data := ItemDatabase.get_item(item_id)
		if icon_data != null and icon_data.icon != null:
			var ic := TextureRect.new()
			ic.name = "Icon"
			ic.texture = icon_data.icon
			ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			ic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			ic.offset_left = 4.0
			ic.offset_top = 4.0
			ic.offset_right = -4.0
			ic.offset_bottom = -4.0
			ic.modulate = Color.WHITE if owned else Color(0.65, 0.65, 0.65, 0.45)
			ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
			b.add_child(ic)
		else:
			var drawn := ITEM_ICONS.lit(item_id, maxf(24.0, btn_h - 14.0))
			if drawn != null:
				drawn.name = "Icon"
				drawn.mouse_filter = Control.MOUSE_FILTER_IGNORE
				drawn.modulate = Color.WHITE if owned else Color(0.65, 0.65, 0.65, 0.45)
				# Anchored to the button: a centre preset set before parenting grows down and right, past the corner.
				drawn.custom_minimum_size = Vector2.ZERO
				drawn.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 7)
				b.add_child(drawn)
		if count > 0:
			var cnt := Label.new()
			cnt.name = "Count"
			cnt.text = str(count)
			cnt.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			cnt.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
			cnt.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			cnt.offset_right = -3.0
			cnt.offset_bottom = -1.0
			cnt.add_theme_font_size_override("font_size", maxi(12, roundi(font_px * 0.78)))
			cnt.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT)
			cnt.add_theme_color_override("font_outline_color", Color.BLACK)
			cnt.add_theme_constant_override("outline_size", 3)
			cnt.mouse_filter = Control.MOUSE_FILTER_IGNORE
			b.add_child(cnt)
		else:
			var idx_lbl := Label.new()
			idx_lbl.name = "Idx"
			idx_lbl.text = str(i + 1)
			idx_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			idx_lbl.vertical_alignment = VERTICAL_ALIGNMENT_TOP
			idx_lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			idx_lbl.offset_left = 3.0
			idx_lbl.offset_top = 1.0
			idx_lbl.add_theme_font_size_override("font_size", maxi(11, roundi(font_px * 0.68)))
			idx_lbl.add_theme_color_override("font_color", Color(0.85, 0.85, 0.85, 0.55))
			idx_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			b.add_child(idx_lbl)
		b.pressed.connect(func() -> void:
			_use_quick_slot(i)
			_utility_tray.hide())
		row_slots.add_child(b)
	var row_tools_a := HBoxContainer.new()
	row_tools_a.add_theme_constant_override("separation", roundi(gap))
	col.add_child(row_tools_a)
	var row_tools_b := HBoxContainer.new()
	row_tools_b.add_theme_constant_override("separation", roundi(gap))
	col.add_child(row_tools_b)
	var tools_a: Array = [
		["Инвентарь" if is_ru else "Bag", func() -> void: UIManager.toggle(&"inventory")],
		["Верстак" if is_ru else "Craft", func() -> void: UIManager.toggle(&"workbench")],
		["Навыки" if is_ru else "Skills", func() -> void: UIManager.toggle(&"skill_tree")],
		["Фонарь+" if is_ru else "Torch+", func() -> void: UIManager.toggle(&"flashlight_upgrade")],
	]
	var tools_b: Array = [
		["Архив" if is_ru else "Log", func() -> void:
			var tm := get_tree().root.find_child("ToastManager", true, false)
			if tm != null and tm.has_method("toggle_log"):
				tm.call("toggle_log")],
		["Колесо" if is_ru else "Wheel", func() -> void:
			if is_instance_valid(_quick_wheel):
				_quick_wheel.open()],
	]
	var has_uv := ProgressTracker.has_crafted("uv_flashlight")
	var has_strobe := ProgressTracker.has_crafted("strobe_flashlight")
	if has_uv or has_strobe:
		tools_b.append(["Обычный" if is_ru else "Beam", func() -> void:
			var pl := get_tree().get_first_node_in_group("player")
			if is_instance_valid(pl) and pl.has_method("set_uv_mode"):
				pl.call("set_uv_mode", false)])
	if has_uv:
		tools_b.append(["УФ" if is_ru else "UV", func() -> void:
			var pl := get_tree().get_first_node_in_group("player")
			if is_instance_valid(pl) and pl.has_method("set_uv_mode"):
				pl.call("set_uv_mode", true)])
	if has_strobe:
		tools_b.append(["Строб" if is_ru else "Strobe", _request_strobe])
	var tool_w := maxf(btn_h * 1.35, minf(ceilf(84.0 * u_sc), floorf((safe_w - gap * 3.0 - 20.0) / 4.0)))
	for pair: Array in [[row_tools_a, tools_a], [row_tools_b, tools_b]]:
		var row_node := pair[0] as HBoxContainer
		for spec: Array in pair[1]:
			var tb := Button.new()
			tb.text = String(spec[0])
			tb.custom_minimum_size = Vector2(tool_w, btn_h)
			tb.add_theme_font_size_override("font_size", font_px)
			var cb: Callable = spec[1]
			tb.pressed.connect(func() -> void:
				_utility_tray.hide()
				cb.call())
			row_node.add_child(tb)
	_utility_tray.reset_size()
	var min_sz := _utility_tray.get_combined_minimum_size()
	var tw := minf(min_sz.x, safe_w)
	var th := minf(min_sz.y, safe_h)
	_utility_tray.size = Vector2(tw, th)
	_utility_tray.position = Vector2(
		clampf((vp.x - tw) * 0.5, inset.x + 12.0, maxf(inset.x + 12.0, vp.x - inset.z - tw - 12.0)),
		clampf(vp.y * 0.12, inset.y + 12.0, maxf(inset.y + 12.0, vp.y - inset.w - th - 12.0))
	)

func _show_slots() -> void:
	var shown: Array[int] = _QUICK_SLOTS.visible_slots()
	var minimal := _PUBG_TOUCH.is_minimal()
	# C50-UI-26: Strictly <= 2 persistent quick weapon cells in MINIMAL (MeleeSlot + 1 active/owned gun or item,
	# NEVER 7 cells even with full inventory, and NEVER duplicate flashlight cell!).
	if minimal:
		var picked: Array[int] = []
		var player := get_tree().get_first_node_in_group("player")
		var held: StringName = _QUICK_SLOTS.held_item(player)
		for i: int in shown:
			var iid: StringName = _slot_items[i]
			if iid == &"flashlight":
				continue
			if held != &"" and (iid == held or _weapon_group_of(iid).has(held)):
				picked = [i]
				break
		if picked.is_empty():
			for i: int in shown:
				var iid: StringName = _slot_items[i]
				if iid != &"flashlight" and not _weapon_group_of(iid).is_empty():
					picked = [i]
					break
		if picked.is_empty():
			for i: int in shown:
				if _slot_items[i] != &"flashlight":
					picked = [i]
					break
		shown = picked
	var calm: bool = _quiet
	for i in _slot_items.size():
		var slot := get_node_or_null("BottomCenter/Slot" + str(i)) as Control
		if slot == null:
			continue
		var now: bool = shown.has(i)
		if now and not slot.visible and _slots_shown and not calm:
			slot.modulate.a = 0.0
			var tw := slot.create_tween().set_parallel(true)
			tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
			tw.tween_property(slot, "modulate:a", 1.0, _SLOT_REVEAL_SEC)
			for path: String in ["IconParent", "Border"]:
				var art := slot.get_node_or_null(path) as Control
				if art != null:
					art.pivot_offset = art.size * 0.5
					art.scale = Vector2.ONE * 0.6
					tw.tween_property(art, "scale", Vector2.ONE, _SLOT_REVEAL_SEC)
		slot.visible = now
	_slots_shown = true
	# A found item widens the row.
	if shown.size() != _slot_count:
		_slot_count = shown.size()
		if is_inside_tree() and has_touch_ui():
			_apply_button_size()

## docs/GAMEFEEL_SPEC.md, "New events to juice": item_picked_up -> a brief
## flash on the quick slot that received the item, opacity ramp only, <= 120 ms,
## skipped entirely under reduce_flash (that spec's toggle for HUD flash beats).
## The slot only holds one flash at a time, so a fast double pickup restarts the
## ramp instead of stacking overlays.
const _SLOT_FLASH_SEC: float = 0.12
const _SLOT_FLASH_ALPHA: float = 0.45
const _SLOT_FLASH_NAME: String = "PickupFlash"

func _on_item_picked_up(item_id: StringName, _amount: int = 1) -> void:
	var index := _slot_items.find(item_id)
	if index < 0:
		return
	if _quiet:
		return
	var slot := get_node_or_null("BottomCenter/Slot" + str(index)) as Control
	if slot == null:
		return
	var flash := slot.get_node_or_null(_SLOT_FLASH_NAME) as ColorRect
	if flash == null:
		flash = ColorRect.new()
		flash.name = _SLOT_FLASH_NAME
		flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
		flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		slot.add_child(flash)
	flash.color = Color(ThemeProvider.COLOR_AMBER, _SLOT_FLASH_ALPHA)
	var tw := flash.create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_property(flash, "color:a", 0.0, _SLOT_FLASH_SEC)
	tw.tween_callback(flash.queue_free)

## Below the 5th status row (VISIBILITY at y~190): at y=182 the button covered the caption ("...ILITY" in docs/stills/tzverify frames).
## The LOG toggle (toast_manager.gd) and this button share one row: both read UiScale.log_map_row(), so the safe-area
## inset is applied once, by the same calculation, and a resize re-places them absolutely instead of adding it twice.
func _add_map_button() -> void:
	var btn := Button.new()
	btn.name = "MapButton"
	btn.size = Vector2(UiScale.min_touch() * 1.5, UiScale.min_touch())
	btn.add_theme_color_override("font_color", Color(0.788, 0.635, 0.290))
	btn.add_theme_font_size_override("font_size", 16)
	btn.text = LocalizationManager.t("MAP_TITLE")
	btn.visible = false  # top-right circular radar minimap opens map cleanly
	btn.pressed.connect(_on_map_btn)
	btn.pressed.connect(_on_btn_pressed.bind(btn))
	add_child(btn)
	get_viewport().size_changed.connect(_place_map_button)
	UniversalMobileViewport.insets_changed.connect(_place_map_button)
	_place_map_button()

func _place_map_button() -> void:
	var btn := get_node_or_null("MapButton") as Button
	if btn == null:
		return
	if has_touch_ui():
		_place_map_button_in_arc()
		return
	btn.position = UiScale.log_map_row(get_viewport().get_visible_rect().size) + Vector2(UiScale.min_touch() * 1.5 + 8.0, 0.0)

## The message log is the third key of the top-right cluster: log, radar, pause.
func _add_log_button() -> void:
	var btn := Button.new()
	btn.name = "LogToggle"
	btn.pressed.connect(_on_log_btn)
	btn.pressed.connect(_on_btn_pressed.bind(btn))
	add_child(btn)
	_name_log_button()
	get_viewport().size_changed.connect(_place_log_button)
	UniversalMobileViewport.insets_changed.connect(_place_log_button)
	_place_log_button()

func _place_log_button() -> void:
	var btn := get_node_or_null("LogToggle") as Button
	if btn == null:
		return
	var side := _TOUCH_LAYOUT.pause_extent(get_viewport())
	var slot := _TOUCH_LAYOUT.log_rect(get_viewport(), UiScale.insets(get_viewport().get_visible_rect().size), side)
	btn.position = slot.position
	btn.size = slot.size
	# The same quiet round as Pause, on the other side of the radar.
	_PUBG_TOUCH.etch(btn, &"LogToggle")
	btn.queue_redraw()

func _name_log_button() -> void:
	var btn := get_node_or_null("LogToggle") as Button
	if btn != null:
		btn.tooltip_text = LocalizationManager.t("HUD_LOG_TITLE")
		btn.accessibility_name = LocalizationManager.t("HUD_LOG_TOGGLE")

func _on_log_btn() -> void:
	var toast := get_tree().root.get_node_or_null("ToastManager")
	if toast != null and toast.has_method("toggle_log"):
		toast.call("toggle_log")

func _on_map_btn() -> void:
	var m: Node = get_tree().root.get_node_or_null("Main3D/Wave2ProgressionMap")
	if m != null and m.has_method("open_full_map"):
		m.call("open_full_map", 0)
		return
	if UIManager and UIManager.has_method("open"):
		UIManager.open(&"district_map")


## The prompt fades in when something is in reach and out when it is not (docs/HUD_PLAN.md row 14); it is hidden once it is gone.
func _on_interact_available(avail: bool) -> void:
	if has_touch_ui():
		return  # the key with the sentence on it comes and goes with the hand (_set_interact_live)
	if avail:
		prompt.visible = true
		prompt.self_modulate.a = 0.0
		_FADE.fade_to(prompt, 1.0, 0.12, "self_modulate:a")
	else:
		_FADE.fade_to(prompt, 0.0, 0.2, "self_modulate:a", true)

## Reference #3: compact charcoal/bronze card in the top third instead of a
## raw white line floating over the middle of the street.
func _style_ref3_notice_card() -> void:
	var card := get_node_or_null("Ref3NoticeCard") as PanelContainer
	if card == null:
		card = PanelContainer.new()
		card.name = "Ref3NoticeCard"
		card.add_to_group(&"hud_notice")
		card.resized.connect(_dock_notice)
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(card)
		if is_instance_valid(notice):
			notice.reparent(card)
	var glass := Ref3HudDirector.make_objective_card_style()
	glass.content_margin_left = 27.0
	glass.content_margin_right = 12.0
	glass.content_margin_top = 5.0
	glass.content_margin_bottom = 5.0
	card.add_theme_stylebox_override("panel", glass)
	card.draw.connect(_draw_notice_tick.bind(card))
	TutorialSystem.hint_moved.connect(_dock_notice)
	card.set_anchors_preset(Control.PRESET_TOP_LEFT)
	card.visible = false
	notice.text = ""
	notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	notice.max_lines_visible = 2
	notice.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	notice.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_LIGHT)
	notice.add_theme_constant_override("outline_size", 0)
	notice.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
	_fit_notice(card)


var _throw_labels: Dictionary[Label, StringName] = {}
var _strobe_cost: Label
var _uv_cost: Label
var _flash_cost: Label
var _flash_wait := 0

func _action_label(parent: Control, id: StringName) -> Label:
	var label := Label.new()
	label.name = id
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_font_override("font", ThemeProvider.mono_font())
	label.add_theme_color_override("font_outline_color", ThemeProvider.COLOR_BG_PANEL)
	label.add_theme_constant_override("outline_size", 2)
	parent.add_child(label)
	label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	label.offset_top = -18
	if not parent is Button:  # a slot is backed by glass already
		label.add_theme_constant_override("outline_size", 0)
		label.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
	else:  # a round key: the glyph moves up, the cost sits clear of it inside the rim
		label.grow_vertical = Control.GROW_DIRECTION_BEGIN
		label.anchor_top = 0.86
		label.anchor_bottom = 0.86
		label.offset_top = 0.0
	return label


func _paint_action(label: Label, caption: String, ink: Color) -> void:
	if label.text != caption:
		label.text = caption
	if label.get_theme_color("font_color") != ink:
		label.add_theme_color_override("font_color", ink)


# A clock replaces the cost while recharging, keeping even a 48 px control readable.
func _refresh_action_labels(player: Node) -> void:
	for label: Label in _throw_labels:
		if not is_instance_valid(label) or not label.is_visible_in_tree():
			continue
		var item := _throw_labels[label]
		var stocked := InventoryManager.count_of(item) > 0
		if not stocked or SecurityVault.throw_ready(item):
			_paint_action(label, "" if not stocked else "•", ThemeProvider.COLOR_SODIUM)
			continue
		# Read the same monotonic deadline as throw_ready, including restored runs.
		var due := SecurityVault.get_guarded_float(StringName("runtime_throw_" + String(item)))
		var left := ceili((due - Time.get_ticks_msec()) * 0.001)
		_paint_action(label, "0:%02d" % left if left > 0 else "×", ThemeProvider.COLOR_TEXT_LIGHT)
	if not is_instance_valid(player) or not player.has_method("trigger_strobe"):
		return
	var lit := bool(player.flashlight_enabled)
	if is_instance_valid(_strobe_cost) and _strobe_cost.is_visible_in_tree():
		var cost := int(player.STROBE_BATTERY_COST)
		var left := ceili(float(player._strobe_cooldown))
		var is_ready := lit and float(player.battery) >= cost
		var caption := ("−%d" if is_ready else "×%d") % cost
		var ink := ThemeProvider.COLOR_TEXT_LIGHT if is_ready else ThemeProvider.COLOR_DANGER_TEXT
		_paint_action(_strobe_cost, "0:%02d" % left if left > 0 else caption, ThemeProvider.COLOR_SODIUM if left > 0 else ink)
	if is_instance_valid(_uv_cost) and _uv_cost.is_visible_in_tree():
		var active := bool(player._uv_on)
		var rate := "×%.1f" % float(player.UV_BATTERY_DRAIN_MULT)
		var ink := ThemeProvider.COLOR_SODIUM if active else ThemeProvider.COLOR_TEXT_LIGHT
		_paint_action(_uv_cost, rate if lit else "×", ink if lit else ThemeProvider.COLOR_DANGER_TEXT)


func _cooldown_seconds() -> int:
	var left := HorrorTension._overdrive_cooldown_sec
	return ceili(left) if left > 0.05 else 0

func _refresh_flash_cost() -> void:
	if not is_instance_valid(_flash_cost):
		return
	var cost := int(SettingsManager.difficulty_scale("overdrive_cost"))
	var player := GameManager.player
	var charge := _bat * 100.0
	if player != null and player.has_method("get_battery"):
		charge = player.get_battery()
	# Match HorrorTension's two-unit reserve. A single tap still toggles the lamp.
	var blocked := charge < cost + 2.0
	_flash_wait = _cooldown_seconds()
	if _flash_wait > 0:
		_paint_action(_flash_cost, "0:%02d" % _flash_wait, ThemeProvider.COLOR_SODIUM)
		return
	# A torch with the charge for it needs no number; the first pulse says what one costs.
	_paint_action(_flash_cost, "×%d" % cost if blocked else "", ThemeProvider.COLOR_DANGER_TEXT)

var _pulse_cost := 0

func _on_overdrive(_origin: Vector3, _radius: float, _duration: float) -> void:
	if not is_inside_tree() or is_queued_for_deletion() or SettingsManager.get_setting("overdrive_cost_seen", false):
		return
	# Player3D sends the stock pulse notice immediately after this signal.
	# Replace that single notice instead of stacking a second toast.
	_pulse_cost = int(SettingsManager.difficulty_scale("overdrive_cost"))
	_show_first_pulse.call_deferred()

func _on_inventory_notice(msg: String) -> void:
	if _pulse_cost > 0 and msg == LocalizationManager.t("HUD_OVERDRIVE_READY"):
		_show_first_pulse()
	else:
		_show_notice(msg)

func _show_first_pulse() -> void:
	if _pulse_cost <= 0 or not is_inside_tree() or is_queued_for_deletion():
		return
	_show_notice(LocalizationManager.tf("HUD_OVERDRIVE_COST", [_pulse_cost]))
	_pulse_cost = 0
	SettingsManager.set_setting("overdrive_cost_seen", true)

func _show_notice(msg: String, upgrade: bool = false) -> void:
	# Scene replacement detaches the HUD before freeing it; autoload signals
	# can still arrive in that interval, when there is no tree for a timer.
	if not is_inside_tree() or is_queued_for_deletion() or not is_instance_valid(notice):
		return
	if is_instance_valid(_compare) and _compare.says(msg):
		return
	_notice_serial += 1
	var serial := _notice_serial
	notice.text = msg
	var card: PanelContainer = get_node_or_null("Ref3NoticeCard") as PanelContainer
	var duration := 4.0 if upgrade else 2.25
	if card != null:
		_fit_notice(card)
		if _notice_fade != null and _notice_fade.is_valid():
			_notice_fade.kill()
		var alpha := clampf(float(SettingsManager.get_setting("hud_opacity", 1.0)), 0.0, 1.0)
		card.modulate.a = alpha
		if not _reduce_motion:
			_notice_fade = create_tween()
			_notice_fade.tween_interval(duration - 0.32)
			_notice_fade.tween_property(card, "modulate:a", 0.0, 0.32)
	notice.self_modulate.a = 1.0
	await get_tree().create_timer(duration).timeout
	if not is_instance_valid(self) or not is_inside_tree() or is_queued_for_deletion():
		return
	# A repeated message owns a fresh timer, even when the text is identical.
	if serial != _notice_serial or not is_instance_valid(notice) or not notice.is_inside_tree():
		return
	if notice.text == msg:
		_upgrade_serial = -1
		notice.text = ""
		if is_instance_valid(card) and card.is_inside_tree():
			card.visible = false

func _apply_borderless_style() -> void:
	MinimalNoSlopHud.strip_yellow_boxes_recursive(self)
	for path in ["TopLeft", "BtnPause"]:
		var control := get_node_or_null(path) as Control
		if control != null:
			if path == "BtnPause":
				_PUBG_TOUCH.etch(control as Button, &"BtnPause")
				continue
			var style := MinimalNoSlopHud.make_borderless_hud_style()
			for state in ["panel", "normal", "pressed", "hover"]:
				control.add_theme_stylebox_override(state, style)
	for label: Label in $BottomCenter.find_children("*", "Label", true, false):
		label.add_theme_constant_override("outline_size", 0)
		label.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
	_QUICK_SLOTS.glass($BottomCenter)
	_no_frame = StyleBoxEmpty.new()
	_mark_equipped(_equipped, true)
