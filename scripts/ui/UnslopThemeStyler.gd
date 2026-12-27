class_name UnslopThemeStyler
extends Node
## Apply style_tree_recursive(scene) after constructing a menu. For a standalone
## action Label, set its "ui_action" metadata to a Callable before styling.
## Set "translation_key" to opt into a catalog key separate from authored text.

const COAL := Color("#070a0f")
const SLATE := Color("#060f13")
const ELEVATED := Color("#18202a")
const EDGE := Color("#26313e")
const CHECK_EDGE := Color("#586775")
const CHECK_SIDE: int = 30
const AMBER := Color("#f0c46c")
const GOLD_HOT := Color("#f2c977")
const INK := Color("#e8ecef")
const MUTED := Color("#8b97a6")
const EMERALD := Color("#4e8c6f")
const WARMTH := Color("#d96b38")
const PANEL := SLATE
const PANEL_EDGE := EDGE

class UIWindowFrame:
	extends RefCounted

	const BACKDROP := Color(UnslopThemeStyler.COAL, 0.94)
	const SURFACE := UnslopThemeStyler.SLATE
	const BORDER := UnslopThemeStyler.EDGE
	const BRASS := UnslopThemeStyler.AMBER

	static func apply(panel: Control, title: Label) -> void:
		if panel.has_meta(&"_brass_frame"):
			return
		panel.set_meta(&"_brass_frame", true)
		# Keep the original 22/14 panel-container insets; the shader replaces
		# the fill, border and eight old corner lines in one draw.
		if panel is PanelContainer:
			var face := UnslopThemeStyler._box(Color.WHITE, Color.WHITE, 0, 22, 14)
			face.set_border_width_all(0)
			panel.add_theme_stylebox_override(&"panel", face)
		elif panel is ColorRect:
			(panel as ColorRect).color = Color.WHITE
		elif not panel is Panel:
			panel.draw.connect(func() -> void: panel.draw_rect(Rect2(Vector2.ZERO, panel.size), Color.WHITE))
		UnslopThemeStyler.glass_surface(panel, SURFACE, 1.0)
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		title.label_settings = null
		title.add_theme_font_override("font", ThemeProvider.heading_font())
		title.add_theme_font_size_override("font_size", 24)
		title.add_theme_color_override("font_color", UnslopThemeStyler.INK)
		title.add_theme_constant_override("outline_size", 0)
		title.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
		title.draw.connect(func() -> void:
			var y := title.size.y - 1.0
			var w := title.size.x
			if w > 1.0:
				title.draw_polygon(PackedVector2Array([Vector2(0, y - 1), Vector2(w, y),
					Vector2(w, y + 1), Vector2(0, y + 1)]),
					PackedColorArray([BRASS, BORDER, BORDER, BRASS]))
		)
		var scope: Node = panel
		if not panel.is_ancestor_of(title):
			while scope != null and not scope.is_ancestor_of(title):
				scope = scope.get_parent()
		elif panel.get_parent() is ColorRect and panel.get_parent().get_parent() is Control:
			# Workbench places its tab strip beside its background frame.
			scope = panel.get_parent().get_parent()
		if scope != null:
			UnslopThemeStyler._watch_actions(scope)


class TextFit:
	extends RefCounted
	var maximum: int
	var locale: String
	var caption: String
	var font: Font
	var width: float = -1.0


static var _shared_theme: Theme
static var _checkbox_icons: Dictionary = {}
static var _slider_caps: Dictionary[Color, Texture2D] = {}


static func _box(fill: Color, edge: Color, radius: int, x: float, y: float) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = edge
	box.set_border_width_all(1)
	box.set_corner_radius_all(radius)
	box.corner_detail = 3
	box.content_margin_left = x
	box.content_margin_right = x
	box.content_margin_top = y
	box.content_margin_bottom = y
	return box


const GLASS_SHADER := preload("res://assets/shaders/ui_panel.gdshader")
enum Finish { LIFT, DOWN, FOCUS, SELECTED, CARD, CARD_LIT, BAY, PRICE, SEAL, BRASS, SMOKE, PLATE }
const TILE := 40
static var _finish_atlas: ImageTexture
static var _finishes: Dictionary = {}


## Local vertex coordinates keep the shader independent of the native stylebox's UVs.
static func glass_surface(control: Control, tint: Color, trim: float) -> void:
	var mat := ShaderMaterial.new()
	mat.shader = GLASS_SHADER
	mat.set_shader_parameter(&"panel_color", tint)
	mat.set_shader_parameter(&"bracket_strength", trim * 0.76)
	mat.set_shader_parameter(&"header_warmth", trim)
	mat.set_shader_parameter(&"frame_inset", 2.75 * trim)
	mat.set_shader_parameter(&"rect_px", control.size)
	control.material = mat
	control.resized.connect(func() -> void: mat.set_shader_parameter(&"rect_px", control.size))


## All native state skins and shop inserts share one tiny atlas. Nine-slice
## corners stay cut from brass at any aspect; the original four layout margins win.
static func finish_box(original: StyleBox, finish: Finish) -> StyleBoxTexture:
	if _finish_atlas == null:
		_build_finishes()
	var pads := Vector4(original.get_margin(SIDE_LEFT), original.get_margin(SIDE_TOP),
		original.get_margin(SIDE_RIGHT), original.get_margin(SIDE_BOTTOM))
	var cache: Dictionary = _finishes[finish]
	if cache.has(pads):
		return cache[pads] as StyleBoxTexture
	var box := StyleBoxTexture.new()
	box.texture = _finish_atlas
	box.region_rect = Rect2(finish * TILE, 0, TILE, TILE)
	var rim := 10.0 if finish == Finish.PLATE else (8.0 if finish == Finish.SEAL else 3.0)
	for side: Side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		box.set_texture_margin(side, rim)
	box.content_margin_left = pads.x
	box.content_margin_top = pads.y
	box.content_margin_right = pads.z
	box.content_margin_bottom = pads.w
	cache[pads] = box
	return box


static func _build_finishes() -> void:
	var img := Image.create(TILE * Finish.size(), TILE, false, Image.FORMAT_RGBA8)
	# A restrained mix of the same lamp, glass and steel for every finish.
	var tops := PackedColorArray([
		SLATE.lerp(AMBER, 0.25), SLATE, Color.TRANSPARENT,
		SLATE.lerp(AMBER, 0.17), ELEVATED.lerp(EDGE, 0.70), ELEVATED.lerp(AMBER, 0.14),
		SLATE, SLATE.lerp(AMBER, 0.27), EMERALD.lerp(INK, 0.31), GOLD_HOT, Color(ELEVATED, 0.92),
		ELEVATED.lerp(SLATE, 0.35)])
	var bases := PackedColorArray([
		SLATE.lerp(AMBER, 0.11), SLATE.lerp(AMBER, 0.14), Color.TRANSPARENT,
		COAL.lerp(AMBER, 0.12), SLATE, SLATE.lerp(AMBER, 0.04),
		COAL.lerp(SLATE, 0.5), SLATE.lerp(AMBER, 0.15), EMERALD.lerp(INK, 0.10),
		AMBER.darkened(0.22), Color(SLATE, 0.86), SLATE.lerp(COAL, 0.45)])
	for finish in Finish.size():
		_finishes[finish] = {}
		for y in TILE:
			for x in TILE:
				var uv := Vector2(x, y) / (TILE - 1.0)
				var edge := mini(mini(x, y), mini(TILE - 1 - x, TILE - 1 - y))
				var color := tops[finish].lerp(bases[finish], uv.y)
				if finish == Finish.BAY:
					var pool := maxf(0.0, 1.0 - ((uv - Vector2(0.48, 0.54)) * 1.8).length_squared())
					color = color.lerp(AMBER.lerp(SLATE, 0.53), 0.33 * pool * pool)
				elif finish == Finish.PRICE:
					color.a = 0.60 * (1.0 - smoothstep(0.35, 1.0, uv.x))
				elif finish == Finish.FOCUS:
					color = Color(GOLD_HOT, 0.92 if edge == 1 else 0.0)
				if finish not in [Finish.PRICE, Finish.FOCUS]:
					var lit := finish in [Finish.LIFT, Finish.CARD_LIT, Finish.SELECTED]
					if edge == 0:
						color = AMBER.lerp(EDGE, 0.35) if lit else EDGE.lerp(MUTED, 0.10)
						# Catch light on the upper lip only; a luminous outline flattens a plate.
						if finish in [Finish.CARD, Finish.CARD_LIT, Finish.SELECTED]:
							color = color.lerp(GOLD_HOT if y == 0 else SLATE, 0.30 if y == 0 else 0.64)
					elif finish in [Finish.BAY, Finish.DOWN] and (x == 1 or y == 1):
						color = COAL
					elif finish in [Finish.BAY, Finish.DOWN] and (x == TILE - 2 or y == TILE - 2):
						color = EDGE.lerp(AMBER, 0.16)
					elif y == 1:
						color = color.lerp(GOLD_HOT, 0.08)
					elif y == TILE - 2:
						color = AMBER if finish == Finish.SELECTED else color.darkened(0.22)
					elif y == TILE - 3 and finish == Finish.SELECTED:
						color = color.lerp(AMBER, 0.38)
					if finish == Finish.BRASS:
						color = GOLD_HOT.lerp(AMBER.darkened(0.22), uv.y)
					# A fixed, deterministic horizontal brush. It lives on the
					# same atlas as the rim: a list never needs a grain overlay.
					var tooth := float((x * 11 + y * 29 + x * y * 5) % 17) / 16.0
					if edge > 1:
						var strength := 0.034 if finish == Finish.BRASS else 0.009
						color += Color(1.0, 0.92, 0.78, 0.0) * ((tooth - 0.5) * strength)
					elif y == 1 and finish not in [Finish.BAY, Finish.DOWN]:
						var filament := 1.0 - smoothstep(0.0, 0.58, absf(uv.x - 0.24))
						color = color.lerp(GOLD_HOT, filament * (0.15 + 0.12 * tooth))
					if finish == Finish.PLATE:
						# Fixed-length brass ticks and a narrow inner shadow, all in the nine-slice.
						var dx := mini(x, TILE - 1 - x)
						var dy := mini(y, TILE - 1 - y)
						if edge == 0:
							color = EDGE.lerp(MUTED, 0.28) if y == 0 or x == 0 else COAL
						elif edge == 1 and dx < 9 and dy < 6:
							color = EDGE.lerp(AMBER, 0.74 if y < 6 else 0.46)
						elif edge == 2:
							color = COAL.lerp(SLATE, 0.35)
					elif finish == Finish.SEAL:
						var corner := Vector2(maxf(0, 6 - mini(x, TILE - 1 - x)), maxf(0, 6 - mini(y, TILE - 1 - y)))
						color.a = clampf(6.5 - corner.length(), 0.0, 1.0)
				img.set_pixel(finish * TILE + x, y, color)
	_finish_atlas = ImageTexture.create_from_image(img)


# Listen inside the modal only. Lazy tabs get exactly the same treatment as
# their initial siblings. No polling, overlay nodes, transforms or input hooks.
static func _watch_actions(node: Node, cohort: StringName = &"") -> void:
	if not node is Control or node.has_meta(&"_brass_watch"):
		return
	node.set_meta(&"_brass_watch", true)
	if cohort.is_empty():
		cohort = StringName("brass_modal_%d" % node.get_instance_id())
	node.child_entered_tree.connect(_on_action_child.bind(cohort))
	if node is BaseButton or node is Slider or node is LineEdit:
		node.add_to_group(cohort)
		node.set_meta(&"_brass_cohort", cohort)
	if node is Button or node is TabBar or node is TabContainer:
		_style_action.call_deferred(node.get_instance_id())
	for child in node.get_children():
		_watch_actions(child, cohort)


static func _on_action_child(node: Node, cohort: StringName) -> void:
	_watch_actions(node, cohort)


# Extend native picking into free space, not the painted rectangle or the
# container's minimum size. No proxy controls, synthetic presses or input handlers.
class TouchEnvelope extends Control:
	func _has_point(point: Vector2) -> bool:
		if Rect2(Vector2.ZERO, size).has_point(point):
			return true
		var at := get_global_transform() * point
		var visual := get_global_rect().abs()
		var extra := (Vector2.ONE * UiScale.min_touch() - visual.size).max(Vector2.ZERO) * 0.5
		if not visual.grow_individual(extra.x, extra.y, extra.x, extra.y).has_point(at):
			return false
		var own_distance := at.distance_squared_to(at.clamp(visual.position, visual.end))
		var group: StringName = get_meta(&"_brass_cohort", &"")
		if group.is_empty() or not is_inside_tree():
			return false
		for other: Control in get_tree().get_nodes_in_group(group):
			if other == self or not other.is_visible_in_tree() or other.mouse_filter == Control.MOUSE_FILTER_IGNORE:
				continue
			var bounds := other.get_global_rect().abs()
			var distance := at.distance_squared_to(at.clamp(bounds.position, bounds.end))
			if distance > own_distance:
				continue
			if distance > 0.0:
				if not other is TouchEnvelope:
					continue
				var pad := (Vector2.ONE * UiScale.min_touch() - bounds.size).max(Vector2.ZERO) * 0.5
				if not bounds.grow_individual(pad.x, pad.y, pad.x, pad.y).has_point(at):
					continue
				if is_equal_approx(distance, own_distance) and other.get_instance_id() > get_instance_id():
					continue
			var parent := other.get_parent_control()
			while parent != null and (not parent.clip_contents or parent.get_global_rect().has_point(at)):
				parent = parent.get_parent_control()
			if parent == null:
				return false
		return true


static func _style_action(id: int) -> void:
	if not is_instance_id_valid(id):
		return
	var control := instance_from_id(id) as Control
	if control == null or not control.is_inside_tree():
		return
	if control is TabBar or control is TabContainer:
		for state: StringName in [&"tab_hovered", &"tab_selected", &"tab_focus"]:
			var finish := Finish.SELECTED if state == &"tab_selected" else (Finish.FOCUS if state == &"tab_focus" else Finish.LIFT)
			control.add_theme_stylebox_override(state, finish_box(control.get_theme_stylebox(state), finish))
		return
	var button := control as Button
	if button != null and button.get_script() == null and button.mouse_filter != Control.MOUSE_FILTER_IGNORE:
		# Never replace an authored script or enlarge a blank cartographic hit region.
		if not button.text.is_empty() or button is CheckBox or button is CheckButton:
			button.set_script(TouchEnvelope)
	# Empty map hit regions, check indicators and dedicated texture buttons keep their exact appearance.
	if button == null or button is CheckBox or button is CheckButton or button.text.is_empty():
		return
	# Lazy pages can supply their own 48 px rows. Allow for the press pulse
	# only where a container can reflow siblings to make room.
	if button.get_parent() is Container and button.custom_minimum_size.y >= UiScale.MIN_TOUCH:
		_fit_touch_row(button)
		if button.has_meta(&"quest_id"):
			# The journal recalculates row heights whenever its scroll area changes.
			button.minimum_size_changed.connect(_fit_touch_row.bind(button))
	for state: StringName in [&"hover", &"pressed", &"hover_pressed", &"focus"]:
		var finish := Finish.LIFT if state == &"hover" else (Finish.FOCUS if state == &"focus" else Finish.DOWN)
		if button.toggle_mode and state in [&"pressed", &"hover_pressed"]:
			finish = Finish.SELECTED
		button.add_theme_stylebox_override(state, finish_box(button.get_theme_stylebox(state), finish))
	button.mouse_entered.connect(_lift.bind(button, &"hover"))
	button.focus_entered.connect(_lift.bind(button, &"focus"))


static func _fit_touch_row(button: Button) -> void:
	if button.custom_minimum_size.y < UISFX.pulse_touch_height():
		button.custom_minimum_size.y = UISFX.pulse_touch_height()


static func _lift(button: Button, state: StringName) -> void:
	if button.disabled or bool(SettingsManager.get_setting("reduce_ui_motion", false)):
		return
	var surface := button.get_theme_stylebox(state) as StyleBoxTexture
	if surface == null or surface.texture != _finish_atlas:
		return
	var tag := StringName("_brass_" + String(state))
	if not button.has_meta(tag):
		surface = surface.duplicate() as StyleBoxTexture
		button.add_theme_stylebox_override(state, surface)
	else:
		var previous := button.get_meta(tag) as Tween
		if previous != null:
			previous.kill()
	surface.modulate_color = Color(0.85, 0.83, 0.80)
	var tween := button.create_tween()
	button.set_meta(tag, tween)
	tween.tween_property(surface, "modulate_color", Color.WHITE, 0.12).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)




## Draw an explicit steel rim and brass check at native resolution.
static func checkbox_icon(checked: bool, disabled: bool = false) -> Texture2D:
	var state: String = ("checked" if checked else "unchecked") + ("_disabled" if disabled else "")
	if _checkbox_icons.has(state):
		return _checkbox_icons[state] as Texture2D
	# Drawn at three pixels to the unit, for a phone that shows the sheet nearly twice as large.
	var img := Image.create(CHECK_SIDE * 3, CHECK_SIDE * 3, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var rim: Color = CHECK_EDGE * Color(1, 1, 1, 0.72) if disabled else AMBER if checked else CHECK_EDGE
	var plate := Rect2i(Vector2i.ZERO, img.get_size()).grow(-6)
	img.fill_rect(plate, rim)
	img.fill_rect(plate.grow(-5), SLATE if not disabled else Color("#111419"))
	if checked:
		var tick: Color = MUTED if disabled else AMBER
		for step: int in 39:  # down to the elbow, then twice as far up
			var elbow := Vector2i(22, 44) if step < 14 else Vector2i(35, 57)
			img.fill_rect(Rect2i(elbow + (Vector2i(step, step) if step < 14 else Vector2i(step - 13, 13 - step)), Vector2i(8, 9)), tick)
	var tex := ImageTexture.create_from_image(img)
	tex.set_size_override(Vector2i.ONE * CHECK_SIDE)
	_checkbox_icons[state] = tex
	return tex


## One engraved thumb per state, shared across all sliders and modal themes.
static func _slider_cap(brass: Color) -> Texture2D:
	if _slider_caps.has(brass):
		return _slider_caps[brass]
	var face := Gradient.new()
	face.offsets = PackedFloat32Array([0.0, 0.20, 0.28, 0.54, 0.63, 0.78, 0.85, 0.92, 1.0])
	face.colors = PackedColorArray([brass, brass, ELEVATED, SLATE, brass, brass.darkened(0.18), COAL, COAL, Color(COAL, 0.0)])
	var cap := GradientTexture2D.new()
	cap.width = 24
	cap.height = 24
	cap.fill = GradientTexture2D.FILL_RADIAL
	cap.fill_from = Vector2(0.5, 0.5)
	cap.fill_to = Vector2(1.0, 0.5)
	cap.gradient = face
	_slider_caps[brass] = cap
	return cap


## Native popups and tooltips live in separate windows, outside the
## UIWindowFrame subtree. Supply their types on the inherited theme.
static func apply_instrument_skin(skin: Theme) -> void:
	# Ordinary buttons and their dropdowns share a quiet underline.
	for state: StringName in [&"hover", &"pressed", &"hover_pressed"]:
		var action := skin.get_stylebox(state, &"Button") as StyleBoxFlat
		if action != null:
			action.border_width_left = 0
			action.border_width_bottom = 2
	var shell := finish_box(_box(SLATE, EDGE, 0, 14, 10), Finish.CARD)
	var seat := finish_box(_box(COAL, EDGE, 0, 1, 1), Finish.BAY)
	var brass := finish_box(_box(AMBER, GOLD_HOT, 0, 0, 0), Finish.BRASS)
	for slider: StringName in [&"HSlider", &"VSlider"]:
		skin.set_icon(&"grabber", slider, _slider_cap(AMBER))
		skin.set_icon(&"grabber_highlight", slider, _slider_cap(GOLD_HOT))
		skin.set_icon(&"grabber_disabled", slider, _slider_cap(MUTED))
	skin.set_stylebox(&"panel", &"TooltipPanel", shell)
	skin.set_color(&"font_color", &"TooltipLabel", INK)
	skin.set_color(&"font_shadow_color", &"TooltipLabel", Color.TRANSPARENT)
	skin.set_stylebox(&"panel", &"PopupMenu", shell)
	skin.set_stylebox(&"hover", &"PopupMenu", finish_box(shell, Finish.LIFT))
	skin.set_color(&"font_color", &"PopupMenu", INK)
	skin.set_color(&"font_hover_color", &"PopupMenu", GOLD_HOT)
	skin.set_color(&"font_disabled_color", &"PopupMenu", MUTED)
	skin.set_constant(&"v_separation", &"PopupMenu", 32)
	skin.set_constant(&"h_separation", &"PopupMenu", 12)
	skin.set_stylebox(&"background", &"ProgressBar", seat)
	skin.set_stylebox(&"fill", &"ProgressBar", brass)
	skin.set_color(&"font_color", &"ProgressBar", INK)
	skin.set_color(&"font_outline_color", &"ProgressBar", COAL)
	skin.set_constant(&"outline_size", &"ProgressBar", 2)
	for axis: StringName in [&"VScrollBar", &"HScrollBar"]:
		var rail := _box(COAL, EDGE, 0, 4, 4)
		var handle := finish_box(rail, Finish.BRASS)
		skin.set_stylebox(&"scroll", axis, finish_box(rail, Finish.BAY))
		skin.set_stylebox(&"scroll_focus", axis, finish_box(rail, Finish.SMOKE))
		skin.set_stylebox(&"grabber", axis, finish_box(rail, Finish.LIFT))
		skin.set_stylebox(&"grabber_highlight", axis, handle)
		skin.set_stylebox(&"grabber_pressed", axis, handle)


static func build_release_theme() -> Theme:
	var skin := Theme.new()
	skin.default_font_size = 16
	var panel := _box(PANEL, PANEL_EDGE, 6, 12.0, 10.0)
	panel.shadow_size = 3
	panel.shadow_offset = Vector2(0.0, 2.0)
	panel.shadow_color = Color(0.0, 0.0, 0.0, 0.28)
	var normal := _box(SLATE, EDGE, 4, 10.0, 5.0)
	var hover := _box(Color("#232322"), AMBER, 4, 10.0, 5.0)
	hover.shadow_color = Color(AMBER, 0.22)
	hover.shadow_size = 2
	var down := _box(Color("#30261a"), PANEL_EDGE, 4, 10.0, 5.0)
	var locked := _box(Color("#111419"), Color("#30353a"), 4, 10.0, 5.0)
	var focus := _box(Color.TRANSPARENT, INK, 4, 0.0, 0.0)
	focus.draw_center = false
	skin.set_stylebox(&"panel", &"PanelContainer", panel)
	skin.set_stylebox(&"panel", &"Panel", panel)
	skin.set_stylebox(&"normal", &"Button", normal)
	skin.set_stylebox(&"hover", &"Button", hover)
	skin.set_stylebox(&"pressed", &"Button", down)
	skin.set_stylebox(&"hover_pressed", &"Button", down)
	skin.set_stylebox(&"disabled", &"Button", locked)
	skin.set_stylebox(&"focus", &"Button", focus)
	# Explicit check indicators keep a visible rim over #060f13 cards.
	skin.set_icon(&"unchecked", &"CheckBox", checkbox_icon(false))
	skin.set_icon(&"checked", &"CheckBox", checkbox_icon(true))
	skin.set_icon(&"unchecked_disabled", &"CheckBox", checkbox_icon(false, true))
	skin.set_icon(&"checked_disabled", &"CheckBox", checkbox_icon(true, true))
	skin.set_color(&"checkbox_unchecked_color", &"CheckBox", Color.WHITE)
	skin.set_color(&"checkbox_checked_color", &"CheckBox", Color.WHITE)
	skin.set_color(&"font_color", &"Label", INK)
	skin.set_color(&"font_color", &"Button", INK)
	skin.set_color(&"font_hover_color", &"Button", AMBER)
	skin.set_color(&"font_pressed_color", &"Button", INK)
	skin.set_color(&"font_disabled_color", &"Button", MUTED)
	skin.set_constant(&"h_separation", &"Button", 6)
	skin.set_type_variation(&"ShopActionLabel", &"Label")
	skin.set_stylebox(&"normal", &"ShopActionLabel", normal)
	skin.set_type_variation(&"WarmthBar", &"ProgressBar")
	skin.set_stylebox(&"background", &"ProgressBar", _box(COAL, EDGE, 3, 1, 1))
	skin.set_stylebox(&"fill", &"ProgressBar", _box(AMBER, AMBER, 3, 0, 0))
	skin.set_stylebox(&"fill", &"WarmthBar", _box(WARMTH, WARMTH, 3, 0, 0))
	skin.set_color(&"font_color", &"ProgressBar", INK)
	skin.set_color(&"font_outline_color", &"ProgressBar", COAL)
	skin.set_constant(&"outline_size", &"ProgressBar", 3)
	for tab_type: StringName in [&"TabBar", &"TabContainer"]:
		skin.set_stylebox(&"tab_unselected", tab_type, normal)
		skin.set_stylebox(&"tab_selected", tab_type, down)
		skin.set_stylebox(&"tab_hovered", tab_type, hover)
		skin.set_stylebox(&"tab_disabled", tab_type, locked)
		skin.set_stylebox(&"tab_focus", tab_type, focus)
		skin.set_color(&"font_selected_color", tab_type, AMBER)
		skin.set_color(&"font_unselected_color", tab_type, INK)
		skin.set_color(&"font_disabled_color", tab_type, MUTED)
	skin.set_stylebox(&"panel", &"TabContainer", panel)
	apply_instrument_skin(skin)
	return skin


static func style_tree_recursive(root: Node) -> void:
	if not is_instance_valid(root):
		return
	if _shared_theme == null:
		_shared_theme = build_release_theme()
	_style_branch(root, false)


static func _style_branch(node: Node, inherited: bool) -> void:
	var control := node as Control
	if control != null:
		if not inherited or control.theme != null:
			control.theme = _shared_theme
		if control is Button or control is Label:
			_style_text(control)
		elif control is ProgressBar:
			if control.is_in_group(&"warmth") or "warmth" in String(control.name).to_lower():
				control.theme_type_variation = &"WarmthBar"
	for child: Node in node.get_children():
		_style_branch(child, control != null)


static func _style_text(control: Control) -> void:
	var button := control as Button
	var label := control as Label
	var key := String(control.get_meta(&"translation_key", ""))
	if button != null:
		if not key.is_empty():
			button.text = key
		if control.has_meta(&"locked"):
			button.disabled = bool(control.get_meta(&"locked"))
		button.clip_text = true
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		if button.get_class() == "Button":
			button.flat = false
		button.custom_minimum_size.y = maxf(button.custom_minimum_size.y, UiScale.min_touch())
	else:
		if not key.is_empty():
			label.text = key
		# Wrapped descriptions retain their full vertical minimum size.
		if label.autowrap_mode != TextServer.AUTOWRAP_OFF:
			return
		label.clip_text = true
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		var binding: Variant = label.get_meta(&"ui_action") if label.has_meta(&"ui_action") else null
		if binding is Callable and (binding as Callable).is_valid():
			_bind_label_action(label, binding as Callable)
		elif label.text.strip_edges().to_upper() in ["BUY", "КУПИТЬ", "UNLOCK", "РАЗБЛОКИРОВАТЬ"]:
			if not label.get_parent() is BaseButton:
				label.theme_type_variation = &"ShopActionLabel"
				label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				label.custom_minimum_size.y = maxf(label.custom_minimum_size.y, UiScale.min_touch())
	# Source keys stay on controls so a locale switch can retranslate them.
	if not control.has_meta(&"_sodium_fit"):
		var base_size := control.get_theme_font_size(&"font_size")
		if label != null and label.label_settings != null:
			base_size = label.label_settings.font_size
			label.label_settings = label.label_settings.duplicate() as LabelSettings
		var cache := TextFit.new()
		cache.maximum = base_size
		control.set_meta(&"_sodium_fit", cache)
	var fit: Callable = _fit_text.bind(control)
	if not control.draw.is_connected(fit):
		control.draw.connect(fit, CONNECT_DEFERRED)
		fit.call_deferred()


static func _bind_label_action(label: Label, action: Callable) -> void:
	var button := label.get_node_or_null(^"_SodiumAction") as Button
	if button == null:
		button = Button.new()
		button.name = &"_SodiumAction"
		button.clip_text = true
		label.add_child(button)
		label.self_modulate.a = 0.0
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if button.has_meta(&"_sodium_binding"):
		var previous: Callable = button.get_meta(&"_sodium_binding")
		if previous.is_valid() and button.pressed.is_connected(previous):
			button.pressed.disconnect(previous)
	button.pressed.connect(action)
	button.set_meta(&"_sodium_binding", action)
	button.text = label.text
	button.disabled = bool(label.get_meta(&"locked", false))
	label.custom_minimum_size = label.custom_minimum_size.max(Vector2.ONE * UiScale.min_touch())
	button.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


static func _fit_text(control: Control) -> void:
	if not is_instance_valid(control) or not control.is_inside_tree() or control.size.x < 1.0:
		return
	var button := control as Button
	var label := control as Label
	var font := control.get_theme_font(&"font")
	var bounds: StyleBox = control.get_theme_stylebox(&"normal")
	var available := control.size.x - bounds.get_minimum_size().x
	var source: String
	if button != null:
		source = button.text
		if button.icon != null:
			available -= button.icon.get_width() + button.get_theme_constant(&"h_separation")
	else:
		source = label.text
		var action_button := label.get_node_or_null(^"_SodiumAction") as Button
		if action_button != null:
			if action_button.text != source:
				action_button.text = source
			return
		if label.label_settings != null and label.label_settings.font != null:
			font = label.label_settings.font
	if control.can_auto_translate():
		source = control.tr(source)
	var cache := control.get_meta(&"_sodium_fit") as TextFit
	var locale := TranslationServer.get_locale()
	if cache.caption == source and cache.locale == locale and cache.font == font and cache.width == available:
		return
	cache.caption = source
	cache.locale = locale
	cache.font = font
	cache.width = available
	var size_px := cache.maximum
	var min_px := mini(size_px, 12)
	while size_px > min_px and font.get_string_size(source, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x > available:
		size_px -= 1
	if label != null and label.label_settings != null:
		if label.label_settings.font_size != size_px:
			label.label_settings.font_size = size_px
	elif control.get_theme_font_size(&"font_size") != size_px:
		control.add_theme_font_size_override(&"font_size", size_px)
