extends RefCounted
## Behind the loading curtain the renderer meets the new street a few materials at a time. Without this the first frame of a district
## compiled every shader in it at once and the bar stood still for four seconds; now each frame takes what fits and the bar moves.
## What has been shown stays shown: hiding it again made most looks cost their price twice.
## Only the renderer's own visibility is touched: `visible` on the nodes stays what the game made it, and finish() gives everything back.

## A frame may take about this long. Shorter ones add up to a longer wait.
const FRAME_MS: float = 240.0
const MOST: int = 32

var _tree: SceneTree
var _met: Array = []          # all geometry that entered behind this curtain
var _fresh: Array = []        # entered since the last frame, not sorted yet
var _unseen: Array = []       # hidden by the game itself so far: it waits for its cue
var _held: Dictionary = {}    # look -> the geometry that waits with it
var _lent: Array[GeometryInstance3D] = []  # drawn this frame wherever the camera looks
var _shown: Dictionary = {}   # looks the renderer has already compiled under the present lights
var _pace: int = 2
var _dealt: int = 0
var _drawing_since: int = 0


func begin(tree: SceneTree) -> void:
	if _tree != null or DisplayServer.get_name() == "headless":
		return
	_tree = tree
	_tree.node_added.connect(_on_added)
	RenderingServer.frame_pre_draw.connect(_before_draw)
	RenderingServer.frame_post_draw.connect(_after_draw)


func is_on() -> bool:
	return _tree != null


func is_busy() -> bool:
	return _tree != null and not (_held.is_empty() and _fresh.is_empty())


## How much of the street has been shown since the lights last changed, 0 to 1.
func share() -> float:
	return float(_shown.size()) / maxi(1, _shown.size() + _held.size()) if _tree != null and _fresh.is_empty() else 0.0


## The lights changed, and with them every shader variant on the street: show it from the beginning again.
func again() -> void:
	if _tree == null:
		return
	_shown.clear()
	_held.clear()
	_unseen.clear()
	_fresh = _met.duplicate()
	_pace = 2


func finish() -> void:
	if _tree == null:
		return
	_tree.node_added.disconnect(_on_added)
	RenderingServer.frame_pre_draw.disconnect(_before_draw)
	RenderingServer.frame_post_draw.disconnect(_after_draw)
	_tree = null
	for look: String in _held:
		_reveal(look)
	_take_back()
	_held.clear()
	_fresh.clear()
	_unseen.clear()
	_met.clear()
	_shown.clear()


func _on_added(node: Node) -> void:
	if node is GeometryInstance3D:
		_met.append(node)
		_fresh.append(node)


func _before_draw() -> void:
	var waiting := _fresh + _unseen
	_unseen.clear()
	for node: Variant in waiting:
		if not is_instance_valid(node) or not (node as Node).is_inside_tree():
			continue
		var geometry := node as GeometryInstance3D
		if not geometry.is_visible_in_tree():
			_unseen.append(geometry)
			continue
		var look := _look_of(geometry)
		if _shown.has(look):
			continue
		if not _held.has(look):
			_held[look] = []
		_held[look].append(geometry)
		RenderingServer.instance_set_visible(geometry.get_instance(), false)
	_fresh.clear()
	_dealt = mini(_pace, _held.size())
	for look: String in _held.keys().slice(0, _dealt):
		_lend(_held[look][0])
		_reveal(look)
		_held.erase(look)
		_shown[look] = true
	_drawing_since = Time.get_ticks_usec()


## What stands behind the player or too far to be drawn would be built when they turn to it. One of every look is drawn wherever it is.
func _lend(node: Variant) -> void:
	if not is_instance_valid(node) or not (node as Node).is_inside_tree():
		return
	var geometry := node as GeometryInstance3D
	RenderingServer.instance_set_extra_visibility_margin(geometry.get_instance(), 16384.0)
	RenderingServer.instance_geometry_set_visibility_range(geometry.get_instance(), 0.0, 0.0, 0.0, 0.0, RenderingServer.VISIBILITY_RANGE_FADE_DISABLED)
	_lent.append(geometry)


func _take_back() -> void:
	for geometry: Variant in _lent:
		if is_instance_valid(geometry):
			var node := geometry as GeometryInstance3D
			RenderingServer.instance_set_extra_visibility_margin(node.get_instance(), node.extra_cull_margin)
			RenderingServer.instance_geometry_set_visibility_range(node.get_instance(), node.visibility_range_begin, node.visibility_range_end,
				node.visibility_range_begin_margin, node.visibility_range_end_margin, node.visibility_range_fade_mode as RenderingServer.VisibilityRangeFadeMode)
	_lent.clear()


func _after_draw() -> void:
	_take_back()
	if _dealt > 0:
		var took := (Time.get_ticks_usec() - _drawing_since) / 1000.0
		_pace = clampi(int(FRAME_MS * _dealt / maxf(took, 1.0)), 1, mini(_pace * 2, MOST))


func _reveal(look: String) -> void:
	for node: Variant in _held[look]:
		if is_instance_valid(node) and (node as Node).is_inside_tree():
			var geometry := node as GeometryInstance3D
			RenderingServer.instance_set_visible(geometry.get_instance(), geometry.is_visible_in_tree())


## What decides which shader programs a node needs: its kind, and for each of its materials the shader or the switches that generate one.
func _look_of(node: GeometryInstance3D) -> String:
	var parts: PackedStringArray = [node.get_class(), str(node.cast_shadow)]
	var materials: Array[Material] = [node.material_override, node.material_overlay]
	var mesh: Mesh = null
	if node is MeshInstance3D:
		mesh = (node as MeshInstance3D).mesh
	elif node is MultiMeshInstance3D and (node as MultiMeshInstance3D).multimesh != null:
		mesh = (node as MultiMeshInstance3D).multimesh.mesh
	elif node is GPUParticles3D:
		mesh = (node as GPUParticles3D).draw_pass_1
	elif node is CPUParticles3D:
		mesh = (node as CPUParticles3D).mesh
	if mesh != null and node.material_override == null:
		for surface in mesh.get_surface_count():
			var own: Material = (node as MeshInstance3D).get_surface_override_material(surface) if node is MeshInstance3D else null
			materials.append(own if own != null else mesh.surface_get_material(surface))
	for material in materials:
		while material != null:
			parts.append(_program_of(material))
			material = material.next_pass
	return "|".join(parts)


func _program_of(material: Material) -> String:
	if material is ShaderMaterial:
		var shader := (material as ShaderMaterial).shader
		return str(shader.get_instance_id()) if shader != null else "none"
	var plain := material as BaseMaterial3D
	if plain == null:
		return material.get_class()
	return str([plain.transparency, plain.shading_mode, plain.blend_mode, plain.cull_mode, plain.depth_draw_mode, plain.diffuse_mode,
		plain.specular_mode, plain.billboard_mode, plain.texture_filter, plain.normal_enabled, plain.emission_enabled, plain.rim_enabled,
		plain.clearcoat_enabled, plain.ao_enabled, plain.uv1_triplanar, plain.vertex_color_use_as_albedo, plain.no_depth_test,
		plain.disable_receive_shadows, plain.proximity_fade_enabled, plain.distance_fade_mode, plain.detail_enabled, plain.grow])
