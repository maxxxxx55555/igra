extends Node3D
## LampDetails (Session 28, V1): what a lit streetlamp does to its surroundings. A cone of faint light from the lamp head to the ground (one MultiMesh, lamp_cone.gdshader: brass-dim and additive, its edges melt
## away, it fades out near the camera and far away, and it follows the power of the district, so a lamp that is dark throws none). It is built from the district's batched lamps (one draw call), follows the graphics
## tier (the Low tier has none) and nothing here runs per frame. Cracks in the pavement at the foot of a pole were tried and went: at a strength the style allows they cannot be seen (docs/TZ_DECISIONS.md, V1-28).

const _CONE := preload("res://assets/shaders/lamp_cone.gdshader")
const _HALOS := preload("res://scripts/world/window_halos.gd")
## The strength of the cone by power stage (DARK, PARTIAL, STREETS, FULL).
const STRENGTH_BY_STAGE: Array[float] = [0.0, 0.20, 0.32, 0.44]
## The cone is a cylinder this wide at the ground and this wide at the lamp head.
const CONE_FOOT_RADIUS_M: float = 2.35
const CONE_HEAD_RADIUS_M: float = 0.17
## The amber of the lit air. It is dark because the street is metered at eight before the air is added (lamp_cone.gdshader).
const AIR := Color(0.345, 0.172, 0.052)

var _district_id: StringName = &""
var _profile: Vector3
var _lamp_tint: Color
var _cone_mat: ShaderMaterial = null
var _cones: MultiMeshInstance3D = null

## `props` is the node that holds the batched lamps of the district (the parent of the dressing).
func build(district_id: StringName, props: Node) -> void:
	_district_id = district_id
	var tier: int = clampi(int(SettingsManager.get_setting("graphics_tier", 2)), 0, 2)
	var lamps := props.get_node_or_null("StreetlightLampsBatched") as MultiMeshInstance3D
	# Steer the existing selected spot over its crossing rather than straight down on the pole.
	# The limiter still owns every slot and the gameplay light zones keep their original poses.
	var feet := PackedVector3Array()
	if props is CityStreetProps:
		var street := props.get_node_or_null(props.street_builder_path) as StreetBuilder
		if street != null:
			for pole: Node in props.get_children():
				if not pole.is_in_group(&"streetlights"):
					continue
				var spot := pole.get_node_or_null(^"SpotLight") as SpotLight3D
				if spot == null:
					continue
				var local_head := street.to_local(spot.global_position)
				var foot := _crossing_foot(street, local_head)
				spot.look_at(street.to_global(foot), Vector3.FORWARD)
				feet.append(props.to_local(street.to_global(foot)))
	if tier == 0 or lamps == null:
		return
	var cone := CylinderMesh.new()
	cone.top_radius = CONE_HEAD_RADIUS_M
	cone.bottom_radius = CONE_FOOT_RADIUS_M
	cone.height = 1.0
	cone.radial_segments = 20
	cone.rings = 5  # the mist is worked out at the corners
	cone.cap_top = false
	cone.cap_bottom = false
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true  # the heat and the light of each arc: streetlight_3d.gd
	mm.mesh = cone
	mm.instance_count = lamps.multimesh.instance_count
	for i in mm.instance_count:
		mm.set_instance_color(i, Color.WHITE)
		var head: Vector3 = lamps.multimesh.get_instance_transform(i).origin
		if props is CityStreetProps and i < props._lamp_local_positions.size():
			head = props._lamp_local_positions[i] + CityStreetProps._LAMP_HEAD_OFFSET
		var foot := feet[i] if i < feet.size() else Vector3(head.x, 0.08, head.z)
		var axis := head - foot
		var frame := Basis(Quaternion(Vector3.UP, axis.normalized()))
		mm.set_instance_transform(i, Transform3D(frame.scaled_local(Vector3(1.0, maxf(axis.length(), 0.5), 1.0)), (head + foot) * 0.5))
	_cone_mat = ShaderMaterial.new()
	_cone_mat.shader = _CONE
	_profile = DistrictThemes.LAMP_BEAMS.get(district_id, DistrictThemes.LAMP_BEAMS[&"suburbs"])
	_lamp_tint = Color(DistrictArchitect11.blueprint(district_id).lamp_hex)
	_cone_mat.render_priority = _HALOS.RENDER_PRIORITY  # sorted after the other transparent objects, as the halos are
	_cones = MultiMeshInstance3D.new()
	_cones.name = "LampCones"
	_cones.add_to_group(&"rehearsed")
	_cones.multimesh = mm
	_cones.material_override = _cone_mat
	_cones.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_apply_stage(PowerGrid.get_stage(district_id))
	add_child(_cones)
	if not EventBus.district_stage_changed.is_connected(_on_stage_changed):
		EventBus.district_stage_changed.connect(_on_stage_changed)
	if not EventBus.settings_changed.is_connected(_on_settings_changed):
		EventBus.settings_changed.connect(_on_settings_changed)

## Place the foot just across the kerb on the actual road, not toward the camera.
static func _crossing_foot(street: StreetBuilder, head: Vector3) -> Vector3:
	var xz := Vector2(head.x, head.z)
	var nearest := xz
	var best := INF
	for road: Dictionary in street.roads:
		var start := street.road_pos_at(road, 0.0)
		var end := street.road_pos_at(road, float(road.length))
		var on_road := Geometry2D.get_closest_point_to_segment(xz, Vector2(start.x, start.z), Vector2(end.x, end.z))
		var d2 := xz.distance_squared_to(on_road)
		if d2 < best:
			nearest = on_road
			best = d2
	var foot := xz + (nearest - xz).limit_length(2.4)
	return Vector3(foot.x, 0.08, foot.y)


func _exit_tree() -> void:
	if is_instance_valid(EventBus) and EventBus.district_stage_changed.is_connected(_on_stage_changed):
		EventBus.district_stage_changed.disconnect(_on_stage_changed)
	if is_instance_valid(EventBus) and EventBus.settings_changed.is_connected(_on_settings_changed):
		EventBus.settings_changed.disconnect(_on_settings_changed)

func _on_settings_changed(key: String, _value: Variant) -> void:
	if key == "graphics_tier":
		_apply_stage(PowerGrid.get_stage(_district_id))

func _on_stage_changed(id: StringName, stage: int) -> void:
	if id == _district_id:
		_apply_stage(stage)

func _apply_stage(stage: int) -> void:
	if _cones == null:
		return
	var index := stage if stage >= 0 and stage < STRENGTH_BY_STAGE.size() else 0
	if int(SettingsManager.get_setting("graphics_tier", 2)) <= 0:
		index = 0
	var strength: float = STRENGTH_BY_STAGE[index]
	# Open up the sodium falloff as the grid recovers, not the cone footprint.
	var fade := 1.0 - strength / STRENGTH_BY_STAGE[3]
	var tint := Color(AIR.r * _lamp_tint.r, AIR.g * _lamp_tint.g / 0.70, AIR.b * _lamp_tint.b / 0.36)
	var amber := AIR.lerp(tint, _profile.x + 0.12 * fade)
	_cone_mat.set_shader_parameter("cone_color", amber)
	_cone_mat.set_shader_parameter("fresnel_power", _profile.y + 0.42 * fade)
	_cone_mat.set_shader_parameter("vertical_fade", _profile.z + 0.27 * fade)
	_cone_mat.set_shader_parameter("intensity", strength)
	_cones.visible = strength > 0.0  # a blended cone of strength 0 still costs its fill
