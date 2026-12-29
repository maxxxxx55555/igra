class_name DestructibleProp
extends StaticBody3D
## Mobile-safe interactive destructible Soviet prop (Cycle 53 Technique #16).
## Wood crates, barricade planks, glass bottles, and loose metal signs shatter
## into bounded pooled debris shards (MAX_ACTIVE_SHARDS = 24, lifetime <= 2.4 s,
## 0 ObjectDB leaks) on iron-pipe melee strike or gunfire (take_damage()).

enum Kind { WOOD_CRATE, BARRICADE_BOARD, GLASS_BOTTLE, METAL_SIGN }

const MAX_ACTIVE_SHARDS: int = 24
const SHARD_LIFE_SEC: float = 2.4
const SFX_WOOD_PATH := "res://assets/audio/sfx/sfx_break_wood.ogg"
const SFX_GLASS_PATH := "res://assets/audio/sfx/sfx_break_glass.ogg"
const SFX_METAL_PATH := "res://assets/audio/sfx/sfx_break_metal.ogg"

static var _active_shards: Array[Node3D] = []
static var _shared_mats: Dictionary = {}

@export var kind: Kind = Kind.WOOD_CRATE
@export var max_hp: float = 28.0

var hp: float = 28.0
var _broken: bool = false
var _mesh: MeshInstance3D = null
var _shape: CollisionShape3D = null

class _ShardCluster extends Node3D:
	var owner_script: Script = null
	var _pieces: Array[MeshInstance3D] = []
	var _vels: Array[Vector3] = []
	var _spins: Array[Vector3] = []
	var _age: float = 0.0
	var _life: float = SHARD_LIFE_SEC

	func _process(delta: float) -> void:
		_age += delta
		if _age >= _life:
			if owner_script != null:
				owner_script.call("_unregister_shards", self)
			queue_free()
			return
		var fade := 1.0 - smoothstep(_life * 0.65, _life, _age)
		for i in _pieces.size():
			var p := _pieces[i]
			if not is_instance_valid(p):
				continue
			var v := _vels[i]
			v.y -= 11.5 * delta
			p.position += v * delta
			if p.position.y < 0.04:
				p.position.y = 0.04
				v.y = absf(v.y) * 0.28
				v.x *= 0.62
				v.z *= 0.62
			_vels[i] = v
			p.rotation += _spins[i] * delta
			p.scale = Vector3.ONE * fade

static func _unregister_shards(cluster: Node3D) -> void:
	_active_shards.erase(cluster)

static func active_shard_count() -> int:
	var count := 0
	for c in _active_shards:
		if is_instance_valid(c):
			count += c.get_child_count()
	return count

static func clear_shared_cache() -> void:
	_shared_mats.clear()
	_active_shards.clear()

static func spawn(parent: Node3D, prop_kind: int, pos: Vector3, yaw_rad: float = 0.0) -> StaticBody3D:
	var script_res := load("res://scripts/world/destructible_prop.gd") as Script
	var node := StaticBody3D.new()
	node.set_script(script_res)
	node.set("kind", prop_kind)
	node.name = "Destructible_%s_%d" % [Kind.keys()[prop_kind], parent.get_child_count()]
	node.position = pos
	node.rotation.y = yaw_rad
	node.collision_layer = 1
	node.collision_mask = 0
	node.add_to_group(&"destructibles")
	node.call("_setup")
	parent.add_child(node)
	return node

func _ready() -> void:
	if _mesh == null:
		_setup()

func _setup() -> void:
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	_mesh = MeshInstance3D.new()
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mesh.visibility_range_end = 42.0
	_mesh.visibility_range_end_margin = 2.5
	match kind:
		Kind.WOOD_CRATE:
			max_hp = 26.0
			var m := BoxMesh.new()
			m.size = Vector3(0.66, 0.56, 0.66)
			_mesh.mesh = m
			_mesh.position = Vector3(0.0, 0.28, 0.0)
			_mesh.material_override = _mat_for(kind)
			box.size = Vector3(0.68, 0.58, 0.68)
			col.position = Vector3(0.0, 0.29, 0.0)
		Kind.BARRICADE_BOARD:
			max_hp = 32.0
			var m := BoxMesh.new()
			m.size = Vector3(1.55, 0.24, 0.07)
			_mesh.mesh = m
			_mesh.position = Vector3(0.0, 1.05, 0.0)
			_mesh.material_override = _mat_for(kind)
			for sx: float in [-0.66, 0.66]:
				var leg := MeshInstance3D.new()
				var lm := BoxMesh.new()
				lm.size = Vector3(0.08, 1.18, 0.08)
				leg.mesh = lm
				leg.material_override = _mat_for(kind)
				leg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				leg.position = Vector3(sx, -0.46, 0.0)
				_mesh.add_child(leg)
			box.size = Vector3(1.55, 1.18, 0.14)
			col.position = Vector3(0.0, 0.59, 0.0)
		Kind.GLASS_BOTTLE:
			max_hp = 5.0
			var cm := CylinderMesh.new()
			cm.top_radius = 0.025
			cm.bottom_radius = 0.055
			cm.height = 0.28
			cm.radial_segments = 8
			_mesh.mesh = cm
			_mesh.position = Vector3(0.0, 0.14, 0.0)
			_mesh.material_override = _mat_for(kind)
			box.size = Vector3(0.16, 0.30, 0.16)
			col.position = Vector3(0.0, 0.15, 0.0)
		Kind.METAL_SIGN:
			max_hp = 22.0
			var sm := BoxMesh.new()
			sm.size = Vector3(0.56, 0.42, 0.04)
			_mesh.mesh = sm
			_mesh.position = Vector3(0.0, 0.85, 0.0)
			_mesh.material_override = _mat_for(kind)
			var post := MeshInstance3D.new()
			var pm := CylinderMesh.new()
			pm.top_radius = 0.025
			pm.bottom_radius = 0.03
			pm.height = 0.86
			pm.radial_segments = 6
			post.mesh = pm
			post.material_override = _mat_for(kind)
			post.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			post.position = Vector3(0.0, -0.42, 0.0)
			_mesh.add_child(post)
			box.size = Vector3(0.56, 1.06, 0.14)
			col.position = Vector3(0.0, 0.53, 0.0)
	hp = max_hp
	col.shape = box
	_shape = col
	add_child(_mesh)
	add_child(col)

func take_damage(amount: float, hit_from: Vector3 = Vector3.ZERO, _is_heavy: bool = false) -> void:
	if _broken or not is_inside_tree():
		return
	hp -= maxf(amount, 1.0)
	var hit_dir := (global_position - hit_from).normalized() if hit_from != Vector3.ZERO else Vector3.BACK
	hit_dir.y = 0.35
	hit_dir = hit_dir.normalized()
	if hp > 0.0:
		# Micro impact jolt before breaking.
		if is_instance_valid(_mesh):
			var tw := create_tween()
			tw.tween_property(_mesh, "rotation_degrees:z", 6.0, 0.05)
			tw.tween_property(_mesh, "rotation_degrees:z", 0.0, 0.08)
		_play_break_sfx(-11.0)
		return
	shatter(hit_dir)

func shatter(impulse_dir: Vector3 = Vector3.UP) -> void:
	if _broken or not is_inside_tree():
		return
	_broken = true
	collision_layer = 0
	if is_instance_valid(_shape):
		_shape.disabled = true
	if is_instance_valid(_mesh):
		_mesh.visible = false
	_play_break_sfx(-5.5)
	_spawn_shards(impulse_dir)
	var parent_node := get_parent()
	if parent_node != null and parent_node.is_inside_tree():
		var pool := preload("res://scripts/effects/vfx_pool.gd")
		pool.contact(self, -1, global_position + Vector3.UP * 0.35, -impulse_dir)
	if EventBus != null:
		EventBus.destructible_broken.emit(global_position, StringName(Kind.keys()[kind]))

func _play_break_sfx(vol_db: float) -> void:
	if not is_instance_valid(AudioManager):
		return
	var sfx_path: String = SFX_WOOD_PATH
	if kind == Kind.GLASS_BOTTLE:
		sfx_path = SFX_GLASS_PATH
	elif kind == Kind.METAL_SIGN:
		sfx_path = SFX_METAL_PATH
	var sfx := load(sfx_path) as AudioStream
	if sfx != null:
		AudioManager.play_sound_3d(sfx, global_position, vol_db, &"Combat")

func _spawn_shards(impulse_dir: Vector3) -> void:
	var host := get_parent()
	if host == null or not is_instance_valid(host):
		return
	var shard_n := 5 if kind == Kind.WOOD_CRATE else 4
	# A05: Purge invalid entries and detach oldest immediately BEFORE queue_free()
	# so live in-tree shard meshes NEVER exceed MAX_ACTIVE_SHARDS (24) on ANY tick!
	var i_clean := _active_shards.size() - 1
	while i_clean >= 0:
		var cand := _active_shards[i_clean]
		if not is_instance_valid(cand) or not cand.is_inside_tree():
			_active_shards.remove_at(i_clean)
		i_clean -= 1
	while _active_shards.size() > 0 and active_shard_count() + shard_n > MAX_ACTIVE_SHARDS:
		var oldest := _active_shards.pop_front() as Node3D
		if is_instance_valid(oldest):
			if oldest.get_parent() != null:
				oldest.get_parent().remove_child(oldest)
			oldest.queue_free()
	var cluster := _ShardCluster.new()
	cluster.owner_script = get_script() as Script
	cluster.name = "DestructibleShards"
	host.add_child(cluster)
	cluster.global_position = global_position
	var mat := _mat_for(kind)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(name) ^ Time.get_ticks_msec()
	for i in shard_n:
		var piece := MeshInstance3D.new()
		var bm := BoxMesh.new()
		if kind == Kind.GLASS_BOTTLE:
			bm.size = Vector3(0.06, 0.08, 0.015)
		elif kind == Kind.METAL_SIGN:
			bm.size = Vector3(0.18, 0.14, 0.025)
		else:
			bm.size = Vector3(rng.randf_range(0.16, 0.34), rng.randf_range(0.04, 0.08), rng.randf_range(0.05, 0.12))
		piece.mesh = bm
		piece.material_override = mat
		piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		piece.position = Vector3(rng.randf_range(-0.18, 0.18), rng.randf_range(0.16, 0.45), rng.randf_range(-0.18, 0.18))
		cluster.add_child(piece)
		cluster._pieces.append(piece)
		var spread := Vector3(rng.randf_range(-1.8, 1.8), rng.randf_range(1.6, 3.8), rng.randf_range(-1.8, 1.8))
		cluster._vels.append(impulse_dir * 2.2 + spread)
		cluster._spins.append(Vector3(rng.randf_range(-7.0, 7.0), rng.randf_range(-7.0, 7.0), rng.randf_range(-7.0, 7.0)))
	_active_shards.append(cluster)

static func _mat_for(prop_kind: Kind) -> Material:
	if _shared_mats.has(prop_kind):
		return _shared_mats[prop_kind] as Material
	var mat := StandardMaterial3D.new()
	var pbr := preload("res://scripts/world/pbr_sets.gd")
	match prop_kind:
		Kind.WOOD_CRATE, Kind.BARRICADE_BOARD:
			pbr.apply(mat, "plywood")
			mat.albedo_color = Color(0.56, 0.45, 0.34)
			mat.roughness = 0.88
		Kind.GLASS_BOTTLE:
			mat.albedo_color = Color(0.24, 0.36, 0.28, 0.72)
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.roughness = 0.12
			mat.metallic = 0.08
			mat.metallic_specular = 0.85
		Kind.METAL_SIGN:
			pbr.apply(mat, "rusted_metal")
			mat.albedo_color = Color(0.58, 0.44, 0.18)
			mat.roughness = 0.56
			mat.metallic = 0.48
	_shared_mats[prop_kind] = mat
	return mat
