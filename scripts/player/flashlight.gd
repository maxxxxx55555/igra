extends PointLight2D
@export var stats: FlashlightStats
var flashlight_enabled: bool = true
var _cone_dirty: bool = true
var _pulse_phase: float = 0.0
const CONE_TEX_SIZE: int = 256
const CONE_COLOR := Color(1.0, 0.86, 0.55)
const PATRON_CONE_COLOR := Color("#f0c46c")
func _ready() -> void:
	if stats == null:
		return
	add_to_group("flashlight")
	shadow_enabled = true
	if BillingService != null and not BillingService.entitlements_changed.is_connected(_on_entitlements_changed):
		BillingService.entitlements_changed.connect(_on_entitlements_changed)
	color = _cone_color()
	_rebuild_cone_texture()
	_cone_dirty = false
	_apply_enabled()
	_emit_state()
func _exit_tree() -> void:
	if BillingService != null and BillingService.entitlements_changed.is_connected(_on_entitlements_changed):
		BillingService.entitlements_changed.disconnect(_on_entitlements_changed)
func _cone_color() -> Color:
	if BillingService != null and BillingService.is_patron():
		return PATRON_CONE_COLOR
	return CONE_COLOR
func _on_entitlements_changed() -> void:
	refresh_upgrades()
func refresh_upgrades() -> void:
	_cone_dirty = true
	color = _cone_color()
	_apply_enabled()
	if flashlight_enabled and stats != null:
		energy = stats.energy_on
func _process(delta: float) -> void:
	delta = clampf(delta, 0.0, 0.05)
	if stats == null:
		return
	if _cone_dirty:
		_rebuild_cone_texture()
		_cone_dirty = false
	var p := get_parent()
	if p and "look_dir" in p:
		rotation = atan2(p.look_dir.y, p.look_dir.x)
	if flashlight_enabled:
		_drain_battery(delta)
	_update_energy(delta)
func toggle() -> void:
	set_is_enabled(not flashlight_enabled)
func set_is_enabled(value: bool) -> void:
	if value and _battery() <= 0.0:
		value = false
	flashlight_enabled = value
	_apply_enabled()
	_emit_state()
func _battery() -> float:
	var p := get_parent()
	if p and p.has_method("get_battery"):
		return p.get_battery()
	return 0.0
func _drain_battery(delta: float) -> void:
	var p := get_parent()
	if p and p.has_method("consume_battery"):
		p.consume_battery(maxf(0.0, stats.drain_per_sec) * delta)
func _apply_enabled() -> void:
	visible = flashlight_enabled
	color = _cone_color()
	if not flashlight_enabled:
		energy = stats.energy_ambient
func _update_energy(delta: float) -> void:
	if not flashlight_enabled:
		return
	var bat: float = _battery()
	if bat <= 0.0:
		set_is_enabled(false)
		EventBus.light_level_changed.emit(0.0)
		return
	_pulse_phase = fmod(_pulse_phase + delta * 2.6, TAU)
	var target := stats.energy_on
	if bat < 18.0 and not SettingsManager.get_setting("reduce_flash", false):
		target *= 0.96 + 0.04 * cos(_pulse_phase)
	energy = lerpf(energy, target, 1.0 - exp(-24.0 * delta))
	var lvl := clampf(energy / maxf(0.001, stats.energy_on), 0.0, 1.0)
	EventBus.light_level_changed.emit(lvl)
func _emit_state() -> void:
	EventBus.flashlight_state_changed.emit(flashlight_enabled)
	EventBus.flashlight_changed.emit()
func _rebuild_cone_texture() -> void:
	if stats == null:
		return
	var tint := _cone_color()
	color = tint
	# PointLight2D multiplies the texture by color. Tint Patron just once.
	if tint == PATRON_CONE_COLOR:
		tint = Color.WHITE
	var size: int = CONE_TEX_SIZE
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var center := Vector2(size * 0.5, size * 0.5)
	var max_len: float = size * 0.5
	var half_ang: float = deg_to_rad(stats.cone_angle_deg * 0.5)
	var feather: float = maxf(0.001, stats.edge_feather)
	for y in size:
		for x in size:
			var p := Vector2(x, y) - center
			var dist: float = p.length()
			var len_norm: float = dist / max_len
			if len_norm > 1.0:
				continue
			var ang: float = absf(atan2(p.y, p.x))
			if ang > half_ang:
				continue
			var radial: float = lerpf(1.0, stats.radial_falloff, len_norm)
			var edge: float = 1.0 - smoothstep(half_ang * (1.0 - feather), half_ang, ang)
			var a: float = clampf(radial * edge, 0.0, 1.0)
			img.set_pixel(x, y, Color(tint.r, tint.g, tint.b, a))
	texture = ImageTexture.create_from_image(img)
	texture_scale = stats.cone_length_px / max_len
func mark_cone_dirty() -> void:
	_cone_dirty = true
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.is_action_pressed("flashlight_toggle"):
			toggle()