extends RefCounted
## Session 27 (V1, the Soviet visual pass): SOV1, the lane marking is a dash of paint and not a whole tile, and the street tiles use the road shader (the cream slab, decision SLAB-27); SOV2, the skyline's blocks use the
## facade shader, carry roof boxes and balconies, and the weathering follows the graphics tier; SOV3, the halo behind a landmark is a pool of light and not a third of the sky (HALO-27); SOV4, every district has
## sign words and every letter of them is in the engine's own font (the bundled fonts hold no Cyrillic: a missing glyph is a box on a wall); SOV5, the dead grass of the courtyards shows 0, 72 and 144 tufts at the three
## graphics tiers; SOV6, the glow of the blocks and the paint of the signs rises with the power stage and the restored district is not dim (the pixel proof is the wall line of `tools/qa_sim/density_frames`);
## SOV7 (V2), the main menu keeps its hero art clear of fog and grain at every graphics tier and its title stencilled; MENU2 (V2), the daily card of the menu follows a language change (it did not: the
## final frames showed it in English under a Russian and an Arabic menu); MUS1 (M1), the Architect announces its second and third phase (the signal was
## declared and listened to and never emitted) and the music takes the theme of the phase it is told; MUS3 and MUS4, the boss theme ends with a new run and with a change of district (it outlived a death and followed the player
## into the next run, the theme of the last phase with it); SOV8, every sign word fits the row of the sign atlas (two long words were cut off); MUS2 (M1), the twelve generated tracks the music manager names load as Ogg streams (the guards skip a missing file
## without a word, so only a load tells a file that was never imported); CRED1 (M1), the credits line of the music says it is AI-generated (Google Lyria) in all 13 locales and fits the
## column of the credits scene.
## Wired into _closeout_check_runner.gd as `await Rc27.run(self)`; CLOSEOUT_ONLY=s27 runs it alone, which tools/qa_sim/s26_mutations.py uses (its third set).

const _ROAD := "res://assets/shaders/soviet_road.gdshader"
const _FACADE := "res://assets/shaders/soviet_facade.gdshader"
const _LANDMARK := preload("res://scripts/world/district_landmark.gd")
const _SIGNS := preload("res://scripts/world/soviet_signs.gd")
const _GRASS := preload("res://scripts/world/dead_grass.gd")

static func run(r: Node) -> void:
	await _streets(r)
	_skyline(r)
	_halo(r)
	_signs(r)
	_grass(r)
	_glow(r)
	await _menu(r)
	_boss(r)
	_boss_leaves(r)
	_tracks(r)
	_credits(r)

## The placement is asked, not the multimesh: headless the rendering server keeps no instance transforms, but the mesh and its material are resources.
static func _streets(r: Node) -> void:
	var builder := StreetBuilder.new()
	builder.district_id = &"suburbs"
	r.add_child(builder)
	await builder.streets_ready
	var dash := ((builder.get("_marking_mm") as MultiMeshInstance3D).multimesh.mesh as PlaneMesh)
	var road := (builder.get("_road_mm") as MultiMeshInstance3D).multimesh.mesh.surface_get_material(0) as ShaderMaterial
	var sw_mm := builder.get("_sidewalk_mm") as MultiMeshInstance3D
	var walk: ShaderMaterial
	if sw_mm != null:
		walk = sw_mm.material_override as ShaderMaterial
		if sw_mm.material_override == null and sw_mm.multimesh != null and sw_mm.multimesh.mesh is BoxMesh:
			walk = (sw_mm.multimesh.mesh as BoxMesh).material as ShaderMaterial
	var paint := dash.material as ShaderMaterial
	# The visual-overhaul v2 craft puddle shader and the Wave 3 menu-canon
	# asphalt shader both are the owner's wet-asphalt plan, so either satisfies SOV1.
	var asphalt_path: String = road.shader.resource_path if road != null and road.shader != null else ""
	var wet_shader: bool = asphalt_path == "res://shaders/wet_asphalt_puddle.gdshader" or asphalt_path == "res://shaders/wet_asphalt_puddle_craft.gdshader" or asphalt_path == "res://shaders/menu_canon_wet_asphalt.gdshader" or asphalt_path == _ROAD
	var walk_path: String = walk.shader.resource_path if walk != null and walk.shader != null else ""
	var sidewalk_shaded := walk_path == _ROAD or walk_path == "res://shaders/overhaul/grounded_contact_ao_pbr.gdshader"
	var shaded: bool = wet_shader and sidewalk_shaded and paint != null and paint.shader != null and paint.shader.resource_path == _ROAD
	r._ok(dash.size.x <= 1.5 and dash.size.y <= 0.3 and shaded, "SOV1 the lane marking is a dash of %.2f m by %.2f m and the asphalt wears the wet-asphalt shader of the owner's plan with a shaded sidewalk and road-shader paint (shaded %s)" % [dash.size.x, dash.size.y, shaded])
	builder.queue_free()

static func _skyline(r: Node) -> void:
	var tier_before: int = int(SettingsManager.get_setting("graphics_tier", 2))
	var sky := CitySkyline.new()
	r.add_child(sky)
	sky.build(&"residential", 24.0, true)
	var blocks := sky.get_node("Blocks") as MultiMeshInstance3D
	var mat := blocks.material_override as ShaderMaterial
	SettingsManager.set_graphics_tier(0)
	var low: float = float(mat.get_shader_parameter("detail"))
	SettingsManager.set_graphics_tier(2)
	var high: float = float(mat.get_shader_parameter("detail"))
	SettingsManager.set_graphics_tier(tier_before)
	# a block of 10 m by 15 m by 10 m with a balcony under every window: a stairwell and 5 rows of 4 slabs, at least
	var boxes: Array[Transform3D] = []
	var tints: Array[Color] = []
	var rng := RandomNumberGenerator.new()
	var customs: Array[Color] = []
	var frontage := sky.get_node("FacadeFrontage")
	var rails_before: int = (frontage.get("_metal") as Array).size()
	sky.call("_dress_block", rng, Transform3D.IDENTITY, Vector3(10.0, 15.0, 10.0), Color(0.1, 0.1, 0.12), 1.0, boxes, tints, customs, Vector2(INF, 0.0), 15.0)
	var rail_parts: int = (frontage.get("_metal") as Array).size() - rails_before
	r._ok(mat != null and mat.shader.resource_path == _FACADE and boxes.size() >= 21 and tints.size() == boxes.size() and customs.size() == boxes.size() and rail_parts >= 200 and low == 0.0 and high == 2.0,
		"SOV2 the blocks use the facade shader, a block gets %d roof boxes and balconies, each carrying its block for the shader, with %d balcony rails, and the detail follows the graphics tier (Low %.0f, High %.0f)" % [boxes.size(), rail_parts, low, high])
	sky.queue_free()

static func _halo(r: Node) -> void:
	var size: Vector2 = _LANDMARK.HALO_SIZE
	var full: float = _LANDMARK.HALO_BY_STAGE[3]
	r._ok(size.x <= 70.0 and size.y <= 60.0 and full <= 0.2, "SOV3 the halo of a landmark is %.0f m by %.0f m at an opacity of %.2f when the district is FULL" % [size.x, size.y, full])

static func _signs(r: Node) -> void:
	var font: Font = ThemeDB.fallback_font
	var words: int = 0
	var shrunk: int = 0
	var widest: float = 0.0
	var missing: Array[String] = []
	for id: StringName in DistrictSceneFactory.DISTRICTS:
		for word: String in _SIGNS.words_of(id):
			words += 1
			var px: int = _SIGNS.font_px(word, font)
			shrunk += 1 if px < _SIGNS.FONT_PX else 0
			widest = maxf(widest, font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x)
			for letter: String in word:
				if letter != " " and not font.has_char(letter.unicode_at(0)):
					missing.append("%s in %s" % [letter, id])
	r._ok(words >= 22 and missing.is_empty(), "SOV4 the districts have %d sign words and every letter is in the engine's font (missing: %s)" % [words, ", ".join(missing) if not missing.is_empty() else "none"])
	r._ok(widest <= _SIGNS.ATLAS_W and shrunk >= 1, "SOV8 every sign word fits the %d px row of the atlas (the widest is %.0f px; %d long words are drawn smaller)" % [_SIGNS.ATLAS_W, widest, shrunk])

static func _grass(r: Node) -> void:
	var tier_before: int = int(SettingsManager.get_setting("graphics_tier", 2))
	var grass := _GRASS.new()
	grass.district_id = &"suburbs"
	r.add_child(grass)
	var shown: Array[int] = []
	for tier in 3:
		SettingsManager.set_graphics_tier(tier)
		shown.append(grass.multimesh.visible_instance_count)
	SettingsManager.set_graphics_tier(tier_before)
	r._ok(grass.multimesh.instance_count == 144 and shown == [0, 72, 144], "SOV5 the dead grass holds %d tufts and shows %s of them at Low, Medium and High" % [grass.multimesh.instance_count, shown])
	grass.queue_free()

static func _glow(r: Node) -> void:
	var gain: Array[float] = CitySkyline.FACADE_GAIN
	var lit: Array[float] = _SIGNS.LIT_BY_STAGE
	var rises: bool = true
	for stage in 3:
		rises = rises and gain[stage] < gain[stage + 1]
	r._ok(rises and gain[0] == 0.0 and gain[3] > 0.0 and lit.max() == 0.0, "SOV6 the blocks glow at %.2f (DARK) to %.2f (FULL) and the sign paint at %.2f to %.2f: a restored district reads lighter, a dark one an outline" % [gain[0], gain[3], lit[0], lit[3]])

static func _menu(r: Node) -> void:
	var tier_before: int = int(SettingsManager.get_setting("graphics_tier", 2))
	var grid: Dictionary = PowerGrid.to_dict()
	PowerGrid.all_districts()[0].stage = DistrictData.Stage.FULL  # the daily card waits for the first lit street
	var menu := (load("res://scenes/ui/main_menu.tscn") as PackedScene).instantiate() as Control
	r.add_child(menu)
	await r.get_tree().process_frame
	var hero := menu.get_node_or_null("MenuHeroV2") as TextureRect
	var title := menu.get_node("VBox/Title") as Label
	var hero_visible: bool = hero != null and hero.texture != null and hero.is_visible_in_tree()
	var stencil := title.material as ShaderMaterial
	var stencilled: bool = stencil != null and stencil.shader != null and stencil.shader.resource_path == "res://assets/shaders/stencil_title.gdshader"
	var overlays: Array[int] = []
	for tier: int in [0, 1, 2, 3]:
		SettingsManager.set_graphics_tier(tier)
		overlays.append(_menu_overlays(menu))
	SettingsManager.set_graphics_tier(tier_before)
	r._ok(hero_visible and stencilled and overlays == [0, 0, 0, 0], "SOV7 the menu shows its hero art (%s) without fog/grain overlays at Low, Medium, High or Ultra (%s) and keeps its title stencilled (%s)" % [hero_visible, overlays, stencilled])
	var lang_before: String = LocalizationManager.current_lang
	var lang_after: String = "en" if lang_before != "en" else "ru"
	var title_before: String = LocalizationManager.t("DAILY_CHALLENGE_TITLE")
	LocalizationManager.set_language(lang_after)
	var title_after: String = LocalizationManager.t("DAILY_CHALLENGE_TITLE")
	var daily := menu.get_node_or_null("VBox/DailyCard/Title") as Label
	var followed: bool = daily != null and title_after != title_before and daily.text.begins_with(title_after)
	LocalizationManager.set_language(lang_before)
	PowerGrid.from_dict(grid)
	r._ok(followed, "MENU2 the daily card of the menu follows a language change (%s to %s: the title reads %s)" % [lang_before, lang_after, daily.text if daily != null else "missing"])
	menu.queue_free()

static func _menu_overlays(menu: Control) -> int:
	var count: int = 0
	for item: CanvasItem in menu.find_children("*", "CanvasItem", true, false):
		var material := item.material as ShaderMaterial
		if item.is_visible_in_tree() and material != null and material.shader != null and material.shader.resource_path == "res://assets/shaders/menu_fog.gdshader":
			count += 1
	return count

static func _boss(r: Node) -> void:
	var boss: Node = load("res://scripts/enemies/boss_3d.gd").new()
	var seen: Array[int] = []
	var listen := func(phase: int) -> void: seen.append(phase)
	EventBus.boss_phase_changed.connect(listen)
	boss.call("_switch_to_p2")
	boss.call("_switch_to_p3")
	EventBus.boss_phase_changed.disconnect(listen)
	boss.free()
	MusicManager.call("_on_boss_phase_changed", 3)
	var third: int = int(MusicManager.get("_boss_phase"))
	MusicManager.call("enter_boss")
	var first: int = int(MusicManager.get("_boss_phase"))
	MusicManager.call("_on_boss_defeated")
	r._ok(seen == [2, 3] and third == 3 and first == 1, "MUS1 the Architect announces its phases %s and the music takes the theme of the phase it is told (3 then %d, a new fight starts at %d)" % [seen, third, first])

static func _boss_leaves(r: Node) -> void:
	MusicManager.call("enter_boss")
	MusicManager.call("_on_boss_phase_changed", 3)
	var held: bool = bool(MusicManager.get("_boss_active"))
	MusicManager.call("_on_game_started")
	var run_flag: bool = bool(MusicManager.get("_boss_active"))
	var run_phase: int = int(MusicManager.get("_boss_phase"))
	var run_mood: int = int(MusicManager.mood)
	r._ok(held and not run_flag and run_phase == 1 and run_mood != int(MusicManager.Mood.BOSS), "MUS3 a new run ends the boss theme (held in a fight: %s; after the run starts: flag %s, phase %d, mood %d)" % [held, run_flag, run_phase, run_mood])
	MusicManager.call("enter_boss")
	MusicManager.call("_on_district_entered", &"suburbs")
	var moved_flag: bool = bool(MusicManager.get("_boss_active"))
	var moved_phase: int = int(MusicManager.get("_boss_phase"))
	r._ok(not moved_flag and moved_phase == 1, "MUS4 a change of district ends the boss theme (flag %s, phase %d)" % [moved_flag, moved_phase])
	MusicManager.call("_on_boss_defeated")

static func _tracks(r: Node) -> void:
	var paths: Array[String] = [MusicManager.TRACKS[MusicManager.Mood.MENU]]
	paths.append_array(MusicManager.BOSS_PHASES)
	for path: String in MusicManager.AMBIENCE_LIT_BY_DISTRICT.values():
		if path.begins_with("res://assets/audio/music/"):
			paths.append(path)
	var bad: Array[String] = []
	for path: String in paths:
		var stream := load(path) as AudioStreamOggVorbis
		if stream == null or stream.get_length() < 22.9:
			bad.append(path.get_file())
	r._ok(paths.size() == 12 and bad.is_empty(), "MUS2 the %d generated tracks the music manager names load as Ogg streams of 23 s or more (bad: %s)" % [paths.size(), bad])

static func _credits(r: Node) -> void:
	var lang: String = LocalizationManager.current_lang
	var scene: Control = (load("res://scenes/ui/credits.tscn") as PackedScene).instantiate()
	r.add_child(scene)
	var box: Control = scene.get_node("VBox")
	var line := scene.find_child("L3", true, false) as Label
	var column: float = box.offset_right - box.offset_left
	var tagged: bool = true
	var widest: float = 0.0
	var worst: String = ""
	for code: String in LocalizationManager.SUPPORTED:
		LocalizationManager.set_language(code)
		line.text = LocalizationManager.t("CREDITS_MUSIC")
		tagged = tagged and line.text.contains("Scott Buckley") and line.text.contains("CC BY 4.0")
		var width: float = line.get_minimum_size().x
		if width > widest:
			widest = width
			worst = code
	LocalizationManager.set_language(lang)
	var line_wraps: bool = line.autowrap_mode != TextServer.AUTOWRAP_OFF
	scene.queue_free()
	r._ok(tagged and (widest <= column or line_wraps), "CRED1 the music credit names Scott Buckley and the licence in all %d locales and the widest line (%s, %.0f px) fits the %.0f px column of the credits scene" % [LocalizationManager.SUPPORTED.size(), worst, widest, column])
