extends Node3D
## Распределительный щит района — главный объект прогресса игры.
##
## Раньше здесь был один вызов PowerGrid.toggle_district(), то есть тумблер
## DARK <-> STREETS. Из-за этого район физически не мог дойти до стадии FULL,
## а от неё зависит вся игра: пререквизиты соседних районов (is_unlocked),
## победа (_check_victory), концовки и достижения. Игру нельзя было пройти
## в принципе — и это при том, что и босс, и экран победы, и пять концовок
## давно написаны.
##
## Теперь щит — то, чем он задуман в GDD §1.2: ремонт за найденные материалы,
## по одной стадии за раз.
##   DARK    --кабель-------->  PARTIAL  (часть фонарей)
##   PARTIAL --предохранитель-> STREETS  (улицы горят)
##   STREETS --транзистор----->  FULL    (район спасён)

@export var district_id: StringName = &""
@export var locked: bool = false

## Что нужно, чтобы поднять район на следующую стадию. Все три предмета
## DistrictLoot кладёт в каждый район, поэтому он проходим «своими силами»,
## но их можно принести и из других районов.
const REPAIR_COST: Dictionary = {
	DistrictData.Stage.PARTIAL: &"cable",
	DistrictData.Stage.STREETS: &"fuse",
	DistrictData.Stage.FULL: &"transistor",
}

## Ключи перечислены явно: статическая проверка локализации не умеет
## разворачивать "DISTRICT_STAGE_%d" и считала бы их потерянными.
const STAGE_MSG_KEYS: Array[String] = [
	"DISTRICT_STAGE_1", "DISTRICT_STAGE_1", "DISTRICT_STAGE_2", "DISTRICT_STAGE_3",
]

const _Props := preload("res://scripts/art/prop_meshes.gd")
const _CLUNK_SFX := preload("res://assets/audio/sfx/interact/fuse_box_close.ogg")
## Wave 3: the cast-iron relay of the owner's reference clunks and blooms
## into sodium light when the player restores a district.
const _RELAY_SFX := preload("res://assets/audio/menu_canon/sfx_lamp_relay_ignite.ogg")
const _FUSE_SFX := preload("res://assets/audio/sfx/interact/fuse_insert.ogg")
var _panel: MeshInstance3D
var _glow: StandardMaterial3D
var _light: OmniLight3D
var _bus: Node
var _pulse: Tween

func _ready() -> void:
	_bus = get_node_or_null("/root/EventBus")
	add_to_group("interactable")
	_build_visual()
	call_deferred("_refresh_visual")
	if is_instance_valid(_bus):
		_bus.district_stage_changed.connect(_on_stage_changed)
		_bus.district_powered.connect(_on_powered)


func _exit_tree() -> void:
	if is_instance_valid(_bus):
		if _bus.district_stage_changed.is_connected(_on_stage_changed):
			_bus.district_stage_changed.disconnect(_on_stage_changed)
		if _bus.district_powered.is_connected(_on_powered):
			_bus.district_powered.disconnect(_on_powered)
	_bus = null
	_stop_pulse()


func _on_stage_changed(id: StringName, _stage_value: int) -> void:
	if id == district_id:
		_refresh_visual()


func _on_powered(_id: StringName) -> void:
	_refresh_visual()


func _stop_pulse() -> void:
	if _pulse != null:
		_pulse.kill()
		_pulse = null


func _build_visual() -> void:
	_panel = MeshInstance3D.new()
	_glow = _Props.dress(_panel, "switch")
	_panel.set_surface_override_material(0, preload("res://scripts/overhaul/ProceduralDetailMeshes.gd").weathered(Color("#242c30"), 0.34))
	add_child(_panel)

	# Щит нужно ещё и не проходить насквозь: голый Node3D был бесплотным.
	var body := StaticBody3D.new()
	body.name = "Body"
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.8, 1.6, 0.2)
	cs.shape = shape
	cs.position = Vector3(0, 0.8, 0)
	body.add_child(cs)
	add_child(body)

	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.7, 0.3)
	_light.light_energy = 0.0
	_light.omni_range = 6.0
	_light.position = Vector3(0, 1.4, 0.6)
	add_child(_light)

	# Unslop pass: the floating district name and the "n/3" stage counter were
	# billboard Label3D texts standing in the world. They were the classic
	# "game dev placeholder" read: two extra draw calls per switch, a bright
	# yellow label over a night street, and the stage was already on the
	# interact prompt (PROMPT_REPAIR) and in the HUD's objective line. The
	# switch now speaks through the panel's own glow only.

func _district_name() -> String:
	var pg := get_node_or_null("/root/PowerGrid")
	if pg != null:
		var d = pg.get_district(district_id)
		if d != null and not String(d.display_name).is_empty():
			return LocalizationManager.name_for("DISTRICT_NAME_", district_id, String(d.display_name))
	return String(district_id).to_upper()

func _stage() -> int:
	var pg := get_node_or_null("/root/PowerGrid")
	return pg.get_stage(district_id) if pg != null else 0

func _next_stage() -> int:
	return mini(_stage() + 1, DistrictData.Stage.FULL)

func _refresh_visual() -> void:
	if not is_inside_tree():
		return
	var pg := get_node_or_null("/root/PowerGrid")
	if pg == null:
		return
	var stage: int = _stage()
	# Свет щита растёт вместе со стадией — видимая награда за ремонт.
	var energy: float = [0.0, 0.6, 1.5, 2.6][clampi(stage, 0, 3)]
	_light.light_energy = energy
	if _glow != null:
		_glow.emission_energy_multiplier = maxf(0.2, energy)

## Interactor скрывает подсказку у полностью восстановленного щита.
func can_interact() -> bool:
	return not locked and district_id != &"" and _stage() < DistrictData.Stage.FULL

func interact_prompt() -> String:
	var pg := get_node_or_null("/root/PowerGrid")
	if pg == null:
		return ""
	if not pg.is_unlocked(district_id):
		return LocalizationManager.tf("PROMPT_NEED_DISTRICT", [pg.missing_prerequisite_name(district_id)])
	var need: StringName = REPAIR_COST.get(_next_stage(), &"")
	return LocalizationManager.tf("PROMPT_REPAIR", [_item_name(need)])

func interact(_player: Node = null) -> void:
	if locked or district_id == &"":
		return
	var pg := get_node_or_null("/root/PowerGrid")
	if pg == null:
		return
	var stage: int = _stage()
	if stage >= DistrictData.Stage.FULL:
		EventBus.inventory_notice.emit(LocalizationManager.t("DISTRICT_ALREADY_FULL"))
		return
	# Порядок восстановления города: без соседа-предка район не запитать.
	if not pg.is_unlocked(district_id):
		EventBus.inventory_notice.emit(
			LocalizationManager.tf("NEED_DISTRICT_FIRST", [pg.missing_prerequisite_name(district_id)]))
		return

	var target: int = stage + 1
	var need: StringName = REPAIR_COST.get(target, &"")
	var inv := get_node_or_null("/root/InventoryManager")
	if need != &"":
		if inv == null or not inv.has(need, 1):
			EventBus.inventory_notice.emit(
				LocalizationManager.tf("NEED_ITEM", [_item_name(need)]))
			return
		inv.remove(need, 1)
		AudioManager.play_sound_3d(_FUSE_SFX, global_position, -6.0, &"Environment")

	if not pg.advance_district(district_id, target):
		return

	_on_repaired(target)

func _on_repaired(stage: int) -> void:
	_refresh_visual()
	AudioManager.play_sound_3d(_CLUNK_SFX, global_position, -6.0, &"Environment")
	AudioManager.play_sound_3d(_RELAY_SFX, global_position, -9.0, &"Environment")
	EventBus.puzzle_solved.emit(StringName("switch_%s" % String(district_id)), district_id)
	EventBus.inventory_notice.emit(
		LocalizationManager.tf(STAGE_MSG_KEYS[clampi(stage, 1, 3)], [_district_name()]))
	if stage >= DistrictData.Stage.FULL:
		EventBus.toast_requested.emit(
			LocalizationManager.tf("DISTRICT_RESTORED_TOAST", [_district_name()]), "objective")
	if not is_instance_valid(_light) or not is_inside_tree():
		return
	_stop_pulse()
	_pulse = create_tween()
	_pulse.tween_property(_light, "light_energy", 4.0, 0.08)
	_pulse.tween_property(_light, "light_energy", _light.light_energy, 0.45)

func _item_name(item_id: StringName) -> String:
	if item_id == &"":
		return ""
	var db := get_node_or_null("/root/ItemDatabase")
	if db != null and db.has_method("get_item"):
		var d = db.call("get_item", item_id)
		if d != null and not String(d.display_name).is_empty():
			return LocalizationManager.name_for("ITEM_", item_id, String(d.display_name))
	var res_path := "res://data/items/%s.tres" % String(item_id)
	if ResourceLoader.exists(res_path):
		var data = load(res_path)
		if data != null and not String(data.display_name).is_empty():
			return LocalizationManager.name_for("ITEM_", item_id, String(data.display_name))
	return String(item_id)
