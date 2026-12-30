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
var _throwing := false
static var _relay_voice: AudioStreamPlayer3D
var _sparks: CPUParticles3D
const _Parts := preload("res://scripts/art/part_mesh.gd")
static var _stages: Dictionary = {}

func _ready() -> void:
	_bus = get_node_or_null("/root/EventBus")
	add_to_group("interactable")
	if not is_instance_valid(_panel):
		_build_visual()
	_refresh_visual()
	if is_instance_valid(_bus):
		_bus.district_stage_changed.connect(_on_stage_changed)
		_bus.district_powered.connect(_on_powered)
		_bus.settings_changed.connect(_on_comfort)


func _exit_tree() -> void:
	if is_instance_valid(_bus):
		if _bus.district_stage_changed.is_connected(_on_stage_changed):
			_bus.district_stage_changed.disconnect(_on_stage_changed)
		if _bus.district_powered.is_connected(_on_powered):
			_bus.district_powered.disconnect(_on_powered)
		if _bus.settings_changed.is_connected(_on_comfort):
			_bus.settings_changed.disconnect(_on_comfort)
	_bus = null
	_stop_pulse()
	request_ready()


func _on_comfort(key: String, value: Variant) -> void:
	if key in ["reduce_flash", "reduce_ui_motion"] and bool(value):
		_stop_pulse()
		_refresh_visual()


func _on_stage_changed(id: StringName, _stage_value: int) -> void:
	if id == district_id:
		_stop_pulse()
		_refresh_visual()


# Loading a save only emits the stage refresh. Both the street relay
# route and direct inventory repairs emit district_powered on success.
func _on_powered(id: StringName) -> void:
	if id != district_id or not is_inside_tree() or is_queued_for_deletion():
		return
	var stage := _stage()
	if stage <= DistrictData.Stage.DARK:
		return
	_stop_pulse()
	_refresh_visual()
	# Leave more than the 3 dB peak-to-peak foley jitter between stages.
	AudioManager.play_sound_3d(_CLUNK_SFX, global_position, -16.0 + 3.5 * stage, &"Environment")
	_pulse = create_tween()
	var latch_time := 0.16 - 0.02 * stage
	if bool(SettingsManager.get_setting("reduce_flash", false)) or bool(SettingsManager.get_setting("reduce_ui_motion", false)):
		_pulse.tween_interval(latch_time)
		_pulse.tween_callback(_relay_click.bind(stage))
		return
	# A short compression against the stop, then the catches take the load.
	# The existing puzzle_solved route owns the haptic; do not double-fire.
	_pulse.tween_property(_panel, "position:z", -0.012, latch_time).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_pulse.tween_callback(_relay_click.bind(stage))
	_pulse.tween_property(_panel, "position:z", 0.0, 0.13).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	var steady := _glow.emission_energy_multiplier
	_pulse.parallel().tween_property(_glow, "emission_energy_multiplier", steady * 1.24, 0.13)
	_pulse.tween_property(_glow, "emission_energy_multiplier", steady, 0.41).set_trans(Tween.TRANS_SINE)


func _relay_click(stage: int) -> void:
	if is_inside_tree() and not is_queued_for_deletion() and stage == _stage():
		# Keep the iron contact, not a stack of overlapping 2.2 s tails
		# when the player fits several components in rapid succession.
		if not is_instance_valid(_relay_voice) or not _relay_voice.playing or _relay_voice.stream != _RELAY_SFX:
			_relay_voice = AudioManager.play_sound_3d(_RELAY_SFX, global_position, -18.5 + 3.5 * stage, &"Environment", Vector2(0.0, 0.78))
		if not bool(SettingsManager.get_setting("reduce_flash", false)) and not bool(SettingsManager.get_setting("reduce_ui_motion", false)):
			_spark_burst(stage)


func _spark_burst(stage: int) -> void:
	if _sparks == null:
		_sparks = CPUParticles3D.new()
		_sparks.name = "RelaySparks"
		_sparks.position = Vector3(0, 1.13, 0.25)
		_sparks.emitting = false
		_sparks.one_shot = true
		_sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_sparks.lifetime = 0.33
		_sparks.explosiveness = 0.91
		_sparks.direction = Vector3(0, 0.66, 1)
		_sparks.spread = 55.0
		_sparks.initial_velocity_min = 1.2
		_sparks.initial_velocity_max = 2.8
		_sparks.gravity = Vector3.DOWN * 12.0
		_sparks.particle_flag_align_y = true
		var streak := BoxMesh.new()
		streak.size = Vector3(0.012, 0.067, 0.012)
		var amber := StandardMaterial3D.new()
		amber.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		amber.albedo_color = Color("#ffc06d")
		streak.material = amber
		_sparks.mesh = streak
		add_child(_sparks)
	_sparks.amount = 4 + 3 * stage
	_sparks.show()
	_sparks.restart()


func _stop_pulse() -> void:
	if is_instance_valid(_panel):
		_panel.position.z = 0.0
	if is_instance_valid(_sparks):
		_sparks.emitting = false
		_sparks.hide()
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

# The stock face has one accent strip and three pins. Split the strip
# into three windows, assigning dark ones to the existing body surface.
# One shared two-surface mesh per state; no overlay meshes or new lights.
static func _stage_mesh(stage: int) -> ArrayMesh:
	if not _stages.has(stage):
		var face: Array = []
		# Four mechanical detents on the original mesh, not a second floating handle.
		var angle := 32.0 + stage * 31.0
		var pivot := Vector3(0.0, 0.84, 0.135)
		var arm := Vector3.UP.rotated(Vector3.RIGHT, deg_to_rad(angle)) * 0.255
		for piece: Array in _Props._parts("switch"):
			var at: Vector3 = piece[2]
			if piece[0] == &"cyl":
				face.append(_Parts.part(&"cyl", Vector3(0.022, arm.length(), 0.022), pivot + arm * 0.5, Vector3(angle, 0, 0), 0))
				continue
			if piece[0] == &"sph":
				var grip := pivot + arm
				face.append(_Parts.part(&"cyl", Vector3(0.034, 0.18, 0.034), grip, Vector3(0, 0, 90), 1 if stage == 0 else 0))
				continue
			if is_equal_approx(at.y, 1.15):
				for index in 3:
					var center := at + Vector3.RIGHT * (index - 1) * 0.17
					face.append(_Parts.part(&"box", Vector3(0.15, 0.12, 0.012), center, Vector3.ZERO, 1 if index < stage else 0))
				continue
			if is_equal_approx(at.y, 1.4):
				piece[4] = 1 if roundi(at.x / 0.22) + 1 < stage else 0
			face.append(piece)
		_stages[stage] = _Parts.build(face)
	return _stages[stage] as ArrayMesh


func _refresh_visual() -> void:
	if not is_inside_tree():
		return
	var pg := get_node_or_null("/root/PowerGrid")
	if pg == null:
		return
	var stage: int = clampi(_stage(), 0, 3)
	_panel.mesh = _stage_mesh(stage)
	# Свет щита растёт вместе со стадией — видимая награда за ремонт.
	var energy: float = [0.0, 0.6, 1.5, 2.6][stage]
	_light.light_energy = energy
	if _glow != null:
		_glow.emission_enabled = stage > 0
		_glow.emission_energy_multiplier = energy

## Interactor скрывает подсказку у полностью восстановленного щита.
func can_interact() -> bool:
	return not locked and not _throwing and district_id != &"" and _stage() < DistrictData.Stage.FULL

func _repair_part(target: int) -> StringName:
	var part: StringName = REPAIR_COST.get(target, &"")
	if not InventoryManager.has(part) and InventoryManager.has(&"repair_kit"):
		return &"repair_kit"
	return part

func interact_prompt() -> String:
	var pg := get_node_or_null("/root/PowerGrid")
	if pg == null:
		return ""
	if not pg.is_unlocked(district_id):
		return LocalizationManager.tf("PROMPT_NEED_DISTRICT", [pg.missing_prerequisite_name(district_id)])
	var need := _repair_part(_next_stage())
	return LocalizationManager.tf("PROMPT_REPAIR", [_item_name(need)])

func interact(_player: Node = null) -> bool:
	if locked or _throwing or district_id == &"" or not is_inside_tree() or is_queued_for_deletion():
		return false
	var pg := get_node_or_null("/root/PowerGrid")
	if pg == null:
		return false
	var stage: int = _stage()
	if stage >= DistrictData.Stage.FULL:
		EventBus.inventory_notice.emit(LocalizationManager.t("DISTRICT_ALREADY_FULL"))
		return false
	# Порядок восстановления города: без соседа-предка район не запитать.
	if not pg.is_unlocked(district_id):
		EventBus.inventory_notice.emit(
			LocalizationManager.tf("NEED_DISTRICT_FIRST", [pg.missing_prerequisite_name(district_id)]))
		return false

	var target: int = stage + 1
	var need := _repair_part(target)
	var inv := get_node_or_null("/root/InventoryManager")
	if need != &"":
		if inv == null or not inv.has(need, 1):
			EventBus.inventory_notice.emit(
				LocalizationManager.tf("NEED_ITEM", [_item_name(need)]))
			return false
		# Inventory notifications can synchronously re-enter the same breaker.
		_throwing = true
		var at := global_position
		if not inv.remove(need, 1):
			_throwing = false
			return false
		AudioManager.play_sound_3d(_FUSE_SFX, at, -6.0, &"Environment")

	var repaired: bool = pg.advance_district(district_id, target)
	if repaired:
		_on_repaired(target)
		if is_inside_tree() and not is_queued_for_deletion():
			GameplayDirector.report_switch_repair(district_id, target, global_position)
	_throwing = false
	return repaired

func _on_repaired(stage: int) -> void:
	EventBus.puzzle_solved.emit(StringName("switch_%s" % String(district_id)), district_id)
	EventBus.inventory_notice.emit(
		LocalizationManager.tf(STAGE_MSG_KEYS[clampi(stage, 1, 3)], [_district_name()]))
	if stage >= DistrictData.Stage.FULL:
		EventBus.toast_requested.emit(
			LocalizationManager.tf("DISTRICT_RESTORED_TOAST", [_district_name()]), "objective")
	elif is_inside_tree():
		# Cycle 53 Holdout / Stalker Surge: flipping a main breaker draws nearby monsters.
		var surge_r := 46.0 if district_id in [&"suburbs", &"residential", &"park"] else 64.0
		EventBus.noise_emitted.emit(Vector2(global_position.x, global_position.z), surge_r)
		EventBus.toast_requested.emit(LocalizationManager.t("SWITCH_SURGE_TOAST"), "warning")
		get_tree().call_group(&"horror_director", &"dead_air")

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
