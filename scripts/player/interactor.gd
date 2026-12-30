extends Node
class_name Interactor
signal target_changed(target: Node, prompt_key: String)
signal interaction_succeeded(target: Node, action: StringName)
## Наведение на объекты и клавиша «Взаимодействовать».
##
## Это самый крупный из недостающих кусков игры. В проекте есть готовые
## интерактивные объекты — рубильник района (power_switch.gd), генератор
## обучения, тайники, двери, осматриваемые предметы: у всех написан метод
## interact(). Но вызвать его было некому.
##
## Единственный живой контроллер игрока (player_3d.gd) на клавишу interact
## делал ровно две вещи: _try_inspect() по группе "inspectable" и вход в
## укрытие. Группу "interactable" не опрашивал никто, InputService.
## interact_requested слушал только puzzle_3d — сцена, которая ни в одном
## районе не стоит. Итог: рубильники в 11 районах были декорацией, район
## нельзя было запитать, а значит и пройти игру.
##
## Здесь один узел на игрока, который:
##   1) каждый кадр ищет ближайшую доступную цель перед игроком;
##   2) показывает подсказку в HUD через player_interact_available;
##   3) по нажатию вызывает interact() у цели, подстраиваясь под обе
##      сигнатуры, встречающиеся в проекте — interact() и interact(player).

## Дальше этого объекты не подхватываются.
const REACH: float = 3.2
const TOUCH_REACH: float = 4.0
const TOUCH_AIM_DOT: float = 0.25
## Косинус половинного угла обзора: цель должна быть примерно перед игроком.
## 0.35 ≈ 110° — достаточно щадяще для тача, где прицелиться точно трудно.
const AIM_DOT: float = 0.35
## Опрос списка целей — 10 раз в секунду; каждый кадр это лишняя работа
## на мобильном GPU, а на глаз разницы нет.
const SCAN_INTERVAL: float = 0.066
const TOUCH_SCAN_INTERVAL := 0.05
var _ray := PhysicsRayQueryParameters3D.new()
var _ray_owner := RID()

const POWER_SWITCH := preload("res://scripts/world/power_switch.gd")
const EdgeHighlight := preload("res://scripts/effects/edge_highlight.gd")
var _edge: EdgeHighlight
var _next_acquire_ms := 0

var _player: Node3D = null
var _aim: Node3D = null
var _target: Node = null
const INTERACT_DEBOUNCE_MSEC := 180
var _last_interact_msec := -INTERACT_DEBOUNCE_MSEC
var _scan_timer: float = 0.0
var _last_available: bool = false

func setup(player: Node3D, aim_source: Node3D = null) -> void:
	_player = player
	_aim = aim_source if aim_source != null else player

func _enter_tree() -> void:
	InputService.interact_requested.connect(_on_interact_requested)
	EventBus.district_entered.connect(_on_district_entered)
	LocalizationManager.language_changed.connect(refresh_prompt_locale)

func _exit_tree() -> void:
	InputService.interact_requested.disconnect(_on_interact_requested)
	EventBus.district_entered.disconnect(_on_district_entered)
	if LocalizationManager.language_changed.is_connected(refresh_prompt_locale):
		LocalizationManager.language_changed.disconnect(refresh_prompt_locale)
	_clear_target()

func _on_district_entered(_district: StringName) -> void:
	_clear_target()
	_scan_timer = 0.0

func _release_target() -> void:
	if is_instance_valid(_target) and _target.tree_exiting.is_connected(_clear_target):
		_target.tree_exiting.disconnect(_clear_target)
	_target = null
	if is_instance_valid(_edge):
		_edge.clear()

func _clear_target() -> void:
	_release_target()
	if _last_available:
		_last_available = false
		EventBus.player_interact_available.emit(false)

func _ready() -> void:
	name = "Interactor"
	if _player == null:
		_player = get_parent() as Node3D
	if _aim == null:
		_aim = _player
	_edge = EdgeHighlight.new()
	_edge.player = _player
	add_child(_edge)

func _process(delta: float) -> void:
	_scan_timer -= delta
	if _scan_timer > 0.0:
		return
	_scan_timer = TOUCH_SCAN_INTERVAL if InputService.is_touch_device() else SCAN_INTERVAL
	_refresh_target()

## Текущая цель — то, что вызовется по нажатию. null, если ничего рядом.
func current_target() -> Node:
	if not is_instance_valid(_target) or not _target.is_inside_tree() or _target.is_queued_for_deletion():
		return null
	return _target

func _refresh_target(force_prompt: bool = false) -> void:
	var found := _find_best()
	var changed := found != _target
	if changed:
		_release_target()
		if is_instance_valid(found) and found.is_inside_tree() and not found.is_queued_for_deletion():
			_target = found
			_target.tree_exiting.connect(_clear_target)
	_refresh_focus()
	var available := current_target() != null
	if available != _last_available:
		_last_available = available
		EventBus.player_interact_available.emit(available)
	if available and (changed or force_prompt) and current_target() != null:
		EventBus.interact_prompt_changed.emit(_prompt_for(_target))

func refresh_prompt_locale(_lang: String = "") -> void:
	if current_target() != null:
		_refresh_target(true)

func _refresh_focus() -> void:
	if not is_instance_valid(_edge) or not is_instance_valid(_player) or not _player.get("gameplay_active") or UIManager.is_hud_blocked():
		if is_instance_valid(_edge):
			_edge.focus(null)
		return
	# Do not narrow touch assist or change which action the prompt performs.
	var aimed := current_target() as Node3D
	if not _edge.direct(aimed):
		aimed = null
		# Overlap pickups (including on desktop) need a rim, not a use prompt.
		var best := REACH * REACH
		for node in get_tree().get_nodes_in_group(&"pickups"):
			var pickup := node as Node3D
			if pickup == null or (pickup is ItemPickup3D and (pickup.item_id == &"" or pickup._picked_up)):
				continue
			var distance := pickup.global_position.distance_squared_to(_player.global_position)
			if distance < best and _edge.direct(pickup) and _has_clear_ray(pickup):
				aimed = pickup
				best = distance
	var acquired := aimed != null and aimed != _edge._focus
	_edge.focus(aimed)
	if acquired and Time.get_ticks_msec() >= _next_acquire_ms and _player.has_method("_pulse"):
		_next_acquire_ms = Time.get_ticks_msec() + 750
		_player.call("_pulse", 7)


func _find_best(touch: bool = InputService.is_touch_device()) -> Node:
	if not is_inside_tree() or not is_instance_valid(_player) or not _player.is_inside_tree():
		return null
	if not _player.get("gameplay_active"):
		return null
	# Leaving the occupied shelter wins even if a closer pickup appears.
	var shelter := _player.get("_hiding_spot") as Node3D if "_hiding_spot" in _player else null
	if is_instance_valid(shelter) and shelter.is_inside_tree() and not shelter.is_queued_for_deletion():
		return shelter
	var origin: Vector3 = _player.global_position
	var forward: Vector3 = -(_aim.global_transform.basis.z) if is_instance_valid(_aim) else Vector3.FORWARD
	forward.y = 0.0
	if forward.length_squared() > 0.0001:
		forward = forward.normalized()

	var best: Node = null
	var best_score: float = -1.0
	var candidates := get_tree().get_nodes_in_group("interactable")
	if touch:
		for pickup in get_tree().get_nodes_in_group("pickups"):
			if pickup is ItemPickup3D and pickup.item_id != &"" and not pickup._picked_up and pickup.is_visible_in_tree():
				candidates.append(pickup)
	for node in candidates:
		if not is_instance_valid(node) or not (node is Node3D):
			continue
		var n3: Node3D = node as Node3D
		var to: Vector3 = n3.global_position - origin
		var dist_sq := to.length_squared()
		if dist_sq > TOUCH_REACH * TOUCH_REACH or node.is_queued_for_deletion():
			continue
		var loose := node is ItemPickup3D
		var assist: bool = touch and (loose or node is POWER_SWITCH or (node is Wave2Interactable and (node.kind == &"relay" or node.kind == &"fusebox")))
		var reach := TOUCH_REACH if assist else REACH
		if dist_sq > reach * reach:
			continue
		if not loose and (not node.has_method("interact") or not _is_available(node)):
			continue
		var flat: Vector3 = Vector3(to.x, 0.0, to.z)
		var dot: float = 1.0
		if flat.length_squared() > 0.0001 and forward.length_squared() > 0.0001:
			dot = forward.dot(flat.normalized())
			if dot < (TOUCH_AIM_DOT if assist else AIM_DOT):
				continue
		# Ближе и прямее по курсу — выше приоритет.
		var score := dot * 2.0 - sqrt(dist_sq) / reach - (0.25 if loose else 0.0)
		# Avoid flickering between two adjacent pickups during small finger drift.
		if assist and node == _target:
			score += 0.07
		if score > best_score and _has_clear_ray(n3):
			best_score = score
			best = node
	return best

## Объект может временно не принимать взаимодействие: занятое укрытие,
## уже решённый пазл, запертый рубильник.
func _is_available(node: Node) -> bool:
	if node.has_method("can_interact"):
		return bool(node.call("can_interact"))
	if node.has_method("can_enter"):
		return bool(node.call("can_enter"))
	if node.get("locked") == true:
		return false
	if node.get("solved") == true:
		return false
	if node.get("completed") == true:
		return false
	return true

func _prompt_for(node: Node) -> String:
	if node == null:
		return ""
	if node.has_method("interact_prompt"):
		return String(node.call("interact_prompt"))
	if node.has_method("get_prompt"):
		return String(node.call("get_prompt"))
	return LocalizationManager.t("PROMPT_INTERACT")

func can_reach(target: Node3D) -> bool:
	return is_instance_valid(_player) and _player.is_inside_tree() and not _player.is_queued_for_deletion() \
		and is_instance_valid(target) and target.is_inside_tree() and not target.is_queued_for_deletion() \
		and _player.global_position.distance_squared_to(target.global_position) <= TOUCH_REACH * TOUCH_REACH \
		and _has_clear_ray(target)


func _has_clear_ray(target: Node3D) -> bool:
	if not is_instance_valid(_player) or not _player.is_inside_tree() or not target.is_inside_tree() or target.get_world_3d() != _player.get_world_3d():
		return false
	var origin := _player.global_position + Vector3.UP * 0.7
	var end := target.global_position + Vector3.UP * 0.15
	if origin.distance_squared_to(end) < 0.00001:
		return true
	var owner_rid := (_player as CollisionObject3D).get_rid() if _player is CollisionObject3D else RID()
	if owner_rid != _ray_owner:
		_ray_owner = owner_rid
		var excluded: Array[RID] = []
		if owner_rid.is_valid():
			excluded.append(owner_rid)
		_ray.exclude = excluded
	_ray.from = origin
	_ray.to = end
	_ray.collision_mask = 1
	_ray.hit_from_inside = true
	var hit := _player.get_world_3d().direct_space_state.intersect_ray(_ray)
	var collider: Node = hit.get("collider")
	return hit.is_empty() or (is_instance_valid(collider) and (collider == target or target.is_ancestor_of(collider)))

func _on_interact_requested() -> void:
	# behind an open screen (the workbench, the map, the codex) the key belongs to that screen: it toggled the generator and replayed the bench
	if not is_inside_tree() or get_tree().paused or UIManager.is_hud_blocked():
		return
	var now := Time.get_ticks_msec()
	if now - _last_interact_msec < INTERACT_DEBOUNCE_MSEC:
		return
	var current := _find_best()
	# A manually supplied prompt can exist outside the scanner. Never reuse a
	# world target after losing line of sight, even within one scan interval.
	if current == null and is_instance_valid(_target) and _target is Node3D and _target.is_inside_tree() and not _target.is_queued_for_deletion():
		if not _target.is_in_group("interactable") and not _target.is_in_group("pickups") and _is_available(_target):
			current = _target
	if current == null:
		return
	if is_instance_valid(_target) and current != _target and not _target.is_queued_for_deletion():
		# Never activate a different door/switch than the displayed prompt.
		# Realign the prompt immediately instead of ignoring a full poll interval.
		_refresh_target()
		return
	_last_interact_msec = now
	_invoke(current)
	if is_instance_valid(_player) and _player.has_method("_pulse"):
		# Existing pickup/repair feedback wins via the player's pulse limiter.
		_player.call("_pulse", 12)
	# Цель могла исчезнуть (queue_free) или перестать быть доступной.
	# Same node can now mean "leave" rather than "hide", or a new
	# repair stage. Refresh the label once, not again next render tick.
	_scan_timer = TOUCH_SCAN_INTERVAL if InputService.is_touch_device() else SCAN_INTERVAL
	_refresh_target.call_deferred(true)

## В проекте сосуществуют две сигнатуры: interact() и interact(player).
## Единый вызов избавляет от «Invalid call. Nonexistent function» в рантайме.
func _invoke(node: Node) -> void:
	if node is ItemPickup3D:
		# Share the overlap transaction, including capacity and save tracking.
		var before_free := node.is_queued_for_deletion()
		var before_inside := node.is_inside_tree()
		var before_count := InventoryManager.slots.size()
		node._on_body_entered(_player)
		var took: bool = (not before_free and node.is_queued_for_deletion()) or (before_inside and not node.is_inside_tree()) or not bool(node.get("visible")) or InventoryManager.slots.size() != before_count
		if took:
			interaction_succeeded.emit(node, &"pickup")
		return
	if not node.has_method("interact"):
		return
	var target_name := String(node.name)
	var arg_count := _interact_arg_count(node)
	var ret: Variant = null
	if arg_count >= 1:
		ret = node.call("interact", _player)
	else:
		ret = node.call("interact")
	# Only a target that says it did something counts: a press that lacked a part, fuel or room in the pack teaches nothing.
	if ret is bool and ret:
		EventBus.interaction_done.emit(target_name)
		interaction_succeeded.emit(node, &"interact")

func _interact_arg_count(node: Node) -> int:
	for m in node.get_method_list():
		if String(m.get("name", "")) == "interact":
			var args: Array = m.get("args", [])
			return args.size()
	return 0
