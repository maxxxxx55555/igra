class_name DistrictSceneFactory
extends Node

const DISTRICTS: Array[StringName] = [
	&"suburbs", &"residential", &"park", &"school", &"hospital",
	&"gas_station", &"police", &"warehouses", &"industrial",
	&"substation", &"power_station",
]
const ENEMY_POOL_SCRIPT: Script = preload("res://scripts/enemies/enemy_pool.gd")

## `stats` receives the milliseconds of each phase (scene, enemies, loot) for WorldRuntime.last_load_stats.
static func build(parent: Node, district_id: StringName, stats: Dictionary = {}) -> Node3D:
	var resolved_id: StringName = district_id if DISTRICTS.has(district_id) else &"suburbs"
	var scene_path: String = district_scene_path(resolved_id)
	if ResourceLoader.exists(scene_path):
		var lap: int = Time.get_ticks_usec()
		var district_scene: PackedScene = load(scene_path) as PackedScene
		if district_scene != null:
			var instance := district_scene.instantiate()
			if instance is Node3D:
				var district_root := instance as Node3D
				district_root.tree_exiting.connect(ObjectPool.trim, CONNECT_ONE_SHOT)
				parent.add_child(district_root)
				lap = _lap(stats, "scene_ms", lap)
				_spawn_district_enemies(district_root)
				lap = _lap(stats, "enemies_ms", lap)
				_populate_loot(district_root, resolved_id)
				_lap(stats, "loot_ms", lap)
				EventBus.district_entered.emit(resolved_id)
				return district_root
			if instance != null:
				instance.free()
	var root: Node3D = Node3D.new()
	root.name = StringName("District_" + String(resolved_id))
	root.tree_exiting.connect(ObjectPool.trim, CONNECT_ONE_SHOT)
	parent.add_child(root)
	var theme: Dictionary = DistrictThemes.get_theme(resolved_id)
	var sb_script: Script = load("res://scripts/world/street_builder.gd") as Script
	if sb_script != null:
		var sb: Node3D = Node3D.new()
		sb.set_script(sb_script)
		sb.name = "StreetBuilder3D"
		sb.set("district_id", resolved_id)
		root.add_child(sb)
	var wx_script: Script = load("res://scripts/effects/weather_vfx.gd") as Script
	if wx_script != null:
		var wx: Node3D = Node3D.new()
		wx.set_script(wx_script)
		wx.name = "WeatherVFX"
		wx.set("weather_kind", String(theme.get("weather", "fog_light")))
		root.add_child(wx)
	_spawn_district_enemies(root)
	_populate_loot(root, resolved_id)
	EventBus.district_entered.emit(resolved_id)
	return root

static func _populate_loot(root: Node3D, id: StringName) -> void:
	DistrictLoot.populate(root, id)
	if int(SettingsManager.get_setting("graphics_tier", 2)) > 2:
		return
	# Small loot detail drops before the 16 m pickup glow. Keep the
	# holder, prompts, trigger, map logic and mission beacons intact.
	for child in root.get_children():
		if child.get_script() == preload("res://scripts/world/secret.gd"):
			var cache := child.get_node_or_null("MeshInstance3D") as MeshInstance3D
			if cache != null:
				cache.visibility_range_end = 24.0
				cache.visibility_range_end_margin = 1.0
		elif child is DocumentPickup or child is ItemPickup3D:
			var piece := child.pickup_mesh as MeshInstance3D if child is DocumentPickup else child.get_node_or_null("MeshInstance3D") as MeshInstance3D
			var reach := 15.0 if child is DocumentPickup else 12.0
			if piece != null and piece.visibility_range_end > reach:
				piece.visibility_range_end = reach
				piece.visibility_range_end_margin = 0.5

## Stores the milliseconds since `since_usec` under `key` and returns the new reference time, so phases chain.
static func _lap(stats: Dictionary, key: String, since_usec: int) -> int:
	var now: int = Time.get_ticks_usec()
	stats[key] = float(now - since_usec) / 1000.0
	return now

static func _spawn_district_enemies(district_root: Node3D) -> void:
	var pool: Node = ENEMY_POOL_SCRIPT.new()
	pool.name = "EnemyPool"
	district_root.add_child(pool)
	pool.spawn_for_district(district_root)

static func district_scene_path(district_id: StringName) -> String:
	return "res://scenes/districts/%s.tscn" % String(district_id)

static func district_count() -> int:
	return DISTRICTS.size()
