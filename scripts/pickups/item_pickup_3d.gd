extends Area3D
class_name ItemPickup3D
## Подбираемый предмет в 3D-мире.
##
## Здесь было три ошибки, из-за которых предмет нельзя было поднять:
## 1) get_node_or_null("InventoryManager") — без ведущего "/root/" от Area3D
##    это искало дочерний узел и всегда возвращало null;
## 2) tween по "modulate" — у Area3D такого свойства нет, анимация исчезновения
##    приводила к ошибке вместо эффекта;
## 3) сама сцена состояла из одного Area3D без коллайдера и меша: предмет был
##    невидим и физически не существовал.
##
## C1-C3 (v1.0.0-ship): the item lies on the ground and looks like what it is (scripts/art/pickup_meshes.gd dresses the
## mesh; the scene holds none, and no light: a district holds a dozen of these, and a real light each was a dozen lights).

@export var item_id: StringName = &""
@export var amount: int = 1

const _Meshes := preload("res://scripts/art/pickup_meshes.gd")

var _picked_up: bool = false
var _pickup_tween: Tween
## Where this pickup sits in its district's loot list (DistrictLoot): taken keys are not spawned again, the rest are.
var loot_key: String = ""

const _PICKUP_GENERIC := preload("res://assets/audio/sfx/interact/loot_pickup_generic.ogg")
const _PICKUP_RARE := preload("res://assets/audio/sfx/interact/loot_pickup_rare.ogg")

func _ready() -> void:
	# WAVE 6 P4: nothing ever added pickups to this group, so _game_test_3d.gd's own check read an always-empty group
	# (no map shows pickups: the owner's map rules of 2026-11-05).
	add_to_group("pickups")
	body_entered.connect(_on_body_entered)
	monitorable = true
	monitoring = true
	if item_id != &"":
		_dress()

func _dress() -> void:
	var piece := get_node_or_null("MeshInstance3D") as MeshInstance3D
	if piece != null:
		_Meshes.dress(self, piece, item_id)

func _on_body_entered(body: Node) -> void:
	if _picked_up:
		return
	if not body.is_in_group("player"):
		return
	var inventory := get_tree().root.get_node_or_null("/root/InventoryManager")
	if inventory == null or not inventory.has_method("try_add"):
		return
	if not inventory.try_add(item_id, amount):
		# Рюкзак перегружен — предмет остаётся лежать, уведомление шлёт инвентарь.
		if not EventBus.inventory_changed.is_connected(_on_room_made):
			EventBus.inventory_changed.connect(_on_room_made, CONNECT_DEFERRED | CONNECT_ONE_SHOT)
		return
	_picked_up = true
	if loot_key != "":
		ProgressTracker.mark_loot_taken(loot_key)
	set_deferred("monitoring", false)
	var data := ItemDatabase.get_item(item_id)
	if data != null:
		UIManager.fly_pickup_icon(global_position, data.icon)
	var rare: bool = data != null and int(data.rarity) >= 2
	AudioManager.play_sound_3d(_PICKUP_RARE if rare else _PICKUP_GENERIC, global_position, -6.0, &"UI")

	# Сигнал item_picked_up уже отправлен внутри InventoryManager.try_add(),
	# который сам же занимается и сетевой синхронизацией инвентаря.
	# Раньше здесь было rpc_id(1, "_server_pickup", ...): по умолчанию
	# multiplayer_peer — это OfflineMultiplayerPeer с id = 1, поэтому
	# has_multiplayer_peer() истинно и в одиночной игре, а вызов уходил
	# самому себе -> "RPC '_server_pickup' on yourself is not allowed".
	# Ветка else дублировала сигнал, из-за чего звук подбора и счётчики
	# квестов срабатывали дважды.

	# Всплываем и гаснем: масштаб вместо несуществующего modulate.
	if not is_inside_tree():
		queue_free()
		return
	_pickup_tween = create_tween().set_parallel(true)
	_pickup_tween.tween_property(self, "global_position:y", global_position.y + 0.6, 0.28)
	_pickup_tween.tween_property(self, "scale", Vector3(0.05, 0.05, 0.05), 0.28)
	_pickup_tween.chain().tween_callback(queue_free)


## The bag changed while the player may still be standing here: try again without stepping off.
func _on_room_made() -> void:
	if not is_inside_tree() or not monitoring:
		return
	for body: Node3D in get_overlapping_bodies():
		_on_body_entered(body)


func _exit_tree() -> void:
	if is_instance_valid(_pickup_tween):
		_pickup_tween.kill()
	_pickup_tween = null
	# A consumed pickup detached during its animation must never be reused.
	if _picked_up and not is_queued_for_deletion():
		queue_free()


func set_item(item: StringName, qty: int) -> void:
	item_id = item
	amount = qty
	_dress()
