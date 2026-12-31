class_name EMAnomalyDirector
extends Node
## A monster walking past live wiring disturbs it. Every lit bulb within 22 m
## answers with a dip that travels outward from the monster, and the keeper's set
## hisses before the eye finds it. One pair of global shader uniforms drives all
## bulbs (em_ripple.gdshaderinc); no lamp gets a light of its own. With nothing lit
## in reach the strength is exactly 0, so a blacked-out street stays black.
##
## For the ash layer: draw while `ash_visible`, as thick as `anomaly_density` (0..1).
## Lit scenery that should ripple joins the group EMITTERS and counts while it burns (`is_burning`);
## a place that disturbs the air by itself joins RIFTS.

const REACH_M := 22.0
const WAVE_M := 7.0
const WAVE_HZ := 1.3
const DEPTH := 0.8
const EMITTERS := &"em_lit"
const RIFTS := &"em_rifts"
const ASH := &"em_ash"
const SCAN_SEC := 0.2
const SURGE_SEC := 3.2

const _STATIC := preload("res://assets/audio/ambience/district_details/police_radio_static.ogg")
const _CARRIER := preload("res://assets/audio/ambience/district_details/power_station_hv_whine.ogg")
const _CRACKLE := preload("res://assets/audio/ambience/district_details/substation_isolator.ogg")
const _BULB_POP := preload("res://assets/audio/sfx/sfx_em_bulb_pop_1980s.ogg")

static var anomaly_density := 0.0
static var ash_visible := false
## 0..1: how close the nearest stalker is, as the set hears it. Zero in shelter and while paused.
static var radar := 0.0

static var _source := Vector4.ZERO
static var _clock := 0.0
static var _surge_at := Vector3.ZERO
static var _surge_left := 0.0

var _scan_left := 0.0
var _target := 0.0
var _emitter := Vector3.INF
var _crackle_left := 2.0
var _burst_left := 1.0


## The curve of em_ripple.gdshaderinc for a real light standing at `at`.
static func gain_at(at: Vector3) -> float:
	if _source.w <= 0.0:
		return 1.0
	var gap := at.distance_to(Vector3(_source.x, _source.y, _source.z))
	var near := _source.w * clampf(1.0 - gap / REACH_M, 0.0, 1.0)
	return 1.0 - DEPTH * near * smoothstep(0.35, 1.0, 0.5 + 0.5 * sin(TAU * (_clock - gap / WAVE_M)))


static func strength() -> float:
	return _source.w


## A payphone lets go of the line: for a few seconds the field stands here.
static func surge(at: Vector3) -> void:
	_surge_at = at
	_surge_left = SURGE_SEC


## A bulb without current disturbs nothing: a lamp says so itself, a mesh by the energy of its glass.
static func is_burning(lamp: Node3D) -> bool:
	if not lamp.is_visible_in_tree():
		return false
	if lamp.has_method(&"is_powered"):
		return lamp.call(&"is_powered")
	var glass := (lamp as GeometryInstance3D).material_override if lamp is GeometryInstance3D else null
	if glass is ShaderMaterial:
		var energy: Variant = (glass as ShaderMaterial).get_shader_parameter(&"energy")
		return energy != null and float(energy) > 0.0
	return glass is BaseMaterial3D and (glass as BaseMaterial3D).emission_enabled and (glass as BaseMaterial3D).emission_energy_multiplier > 0.0


func _ready() -> void:
	add_to_group(&"em_anomaly")
	EventBus.game_state_changed.connect(_on_state)
	# The scan runs five times a second. A light that goes out takes the ash with it in the same frame.
	EventBus.flashlight_state_changed.connect(_sync_ash.unbind(1))
	EventBus.player_battery_changed.connect(_sync_ash.unbind(1))
	EventBus.district_entered.connect(_sync_ash.unbind(1))
	EventBus.district_stage_changed.connect(_on_stage)
	_quiet()


func _exit_tree() -> void:
	_quiet()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED:
		radar = 0.0


func _on_state(_state: int) -> void:
	if not GameManager.is_playing():
		_quiet()


func _sync_ash() -> void:
	var actor := GameManager.player as Node3D
	var live := GameManager.is_playing() and is_instance_valid(actor) and actor.is_inside_tree()
	var street := PowerGrid.get_stage(StringName(DistrictManager.current_district)) > DistrictData.Stage.DARK
	ash_visible = live and (street or (bool(actor.get("flashlight_enabled")) and float(actor.get("battery")) > 0.0))
	if not ash_visible:
		get_tree().call_group(ASH, &"settle")


func _on_stage(id: StringName, stage: int) -> void:
	_sync_ash()
	if stage <= DistrictData.Stage.DARK and String(id) == DistrictManager.current_district:
		_target = 0.0
		_write(Vector4.ZERO)


func _quiet() -> void:
	anomaly_density = 0.0
	ash_visible = false
	radar = 0.0
	_surge_left = 0.0
	_target = 0.0
	_write(Vector4.ZERO)


func _process(delta: float) -> void:
	_surge_left = maxf(0.0, _surge_left - delta)
	_scan_left -= delta
	if _scan_left <= 0.0:
		_scan_left = SCAN_SEC
		_scan()
	if _target <= 0.0 and _source.w <= 0.0:
		return
	_clock = fposmod(_clock + delta * WAVE_HZ, 1.0)
	_write(Vector4(_source.x, _source.y, _source.z, move_toward(_source.w, _target, delta * 2.0)))


func _write(value: Vector4) -> void:
	_source = value
	RenderingServer.global_shader_parameter_set(&"em_source", value)
	RenderingServer.global_shader_parameter_set(&"em_clock", _clock)


func _scan() -> void:
	var actor := GameManager.player as Node3D
	if not GameManager.is_playing() or not is_instance_valid(actor) or not actor.is_inside_tree():
		if ash_visible or _source.w > 0.0:
			_quiet()
		return
	var here := actor.global_position
	var threat := _nearest(&"monsters", here)
	var gap := threat.distance_to(here)
	var sheltered := LightGrid.is_lit(here, 0.3) or bool(actor.get("_in_hiding"))
	radar = 0.0 if sheltered else clampf(1.0 - gap / (REACH_M * MetaLoop.mult("em_range")), 0.0, 1.0)
	var field := maxf(clampf(1.0 - gap / REACH_M, 0.0, 1.0), clampf(1.0 - _nearest(RIFTS, here).distance_to(here) / REACH_M, 0.0, 1.0))
	field = maxf(field, _surge_left / SURGE_SEC)
	anomaly_density = clampf(field * MetaLoop.mult("anomaly"), 0.0, 1.0)
	_sync_ash()

	var at := _surge_at if _surge_left > 0.0 else threat
	_emitter = _lit_near(at, here)
	_target = 1.0 if _emitter.is_finite() and not bool(SettingsManager.get_setting("reduce_flash", false)) else 0.0
	if _target > 0.0:
		_source = Vector4(at.x, at.y, at.z, _source.w)
	_sound(here)


## The closest living monster or rift to the keeper, INF when there is none.
func _nearest(group: StringName, here: Vector3) -> Vector3:
	var best := Vector3.INF
	var least := INF
	for node in get_tree().get_nodes_in_group(group):
		var body := node as Node3D
		if body == null or not body.is_visible_in_tree() or (body is BaseMonster and body.ai_state == BaseMonster.State.DEAD):
			continue
		var gap := body.global_position.distance_squared_to(here)
		if gap < least:
			least = gap
			best = body.global_position
	return best


## Of the burning bulbs inside the field, the one nearest the keeper.
func _lit_near(at: Vector3, here: Vector3) -> Vector3:
	var best := Vector3.INF
	if not at.is_finite():
		return best
	var least := INF
	for lamp: Node3D in get_tree().get_nodes_in_group(&"streetlights") + get_tree().get_nodes_in_group(EMITTERS):
		if not is_burning(lamp):
			continue
		var spot := lamp.global_position
		var gap := spot.distance_squared_to(here)
		if gap < least and spot.distance_squared_to(at) < REACH_M * REACH_M:
			least = gap
			best = spot
	return best


func _sound(here: Vector3) -> void:
	_crackle_left -= SCAN_SEC
	_burst_left -= SCAN_SEC
	# A detail never takes the voice an attack may need, and never talks over a warning.
	if get_tree().has_group(HorrorTension.WARNING_VOICES) or not AudioManager.has_voice_room(2) or not AudioManager.ensure_voice_slot():
		return
	if _target > 0.0 and _crackle_left <= 0.0:
		_crackle_left = randf_range(2.6, 4.8)
		AudioManager.play_sound_3d(_CRACKLE, _emitter + Vector3.UP * 3.0, -19.0, &"Environment", Vector2(randf_range(0.5, 9.5), 0.9))
		if anomaly_density > 0.65 and AudioManager.has_voice_room(3):
			AudioManager.play_sound_3d(_BULB_POP, _emitter + Vector3.UP * 3.0, -14.0, &"Environment")
	if radar > 0.0 and _burst_left <= 0.0:
		_burst_left = lerpf(4.6, 1.2, radar)
		var span := Vector2(randf_range(1.0, 27.0), lerpf(0.28, 0.75, radar))
		AudioManager.play_sound_3d(_STATIC, here, lerpf(-34.0, -17.0, radar), &"Environment", span)
		if radar > 0.45:
			AudioManager.play_sound_3d(_CARRIER, here, lerpf(-38.0, -25.0, radar), &"Environment", span, 1.5)
