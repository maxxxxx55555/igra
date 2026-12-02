extends RefCounted
## Session 29 (the v10.0.0-ship pass), R6 the exit leaks, F19 the brightness drift and R2 the light limiter. LEAK1 every close button a screen keeps is in the tree or null: the six screens without a close button each held a
## `Button.new()` that never entered it, and at exit those six Buttons kept their theme styles, shaped texts and two fonts alive (12 ShapedTextData and 2 Font RIDs, 37 ObjectDB instances in a short run). LAMP2 the lamps do
## not flicker in step: all 48 lamps of a district started their sine at 0, so the street pulsed by 15 % and fell to a fifth of its light six times a second together (two frames of one view differed by up to 20 %).
## LIMIT1 to LIMIT3 verify the light budget, including lights that go out and relight.

const _LAMP := preload("res://scenes/props/streetlight_3d.tscn")
const _LIGHT_LIMITER := preload("res://scripts/systems/light_limiter.gd")

static func run(r: Node) -> void:
	_screens(r)
	await _lamps(r)
	await _limiter(r)

static func _screens(r: Node) -> void:
	var screens: Node = r._main.get_node_or_null("Screens")
	var data: Dictionary = screens.get("_screen_data") if screens != null else {}
	var bare: int = 0
	var orphans: int = 0
	for entry: Dictionary in data.values():
		var button: Button = entry.get("close_btn")
		bare += 1 if button == null else 0
		orphans += 1 if button != null and not button.is_inside_tree() else 0
	r._ok(not data.is_empty() and bare > 0 and orphans == 0, "LEAK1 no screen holds a close button outside the tree (%d screens, %d without a close button, %d orphans)" % [data.size(), bare, orphans])

## Twelve lit lamps 11 m apart stand on their own phases of the flicker (buckets of half a radian over the 12 rad/s sine): lamps that start together stand in one.
static func _lamps(r: Node) -> void:
	var holder := Node3D.new()
	r._main.add_child(holder)
	var lamps: Array[Node3D] = []
	for i in 12:
		var lamp := _LAMP.instantiate() as Node3D
		lamp.set("force_on", true)
		lamp.position = Vector3(float(i) * 11.0, 0.0, float(i % 3) * 7.0)
		holder.add_child(lamp)
		lamps.append(lamp)
	for _frame in 3:
		await r.get_tree().process_frame
	var phases: Dictionary = {}
	for lamp in lamps:
		phases[int(fposmod(float(lamp.get("_t")) * 12.0, TAU) / 0.5)] = true
	holder.queue_free()
	r._ok(phases.size() >= 5, "LAMP2 twelve lit lamps stand on %d of 13 phases of the flicker (one when they flicker in step)" % phases.size())

## Use nine ranked lights to test both sides of the budget. Keep the district
## lights out of the fixture so reserved and prioritized lights cannot change the result.
static func _limiter(r: Node) -> void:
	var limiter: Node = r.get_tree().root.get_node_or_null("LightLimiter")
	var camera: Camera3D = r.get_viewport().get_camera_3d()
	if limiter == null or camera == null:
		r._ok(false, "LIMIT1 the LightLimiter and a camera exist")
		return
	var others: Array[Node] = r.get_tree().get_nodes_in_group(_LIGHT_LIMITER.GROUP)
	for light: Node in others:
		light.remove_from_group(_LIGHT_LIMITER.GROUP)
	var holder := Node3D.new()
	r._main.add_child(holder)
	var at: Vector3 = camera.global_position
	var lit: Array[OmniLight3D] = []
	for i in 9:
		var light := OmniLight3D.new()
		light.light_energy = 1.0
		holder.add_child(light)
		light.global_position = at + Vector3(0.0, 0.0, -2.0 - float(i))
		lit.append(light)
	var idle := OmniLight3D.new()
	idle.light_energy = 0.0
	holder.add_child(idle)
	idle.global_position = at + Vector3(0.0, 0.0, -1.0)
	var lamp := _LAMP.instantiate() as Node3D
	holder.add_child(lamp)
	lamp.global_position = at + Vector3(1.0, 0.0, -1.5)
	var glow := lamp.get_node("Glow") as OmniLight3D
	await r.get_tree().process_frame
	limiter.call("_update_lights")
	var cap: int = _LIGHT_LIMITER.MAX_VISIBLE
	var shown: int = 0
	for i in cap:
		shown += 1 if lit[i].visible else 0
	var overflow_hidden: bool = true
	for i in range(cap, lit.size()):
		if lit[i].visible:
			overflow_hidden = false
	r._ok(shown == cap and overflow_hidden, "LIMIT1 of nine lit lights the %d nearest (MAX_VISIBLE) are shown and the rest are hidden (%d of %d shown, extra_hidden %s)" % [cap, shown, cap, overflow_hidden])
	r._ok(not idle.visible and not glow.visible, "LIMIT2 a light of no energy and the glow of a lamp that is out stay off (idle %s, glow %s)" % [idle.visible, glow.visible])
	idle.light_energy = 1.0
	limiter.call("_update_lights")
	r._ok(idle.visible, "LIMIT3 the light that was hidden for want of energy comes back when it is lit (idle %s)" % idle.visible)
	holder.queue_free()
	for light in others:
		if is_instance_valid(light):
			light.add_to_group(_LIGHT_LIMITER.GROUP)
