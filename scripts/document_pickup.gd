class_name DocumentPickup
extends Node3D

@export var document_id: String = ""
@export var document_title: String = "Untitled"
@export var document_content: String = ""
## C4 (v1.0.0-ship): a lore note pinned upright on a streetlight pole (DistrictLoot), found with the flashlight; the other kind lies flat on the ground. Neither bobs, turns or glows.
@export var mounted: bool = false

const CATALOG_PATH: String = "res://data/documents/documents_catalog.json"
const _Meshes := preload("res://scripts/art/pickup_meshes.gd")
## The place each lore photograph was taken. The prints are faded, so the place is what is left to see.
const _PRINTS := "res://assets/photos/%s.webp"
const PICTURES: Dictionary = {
	"gas_station_note_02": "foggy_avenue", "gas_station_note_05": "abandoned_street",
	"hospital_note_02": "empty_hospital", "hospital_note_07": "broken_lamp",
	"industrial_note_02": "warehouse_shadow", "industrial_note_08": "last_streetlight",
	"park_note_02": "old_park", "park_note_05": "old_park",
	"police_note_02": "abandoned_street", "police_note_05": "broken_lamp",
	"power_station_note_02": "night_substation", "power_station_note_06": "night_substation", "power_station_note_08": "foggy_avenue",
	"residential_note_02": "last_streetlight", "residential_note_05": "abandoned_street",
	"school_note_02": "ruined_school", "school_note_05": "ruined_school",
	"substation_note_02": "night_substation", "substation_note_06": "broken_lamp", "substation_note_08": "warehouse_shadow",
	"suburbs_note_01": "foggy_avenue", "suburbs_note_06": "childs_drawing",
	"warehouses_note_02": "warehouse_shadow", "warehouses_note_08": "warehouse_shadow",
}
static var _print_mesh: QuadMesh

## Скрипт делят две разные сцены: в scenes/pickups меш зовётся MeshInstance3D,
## а в scenes/gameplay меш зовётся PickupMesh. Жёсткий $-путь падал на одной
## из них, поэтому ищем оба имени.
var pickup_mesh: MeshInstance3D = null
@onready var collect_area: Area3D = $CollectArea

var is_collected: bool = false

signal document_collected(title: String, doc_id: String)

func _ready() -> void:
	pickup_mesh = (get_node_or_null("PickupMesh") as MeshInstance3D)
	if pickup_mesh == null:
		pickup_mesh = get_node_or_null("MeshInstance3D") as MeshInstance3D
	if pickup_mesh != null:
		_Meshes.dress(self, pickup_mesh, ProgressTracker.media_kind(document_id), not mounted)
		_lay_print()
		if mounted:
			pickup_mesh.position = Vector3.ZERO
			pickup_mesh.rotation_degrees.x = 90.0
	_load_from_catalog()
	if document_id != "":
		# /root/JournalManager не существует; учёт документов ведёт ProgressTracker.
		if ProgressTracker.is_doc_unlocked(document_id):
			queue_free()
			return
	collect_area.body_entered.connect(_on_body_entered)

static func picture_of(id: String) -> Texture2D:
	return load(_PRINTS % PICTURES[id]) as Texture2D if PICTURES.has(id) else null


## The glossy side of a photograph: the picture itself, just above the white card the shared mesh supplies.
func _lay_print() -> void:
	var picture := picture_of(document_id)
	if picture == null:
		return
	if _print_mesh == null:
		_print_mesh = QuadMesh.new()
		_print_mesh.size = Vector2(0.136, 0.136)
		_print_mesh.orientation = PlaneMesh.FACE_Y
	var gloss := StandardMaterial3D.new()
	gloss.albedo_texture = picture
	gloss.albedo_color = Color(0.90, 0.82, 0.70)
	gloss.roughness = 0.24
	var face := MeshInstance3D.new()
	face.name = "Print"
	face.mesh = _print_mesh
	face.material_override = gloss
	face.position = Vector3(0.0, 0.0075, -0.014)
	face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	face.visibility_range_end = 20.0
	pickup_mesh.add_child(face)


func _on_body_entered(body: Node) -> void:
	if is_collected:
		return
	if body.is_in_group("player"):
		_collect()

func _collect() -> void:
	is_collected = true
	visible = false
	if pickup_mesh != null:
		pickup_mesh.visible = false
	# У Area3D нет свойства disabled — отключается монитор столкновений.
	# _collect() бежит из _on_body_entered (сигнал физики), где прямое
	# присваивание monitoring блокируется движком ("Function blocked
	# during in/out signal") — тот же set_deferred, что в item_pickup_3d.gd.
	collect_area.set_deferred("monitoring", false)
	# Раньше подбор только гасил модельку: документ не засчитывался в
	# прогресс, не открывался в журнале и игрок не получал уведомления.
	if document_id != "":
		ProgressTracker.unlock_doc(document_id)
	EventBus.inventory_notice.emit(
		LocalizationManager.t("DOC_FOUND") + ": " + document_title)
	document_collected.emit(document_title, document_id)
	queue_free()

## Заголовок и текст берём из data/documents/documents_catalog.json —
## 33 готовых документа, которые до сих пор не читал никто.
func _load_from_catalog() -> void:
	if document_id == "" or document_content != "":
		return
	var f := FileAccess.open(CATALOG_PATH, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if not (parsed is Array):
		return
	for entry in (parsed as Array):
		if entry is Dictionary and String(entry.get("doc_id", "")) == document_id:
			# Content-authored entries (e.g. suburbs lore) ship i18n keys
			# instead of raw text so they translate; legacy entries keep
			# raw text as-is.
			if entry.has("title_key"):
				document_title = LocalizationManager.t(String(entry["title_key"]))
			else:
				document_title = String(entry.get("title", document_title))
			if entry.has("content_key"):
				document_content = LocalizationManager.t(String(entry["content_key"]))
			else:
				document_content = String(entry.get("content", ""))
			return
