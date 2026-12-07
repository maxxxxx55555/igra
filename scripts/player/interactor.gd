extends Node
class_name Interactor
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
## Косинус половинного угла обзора: цель должна быть примерно перед игроком.
## 0.35 ≈ 110° — достаточно щадяще для тача, где прицелиться точно трудно.
const AIM_DOT: float = 0.35
## Опрос списка целей — 10 раз в секунду; каждый кадр это лишняя работа
## на мобильном GPU, а на глаз разницы нет.
const SCAN_INTERVAL: float = 0.1
const BUFFER_MSEC: int = 100
const AIM_GRACE_MSEC: int = 80

const EdgeHighlight := preload("res://scripts/effects/edge_highlight.gd")

var _player: Node3D = null
var _aim: Node3D = null
var _target: Node = null
const INTERACT_DEBOUNCE_MSEC := 180
var _last_interact_msec := -INTERACT_DEBOUNCE_MSEC
var _scan_timer: float = 0.0
var _last_available: bool = false
var _buffer_until: int = -1
var _target_seen_at: int = -1
var _ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()

func setup(player: Node3D, aim_source: Node3D = null) -> void:
	_player = player
	_aim = aim_source if aim_source != null else player

func _ready() -> void:
	name = "Interactor"
	if _player == null:
		_player = get_parent() as Node3D
	if _aim == null:
		_aim = _player
	_ray.collision_mask = 1
	if _player is CollisionObject3D:
		_ray.exclude = [(_player as CollisionObject3D).get_rid()]
	var edge: Node = EdgeHighlight.new()
	edge.player = _player
	add_child(edge)
	var isv := get_node_or_null("/root/InputService")
	if isv != null and isv.has_signal("interact_requested"):
		isv.interact_requested.connect(_on_interact_requested)

func _process(delta: float) -> void:
	if _buffer_until >= 0:
		var now: int = Time.get_ticks_msec()
		if now > _buffer_until or UIManager.is_hud_blocked():
			_buffer_until = -1
		else:
			_try_interact(now)
	_scan_timer -= AntiTunnelCollisionGuard.safe_delta(delta)
	if _scan_timer <= 0.0:
		_scan_timer = SCAN_INTERVAL
		_refresh_target()

func current_target() -> Node:
	return _target if is_instance_valid(_target) and not _target.is_queued_for_deletion() else null

func _refresh_target() -> void:
	var found: Node = _find_best()
	var available: bool = is_instance_valid(found)
	var changed: bool = found != _target
	_target = found
	if available:
		_target_seen_at = Time.get_ticks_msec()
	if available != _last_available:
		_last_available = available
		EventBus.player_interact_available.emit(available)
	if changed and available:
		EventBus.interact_prompt_changed.emit(_prompt_for(found))

func _find_best() -> Node:
	if _player == null or not is_instance_valid(_player):
		return null
	if not _player.get("gameplay_active"):
		return null
	var origin: Vector3 = _player.global_position
	var forward: Vector3 = -(_aim.global_transform.basis.z) if is_instance_valid(_aim) else Vector3.FORWARD
	forward.y = 0.0
	if forward.length_squared() > 0.0001:
		forward = forward.normalized()

	var best: Node = null
	var best_score: float = -1.0
	for node: Node in get_tree().get_nodes_in_group(&"interactable"):
		if not is_instance_valid(node) or not (node is Node3D):
			continue
		var n3: Node3D = node as Node3D
		var to: Vector3 = n3.global_position - origin
		var dist: float = to.length()
		if not is_finite(dist) or dist > REACH:
			continue
		if not node.has_method("interact") or node.is_queued_for_deletion() or not _is_available(node):
			continue
		var flat: Vector3 = Vector3(to.x, 0.0, to.z)
		var dot: float = 1.0
		if flat.length_squared() > 0.0001 and forward.length_squared() > 0.0001:
			dot = forward.dot(flat.normalized())
			if dot < AIM_DOT:
				continue
		# Ближе и прямее по курсу — выше приоритет.
		var score: float = dot * 2.0 - dist / REACH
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

func _has_clear_ray(target: Node3D) -> bool:
	if not is_instance_valid(_player) or not _player.is_inside_tree() or not target.is_inside_tree():
		return false
	var origin := _player.global_position + Vector3.UP * 0.7
	var end := target.global_position + Vector3.UP * 0.15
	if origin.distance_squared_to(end) < 0.00001:
		return true
	_ray.from = origin
	_ray.to = end
	var hit: Dictionary = _player.get_world_3d().direct_space_state.intersect_ray(_ray)
	var collider: Node = hit.get("collider") as Node
	return hit.is_empty() or (is_instance_valid(collider) and (collider == target or target.is_ancestor_of(collider)))

func _on_interact_requested() -> void:
	if UIManager.is_hud_blocked() or not is_instance_valid(_player) or not bool(_player.get(&"gameplay_active")):
		return
	var now: int = Time.get_ticks_msec()
	if now - _last_interact_msec < INTERACT_DEBOUNCE_MSEC:
		return
	_buffer_until = now + BUFFER_MSEC
	_try_interact(now)

func _try_interact(now: int) -> void:
	if not is_instance_valid(_player) or not bool(_player.get(&"gameplay_active")):
		_buffer_until = -1
		return
	var target: Node = _find_best()
	if target == null and now - _target_seen_at <= AIM_GRACE_MSEC:
		var previous: Node3D = current_target() as Node3D
		if is_instance_valid(previous) and _is_available(previous) and _has_clear_ray(previous) \
				and _player.global_position.distance_squared_to(previous.global_position) <= REACH * REACH:
			target = previous
	if not is_instance_valid(target):
		return
	_buffer_until = -1
	_last_interact_msec = now
	_scan_timer = 0.0
	_invoke(target)

## В проекте сосуществуют две сигнатуры: interact() и interact(player).
## Единый вызов избавляет от «Invalid call. Nonexistent function» в рантайме.
func _invoke(node: Node) -> void:
	if not is_instance_valid(node) or not node.has_method(&"interact") or node.is_queued_for_deletion():
		return
	var label: String = String(node.name)
	var arg_count: int = _interact_arg_count(node)
	if arg_count >= 1:
		node.call("interact", _player)
	else:
		node.call("interact")
	EventBus.interaction_done.emit(label)

func _interact_arg_count(node: Node) -> int:
	for m: Dictionary in node.get_method_list():
		if String(m.get("name", "")) == "interact":
			var args: Array = m.get("args", [])
			return args.size()
	return 0
