extends Node
## One shared budget: the player's beam, the sun, then the nearest local lights.
## Lamp glass stays emissive when a lamp loses its dynamic slot.
const MAX_VISIBLE: int = 3
const CHECK_INTERVAL: float = 0.12
const GROUP := &"budgeted_world_lights"
const LIT_MIN := 0.001

# Visibility and stage changes rebalance immediately. While walking, survey
# one quarter of the registry per frame and publish only a complete ranking.
const SLICES := 4
const ULTRA_VISIBLE := 4
var active_streetlights: Array[SpotLight3D] = []
var _timer := 0.0
var _cursor := 0
var _eye := Vector3.ZERO
var _mobile := true
var _visible: Array[Light3D] = []
var _beams: Array[SpotLight3D] = []
var _street: SpotLight3D
var _interior: Light3D
var _street_dist := INF
var _interior_dist := INF
var _count := 0
var _lights: Array[Light3D] = []
var _hidden: Dictionary = {}  # Only restore lights hidden by this limiter.
var _local: Array[Light3D] = []
var _distances := PackedFloat32Array()
var _updating := false
var _pending := false
var _shadow_lamp: Light3D

func _ready() -> void:
	_local.resize(ULTRA_VISIBLE)
	_distances.resize(ULTRA_VISIBLE)
	get_tree().node_added.connect(_on_node_added)
	get_tree().node_removed.connect(_on_node_removed)
	EventBus.district_stage_changed.connect(_on_stage)
	EventBus.settings_changed.connect(_on_setting)

func _exit_tree() -> void:
	if is_inside_tree():
		get_tree().node_added.disconnect(_on_node_added)
		get_tree().node_removed.disconnect(_on_node_removed)
	if is_instance_valid(EventBus) and EventBus.district_stage_changed.is_connected(_on_stage):
		EventBus.district_stage_changed.disconnect(_on_stage)
	if is_instance_valid(EventBus) and EventBus.settings_changed.is_connected(_on_setting):
		EventBus.settings_changed.disconnect(_on_setting)
	for light in _lights:
		if is_instance_valid(light) and light.visibility_changed.is_connected(_schedule):
			light.visibility_changed.disconnect(_schedule)
			if _hidden.has(light.get_instance_id()):
				light.visible = true
	_lights.clear()
	_hidden.clear()
	_visible.clear()
	_beams.clear()
	active_streetlights.clear()
	_local.clear()
	_distances.clear()

func _on_node_added(node: Node) -> void:
	if node is Light3D:
		node.add_to_group(GROUP)
		if node is OmniLight3D:
			node.add_to_group(&"omni_lights")
		_lights.append(node)
		node.visibility_changed.connect(_schedule)
		_schedule()

func _on_node_removed(node: Node) -> void:
	if node is Light3D:
		_lights.erase(node)
		if node.visibility_changed.is_connected(_schedule):
			node.visibility_changed.disconnect(_schedule)
		if _hidden.erase(node.get_instance_id()):
			node.visible = true
		if node is SpotLight3D:
			active_streetlights.erase(node)
		_schedule()

func _on_stage(_id: StringName, _stage: int) -> void:
	_schedule()

func _on_setting(key: String, _value: Variant) -> void:
	if key == "graphics_tier":
		_schedule()

func _schedule() -> void:
	# A whole district can enter, or all lamps be restored, in one frame.
	if not _updating and not _pending:
		_pending = true
		_flush.call_deferred()

func _flush() -> void:
	if _pending and is_inside_tree():
		_update_lights()

func _process(delta: float) -> void:
	_timer -= delta
	if _pending:
		_update_lights()
	elif _cursor > 0 or _timer <= 0.0:
		_survey(ceili(float(_lights.size()) / SLICES))

func _update_lights() -> void:
	_pending = false
	_cursor = 0
	_survey(_lights.size())

func _survey(limit: int) -> void:
	if _cursor == 0:
		_timer = CHECK_INTERVAL
		var camera := get_viewport().get_camera_3d()
		if camera == null:
			active_streetlights.clear()
			return
		_eye = camera.global_position
		_mobile = int(SettingsManager.get_setting("graphics_tier", 2)) <= 2
		_count = 0
		_visible.clear()
		_beams.clear()
		_street = null
		_interior = null
		_street_dist = INF
		_interior_dist = INF
	_updating = true
	var player := GameManager.player
	var end := mini(_cursor + limit, _lights.size())
	while _cursor < end:
		var light := _lights[_cursor]
		_cursor += 1
		if not light.is_in_group(GROUP) or light.is_queued_for_deletion():
			continue
		if light is SpotLight3D and is_instance_valid(player) and player.is_ancestor_of(light):
			_beams.append(light)
			continue
		if not light.is_visible_in_tree():
			if not _hidden.has(light.get_instance_id()):
				continue
			var parent := light.get_parent_node_3d()
			if parent != null and not parent.is_visible_in_tree():
				continue
		if light.light_energy <= LIT_MIN:
			_hide(light)
			continue
		if light.visible:
			_visible.append(light)
		if _mobile and not light is DirectionalLight3D and light.shadow_enabled:
			light.shadow_enabled = false
		var distance := light.global_position.distance_squared_to(_eye)
		if light is DirectionalLight3D:
			distance = -3.0
		elif light is SpotLight3D and light.get_parent().is_in_group(&"streetlights"):
			if distance < _street_dist:
				_street = light
				_street_dist = distance
		elif light.is_in_group(&"interior_fixtures") and distance < _interior_dist:
			_interior = light
			_interior_dist = distance
		_offer(light, distance)
	if _cursor >= _lights.size():
		_cursor = 0
		_commit_lights()
	_updating = false

# Stable top four. A category winner may already be in the shortlist;
# move that entry to its priority position instead of using a second slot.
func _offer(light: Light3D, distance: float) -> void:
	if _count == ULTRA_VISIBLE and distance >= _distances[ULTRA_VISIBLE - 1]:
		return
	var i := mini(_count, ULTRA_VISIBLE - 1)
	var existing := _local.find(light) if distance == -2.0 or distance == -1.0 else -1
	if existing >= 0 and existing < _count:
		i = existing
	else:
		_count = mini(_count + 1, ULTRA_VISIBLE)
	while i > 0 and distance < _distances[i - 1]:
		_distances[i] = _distances[i - 1]
		_local[i] = _local[i - 1]
		i -= 1
	_distances[i] = distance
	_local[i] = light

func _commit_lights() -> void:
	if _street != null:
		_offer(_street, -2.0)
	if _interior != null:
		_offer(_interior, -1.0)
	var slots := MAX_VISIBLE if _mobile else ULTRA_VISIBLE
	for beam in _beams:
		if beam.is_visible_in_tree() and beam.light_energy > LIT_MIN:
			slots -= 1
	var winners := clampi(slots, 0, _count)
	# Retire displaced lights before showing a new winner. The periodic
	# path only touches previously visible nodes and the four finalists.
	for light in _visible:
		var rank := _local.find(light)
		if rank < 0 or rank >= winners or light.light_energy <= LIT_MIN:
			_hide(light)
	active_streetlights.clear()
	var ultra_lamp: Light3D
	for i in winners:
		var light := _local[i]
		if light.is_queued_for_deletion() or light.light_energy <= LIT_MIN:
			continue
		if not _mobile and light == _street and int(SettingsManager.get_setting("shadows", 2)) >= 2:
			ultra_lamp = light
		if _hidden.erase(light.get_instance_id()):
			light.visible = true
		if light is SpotLight3D and light.get_parent().is_in_group(&"streetlights"):
			active_streetlights.append(light)
	if ultra_lamp != _shadow_lamp:
		if is_instance_valid(_shadow_lamp):
			_shadow_lamp.shadow_enabled = false
		_shadow_lamp = ultra_lamp
		if ultra_lamp != null:
			ShadowAndRestorationRig.configure_mobile_shadows(null, null, ultra_lamp)

func _hide(light: Light3D) -> void:
	if light.visible:
		light.visible = false
		_hidden[light.get_instance_id()] = true
