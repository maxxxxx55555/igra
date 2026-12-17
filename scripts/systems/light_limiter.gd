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
var active_streetlights: Array[SpotLight3D] = []
var _timer := 0.0
var _cursor := 0
var _eye := Vector3.ZERO
var _mobile := true
# Keep survey capacity across slices and ticks. Only visible entries need
# retiring; a district-sized append/clear cycle would keep reallocating.
class VisibleSet extends RefCounted:
	var slots: Array[Light3D] = []
	var count := 0

	func append(light: Light3D) -> void:
		if light.visible:
			slots[count] = light
			count += 1

var lit := VisibleSet.new()
var _reserved := 0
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
	_local.resize(MAX_VISIBLE)
	_distances.resize(MAX_VISIBLE)
	get_tree().node_added.connect(_on_node_added)
	EventBus.district_stage_changed.connect(_on_stage)
	EventBus.settings_changed.connect(_on_setting)

func _exit_tree() -> void:
	if is_inside_tree():
		get_tree().node_added.disconnect(_on_node_added)
	if is_instance_valid(EventBus) and EventBus.district_stage_changed.is_connected(_on_stage):
		EventBus.district_stage_changed.disconnect(_on_stage)
	if is_instance_valid(EventBus) and EventBus.settings_changed.is_connected(_on_setting):
		EventBus.settings_changed.disconnect(_on_setting)
	for light in _lights:
		var retire := _retire.bind(light)
		if light.tree_exiting.is_connected(retire):
			light.tree_exiting.disconnect(retire)
		if is_instance_valid(light) and light.visibility_changed.is_connected(_schedule):
			light.visibility_changed.disconnect(_schedule)
			if _hidden.has(light.get_instance_id()):
				light.visible = true
	_lights.clear()
	_hidden.clear()
	lit.slots.clear()
	active_streetlights.clear()
	_local.clear()
	_distances.clear()

func _on_node_added(node: Node) -> void:
	if node is Light3D:
		node.add_to_group(GROUP)
		if node is OmniLight3D:
			node.add_to_group(&"omni_lights")
		_lights.append(node)
		if lit.slots.size() < _lights.size():
			lit.slots.resize(maxi(16, _lights.size() * 2))
		node.tree_exiting.connect(_retire.bind(node), CONNECT_ONE_SHOT)
		node.visibility_changed.connect(_schedule)
		_schedule()

func _retire(light: Light3D) -> void:
	_lights.erase(light)
	if light.visibility_changed.is_connected(_schedule):
		light.visibility_changed.disconnect(_schedule)
	if _hidden.erase(light.get_instance_id()):
		light.visible = true
	_sync_lamp(light)
	if light is SpotLight3D:
		active_streetlights.erase(light)
	# Discard the entire partial survey BEFORE Godot releases the node.
	_cursor = 0
	_count = 0
	lit.count = 0
	if light == _shadow_lamp:
		_shadow_lamp = null
	_schedule()


func _sync_lamp(light: Light3D) -> void:
	var lamp := light.get_parent()
	if lamp != null and lamp.is_in_group(&"streetlights") and lamp.has_method(&"sync_process_state"):
		lamp.call(&"sync_process_state")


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
		lit.count = 0
		_reserved = 0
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
			if light.is_visible_in_tree() and light.light_energy > LIT_MIN:
				_reserved += 1
			continue
		if not light.is_visible_in_tree():
			if not _hidden.has(light.get_instance_id()):
				continue
			var parent := light.get_parent_node_3d()
			if parent != null and not parent.is_visible_in_tree():
				continue
		if light.light_energy > LIT_MIN:
			lit.append(light)
		else:
			_hide(light)
			continue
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

# Stable bounded top-k. A category winner may already be in the shortlist;
# move that entry to its priority position instead of using a second slot.
func _offer(light: Light3D, distance: float) -> void:
	if _count == MAX_VISIBLE and distance >= _distances[MAX_VISIBLE - 1]:
		return
	var i := mini(_count, MAX_VISIBLE - 1)
	var existing := -1
	if distance == -2.0 or distance == -1.0:
		for j in _count:
			if _local[j] == light:
				existing = j
				break
	if existing >= 0 and existing < _count:
		i = existing
	else:
		_count = mini(_count + 1, MAX_VISIBLE)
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
	var reserved := _reserved
	var winners := clampi(MAX_VISIBLE - reserved, 0, _count)
	# Retire displaced lights before promoting winners. Never search unused
	# scratch entries: a removed light may outlive a sliced survey.
	for j in lit.count:
		var light := lit.slots[j]
		var i := _rank(light)
		if i < MAX_VISIBLE - reserved:
			if light.light_energy > LIT_MIN:
				continue
		_hide(light)
	var published := 0
	var ultra_lamp: Light3D
	for i in winners:
		var light := _local[i]
		if light.is_queued_for_deletion() or light.light_energy <= LIT_MIN:
			continue
		if not _mobile and light == _street and int(SettingsManager.get_setting("shadows", 2)) >= 2:
			ultra_lamp = light
		if not light.visible:
			if _hidden.erase(light.get_instance_id()):
				light.visible = true
				_sync_lamp(light)
		else:
			_hidden.erase(light.get_instance_id())
		if light is SpotLight3D and light.get_parent().is_in_group(&"streetlights"):
			if published == active_streetlights.size():
				active_streetlights.append(light)
			else:
				active_streetlights[published] = light
			published += 1
	if published != active_streetlights.size():
		active_streetlights.resize(published)
	if ultra_lamp != _shadow_lamp:
		if is_instance_valid(_shadow_lamp):
			_shadow_lamp.shadow_enabled = false
		_shadow_lamp = ultra_lamp
		if ultra_lamp != null:
			ShadowAndRestorationRig.configure_mobile_shadows(null, null, ultra_lamp)

func _rank(light: Light3D) -> int:
	for i in _count:
		if _local[i] == light:
			return i
	return MAX_VISIBLE

func _hide(light: Light3D) -> void:
	if light.visible:
		light.visible = false
		_hidden[light.get_instance_id()] = true
		_sync_lamp(light)
