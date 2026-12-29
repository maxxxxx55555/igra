extends Node3D
## What the lamps of a district do to its ground. A district has some sixty sodium lamps and a phone can afford one of them as a
## real light, so the pools are drawn once, from above, into one small map that the road, the walks, the yards and the feet of the
## walls read with a single tap: every lamp lights the stone under it at every tier, and it costs no quad and no draw. A lamp that
## strikes, dies or is switched redraws the map; a walk down the street never does.
## The same node tells the wet road which heads are in sight of the camera, nearest first, so that a streak of amber lies on the
## water under a lamp the player can see and none of them shines through a house.

const _DETAILS := preload("res://scripts/world/lamp_details.gd")
const _NIGHT := preload("res://scripts/world_env_setup.gd")

const TEXEL_M := 0.6
const REACH_M := 8.4
const STEPS := 14
const REDRAW_SEC := 0.08
## A street whose nearest lit pole stands back sees only the faint skirt of the red strike. Its red pools are laid this much stronger; hot ones never.
const FLUSH: Array[float] = [1.0, 2.8, 4.4]
const FLUSH_FROM_M: Array[float] = [5.2, 6.8]
## How fast the wet road takes on the brighter night sky when the power returns.
const SKY_PACE := 0.21
## The heart of a pool by power stage, in the light a white stone would throw back.
const GAIN_BY_STAGE: Array[float] = [0.0, 0.70, 0.95, 1.20]
const MAX_LEAN_M := 2.2
## The heads the road mirrors, by tier. Low has no film to mirror them in.
const HEADS_BY_TIER: Array[int] = [0, 4, 6, 6]
const MAX_HEADS := 6
const HEAD_POWER := 4.8
const SIGHT_M := 62.0
const SURVEY_SEC := 0.12
const RAYS_PER_TICK := 2
## A lamp this far off no longer shows on a thing in the player's hands.
const HAND_M := 17.0
## How much of the brightness of the night sky the water gives back.
const SKY_MIRROR := 1.45
const _SODIUM := Color("#e8a846")
const _LIT_BY_MAP: Array[NodePath] = [^"Skyline/DarkGround", ^"Skyline/Blocks", ^"Skyline/Windows", ^"Skyline/DeadGrass"]

static var _stamps: Array[Image] = []
## The lamps round the player as one: the way to it in the world, as long as the share of its light that arrives.
static var _glow := Vector3.ZERO
## The hides of the creatures (monster_rig.gd) stand in the same light. They come and go with the pool, so the map holds them loosely.
static var _hides: Array[WeakRef] = []
static var _shared: Dictionary = {}
static var _teller := 0

var _district: StringName = &""
var _stage := 0
var _gain := 0.0
var _sky := 0.0
var _tier := 2
var _heads := PackedVector3Array()
var _feet := PackedVector2Array()
var _leans := PackedVector2Array()
var _levels := PackedInt32Array()
var _corner := Vector2.ZERO
var _image: Image
var _map: ImageTexture
var _dirty := false
var _redraw := 0.0
var _lit: Array[ShaderMaterial] = []
var _wet: Array[ShaderMaterial] = []
var _light := Vector3.ZERO

var _seen := PackedByteArray()
var _ray_cursor := 0
var _ray: PhysicsRayQueryParameters3D
var _survey := 0.0
var _picked := PackedInt32Array()
var _close := PackedInt32Array()
var _slot_lamp := PackedInt32Array()
var _slot_heat := PackedFloat32Array()
var _sent := PackedVector4Array()
var _sent_count := -1


## Lamps are supplied at their rotated head sockets in the space of `props`, in the order of the lamps.
func build(district_id: StringName, props: Node3D, street: StreetBuilder, anchors: Array[Vector3]) -> void:
	_district = district_id
	var box := Rect2()
	for i in anchors.size():
		var head := props.to_global(anchors[i])
		var foot := head
		if street != null:
			foot = street.to_global(_DETAILS._crossing_foot(street, street.to_local(head)))
		_heads.append(head)
		_feet.append(Vector2(foot.x, foot.z))
		box = Rect2(_feet[i], Vector2.ZERO) if i == 0 else box.expand(_feet[i])
	_leans.resize(anchors.size())
	_levels.resize(anchors.size())
	_seen.resize(anchors.size())
	box = box.grow(REACH_M + TEXEL_M)
	_corner = box.position
	var texels := Vector2i((box.size / TEXEL_M).ceil())
	_image = Image.create_empty(texels.x, texels.y, false, Image.FORMAT_LA8)
	_image.fill(Color(1.0, 1.0, 1.0, 0.0))
	_map = ImageTexture.create_from_image(_image)
	for slot in MAX_HEADS:
		_slot_lamp.append(-1)
		_slot_heat.append(0.0)
	_sent.resize(MAX_HEADS)
	_tier = int(SettingsManager.get_setting("graphics_tier", 2))
	EventBus.district_stage_changed.connect(_on_stage_changed)
	EventBus.settings_changed.connect(_on_setting_changed)
	# The walls, the grass and the street finish in the same frame, after the lamps.
	_bind.call_deferred(props, street)


## Puts a creature's hide under the lamps of this district and of every district after it.
static func shine_on(coat: ShaderMaterial) -> void:
	for key: StringName in _shared:
		coat.set_shader_parameter(key, _shared[key])
	_hides.append(weakref(coat))


static func _tell_hides(key: StringName, value: Variant) -> void:
	_shared[key] = value
	for i in range(_hides.size() - 1, -1, -1):
		var coat := _hides[i].get_ref() as ShaderMaterial
		if coat == null:
			_hides.remove_at(i)
		else:
			coat.set_shader_parameter(key, value)


## The same light for what the player holds: its direction in the space of the eye, and in w how strong it is. No room lets it in.
static func near_lamp(camera: Camera3D) -> Vector4:
	var power := _glow.length() * smoothstep(52.0, 72.0, camera.fov)
	if power < 0.004:
		return Vector4(0.0, 1.0, 0.0, 0.0)
	var way := camera.global_basis.orthonormalized().inverse() * _glow.normalized()
	return Vector4(way.x, way.y, way.z, minf(power, 1.0))


func _exit_tree() -> void:
	_glow = Vector3.ZERO
	# The next district may be up before this one is gone.
	if _teller == get_instance_id():
		_tell_hides(&"lamp_light", Vector3.ZERO)
		_tell_hides(&"lamp_map", null)
		_shared.clear()
	if not is_instance_valid(EventBus):
		return
	if EventBus.district_stage_changed.is_connected(_on_stage_changed):
		EventBus.district_stage_changed.disconnect(_on_stage_changed)
	if EventBus.settings_changed.is_connected(_on_setting_changed):
		EventBus.settings_changed.disconnect(_on_setting_changed)


func _bind(props: Node3D, street: StreetBuilder) -> void:
	if not is_inside_tree() or not is_instance_valid(props):
		return
	if is_instance_valid(street):
		for mat: ShaderMaterial in street._surfaces:
			_lit.append(mat)
			if float(mat.get_shader_parameter(&"paint") if mat.get_shader_parameter(&"paint") != null else 0.0) < 0.5:
				_wet.append(mat)
	for path in _LIT_BY_MAP:
		var node := props.get_node_or_null(path) as GeometryInstance3D
		if node != null and node.material_override is ShaderMaterial:
			_lit.append(node.material_override)
	for rain in get_tree().get_nodes_in_group(&"lamp_lit_air"):
		var drops := rain.get_meta(&"lamp_lit", null) as ShaderMaterial
		if drops != null:
			_lit.append(drops)
	_lit.append(preload("res://scripts/effects/vfx_pool.gd").air())
	var size := Vector2(_image.get_size()) * TEXEL_M
	for mat in _lit:
		mat.set_shader_parameter(&"lamp_map", _map)
		mat.set_shader_parameter(&"lamp_rect", Vector4(_corner.x, _corner.y, 1.0 / size.x, 1.0 / size.y))
	_teller = get_instance_id()
	_tell_hides(&"lamp_map", _map)
	_tell_hides(&"lamp_rect", Vector4(_corner.x, _corner.y, 1.0 / size.x, 1.0 / size.y))
	_stage = clampi(PowerGrid.get_stage(_district), 0, 3)
	_gain = GAIN_BY_STAGE[_stage]
	_sky = _NIGHT.SKY_GAIN_BY_STAGE[_stage]
	_send_light()


## The share of its power a lamp burns with now, 0 to 1: streetlight_3d.gd calls it all through the strike of a lamp.
func set_level(lamp: int, fraction: float) -> void:
	if lamp < 0 or lamp >= _levels.size():
		return
	var level := clampi(roundi(fraction * STEPS), 0, STEPS)
	if _levels[lamp] != level:
		_levels[lamp] = level
		_dirty = true


## Leans a pool toward the verge a restoration route runs along (a point of the world), and back on an infinite one.
func lean(lamp: int, spill: Vector2) -> void:
	if lamp < 0 or lamp >= _leans.size():
		return
	var offset := (spill - _feet[lamp]).limit_length(MAX_LEAN_M) if spill.is_finite() else Vector2.ZERO
	if not _leans[lamp].is_equal_approx(offset):
		_leans[lamp] = offset
		_dirty = true


## The light one lamp lays at `metres` from the foot of its beam: a hot core inside a wide inverse-square skirt, gone at REACH_M.
static func falloff(metres: float) -> float:
	var core := pow(1.0 + pow(metres / 2.1, 2.0), -1.5)
	var skirt := pow(1.0 + pow(metres / 3.7, 2.0), -1.5)
	return (0.66 * core + 0.34 * skirt) * (1.0 - smoothstep(0.45 * REACH_M, REACH_M, metres))


func _flush() -> int:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return 0
	var eye := Vector2(camera.global_position.x, camera.global_position.z)
	var nearest := INF
	for lamp in _levels.size():
		if _levels[lamp] > 0:
			nearest = minf(nearest, eye.distance_to(_feet[lamp]))
	return 0 if nearest < FLUSH_FROM_M[0] else (1 if nearest < FLUSH_FROM_M[1] else 2)


## STEPS stamps for every flush, one after another.
static func _stamp_set() -> Array[Image]:
	if _stamps.is_empty():
		var half := ceili(REACH_M / TEXEL_M)
		for i in STEPS * FLUSH.size():
			var level := i % STEPS + 1
			var boost := lerpf(FLUSH[i / STEPS], 1.0, smoothstep(0.35, 0.80, float(level) / STEPS))
			var stamp := Image.create_empty(half * 2 + 1, half * 2 + 1, false, Image.FORMAT_LA8)
			# The luminance of the map is the heat of the arc: a lamp that has just struck lays a red pool, a hot one an amber one.
			var heat := smoothstep(0.10, 0.85, float(level) / STEPS)
			for y in stamp.get_height():
				for x in stamp.get_width():
					var light := minf(1.0, falloff(Vector2(x - half, y - half).length() * TEXEL_M) * level / STEPS * boost)
					stamp.set_pixel(x, y, Color(heat, heat, heat, sqrt(light)))
			_stamps.append(stamp)
	return _stamps


var _last_map_sig: int = -1

func _draw_map() -> void:
	_dirty = false
	var flush_key := _flush()
	var sig := flush_key
	for lv in _levels:
		sig = sig * 31 + lv
	if sig == _last_map_sig:
		return
	_last_map_sig = sig
	_image.fill(Color(1.0, 1.0, 1.0, 0.0))
	var stamps := _stamp_set()
	var whole := Rect2i(Vector2i.ZERO, stamps[0].get_size())
	var half := whole.size / 2
	var first := flush_key * STEPS - 1
	for lamp in _levels.size():
		if _levels[lamp] > 0:
			var at := Vector2i(((_feet[lamp] + _leans[lamp] - _corner) / TEXEL_M).floor())
			_image.blend_rect(stamps[first + _levels[lamp]], whole, at - half)
	_map.update(_image)


func _process(delta: float) -> void:
	_redraw -= delta
	if _dirty and _redraw <= 0.0:
		_redraw = REDRAW_SEC
		_draw_map()
	var goal := GAIN_BY_STAGE[_stage]
	var sky: float = _NIGHT.SKY_GAIN_BY_STAGE[_stage]
	if not is_equal_approx(_gain, goal) or not is_equal_approx(_sky, sky):
		_gain = move_toward(_gain, goal, delta * 1.6)
		_sky = move_toward(_sky, sky, delta * SKY_PACE)
		_send_light()
	_survey -= delta
	var due := _survey <= 0.0
	if due:
		_survey = SURVEY_SEC
	_gather(due)
	if _wet.is_empty():
		return
	if due:
		_pick_heads()
	_send_heads(delta)


## Sums the lamps round the eye. A sum glides from one lamp to the next, where the nearest alone would jump.
func _gather(survey: bool) -> void:
	_glow = Vector3.ZERO
	var camera := get_viewport().get_camera_3d()
	if camera == null or _gain <= 0.0:
		return
	var eye := camera.global_position
	if survey:
		_close.clear()
		for lamp in _heads.size():
			if _heads[lamp].distance_squared_to(eye) < HAND_M * HAND_M:
				_close.append(lamp)
	for lamp in _close:
		var way := _heads[lamp] - eye
		var metres := maxf(way.length(), 0.5)
		var share := float(_levels[lamp]) / STEPS / (1.0 + pow(metres / 4.6, 2.0)) * (1.0 - smoothstep(0.6 * HAND_M, HAND_M, metres))
		_glow += way / metres * share
	_glow *= _gain


func _physics_process(_delta: float) -> void:
	if _stage == 0 or HEADS_BY_TIER[clampi(_tier, 0, 3)] == 0 or _heads.is_empty():
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	if _ray == null:
		_ray = PhysicsRayQueryParameters3D.new()
		_ray.collision_mask = 1
		_ray.collide_with_areas = false
	var body := GameManager.player as CollisionObject3D
	_ray.exclude = [body.get_rid()] if is_instance_valid(body) else []
	_ray.from = camera.global_position
	var space := get_world_3d().direct_space_state
	var cast := 0
	for _i in _heads.size():
		_ray_cursor = (_ray_cursor + 1) % _heads.size()
		if _levels[_ray_cursor] == 0 or _ray.from.distance_squared_to(_heads[_ray_cursor]) > SIGHT_M * SIGHT_M:
			_seen[_ray_cursor] = 0
			continue
		_ray.to = _heads[_ray_cursor].move_toward(_ray.from, 0.4)
		_seen[_ray_cursor] = 1 if space.intersect_ray(_ray).is_empty() else 0
		cast += 1
		if cast >= RAYS_PER_TICK:
			return


## The heads whose reflection the player can see, ranked by distance and by how far off the view they stand.
func _pick_heads() -> void:
	_picked.clear()
	var budget := HEADS_BY_TIER[clampi(_tier, 0, 3)]
	var camera := get_viewport().get_camera_3d()
	if camera == null or _stage == 0 or budget == 0:
		return
	var eye := camera.global_position
	var ahead := -camera.global_basis.z
	var scores := PackedFloat32Array()
	for lamp in _heads.size():
		if _seen[lamp] == 0:
			continue
		var to := _heads[lamp] - eye
		var metres := to.length()
		var facing := to.dot(ahead) / maxf(metres, 0.01)
		if facing < 0.25:
			continue
		var score := metres * (1.7 - facing)
		var place := scores.bsearch(score)
		if place < budget:
			scores.insert(place, score)
			_picked.insert(place, lamp)
			if scores.size() > budget:
				scores.resize(budget)
				_picked.resize(budget)


## A head fades in and out of its slot: a lamp that comes round the corner of a house never snaps a streak onto the road.
func _send_heads(delta: float) -> void:
	for slot in MAX_HEADS:
		var lamp := _slot_lamp[slot]
		if lamp >= 0:
			var kept := _picked.has(lamp)
			_slot_heat[slot] = move_toward(_slot_heat[slot], 1.0 if kept else 0.0, delta * (3.0 if kept else 5.0))
			if not kept and _slot_heat[slot] <= 0.0:
				_slot_lamp[slot] = -1
	for lamp in _picked:
		if not _slot_lamp.has(lamp):
			var free := _slot_lamp.find(-1)
			if free < 0:
				break
			_slot_lamp[free] = lamp
			_slot_heat[free] = 0.0
	var count := 0
	var changed := false
	for slot in MAX_HEADS:
		var lamp := _slot_lamp[slot]
		if lamp < 0:
			continue
		var head := _heads[lamp]
		var heat := HEAD_POWER * _slot_heat[slot] * float(_levels[lamp]) / STEPS
		var value := Vector4(head.x, head.y, head.z, heat)
		if not _sent[count].is_equal_approx(value):
			_sent[count] = value
			changed = true
		count += 1
	if changed or count != _sent_count:
		_sent_count = count
		for mat in _wet:
			mat.set_shader_parameter(&"lamp_heads", _sent)
			mat.set_shader_parameter(&"lamp_count", count)


func _send_light() -> void:
	var lamp := _SODIUM.lerp(Color(DistrictArchitect11.blueprint(_district).lamp_hex), 0.35).srgb_to_linear()
	_light = Vector3(lamp.r, lamp.g, lamp.b) * _gain
	for mat in _lit:
		mat.set_shader_parameter(&"lamp_light", _light)
	if _teller == get_instance_id():
		_tell_hides(&"lamp_light", _light)
	var theme := DistrictThemes.get_theme(_district)
	var sky := _sky * SKY_MIRROR
	var low := Color(theme.get("horizon", _NIGHT.HORIZON)).lerp(theme.fog, 0.55).srgb_to_linear() * sky
	var high: Color = _NIGHT.muted(Color(theme.sky).lerp(_NIGHT.NIGHT_STEEL, _NIGHT.STEEL_SHARE), _NIGHT.SKY_HUE).srgb_to_linear() * sky
	for mat in _wet:
		mat.set_shader_parameter(&"sky_low", Vector3(low.r, low.g, low.b))
		mat.set_shader_parameter(&"sky_high", Vector3(high.r, high.g, high.b))


func _on_stage_changed(id: StringName, stage: int) -> void:
	if id != _district:
		return
	_stage = clampi(stage, 0, 3)
	if _stage == 0:
		# DARK is dark at once, whatever a lamp was doing.
		_gain = 0.0
		_sky = _NIGHT.SKY_GAIN_BY_STAGE[0]
		_send_light()


func _on_setting_changed(key: String, value: Variant) -> void:
	if key == "graphics_tier":
		_tier = int(value)
