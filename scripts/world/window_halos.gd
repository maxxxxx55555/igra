extends RefCounted
## WindowHalos (Session 28, V1): the faint glow a lit pane throws on the wall round it. One MultiMesh of larger additive quads a centimetre behind the glass, one per pane (window_halo.gdshader), lit with the panes by
## their power stage. The skyline owns the panes and sets each halo's colour to its pane's lamp (black for a dark pane, which adds nothing); the Low tier keeps them hidden.

const _SHADER := preload("res://assets/shaders/window_halo.gdshader")
## The quad is this many times the pane. It is never drawn without power.
const SCALE: float = 1.78
## The render priority of both additive shaders of V1 (the halos and the lamp cones: scripts/world/lamp_details.gd): at the default they were sorted before something that the flashlight draws, and with it on a cone was a cream pyramid that
## hid what stood behind it and a halo a pale block (launches 9 to 12 of Session 28, V1B); sorted after every other transparent object they are what they were with it off.
const RENDER_PRIORITY: int = 5
const BY_STAGE: Array[float] = [0.0, 0.38, 0.76, 1.12]

static func build(parent: Node3D, panes: Array[Transform3D], pane_size: Vector2) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var quad := QuadMesh.new()
	quad.size = pane_size * SCALE
	mm.mesh = quad
	mm.instance_count = panes.size()
	for i in panes.size():
		mm.set_instance_transform(i, Transform3D(panes[i].basis, panes[i].origin - panes[i].basis.z * 0.01))
		mm.set_instance_color(i, Color.BLACK)
	var material := ShaderMaterial.new()
	material.shader = _SHADER
	material.render_priority = RENDER_PRIORITY
	material.set_shader_parameter("scale", SCALE)
	var halos := MultiMeshInstance3D.new()
	halos.name = "WindowHalos"
	halos.visible = false
	halos.multimesh = mm
	halos.material_override = material
	halos.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	halos.add_to_group(&"rehearsed")  # drawn once behind the curtain: scripts/world_env_setup.gd
	parent.add_child(halos)
	return halos

static func set_stage(halos: MultiMeshInstance3D, stage: int, detail: float) -> void:
	if stage < 0 or stage >= BY_STAGE.size():
		stage = 0
	(halos.material_override as ShaderMaterial).set_shader_parameter("strength", BY_STAGE[stage])
	halos.visible = stage > 0 and detail > 0.5
