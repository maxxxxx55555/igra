extends Node3D
## Находимый секрет района (content/secrets.json, 26 штук на 11 районов).
##
## Раньше этот скрипт наследовал Area2D — наследие двухмерной версии игры.
## Interactor.gd отбирает цели строкой `not (node is Node3D): continue`, то
## есть секрет молча не попадал в список взаимодействуемых вообще нигде:
## сигнал secret_found не мог быть испущен в принципе, а на него завязаны
## квесты, достижение «secret_hunter», XP, награды и счётчик ProgressTracker.
## Двенадцать scenes/secrets/secret_room_*.tscn при этом стоят пустыми
## заглушками (75 байт, один голый Node3D).
##
## Теперь секрет — обычный 3D-интерактив: та же группа "interactable" и тот
## же контракт can_interact()/interact_prompt()/interact(player), что у щита
## района и пазлов.

const _Guard := preload("res://scripts/inventory/interaction_guard.gd")
const _DISCOVERY := preload("res://assets/audio/ui/ui_secret_discovery_sting.ogg")
const _Props := preload("res://scripts/art/prop_meshes.gd")

@export var secret_id: StringName = &""
@export var item_id: StringName = &"battery"
@export var amount: int = 1
## НЕ называть это district_id. Щит района экспортирует ровно такое имя, и всё,
## что ищет щит по группе "interactable", опознаёт его утиной типизацией
## «есть district_id и есть interact()» — например
## _qa_autoplay_runner._switch_node(). Секрет подходил под тот же шаблон и
## возвращался вместо щита: бот шёл к секрету, брал его, район не двигался,
## прогон вставал в софтлок на 45 секунд.
@export var home_district: StringName = &""
## Стадия района, ниже которой секрет ещё не найти (content: min_stage 0..3).
@export var min_stage: int = 0
@export var title_key: String = ""

static var _calmed_mats: Array[Material] = []
static var _rim_mat: ShaderMaterial = null

var _taken: bool = false

func _ready() -> void:
	add_to_group("interactable")
	var piece := get_node_or_null("MeshInstance3D") as MeshInstance3D
	if piece != null:
		_Props.dress(piece, "secret")
		_calm_secret_finish(piece)
	_refresh_gate()
	if not EventBus.district_stage_changed.is_connected(_on_stage_changed):
		EventBus.district_stage_changed.connect(_on_stage_changed)

func _exit_tree() -> void:
	# Retain active secret materials statically during teardown so MeshInstance3D
	# never releases RIDs before deferred render updates complete.
	if EventBus != null and EventBus.district_stage_changed.is_connected(_on_stage_changed):
		EventBus.district_stage_changed.disconnect(_on_stage_changed)

func _on_stage_changed(id: StringName, _stage: int) -> void:
	if id == home_district:
		_refresh_gate()

## Секрет со стадией выше текущей не виден и не берётся: район сначала надо
## починить. Гейт живёт в самом объекте, поэтому DistrictLoot раскладывает
## всё сразу и не обязан пересобирать район при каждой смене стадии.
func _calm_secret_finish(piece: MeshInstance3D) -> void:
	# Replace blown-out white accent with weathered brass + subtle warm rim under streetlights.
	var surf_count: int = piece.mesh.get_surface_count() if piece.mesh != null else 0
	if _calmed_mats.size() != surf_count:
		_calmed_mats.clear()
		for s in range(surf_count):
			var src := piece.get_active_material(s)
			var kept: Material = null
			if src is StandardMaterial3D:
				var m := (src as StandardMaterial3D).duplicate() as StandardMaterial3D
				var lum: float = m.albedo_color.get_luminance()
				if lum > 0.45 or (m.emission_enabled and m.emission_energy_multiplier > 0.6):
					m.albedo_color = Color(0.52, 0.39, 0.16, 1.0)
					m.metallic = 0.55
					m.roughness = 0.48
					m.emission_enabled = true
					m.emission = Color("#d99b38")
					m.emission_energy_multiplier = 0.28
				kept = m
			_calmed_mats.append(kept)
	for s in range(surf_count):
		if _calmed_mats[s] != null:
			piece.set_surface_override_material(s, _calmed_mats[s])
	if surf_count > 0:
		if _rim_mat == null:
			var rim := ShaderMaterial.new()
			rim.shader = preload("res://assets/shaders/pickup_glow.gdshader")
			_rim_mat = rim
		piece.material_overlay = _rim_mat


func _refresh_gate() -> void:
	visible = _available()

func can_interact() -> bool:
	return _available() and _Guard.live(self, GameManager.player)

func _available() -> bool:
	if _taken or ProgressTracker.is_secret_found(String(secret_id)):
		return false
	if home_district == &"":
		return true
	return PowerGrid.get_stage(home_district) >= min_stage

func interact_prompt() -> String:
	return LocalizationManager.t("PROMPT_INTERACT")

func interact(player: Node = null) -> void:
	if not can_interact() or (player != null and player != GameManager.player):
		return
	if home_district != &"" and String(home_district) != DistrictManager.current_district:
		return
	# BREAK_REPORT B9: _taken/secret_found/queue_free() used to fire
	# regardless of whether the item actually fit - a full backpack still
	# permanently consumed the secret (ProgressTracker records the id,
	# DistrictLoot skips it on future visits) with nothing to show for it.
	# try_add() is now atomic (all-or-nothing, see inventory_manager.gd),
	# so a false here means genuinely nothing landed - leave the secret in
	# the world exactly as it was and let the player come back with room.
	# Reserve before try_add: its synchronous pickup listeners can interact again.
	_taken = true
	if not InventoryManager.try_add(item_id, amount):
		_taken = false
		return
	# UISFX normally plays this exact sting on secret_found. If UI audio has
	# not unlocked yet, route it once through the shared, capped UI pool.
	var ui_ready := UISFX.is_node_ready() and UISFX._can_play()
	EventBus.secret_found.emit(String(secret_id))
	if not ui_ready:
		AudioManager.play_sfx(_DISCOVERY, 9.0, &"UI")
	var title: String = LocalizationManager.t(title_key) if title_key != "" else ""
	var notice: String = LocalizationManager.t("SECRET_FOUND")
	EventBus.toast_requested.emit(notice if title == "" else "%s — %s" % [notice, title], "secret")
	queue_free()
