extends Node
class_name WeaponManager
## GDD §18 / §24.1: the player's firearms. They are found in the world (weapon_pickup.gd) and kept in
## ProgressTracker, so they survive a save; the two weapon quick slots draw them, one ammo reserve feeds them all.

signal weapon_switched(weapon: WeaponBase)
## (magazine, reserve) of the drawn weapon: the HUD's "12 / 36".
signal ammo_changed(current: int, reserve: int)

const SCENES: Dictionary = {
	&"pistol": preload("res://scenes/weapons/weapon_pistol.tscn"),
	&"rifle": preload("res://scenes/weapons/weapon_rifle.tscn"),
	&"shotgun": preload("res://scenes/weapons/weapon_shotgun.tscn"),
}
## Per-model grip, presentation and animated part.
const _Weapons := preload("res://scripts/art/weapon_meshes.gd")
const MECHANICAL_SOUNDS := {
	&"pistol": {
		&"draw": preload("res://assets/audio/sfx/weapons/pistol_draw.ogg"),
		&"holster": preload("res://assets/audio/sfx/weapons/pistol_holster.ogg"),
		&"empty": preload("res://assets/audio/sfx/weapons/pistol_empty.ogg"),
	},
	&"rifle": {
		&"draw": preload("res://assets/audio/sfx/weapons/rifle_draw.ogg"),
		&"holster": preload("res://assets/audio/sfx/weapons/rifle_holster.ogg"),
		&"empty": preload("res://assets/audio/sfx/weapons/rifle_empty.ogg"),
	},
	&"shotgun": {
		&"draw": preload("res://assets/audio/sfx/weapons/shotgun_draw.ogg"),
		&"holster": preload("res://assets/audio/sfx/weapons/shotgun_holster.ogg"),
		&"empty": preload("res://assets/audio/sfx/weapons/shotgun_empty.ogg"),
	},
}
const DRY_FIRE_MS: int = 280
var _next_dry_fire_ms: int = 0

const _Effects := preload("res://scripts/effects/vfx_pool.gd")
const _Cases := preload("res://scripts/effects/shell_eject.gd")
## Where the drawn weapon sits in the camera's frame. Both hands hold it, so it stands at arm's length: the grips are in the picture,
## and the sleeves and the butt of a long gun leave it at the bottom edge, where an end in plain view would float.
## All of it stands right of the row of slots and under the crosshair.
const HOLD: Dictionary = {
	&"pistol": Vector3(0.271, -0.175, -0.36),
	&"rifle": Vector3(0.350, -0.207, -0.302),
	&"shotgun": Vector3(0.340, -0.206, -0.306),
}
## A long phone (20:9 and up) has room beside the slots: a long gun stands this much farther out, and its supporting arm leans in more.
const HOLD_WIDE_M: float = 0.06
## The row of slots and the bag grow with a small screen and with what the player carries. HOLD clears a row that ends SLOTS_REACH half
## heights right of the middle; past that the hands move out with it and away from the eye. SLOTS_MOST is as far as they go: all six slots
## and the bag on a phone 800 points wide.
const SLOTS_REACH: float = 0.311
const SLOTS_MOST: float = 1.12
## The pistol by a half height of row: metres to the right, metres more past SHOULDER_AT, and metres back.
const CLEAR_SLOTS: float = 0.45
const CLEAR_MORE: float = 0.14
const SLOTS_BACK: float = 0.24
## A long gun is shouldered at the length of the arms there. From a row SHOULDER_AT longer than SLOTS_REACH on it stands at this height and
## depth and turns its muzzle out by this much; SHOULDER_MORE is what each further half height of row adds to the depth and to the turn.
const SHOULDER_AT: float = 0.23
const SHOULDER := Vector3(-0.145, -0.62, -0.12)
const SHOULDER_MORE := Vector2(-0.20, -0.15)
## The supporting forearm is never a post: the gun stands so far right that the sleeve leans toward the player by this much (the tangent) on
## its way from the wrist to the foot of the picture beside the row.
const ARM_LEAN: float = 0.37
## On a 16:9 screen the gun has to make room for the thumb as well: a little more lean takes its stock off the trigger button.
const ARM_LEAN_SHORT: float = 0.46
## The elbow of the supporting arm in the frame of the eye: low on the left, where a rifleman keeps it. The arm swings to it from wherever
## the hand is. While the row of slots is shown the sleeve leaves the picture right of it, SLEEVE_HALF half heights from edge to core.
const ELBOW := Vector3(-0.12, -0.52, -0.36)
const ELBOW_MOST_X: float = 0.75
const SLEEVE_HALF: float = 0.135
## A forearm keeps its length: with the gun out at the shoulder the elbow goes this much farther from the eye, and the sleeve is as much thinner.
const ELBOW_OUT: float = 1.55
const NO_ROW: float = -1.0
## The reload of viewmodel_motion.gd dips out of the picture. The hand at the magazine is worth seeing: the gun tips up and stays in sight.
const RELOAD_TIP_RAD: float = 0.42
const RELOAD_LIFT_M: float = 0.08
## Half the view angle those numbers were framed at: 80 degrees, main_3d.tscn.
const HOLD_LENS: float = 40.0
## The muzzle of a pistol turns a little toward the middle of the view, which shows its side and not only its back. A long gun shows enough
## of it as it is, and turns a hair the other way: that carries its fore-end off the slots and gives the supporting arm room to lean.
const HOLD_YAW: Dictionary = {&"pistol": 0.14, &"rifle": -0.05, &"shotgun": -0.05}
## And it leans in a little, as a gun held off the shoulder does.
const HOLD_LEAN: float = 0.14
const _Motion := preload("res://scripts/weapons/viewmodel_motion.gd")
const _B10 := preload("res://scripts/art/b10_assets.gd")
const _Arms := preload("res://scripts/art/viewmodel_arms.gd")
const _Flare := preload("res://scripts/effects/muzzle_flare.gd")
const _Lamps := preload("res://scripts/world/lamp_ground.gd")
## A flash burns ahead of the gun and a little over it: only the edges that turn away from the eye catch it.
const FLASH_ON_STEEL := Vector4(-0.12, 0.28, -0.95, 2.0)
## Bounce on the gun and gloves by district stage, and off the lit beam. DARK without a beam stays black.
const FILL_BY_STAGE: Array[float] = [0.0, 0.42, 0.66, 0.80]
const BEAM_FILL: float = 0.62

var equipped: StringName = &""
var _weapons: Dictionary = {}
var _motion := _Motion.new()
var _part: Node3D
## The gloves by weapon, and how far the supporting hand has followed the slide handle.
var _gloves: Dictionary = {}
var _pump := 0.0
var _support_sent := Transform3D.IDENTITY
var _forearm_sent := Transform3D.IDENTITY
var _magazine_sent := Transform3D.IDENTITY
var _rack_age := -1.0
var _fill_district: StringName
var _fill_waking := false
var _lamp_sent := Vector4.INF
## Where the row of slots ends beyond SLOTS_REACH, eased; the torch hand keeps clear of it too.
var slots_over := 0.0
var _slots_seen := 0.0
var _slots_wait := 0.0
## The end of the row itself, in half heights right of the middle, eased; NO_ROW while it is hidden.
var _row_end := NO_ROW
var _row_seen := NO_ROW


func _enter_tree() -> void:
	_fill_district = StringName(DistrictManager.current_district)
	_update_fill()
	EventBus.flashlight_state_changed.connect(_update_fill.unbind(1))
	EventBus.district_stage_changed.connect(_update_fill.unbind(2))
	if not EventBus.district_entered.is_connected(_district_changed):
		EventBus.district_entered.connect(_district_changed)
	if not EventBus.settings_changed.is_connected(_comfort_changed):
		EventBus.settings_changed.connect(_comfort_changed)


func _ready() -> void:
	for id in ProgressTracker.get_weapons():
		_spawn(StringName(id))

func _process(delta: float) -> void:
	var weapon := get_current_weapon()
	var viewport := get_viewport() if is_inside_tree() else null
	var cam := viewport.get_camera_3d() if viewport != null else null
	if viewport != null:
		_watch_slots(delta, viewport)
	if weapon != null and cam != null:
		var actor := get_parent()
		var stride: Vector3 = actor.call("view_stride") if actor.has_method("view_stride") else Vector3.ZERO
		var offset := _motion.offset(delta, cam.global_basis, weapon.is_reloading(), stride, weapon.get_reload_progress())
		offset.basis = Basis(Vector3.RIGHT, RELOAD_TIP_RAD * _motion._reload) * offset.basis
		offset.origin.y += RELOAD_LIFT_M * _motion._reload
		# An interior narrows the lens to 48 degrees. The gun backs away by as much, so that it neither swells nor sinks under the glass.
		var hold: Vector3 = HOLD[equipped]
		hold.z *= tan(deg_to_rad(HOLD_LENS)) / tan(deg_to_rad(cam.fov) * 0.5)
		# A 4:3 tablet is narrower: the gun moves in with its edge.
		var aspect := viewport.get_visible_rect().size.aspect() * 9.0 / 16.0
		hold.x *= minf(aspect, 1.0)
		var yaw := float(HOLD_YAW[equipped])
		if equipped == &"pistol":
			hold += Vector3(slots_over * CLEAR_SLOTS + maxf(slots_over - SHOULDER_AT, 0.0) * CLEAR_MORE, 0.0, -slots_over * SLOTS_BACK)
		else:
			var shoulder := _shoulder()
			var further := maxf(slots_over - SHOULDER_AT, 0.0)
			hold.x += HOLD_WIDE_M * clampf((aspect - 1.0) * 4.0, 0.0, 1.0) * (1.0 - shoulder)
			hold.y = lerpf(hold.y, SHOULDER.x, shoulder)
			hold.z = lerpf(hold.z, SHOULDER.y + SHOULDER_MORE.x * further, shoulder)
			yaw = lerpf(yaw, SHOULDER.z + SHOULDER_MORE.y * further, shoulder)
			var lean := lerpf(ARM_LEAN_SHORT, ARM_LEAN, clampf((aspect - 1.0) * 4.0, 0.0, 1.0))
			hold.x = _clear_row(hold, Basis(Vector3.UP, yaw) * Basis(Vector3.BACK, HOLD_LEAN), tan(deg_to_rad(cam.fov) * 0.5), lean)
		weapon.global_transform = cam.global_transform * Transform3D(Basis(Vector3.UP, yaw) * Basis(Vector3.BACK, HOLD_LEAN), hold) * offset
		_tick_rack(delta)
		_carry_support(weapon, cam)
		_light_steel(weapon, cam)


## Four times a second is enough for a row that changes with a pickup or a turn of the phone. A hidden HUD leaves the hands where they are.
func _watch_slots(delta: float, viewport: Viewport) -> void:
	var step := clampf(delta, 0.0, 0.1) if is_finite(delta) else 0.0
	_slots_wait -= step
	if _slots_wait <= 0.0:
		_slots_wait = 0.25
		var scene := get_tree().current_scene
		var row := scene.get_node_or_null(^"HUD/BottomCenter") as Control if scene != null else null
		var view := viewport.get_visible_rect().size
		if row != null and row.is_visible_in_tree() and view.y > 0.0:
			var bag := row.get_node_or_null(^"../BottomRight/BtnInventory") as Control
			var end := bag.get_global_rect().end.x if bag != null and bag.is_visible_in_tree() else row.get_global_rect().end.x
			_row_seen = (end - view.x * 0.5) / (view.y * 0.5)
			_slots_seen = clampf(_row_seen, SLOTS_REACH, SLOTS_MOST) - SLOTS_REACH
		else:
			_row_seen = NO_ROW
	slots_over = lerpf(slots_over, _slots_seen, 1.0 - exp(-8.0 * step))
	_row_end = lerpf(_row_end, _row_seen, 1.0 - exp(-8.0 * step))


## The street lamps slide along the steel as the player walks under them, and a shot flashes on its edges.
func _light_steel(weapon: WeaponBase, cam: Camera3D) -> void:
	if _fill_waking or ShadowAndRestorationRig.dawn < 1.0:
		_update_fill()
	var lamp := _Lamps.near_lamp(cam)
	var flare := weapon.get_node_or_null(^"MuzzleFlare") as _Flare
	var burn := flare.heat() if flare != null else 0.0
	lamp = lamp.lerp(FLASH_ON_STEEL, burn)
	if not lamp.is_equal_approx(_lamp_sent):
		_lamp_sent = lamp
		_Weapons.set_lamp(equipped, lamp, burn)
		(_gloves[equipped] as ShaderMaterial).set_shader_parameter(&"lamp_near", lamp)
		(_gloves[equipped] as ShaderMaterial).set_shader_parameter(&"flash", burn)
		_Cases.metal().set_shader_parameter(&"lamp_near", lamp)


## 0 with a short row of slots, 1 with a long gun all the way out at the shoulder.
func _shoulder() -> float:
	return minf(slots_over / SHOULDER_AT, 1.0)


## The middle of the supporting sleeve at the foot of the picture, right of a row of slots that ends at `row`, in half heights from the middle.
func _sleeve_foot(row: float) -> float:
	return row + lerpf(SLEEVE_HALF, SLEEVE_HALF / ELBOW_OUT + 0.045, _shoulder())


## How far right a long gun held at `hold` stands, at the least, for its supporting forearm to pass the row of slots and lean by ARM_LEAN.
## It goes by the row that was last seen: a HUD that hides for a moment does not move the gun.
func _clear_row(hold: Vector3, turn: Basis, half_tan: float, lean: float = ARM_LEAN) -> float:
	var wrist := hold + turn * (_Arms.wrist(_B10.HANDS, equipped, _Arms.support(_B10.HANDS, equipped, 0.0)) - Vector3(0.0, 0.0, _Weapons.HELD_FORWARD_M))
	var reach := maxf(-wrist.z, 0.05) * half_tan
	return maxf(hold.x, hold.x - wrist.x + (_sleeve_foot(SLOTS_REACH + slots_over) + lean * maxf(0.96 + wrist.y / reach, 0.0)) * reach)


## Where the supporting elbow is for a wrist at `wrist`, both in the frame of the eye: at ELBOW, or as near to it as the row of slots allows.
func _elbow(wrist: Vector3, half_tan: float) -> Vector3:
	var elbow := ELBOW * lerpf(1.0, ELBOW_OUT, _shoulder())
	elbow.z *= tan(deg_to_rad(HOLD_LENS)) / half_tan
	var from := Vector2(wrist.x, -wrist.y) / (maxf(-wrist.z, 0.05) * half_tan)
	var reach := -elbow.z * half_tan
	# The line of the arm in the picture, drawn through the free point beside the foot of the row.
	var past := (-elbow.y / reach - from.y) / maxf(0.96 - from.y, 0.3)
	elbow.x = clampf((from.x + (_sleeve_foot(_row_end) - from.x) * past) * reach, ELBOW.x, ELBOW_MOST_X)
	return elbow


## The supporting hand rides the slide handle, and in a reload it goes for the magazine and takes it along. The elbow stays with the player.
func _carry_support(weapon: WeaponBase, cam: Camera3D) -> void:
	var progress := weapon.get_reload_progress() if weapon.is_reloading() and not _Motion.calm() else 0.0
	var hand := _Arms.support(_B10.HANDS, equipped, progress)
	hand.origin.z += _pump
	if hand != _support_sent:
		_support_sent = hand
		(_gloves[equipped] as ShaderMaterial).set_shader_parameter(&"support", hand)
	var arm := hand
	if equipped != &"pistol":
		var eye := cam.global_transform.affine_inverse() * weapon.global_transform * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -_Weapons.HELD_FORWARD_M))
		arm = _Arms.forearm(_B10.HANDS, equipped, hand, eye.affine_inverse() * _elbow(eye * _Arms.wrist(_B10.HANDS, equipped, hand), tan(deg_to_rad(cam.fov) * 0.5)))
	if not arm.is_equal_approx(_forearm_sent):
		_forearm_sent = arm
		(_gloves[equipped] as ShaderMaterial).set_shader_parameter(&"forearm", arm)
	var clip := _Arms.magazine(_B10.HANDS, equipped, progress)
	if clip != _magazine_sent:
		_magazine_sent = clip
		_Weapons.set_magazine(equipped, clip)


func _rack(model: Node3D) -> void:
	var current := get_current_weapon()
	if current == null or model.get_parent() != current or _Motion.calm():
		return
	_part = model.get_child(1) as Node3D
	_rack_age = 0.0


func _tick_rack(delta: float) -> void:
	if _rack_age < 0.0 or not is_instance_valid(_part):
		return
	_rack_age += clampf(delta, 0.0, 0.1) if is_finite(delta) else 0.0
	var delay := 0.0
	var travel := 0.032
	var duration := 0.115
	if equipped == &"shotgun":
		# Pause after the initial kick; a longer return after the case leaves.
		delay = 0.145
		duration = 0.29
		travel = 0.071
	elif equipped == &"rifle":
		duration = 0.09
		travel = 0.024
	var phase := clampf((_rack_age - delay) / duration, 0.0, 1.0)
	if phase >= 1.0 or _Motion.calm():
		_move_part(0.0)
		_rack_age = -1.0
	else:
		_move_part(travel * (smoothstep(0.0, 0.35, phase) - smoothstep(0.40, 1.0, phase)))


func _move_part(travel: float) -> void:
	_part.position.z = travel
	_pump = travel if equipped == &"shotgun" else 0.0


func _reset_pose() -> void:
	_motion.reset()
	_rack_age = -1.0
	if is_instance_valid(_part):
		_move_part(0.0)
	_part = null
	_pump = 0.0
	var weapon := get_current_weapon()
	if is_instance_valid(weapon):
		weapon.cancel_case()
		# Put away in the middle of a reload, the gun is drawn again whole and in both hands.
		_support_sent = Transform3D.IDENTITY
		_forearm_sent = Transform3D.IDENTITY
		_magazine_sent = Transform3D.IDENTITY
		(_gloves[equipped] as ShaderMaterial).set_shader_parameter(&"support", Transform3D.IDENTITY)
		(_gloves[equipped] as ShaderMaterial).set_shader_parameter(&"forearm", Transform3D.IDENTITY)
		_Weapons.set_magazine(equipped, Transform3D.IDENTITY)


func _update_fill() -> void:
	var stage := clampi(PowerGrid.get_stage(_fill_district), 0, FILL_BY_STAGE.size() - 1)
	var fill := ShadowAndRestorationRig.waking(FILL_BY_STAGE, stage)
	_fill_waking = ShadowAndRestorationRig.dawn < 1.0
	if get_parent().get("flashlight_enabled") == true:
		fill = maxf(fill, BEAM_FILL)
	for id: StringName in _weapons:
		var weapon := _weapons[id] as WeaponBase
		(weapon.get_node("ViewmodelLight") as OmniLight3D).visible = fill > 0.0
		_Weapons.set_fill(id, fill)
		(_gloves[id] as ShaderMaterial).set_shader_parameter(&"fill", fill)
	_Cases.metal().set_shader_parameter(&"fill", fill)


func _district_changed(id: StringName) -> void:
	_fill_district = id
	if id != &"":
		_update_fill()
	_reset_pose()
	_Effects.clear()
	_Cases.clear()


func _comfort_changed(key: String, value: Variant) -> void:
	if key == "reduce_flash" and bool(value):
		_Effects.cancel_flashes()
		_motion.reset()
	elif (key == "reduce_camera_motion" or key == "reduce_ui_motion") and bool(value):
		_reset_pose()
		_Cases.clear()


func _spawn(id: StringName) -> void:
	var weapon := (SCENES[id] as PackedScene).instantiate() as WeaponBase
	weapon.visible = false
	weapon.manager = self
	weapon.set_shooter(get_parent() as Node3D)
	var model := _Weapons.model(id)
	weapon.muzzle_local = model.position + _Weapons.tip_offset(id)
	var flare := _Flare.new()
	flare.setup(id)
	flare.position = weapon.muzzle_local
	weapon.fired.connect(func() -> void:
		ProgressTracker.shots += 1
		_motion.kick(weapon.recoil, id)
		_rack(model)
		flare.fire(weapon.fire_rate))
	weapon.reloaded.connect(_rack.bind(model))
	weapon.ammo_changed.connect(func(_current: int, _mag: int) -> void:
		if weapon == get_current_weapon():
			_emit_ammo()
		elif _weapons.has(id):
			EventBus.inventory_changed.emit())  # put away in the middle of a reload: the pack shows the magazine it ends with
	add_child(weapon)
	SecurityVault.set_guarded_int(StringName("runtime_magazine_%s" % id), weapon.max_ammo)
	weapon.add_child(model)
	weapon.add_child(flare)
	# Both hands were closed on this model and share its frame.
	_gloves[id] = _B10.add_hands(weapon, model.position, id)
	for mesh: GeometryInstance3D in weapon.find_children("*", "GeometryInstance3D", true, false):
		mesh.layers = 2
	var viewmodel_light := OmniLight3D.new()
	viewmodel_light.name = "ViewmodelLight"
	viewmodel_light.light_cull_mask = 2
	# A hand's width from the gun: any more than this clips blued steel and dark cloth to white.
	viewmodel_light.light_color = Color(0.92, 0.84, 0.70)
	viewmodel_light.light_energy = 0.02
	viewmodel_light.light_specular = 0.35
	viewmodel_light.light_indirect_energy = 0.0
	viewmodel_light.omni_range = 1.2
	viewmodel_light.shadow_enabled = false
	viewmodel_light.position = Vector3(-0.16, 0.16, 0.08)
	weapon.add_child(viewmodel_light)
	_weapons[id] = weapon
	_update_fill()

## A weapon found in the world: kept for the run (and the save) and announced.
func unlock(id: StringName) -> bool:
	if not SCENES.has(id) or not ProgressTracker.unlock_weapon(String(id)):
		return false
	_spawn(id)
	EventBus.inventory_notice.emit(LocalizationManager.tf("WEAPON_FOUND", [_display_name(id)]))
	EventBus.inventory_changed.emit()  # the bar shows the slot of a gun from now on
	return true

func is_unlocked(id: StringName) -> bool:
	return _weapons.has(id)

func has_weapon_equipped() -> bool:
	return equipped != &""

## The magazine the weapon in hand was made with, from guarded memory (0 with empty hands): the watchdog holds `max_ammo` to it.
func magazine_size() -> int:
	return SecurityVault.get_guarded_int(StringName("runtime_magazine_%s" % equipped)) if has_weapon_equipped() else 0


## A carried weapon, drawn or not; null for one still to be found.
func get_weapon(id: StringName) -> WeaponBase:
	return _weapons.get(id) as WeaponBase

func get_current_weapon() -> WeaponBase:
	return get_weapon(equipped)

func _play_mechanical(action: StringName, weapon: WeaponBase) -> void:
	if not weapon.is_inside_tree():
		return
	var clip: AudioStream = MECHANICAL_SOUNDS[equipped][action]
	if get_tree().paused:  # the pack opened from Pause: a voice in the world would wait for Resume
		AudioManager.play_sfx(clip, 0.0, &"Combat")
	else:
		AudioManager.play_sound_3d(clip, weapon.global_position)

func equip(id: StringName) -> bool:
	if not _weapons.has(id):
		return false
	if equipped == id:
		return true
	_reset_pose()
	var drawn := get_current_weapon()
	if drawn != null:
		_play_mechanical(&"holster", drawn)
		drawn.visible = false
	equipped = id
	var weapon := get_current_weapon()
	weapon.weapon_name = StringName(_display_name(id))
	weapon.visible = true
	_lamp_sent = Vector4.INF
	_motion.draw(id)
	# Equip and fire may occur in the same input frame.
	_process(0.0)
	_play_mechanical(&"draw", weapon)
	weapon_switched.emit(weapon)
	_emit_ammo()
	EventBus.inventory_notice.emit(LocalizationManager.tf("WEAPON_READY", [_display_name(id)]))
	return true

func holster() -> void:
	_reset_pose()
	var drawn := get_current_weapon()
	if drawn != null:
		_play_mechanical(&"holster", drawn)
		drawn.visible = false
	equipped = &""
	weapon_switched.emit(null)
	EventBus.inventory_notice.emit(LocalizationManager.t("WEAPON_HOLSTERED"))

## A weapon quick slot: draws the first of `ids` the player owns; pressed again, the next one,
## then the weapon is lowered and the hands are free for melee.
func cycle(ids: Array) -> void:
	var owned: Array = ids.filter(func(id: StringName) -> bool: return _weapons.has(id))
	if owned.is_empty():
		EventBus.inventory_notice.emit(LocalizationManager.t("WEAPON_NONE"))
		return
	var at: int = owned.find(equipped)
	if at < 0:
		equip(owned[0])
	elif at + 1 < owned.size():
		equip(owned[at + 1])
	else:
		holster()

## One trigger pull from the camera; an empty magazine reloads from the reserve, or says there is none.
func fire() -> bool:
	var weapon := get_current_weapon()
	var viewport := get_viewport() if is_inside_tree() else null
	var cam := viewport.get_camera_3d() if viewport != null else null
	if weapon == null or cam == null or get_tree().paused or GameManager.is_dead():
		return false
	if weapon.current_ammo <= 0 and not weapon.is_reloading() and not reload():
		var now := Time.get_ticks_msec()
		if now >= _next_dry_fire_ms:
			_next_dry_fire_ms = now + DRY_FIRE_MS
			_play_mechanical(&"empty", weapon)
			EventBus.inventory_notice.emit(LocalizationManager.t("WEAPON_NO_AMMO"))
		return false
	# No draw lockout, and a same-frame tracer still starts at the raised model.
	if weapon.can_fire() and _motion.finish_draw():
		_process(0.0)
	return weapon.fire(cam.global_position, -cam.global_transform.basis.z)

func reload() -> bool:
	var weapon := get_current_weapon()
	return weapon != null and weapon.try_reload()

func reserve() -> int:
	return maxi(0, ProgressTracker.ammo)

## Every round `id` can still fire: what is in its magazine and the shared reserve.
func rounds(id: StringName) -> int:
	var weapon := get_weapon(id)
	return reserve() + (maxi(0, weapon.current_ammo) if weapon != null else 0)

## Hands over up to `count` rounds from the reserve (a reload).
func take_ammo(count: int) -> int:
	var got := clampi(count, 0, reserve())
	ProgressTracker.add_ammo(-got)
	return got

func add_ammo(count: int) -> void:
	ProgressTracker.add_ammo(count)
	_emit_ammo()

func _emit_ammo() -> void:
	var weapon := get_current_weapon()
	var current: int = weapon.current_ammo if weapon != null else 0
	ammo_changed.emit(current, reserve())
	EventBus.ammo_changed.emit(current, reserve())

func _display_name(id: StringName) -> String:
	return LocalizationManager.name_for("ITEM_", id, String(id).capitalize())

func _exit_tree() -> void:
	if is_instance_valid(EventBus):
		EventBus.flashlight_state_changed.disconnect(_update_fill.unbind(1))
		EventBus.district_stage_changed.disconnect(_update_fill.unbind(2))
		if EventBus.district_entered.is_connected(_district_changed):
			EventBus.district_entered.disconnect(_district_changed)
		if EventBus.settings_changed.is_connected(_comfort_changed):
			EventBus.settings_changed.disconnect(_comfort_changed)
	_district_changed(&"")
