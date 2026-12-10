extends Node

const PLAYER := preload("res://scripts/player/player_3d.gd")
const SHADOW := preload("res://scripts/enemies/shadow_3d.gd")
const AUDIO := preload("res://scripts/systems/audio_manager.gd")
class BeamFixture extends CharacterBody3D:
	var flashlight_enabled := true
	var flashlight := SpotLight3D.new()
	var focused := false

	func is_beam_focused() -> bool:
		return focused

var failures := 0

func expect(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("Twilight check failed: ", label)

func _ready() -> void:
	await get_tree().process_frame
	var player := PLAYER.new()
	var shadow := SHADOW.new()
	player.battery = 19.0
	var result := HorrorTension.trigger_flashlight_overdrive(Vector3.ZERO, player.battery)
	expect(not result.triggered, "reserve prevents unaffordable pulse")
	var lit := player.get_visibility_scale()
	player.flashlight_enabled = false
	expect(player.get_visibility_scale() <= lit * 0.5, "dark walking signature")
	player.flashlight_enabled = true
	player.battery = 20.0
	result = HorrorTension.trigger_flashlight_overdrive(Vector3.ZERO, player.battery)
	player.consume_battery(result.battery_cost)
	expect(player.is_beam_focused() and is_equal_approx(player.battery, 2.0), "focus spends charge")
	expect(not HorrorTension.trigger_flashlight_overdrive(Vector3.ZERO, 100.0).triggered, "pulse cooldown")
	shadow.player_ref = player
	shadow.hp = 20.0
	shadow._handle_light_reaction(0.05)
	expect(shadow.ai_state != BaseMonster.State.FLEE, "unlit shadow holds position")
	shadow._is_in_flashlight = true
	shadow._handle_light_reaction(0.05)
	expect(shadow.ai_state == BaseMonster.State.FLEE and shadow._teleport_cooldown > 0.0, "focus deters shadow teleport")
	player.consume_battery(200.0)
	expect(player.battery == 0.0, "battery floor")
	player.add_battery(2000.0)
	expect(player.battery == player.battery_max, "battery ceiling")
	shadow.free()
	player.free()
	await _check_reveal()
	for mobile in [true, false]:
		var manager := AUDIO.new()
		manager._voice_limit = 24 if mobile else 48
		manager._spatial_limit = AUDIO.spatial_voice_limit(mobile)
		add_child(manager)
		var voices: Array[WeakRef] = []
		for i in 60:
			var voice := manager.play_sound_3d(AudioManager.HURT_SFX, Vector3.ZERO, -60.0, &"UI")
			if voice != null:
				voices.append(weakref(voice))
		expect(voices.size() == manager._spatial_limit, "saturated pool preserves tails")
		expect(manager._pool.size() + voices.size() + 5 <= (24 if mobile else 48), "platform voice budget")
		var beds: Array[AudioStreamPlayer] = []
		for i in manager._voice_limit:
			if not manager.has_voice_room():
				break
			var bed := AudioStreamPlayer.new()
			bed.stream = AudioManager.WIND_SFX
			bed.volume_db = -80.0
			add_child(bed)
			bed.play()
			beds.append(bed)
		manager.play_sfx(AudioManager.HURT_SFX, -60.0, &"UI")
		expect(not manager._pool[0].playing, "other buses count toward the voice limit")
		for bed in beds:
			bed.free()
		remove_child(manager)
		expect(manager._pool.is_empty() and manager._pool_3d.is_empty(), "teardown empties pools")
		manager.free()
		for ref in voices:
			expect(ref.get_ref() == null, "teardown frees positional voice")
	print("Twilight checks: ", failures, " failures")
	GameManager.quit_game(0 if failures == 0 else 1)

func _check_reveal() -> void:
	var holder := BeamFixture.new()
	add_child(holder)
	holder.add_child(holder.flashlight)
	holder.flashlight.spot_range = 30.0
	var reveal := preload("res://scripts/gameplay/flashlight_reveal.gd").new()
	reveal.player = holder
	holder.add_child(reveal)
	var document := Node3D.new()
	document.add_to_group(&"pickup")
	add_child(document)
	document.position = Vector3.FORWARD * 18.0
	var paper := MeshInstance3D.new()
	paper.mesh = BoxMesh.new()
	document.add_child(paper)
	expect(not reveal.wanted().has(paper), "regular beam has limited reach")
	holder.focused = true
	expect(reveal.wanted().has(paper), "focus reveals a distant document")
	holder.flashlight.rotation.y = PI
	expect(not reveal.wanted().has(paper), "aim gates the reveal")
	holder.flashlight.rotation.y = 0.0
	holder.flashlight_enabled = false
	expect(not reveal.wanted().has(paper), "darkness removes the distant highlight")
	holder.flashlight_enabled = true
	var wall := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	collider.shape = BoxShape3D.new()
	wall.add_child(collider)
	wall.position = Vector3.FORWARD * 9.0
	add_child(wall)
	await get_tree().physics_frame
	await get_tree().physics_frame
	expect(not reveal.wanted().has(paper), "walls occlude the reveal")
	wall.free()
	document.free()
	holder.free()
