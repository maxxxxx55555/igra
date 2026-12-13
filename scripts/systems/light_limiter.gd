extends Node
## One shared budget: the player's beam, the sun, then the nearest local lights.
## Lamp glass stays emissive when a lamp loses its dynamic slot.
const MAX_VISIBLE: int = 3
const CHECK_INTERVAL: float = 0.12
const GROUP := &"budgeted_world_lights"
const LIT_MIN := 0.001

var _timer := 0.0
var _lights: Array[Light3D] = []
var _hidden: Dictionary = {}  # Only restore lights hidden by this limiter.
var _local: Array[Light3D] = []
var _distances := PackedFloat32Array()
var _updating := false
var _pending := false
var _shadow_lamp: Light3D

func _ready() -> void:
	get_tree().node_added.connect(_on_node_added)
	get_tree().node_removed.connect(_on_node_removed)
	EventBus.district_stage_changed.connect(_on_stage)

func _exit_tree() -> void:
	if is_inside_tree():
		get_tree().node_added.disconnect(_on_node_added)
		get_tree().node_removed.disconnect(_on_node_removed)
	if is_instance_valid(EventBus) and EventBus.district_stage_changed.is_connected(_on_stage):
		EventBus.district_stage_changed.disconnect(_on_stage)
	for light in _lights:
		if is_instance_valid(light) and light.visibility_changed.is_connected(_schedule):
			light.visibility_changed.disconnect(_schedule)
			if _hidden.has(light.get_instance_id()):
				light.visible = true
	_lights.clear()
	_hidden.clear()
	_local.clear()
	_distances.clear()

func _on_node_added(node: Node) -> void:
	if node is Light3D:
		node.add_to_group(GROUP)
		if node is OmniLight3D:
			node.add_to_group(&"omni_lights")
		_lights.append(node)
		_local.resize(_lights.size())
		_distances.resize(_lights.size())
		node.visibility_changed.connect(_schedule)
		_schedule()

func _on_node_removed(node: Node) -> void:
	if node is Light3D:
		_lights.erase(node)
		if node.visibility_changed.is_connected(_schedule):
			node.visibility_changed.disconnect(_schedule)
		if _hidden.erase(node.get_instance_id()):
			node.visible = true
		_timer = 0.0

func _on_stage(_id: StringName, _stage: int) -> void:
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
	if _timer <= 0.0 or _pending:
		_update_lights()

func _update_lights() -> void:
	_pending = false
	_timer = CHECK_INTERVAL
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	_updating = true
	var eye := camera.global_position
	var player := GameManager.player
	var reserved := 0
	var count := 0
	var street: Light3D
	var interior: Light3D
	var street_dist := INF
	var interior_dist := INF
	var mobile_budget := int(SettingsManager.get_setting("graphics_tier", 2)) <= 2
	for light in _lights:
		if not light.is_in_group(GROUP) or light.is_queued_for_deletion():
			continue
		if light is SpotLight3D and is_instance_valid(player) and player.is_ancestor_of(light):
			if light.is_visible_in_tree() and light.light_energy > LIT_MIN:
				reserved += 1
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
		if mobile_budget and not light is DirectionalLight3D and light.shadow_enabled:
			light.shadow_enabled = false
		var distance := light.global_position.distance_squared_to(eye)
		if light is DirectionalLight3D:
			distance = -3.0
		elif light is SpotLight3D and light.get_parent().is_in_group("streetlights"):
			if distance < street_dist:
				street = light
				street_dist = distance
		elif light.is_in_group("interior_fixtures") and distance < interior_dist:
			interior = light
			interior_dist = distance
		_local[count] = light
		_distances[count] = distance
		count += 1
	# Select at most three winners in preallocated storage, not an O(n log n)
	# sort with repeated global transform lookups. Ties resolve deterministically.
	for i in count:
		if _local[i] == street:
			_distances[i] = -2.0
		elif _local[i] == interior:
			_distances[i] = -1.0
	var ultra_lamp: Light3D
	for i in count:
		var light := _local[i]
		if i < (MAX_VISIBLE if mobile_budget else 4) - reserved:
			var best := i
			for j in range(i + 1, count):
				if _distances[j] < _distances[best]:
					best = j
			if best != i:
				light = _local[best]
				_local[best] = _local[i]
				_distances[best] = _distances[i]
			if not mobile_budget and light == street and int(SettingsManager.get_setting("shadows", 2)) >= 2:
				ultra_lamp = light
			if _hidden.erase(light.get_instance_id()):
				light.visible = true
		else:
			_hide(light)
		_local[i] = null
	if ultra_lamp != _shadow_lamp:
		if is_instance_valid(_shadow_lamp):
			_shadow_lamp.shadow_enabled = false
		_shadow_lamp = ultra_lamp
		if ultra_lamp != null:
			ShadowAndRestorationRig.configure_mobile_shadows(null, null, ultra_lamp)
	_updating = false

func _hide(light: Light3D) -> void:
	if light.visible:
		light.visible = false
		_hidden[light.get_instance_id()] = true
