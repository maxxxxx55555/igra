class_name WiredPayphone
extends Node3D
## A street payphone on a dead line. PsychologicalHorrorDirector lets a nearby one
## ring in a dark street; lifting the receiver plays clicks, a scrap of the
## dispatcher's tape, then either where a relay lies or a surge on the line.
## It carries no light and no emission of its own.
##
## Art contract: the look is built in _build_shell() alone. A modelled booth goes
## there (origin on the ground, door towards +Z, footprint within 0.95 m).

enum State { IDLE, RINGING, LINE }

const RINGS := 8
const RING_SEC := 1.2
const REST_SEC := 2.4
const BELL_HZ := 16000
const HANG_UP_M := 4.0
const NOISE_M := 14.0
const TAPES := 6

const _Guard := preload("res://scripts/inventory/interaction_guard.gd")
const _PBR := preload("res://scripts/world/pbr_sets.gd")
const _CLICK := preload("res://assets/audio/sfx/sfx_click.ogg")
const _STATIC := preload("res://assets/audio/ambience/district_details/police_radio_static.ogg")
const _VOICE := preload("res://assets/audio/ambience/district_details/hospital_pa_mumble.ogg")

static var _bell: AudioStreamWAV
static var _shell: ArrayMesh

## Not `district_id`: helpers recognise a breaker by that name.
@export var home_district: StringName = &""

var state := State.IDLE

var _voice: AudioStreamPlayer3D
var _rings_left := 0
var _wait := 0.0
var _call: Tween


static func spawn(parent: Node3D, at: Vector3, yaw: float, district: StringName) -> WiredPayphone:
	var phone := WiredPayphone.new()
	phone.name = "WiredPayphone"
	phone.home_district = district
	phone.position = at
	phone.rotation.y = yaw
	parent.add_child(phone)
	return phone


func _ready() -> void:
	add_to_group(&"interactable")
	add_to_group(&"payphones")
	set_process(false)
	var body := StaticBody3D.new()
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.9, 2.2, 0.9)
	shape.shape = box
	shape.position.y = 1.1
	body.add_child(shape)
	add_child(body)
	_build_shell()
	if _bell == null:
		_bell = _cast_bell() # Here, under the loading screen, and never at the first ring.
	_voice = AudioStreamPlayer3D.new()
	_voice.stream = _bell
	_voice.bus = &"Environment"
	_voice.unit_size = 7.0
	_voice.max_distance = 46.0
	_voice.volume_db = -7.0
	_voice.max_db = -7.0
	_voice.position.y = 1.5
	add_child(_voice)
	EventBus.game_state_changed.connect(_on_state)
	EventBus.player_died.connect(hush)
	EventBus.district_entered.connect(_on_district)


func _exit_tree() -> void:
	hush()


func _on_state(_state: int) -> void:
	if not GameManager.is_playing():
		hush()


func _on_district(id: StringName) -> void:
	if id != home_district:
		hush()


func ring() -> bool:
	if state != State.IDLE or not is_inside_tree() or not GameManager.is_playing():
		return false
	state = State.RINGING
	_rings_left = RINGS
	_wait = 0.0
	set_process(true)
	return true


## Stops the bell and drops the line at once.
func hush() -> void:
	state = State.IDLE
	set_process(false)
	if is_instance_valid(_call):
		_call.kill()
	if is_instance_valid(_voice):
		_voice.stop()


func can_interact() -> bool:
	return state != State.LINE and String(home_district) == DistrictManager.current_district and _Guard.live(self, GameManager.player)


func interact_prompt() -> String:
	return LocalizationManager.t("PAYPHONE_INTERACT")


func interact(player: Node = null) -> void:
	if not can_interact() or (player != null and player != GameManager.player):
		return
	hush()
	state = State.LINE
	set_process(true)
	_sound(_CLICK, -6.0)
	_say("PAYPHONE_DEAD_LINE")
	if MetaLoop.answered(String(home_district)):
		_call = create_tween()
		_call.tween_interval(2.0)
		_call.tween_callback(_hang_up)
		return
	_call = create_tween()
	_call.tween_interval(0.5)
	_call.tween_callback(_sound.bind(_CLICK, -9.0))
	_call.tween_interval(0.9)
	_call.tween_callback(_sound.bind(_STATIC, -13.0, Vector2(4.0, 5.2)))
	_call.tween_callback(_sound.bind(_VOICE, -12.0, Vector2(2.5, 4.6)))
	_call.tween_callback(_say.bind("PAYPHONE_STATIC_VOICE"))
	_call.tween_interval(2.6)
	_call.tween_callback(_say.bind("PAYPHONE_TAPE_%d" % (_index() % TAPES)))
	_call.tween_interval(3.0)
	_call.tween_callback(_pay_off)


func _process(delta: float) -> void:
	var actor := GameManager.player as Node3D
	if state == State.LINE:
		if not is_instance_valid(actor) or actor.global_position.distance_to(global_position) > HANG_UP_M:
			_hang_up()
		return
	_wait -= delta
	if _wait > 0.0:
		return
	if _rings_left <= 0:
		hush()
		return
	_rings_left -= 1
	_wait = RING_SEC + REST_SEC
	if AudioManager.is_unlocked() and AudioManager.ensure_voice_slot():
		_voice.play()
	if home_district != &"suburbs" and PowerGrid.get_stage(home_district) == DistrictData.Stage.DARK:
		EventBus.noise_emitted.emit(Vector2(global_position.x, global_position.z), NOISE_M)


func _pay_off() -> void:
	MetaLoop.payphone_answered(String(home_district))
	var relay := _nearest_relay()
	if relay != null and (_index() % 2 == 0 or MetaLoop.worn("dispatcher_tape")):
		_tell_where(relay.global_position)
	else:
		EMAnomalyDirector.surge(global_position)
		_sound(_STATIC, -6.0, Vector2(12.0, 1.3))
		_say("PAYPHONE_ANOMALY_RING")
	_hang_up()


func _hang_up() -> void:
	_sound(_CLICK, -8.0)
	hush()


func _index() -> int:
	return maxi(0, DistrictSceneFactory.DISTRICTS.find(home_district))


func _nearest_relay() -> Node3D:
	var best: Node3D = null
	for node in get_tree().get_nodes_in_group(&"interactable"):
		var part := node as Wave2Interactable
		if part == null or part.kind != &"relay" or not part.is_inside_tree() or part.is_queued_for_deletion() or Wave2Flow.has_relay_part(part.part_id):
			continue
		if best == null or part.global_position.distance_squared_to(global_position) < best.global_position.distance_squared_to(global_position):
			best = part
	return best


## The voice knows which way the listener is facing.
func _tell_where(at: Vector3) -> void:
	var actor := GameManager.player as Node3D
	var offset := actor.global_transform.basis.inverse() * (at - actor.global_position)
	var side := "RIGHT" if offset.x > 0.0 else "LEFT"
	if absf(offset.z) > absf(offset.x):
		side = "BEHIND" if offset.z > 0.0 else "AHEAD"
	EventBus.toast_requested.emit(LocalizationManager.tf("PAYPHONE_CLUE_" + side, [maxi(1, roundi(Vector2(offset.x, offset.z).length()))]), "caption")


func _say(key: String) -> void:
	EventBus.toast_requested.emit(LocalizationManager.t(key), "caption")


func _sound(stream: AudioStream, volume_db: float, span := Vector2.ZERO) -> void:
	if AudioManager.has_voice_room(2):
		AudioManager.play_sound_3d(stream, global_position + Vector3.UP * 1.4, volume_db, &"Environment", span)


## Two brass gongs struck in turn by a 24 Hz clapper, left to ring out after the last stroke.
static func _cast_bell() -> AudioStreamWAV:
	var count := int(BELL_HZ * (RING_SEC + 0.5))
	var bytes := PackedByteArray()
	bytes.resize(count * 2)
	var partials: Array[Vector3] = [Vector3(1010.0, 0.34, 0.0), Vector3(2690.0, 0.13, 0.0), Vector3(1265.0, 0.31, 1.0), Vector3(3340.0, 0.11, 1.0)]
	# A damped two-pole resonator per partial: no sine call for each sample.
	var turn := PackedFloat32Array()
	var last := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
	var older := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
	var decay := exp(-1.0 / (0.16 * BELL_HZ))
	for partial in partials:
		turn.append(2.0 * decay * cos(TAU * partial.x / BELL_HZ))
	var stroke := roundi(BELL_HZ / 24.0)
	for i in count:
		var hit := i % stroke == 0 and i < BELL_HZ * RING_SEC
		var gong := floori(float(i) / stroke) % 2
		var mix := 0.0
		for p in 4:
			var value := turn[p] * last[p] - decay * decay * older[p]
			if hit and int(partials[p].z) == gong:
				value += partials[p].y * sin(TAU * partials[p].x / BELL_HZ)
			older[p] = last[p]
			last[p] = value
			mix += value
		bytes.encode_s16(i * 2, int(clampf(mix, -1.0, 1.0) * 30000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = BELL_HZ
	wav.data = bytes
	return wav


## A plain steel kiosk until the modelled booth arrives.
func _build_shell() -> void:
	if _shell == null:
		var steel := _paint("rusted_metal", Color(0.20, 0.24, 0.25))
		var iron := _paint("", Color(0.04, 0.04, 0.043))
		_shell = ArrayMesh.new()
		_weld(steel, [
			[Vector3(0.9, 0.1, 0.9), Vector3(0.0, 0.05, 0.0)], [Vector3(0.94, 0.12, 0.94), Vector3(0.0, 2.2, 0.0)],
			[Vector3(0.9, 0.26, 0.05), Vector3(0.0, 2.02, 0.43)], [Vector3(0.84, 1.95, 0.05), Vector3(0.0, 1.1, -0.42)],
			[Vector3(0.05, 0.85, 0.8), Vector3(-0.42, 0.52, 0.0)], [Vector3(0.05, 0.85, 0.8), Vector3(0.42, 0.52, 0.0)],
			[Vector3(0.06, 2.1, 0.06), Vector3(-0.42, 1.1, 0.42)], [Vector3(0.06, 2.1, 0.06), Vector3(0.42, 1.1, 0.42)],
		])
		_weld(iron, [
			[Vector3(0.34, 0.5, 0.18), Vector3(0.0, 1.38, -0.3)], [Vector3(0.07, 0.26, 0.07), Vector3(-0.23, 1.4, -0.26)],
			[Vector3(0.6, 0.04, 0.26), Vector3(0.0, 0.98, -0.26)], [Vector3(0.12, 0.12, 0.03), Vector3(0.05, 1.42, -0.2)],
		])
	var kiosk := MeshInstance3D.new()
	kiosk.name = "Shell"
	kiosk.mesh = _shell
	kiosk.visibility_range_end = 60.0
	add_child(kiosk)
	var sign_text := Label3D.new()
	sign_text.text = "ТАКСОФОН"
	sign_text.font_size = 64
	sign_text.pixel_size = 0.0022
	sign_text.shaded = true # Paint, not a lamp: black until a torch finds it.
	sign_text.modulate = Color(0.62, 0.58, 0.46)
	sign_text.outline_size = 0
	sign_text.position = Vector3(0.0, 2.02, 0.458)
	sign_text.visibility_range_end = 30.0
	add_child(sign_text)


static func _paint(texture_set: String, tint: Color) -> StandardMaterial3D:
	var paint := StandardMaterial3D.new()
	_PBR.apply(paint, texture_set)
	paint.albedo_color = tint
	paint.specular_mode = BaseMaterial3D.SPECULAR_DISABLED # A flat panel throws the torch straight back and burns white.
	return paint


static func _weld(paint: Material, boxes: Array) -> void:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for spec: Array in boxes:
		var box := BoxMesh.new()
		box.size = spec[0]
		tool.append_from(box, 0, Transform3D(Basis.IDENTITY, spec[1]))
	tool.set_material(paint)
	tool.commit(_shell)
