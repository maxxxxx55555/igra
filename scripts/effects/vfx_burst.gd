class_name VFXBurst
extends GPUParticles3D
## One-shot burst VFX: hit/blood/muzzle scenes each set their own
## amount/lifetime/one_shot/explosiveness directly on the node and their
## look via the exports below. FINAL PERFECTION P2.2: the three vfx_*.tscn
## scenes used to share ambient_particles.gd, which overwrote every scene's
## amount/lifetime/one_shot with the same "background dust" values in
## _ready() - none of the per-scene tuning ever took effect, and nothing
## instantiated them anyway.

@export var burst_color: Color = Color(1.0, 0.6, 0.2, 1.0)
@export var burst_texture: Texture2D = null
@export var spread_deg: float = 45.0
@export var velocity_min: float = 1.5
@export var velocity_max: float = 4.0
@export var gravity: Vector3 = Vector3(0.0, -4.0, 0.0)
@export var particle_scale_min: float = 0.04
@export var particle_scale_max: float = 0.09
@export var emit_direction: Vector3 = Vector3(0.0, 1.0, 0.0)
## Set by VFXPool: a pooled burst parks itself when it finishes (replay() plays it again) instead of freeing itself.
var pooled: bool = false
var parked: bool = false
var look := &""

## What flies off a hit, in metres and seconds. A spark is a hair of light along its own path and cools as it goes. A chip of stone, a shred of
## hide and a drop are specks that are only seen where light falls on them. A burst without a look is a sprite: confetti, a sparkle, the strobe.
const LOOKS := {
	&"spark": {"size": Vector2(0.0085, 0.125), "speed": Vector2(2.6, 7.8), "spread": 54.0, "fall": -8.5, "drag": Vector2(0.8, 2.6), "scale": Vector2(0.28, 1.20), "life": 0.36, "along": true, "lit": false, "color": Color.WHITE},
	&"powder": {"size": Vector2(0.0030, 0.030), "speed": Vector2(2.0, 8.0), "spread": 21.0, "fall": -1.0, "drag": Vector2(4.0, 9.0), "scale": Vector2(0.35, 1.0), "life": 0.075, "along": true, "lit": false, "color": Color.WHITE},
	&"stone": {"size": Vector2(0.0260, 0.0165), "speed": Vector2(1.1, 3.8), "spread": 44.0, "fall": -9.8, "drag": Vector2(0.2, 1.0), "scale": Vector2(0.30, 1.35), "life": 0.55, "along": false, "lit": true, "color": Color(0.190, 0.178, 0.160)},
	&"wood": {"size": Vector2(0.0085, 0.0380), "speed": Vector2(1.0, 3.2), "spread": 40.0, "fall": -9.0, "drag": Vector2(0.4, 1.6), "scale": Vector2(0.35, 1.2), "life": 0.55, "along": false, "lit": true, "color": Color(0.085, 0.052, 0.027)},
	&"hide": {"size": Vector2(0.0280, 0.0150), "speed": Vector2(0.9, 3.3), "spread": 50.0, "fall": -8.5, "drag": Vector2(0.8, 2.2), "scale": Vector2(0.30, 1.3), "life": 0.46, "along": false, "lit": true, "color": Color(0.020, 0.015, 0.012)},
	&"drop": {"size": Vector2(0.0150, 0.0520), "speed": Vector2(1.5, 5.2), "spread": 34.0, "fall": -9.4, "drag": Vector2(0.4, 1.4), "scale": Vector2(0.28, 1.45), "life": 0.54, "along": true, "lit": true, "color": Color(0.030, 0.0030, 0.0026)},
}
const _LOOK_BY_SCENE := {
	"vfx_hit_spark.tscn": &"spark", "vfx_muzzle_flash.tscn": &"powder", "vfx_blood_hit.tscn": &"drop", "vfx_blood.tscn": &"drop",
}
static var _quads: Dictionary = {}
static var _ramps: Dictionary = {}


func _ready() -> void:
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Keep pooled effects cheap: shape a single short impulse on creation,
	# never allocate a light or rebuild the material when the burst is replayed.
	process_material = ParticleProcessMaterial.new()
	dress(_LOOK_BY_SCENE.get(scene_file_path.get_file(), &""))
	if one_shot:
		finished.connect(_on_finished)
	emitting = true


## Gives the burst the look of what was hit. Quads, materials and ramps are made once and shared, so a change of look costs a few numbers.
func dress(as_look: StringName) -> void:
	if draw_pass_1 != null and look == as_look:
		return
	look = as_look
	var mat := process_material as ParticleProcessMaterial
	var set_: Dictionary = LOOKS.get(look, {})
	draw_pass_1 = _quad(look, burst_texture)
	mat.color_ramp = _ramp(look)
	mat.direction = emit_direction
	if set_.is_empty():
		mat.spread = spread_deg
		mat.gravity = gravity
		mat.scale_min = particle_scale_min
		mat.scale_max = particle_scale_max
	else:
		var wide := scene_file_path.ends_with("/vfx_blood.tscn")
		spread_deg = 100.0 if wide else float(set_["spread"])
		lifetime = float(set_["life"]) * (1.35 if wide else 1.0)
		explosiveness = 1.0
		velocity_min = set_["speed"].x
		velocity_max = set_["speed"].y
		burst_color = set_["color"]
		mat.spread = spread_deg
		mat.gravity = Vector3(0.0, set_["fall"], 0.0)
		mat.damping_min = set_["drag"].x
		mat.damping_max = set_["drag"].y
		mat.scale_min = set_["scale"].x
		mat.scale_max = set_["scale"].y
		mat.angle_min = 0.0 if set_["along"] else -180.0
		mat.angle_max = 0.0 if set_["along"] else 180.0
		transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY if set_["along"] else GPUParticles3D.TRANSFORM_ALIGN_DISABLED
	mat.initial_velocity_min = velocity_min
	mat.initial_velocity_max = velocity_max
	mat.color = burst_color


## A hot pin of steel cools from straw through orange to a red that is gone; everything else only fades at the end of its flight.
static func _ramp(for_look: StringName) -> GradientTexture1D:
	var hot := for_look == &"spark" or for_look == &"powder"
	var key := &"hot" if hot else (&"speck" if LOOKS.has(for_look) else &"sprite")
	if not _ramps.has(key):
		var fade := Gradient.new()
		fade.offsets = PackedFloat32Array([0.0, 0.30, 0.65, 1.0] if hot else ([0.0, 0.70, 0.71, 1.0] if key == &"speck" else [0.0, 0.18, 0.19, 1.0]))
		fade.colors = PackedColorArray([Color(0.95, 0.78, 0.52, 1.0), Color(0.52, 0.205, 0.045, 1.0), Color(0.155, 0.026, 0.004, 0.85), Color(0.03, 0.003, 0.0, 0.0)] if hot
			else [Color.WHITE, Color.WHITE, Color.WHITE, Color(1.0, 1.0, 1.0, 0.0)])
		var ramp := GradientTexture1D.new()
		ramp.width = 32
		ramp.use_hdr = false
		ramp.gradient = fade
		_ramps[key] = ramp
	return _ramps[key]


static func _quad(for_look: StringName, texture: Texture2D) -> QuadMesh:
	var set_: Dictionary = LOOKS.get(for_look, {})
	var key: Variant = for_look
	if set_.is_empty():
		key = texture
	if _quads.has(key):
		return _quads[key]
	var mesh := QuadMesh.new()
	mesh.size = set_.get("size", Vector2.ONE)
	var m := StandardMaterial3D.new()  # a burst without a texture is plain squares of its colour (the confetti)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL if set_.get("lit", false) else BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.billboard_mode = BaseMaterial3D.BILLBOARD_DISABLED if set_.get("along", false) else BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true  # a billboard drops the scale of a particle unless it keeps it: every particle was the 1 m of its quad and a burst filled the screen
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if set_.is_empty():
		m.albedo_texture = texture
	elif set_["lit"]:
		# Nothing glints: a wet speck in the torch at arm's length would burn white, like a scrap of paper.
		m.roughness = 1.0
		m.metallic_specular = 0.0
	mesh.material = m
	_quads[key] = mesh
	return mesh


func _on_finished() -> void:
	if pooled:
		parked = true
	else:
		queue_free()

## Points the burst along `direction` (blood leaves a hit away from where it came from); the zero vector puts the scene's own direction back.
func aim(direction: Vector3 = Vector3.ZERO) -> void:
	var mat := process_material as ParticleProcessMaterial
	if mat != null:
		mat.color = burst_color
		mat.direction = (direction if direction != Vector3.ZERO else emit_direction).normalized()

## Plays a pooled burst again from where the pool put it. The material and mesh built in _ready stay: nothing is rebuilt.
func replay() -> void:
	parked = false
	restart()
