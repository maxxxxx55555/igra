extends Node
class_name FootstepSystem

# Only unmarked ground inherits district character. Tagged street strips win.
const DISTRICT_GROUND := {
	"suburbs": "asphalt_wet", "residential": "concrete",
	"park": "grass", "gas_station": "gravel",
	"school": "tile", "hospital": "tile", "police": "concrete",
	"warehouses": "metal", "industrial": "concrete",
	"substation": "metal", "power_station": "metal",
}

# Real surface OGGs with a recorded fallback for untagged ground.
const MATERIALS := {
	"asphalt_dry": {"volume": -6.0, "pitch_range": [0.94, 1.06], "sample": "step_asphalt_dry"},
	"asphalt_wet": {"volume": -8.0, "pitch_range": [0.92, 1.04], "sample": "step_asphalt_wet"},
	"concrete":    {"volume": -4.0, "pitch_range": [0.96, 1.05], "sample": "footstep_concrete"},
	"wood":        {"volume": -10.0, "pitch_range": [0.95, 1.08], "sample": "footstep_wood"},
	"metal":       {"volume": -6.0, "pitch_range": [0.95, 1.07], "sample": "footstep_metal"},
	"puddle":      {"volume": -7.0, "pitch_range": [0.95, 1.05], "sample": "step_puddle"},
	"glass":       {"volume": -6.0, "pitch_range": [0.96, 1.09], "sample": "step_glass"},
	"grass":       {"volume": -10.0, "pitch_range": [0.92, 1.02], "sample": "footstep_concrete"},
	"gravel":      {"volume": -6.5, "pitch_range": [0.98, 1.08], "sample": "footstep_concrete"},
	"tile":        {"volume": -8.0, "pitch_range": [0.94, 1.06], "sample": "footstep_concrete"},
	"default":     {"volume": -8.0, "pitch_range": [0.94, 1.06], "sample": "footstep_concrete"},
}

## GDD A03 (6 surfaces x 3 speeds): the three audible player states
## STEALTH/WALK/RUN map onto the delivered footsteps/<surface>_{walk,jog,
## sprint}.ogg sets. Surfaces with a single sample (puddle, glass)
## carry speed in volume + pitch instead (TZ_DECISIONS A03, DR-5).
const SPEED_SURFACES: Array[String] = ["concrete", "metal", "wood", "grass", "gravel", "tile"]

# The dry road and both hard-sole alternates use separate stone recordings.
const ASPHALT_TAKES := {
	"asphalt_dry": ["step_asphalt_dry", "footstep_concrete", "sfx_step"],
	"asphalt_wet": ["wet_01", "wet_02", "wet_03"],
}
const CLANK_VOLUME: float = -19.0
const CLANK_SAMPLE: String = "step_clank"
const WEIGHT_CLANK_THRESHOLD: float = 35.0
const SFX_DIR: String = "res://assets/audio/sfx/"

# Must mirror player_3d.gd: enum State { IDLE, WALK, RUN, STEALTH, CROUCH }
const STATE_IDLE: int = 0
const STATE_WALK: int = 1
const STATE_RUN: int = 2
const STATE_STEALTH: int = 3
const STATE_CROUCH: int = 4
const AUDIBLE_STATES: Array[int] = [STATE_STEALTH, STATE_WALK, STATE_RUN]
const SPEED_FILE := {STATE_CROUCH: "walk", STATE_STEALTH: "walk", STATE_WALK: "jog", STATE_RUN: "sprint"}
const SPEED_VOLUME := {STATE_CROUCH: 0.12, STATE_STEALTH: 0.3, STATE_WALK: 1.0, STATE_RUN: 1.5}
const SPEED_PITCH := {STATE_CROUCH: [0.92, 0.96], STATE_STEALTH: [0.94, 0.99], STATE_WALK: [0.96, 1.04], STATE_RUN: [1.0, 1.05]}

var _player: Node3D
var _raycast: RayCast3D
var _step_counter: int = 0
var _wet_stride := 0.0
var _road_water := false
var _audio_player: AudioStreamPlayer3D
var _step_stream: AudioStream = null
var _streams: Dictionary = {}
var _bags: Dictionary = {}
var _last_take: Dictionary = {}
var _last_pitch: float = -1.0
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_audio_player = AudioStreamPlayer3D.new()
	_audio_player.name = "FootstepAudio"
	_audio_player.bus = &"Footsteps"
	_audio_player.max_distance = 20.0
	_audio_player.unit_size = 3.0
	_audio_player.max_db = -4.0
	_audio_player.attenuation_filter_cutoff_hz = AudioManager.ATTEN_CUTOFF_HZ
	_audio_player.attenuation_filter_db = AudioManager.ATTEN_FILTER_DB
	add_child(_audio_player)
	_step_stream = _resolve_step_stream()
	_load_samples()

## Per-surface OGGs cached once; missing files silently fall back to _step_stream.
func _load_samples() -> void:
	_streams["wet_01"] = preload("res://assets/audio/menu_canon/sfx_step_wet_asphalt_01.ogg")
	_streams["wet_02"] = preload("res://assets/audio/menu_canon/sfx_step_wet_asphalt_02.ogg")
	_streams["wet_03"] = preload("res://assets/audio/menu_canon/sfx_step_wet_asphalt_03.ogg")
	var names: Array = [CLANK_SAMPLE, "sfx_step"]
	for key in MATERIALS:
		names.append(String(MATERIALS[key]["sample"]))
	for surface in SPEED_SURFACES:
		for state in AUDIBLE_STATES:
			names.append(_step_sample(surface, state))
	for n in names:
		var path: String = SFX_DIR + String(n) + ".ogg"
		if not _streams.has(n) and ResourceLoader.exists(path):
			_streams[n] = load(path)

func _sample(sample_name: String) -> AudioStream:
	return _streams.get(sample_name, _step_stream)

func _resolve_step_stream() -> AudioStream:
	return preload("res://assets/audio/sfx/sfx_step.ogg")

func set_player(player: Node3D) -> void:
	_player = player
	if _player == null:
		return
	_raycast = _player.get_node_or_null("FootstepRaycast")
	if _raycast == null:
		_raycast = RayCast3D.new()
		_raycast.name = "FootstepRaycast"
		_raycast.target_position = Vector3(0, -1.5, 0)
		_raycast.collision_mask = 1
		_raycast.enabled = true
		_player.add_child(_raycast)

func play_step(state: int, speed: float, weight_kg: float) -> void:
	if not is_instance_valid(_player) or not is_instance_valid(_raycast) or _step_stream == null:
		return
	# Crouch uses the quiet walk take. Idle stays silent.
	if state == STATE_IDLE or not AudioManager.is_unlocked() or AudioManager.is_suspended():
		return
	if not GameManager.is_playing() or not is_inside_tree() or get_tree().paused:
		return

	# Keep two slots for simultaneous detection and attack warnings.
	if not AudioManager.has_voice_room(1 if _audio_player.playing else 2):
		return
	_raycast.force_raycast_update()
	_road_water = false
	var surface := _detect_material()
	_step_counter += 1

	# The player owns stride timing. Accumulate splash accents only on wet
	# roads, leaving explicit puddles and the fourth-step load clank intact.
	if surface == "asphalt_wet" or _road_water:
		surface = "asphalt_wet"
		var rain := clampf(WeatherSystem.rain_strength(), 0.0, 1.0)
		_wet_stride += smoothstep(0.35, 1.0, rain) * lerpf(0.22, 0.48, clampf(speed / 6.0, 0.0, 1.0))
		if _wet_stride >= 1.0:
			_wet_stride -= 1.0
			surface = "puddle"
	else:
		_wet_stride = 0.0
	var mat: Dictionary = MATERIALS.get(surface, MATERIALS["default"])
	var volume := float(mat["volume"]) + linear_to_db(float(SPEED_VOLUME.get(state, 1.0)))
	if not _play(_next_take(surface, state), volume, _step_pitch(surface, state)):
		return
	# The optional pack sound borrows a pooled voice and never cuts off the sole.
	if state in [STATE_WALK, STATE_RUN] and weight_kg > WEIGHT_CLANK_THRESHOLD and _step_counter % 4 == 0:
		if _streams.has(CLANK_SAMPLE):
			AudioManager.play_sound_3d(_streams[CLANK_SAMPLE], _player.global_position, CLANK_VOLUME, &"Footsteps")

# Each material exhausts its takes before a refill, including across speed changes.
func _next_take(surface: String, state: int) -> AudioStream:
	if not ASPHALT_TAKES.has(surface) and (surface not in SPEED_SURFACES or state == STATE_CROUCH):
		return _sample(_step_sample(surface, state))
	var bag: Array = _bags.get(surface, [])
	if bag.is_empty():
		if ASPHALT_TAKES.has(surface):
			bag.append_array(ASPHALT_TAKES[surface])
		else:
			for speed: int in AUDIBLE_STATES:
				var take := _step_sample(surface, speed)
				if _streams.has(take):
					bag.append(take)
		if bag.is_empty():
			return _step_stream
		bag.shuffle()
		var preferred := bag.find(_step_sample(surface, state)) if surface in SPEED_SURFACES else -1
		if preferred >= 0:
			var first: String = bag.pop_at(preferred)
			bag.append(first)
		if bag.size() > 1 and bag.back() == _last_take.get(surface, ""):
			bag.push_front(bag.pop_back())
		_bags[surface] = bag
	var selected: String = bag.pop_back()
	_last_take[surface] = selected
	return _sample(selected)

func _step_sample(surface: String, state: int) -> String:
	if surface in SPEED_SURFACES:
		return "footsteps/%s_%s" % [surface, SPEED_FILE.get(state, "jog")]
	return String(MATERIALS.get(surface, MATERIALS["default"])["sample"])

func _step_pitch(surface: String, state: int) -> Array:
	var r: Array = MATERIALS.get(surface, MATERIALS["default"])["pitch_range"]
	var speed: Array = SPEED_PITCH.get(state, SPEED_PITCH[STATE_WALK])
	# Keep distinct gait floors even for single-take surfaces. Wet contact
	# softens the upper end without shifting the gait into the next band.
	var center := clampf((speed[0] + speed[1]) * 0.5, 0.99, 1.01)
	var high := minf(1.06, center + 0.05 + (float(r[1]) - 1.05) * 0.2)
	if surface in ["asphalt_wet", "puddle"]:
		high -= 0.01 * WeatherSystem.rain_strength()
	return [maxf(0.95, center - 0.05), minf(1.05, high)]

func _play(stream: AudioStream, volume_db: float, pitch_range: Array) -> bool:
	if stream == null or not AudioManager.admit_clip(stream, _audio_player):
		return false
	_audio_player.stream = stream
	_audio_player.volume_db = volume_db + AudioManager.detail_gain_db()
	var lo: float = float(pitch_range[0])
	var hi: float = float(pitch_range[1])
	var next_pitch := _rng.randf_range(lo, hi)
	if absf(next_pitch - _last_pitch) < 0.015:
		var direction := 1.0 if _last_pitch < (lo + hi) * 0.5 else -1.0
		next_pitch = clampf(_last_pitch + direction * 0.02, lo, hi)
	_last_pitch = next_pitch
	_audio_player.pitch_scale = next_pitch
	_audio_player.global_position = _player.global_position
	_audio_player.play()
	return true

func _district_ground() -> String:
	return _wetted(DISTRICT_GROUND.get(DistrictManager.current_district, "default"))

func _detect_material() -> String:
	if not _raycast.is_colliding():
		return _district_ground()
	var collider := _raycast.get_collider()
	if collider == null:
		return _district_ground()
	var surface := _surface_tag(collider, _raycast.get_collider_shape())
	if surface in MATERIALS and surface != "default":
		return _wetted(surface)
	var n: String = String(collider.name).to_lower()
	if "puddle" in n or "water" in n:
		return "puddle"
	if "metal" in n or "steel" in n or "grate" in n:
		return "metal"
	if "gravel" in n:
		return "gravel"
	if "asphalt" in n or "road" in n or "street" in n:
		return _wetted("asphalt_dry")
	if "concrete" in n or "sidewalk" in n:
		return "concrete"
	if "wood" in n or "plank" in n:
		return "wood"
	if "glass" in n:
		return "glass"
	if "grass" in n or "lawn" in n:
		return "grass"
	if "tile" in n:
		return "tile"
	return _district_ground()

## The surface a ray met: the metadata "surface" of the shape it hit (a street strip is one body of many shapes), then of the body, then the
## property surface_material. Empty when nothing is tagged; the names of the body are the last guess.
func _surface_tag(collider: Object, shape_index: int) -> String:
	var body := collider as CollisionObject3D
	if body != null:
		var shape_node: Object = body.shape_owner_get_owner(body.shape_find_owner(shape_index))
		if shape_node != null and shape_node.has_meta(&"surface"):
			return String(shape_node.get_meta(&"surface"))
	if collider.has_meta(&"surface"):
		return String(collider.get_meta(&"surface"))
	var legacy: Variant = collider.get("surface_material")
	return String(legacy) if legacy != null else ""

## Rain wets the road: a shower leaves it wet, a storm leaves standing water.
const WET_RAIN: float = 0.5
const PUDDLE_RAIN: float = 0.9

func _wetted(surface: String) -> String:
	var weather := get_node_or_null("/root/WeatherSystem")
	var rain: float = float(weather.call("rain_strength")) if weather != null else 0.0
	if surface in ["asphalt_dry", "asphalt_wet"] and rain >= PUDDLE_RAIN:
		_road_water = true
		return "puddle"
	if surface == "asphalt_dry" and rain >= WET_RAIN:
		return "asphalt_wet"
	return surface

func _exit_tree() -> void:
	if is_instance_valid(_audio_player):
		_audio_player.stop()
		_audio_player.stream = null
	# The runtime reparents the same player on arrival; _ready will not run
	# twice. This node owns its sample cache until the player is freed.
