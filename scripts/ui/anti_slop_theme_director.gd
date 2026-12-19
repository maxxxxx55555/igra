# Save to: scripts/ui/anti_slop_theme_director.gd
class_name AntiSlopThemeDirector
extends RefCounted

const TEX_ROOT := "res://assets/textures/ui_craft/"

const COL_SHADOW_DEEP := Color("#070a0f")
const COL_SHADOW_MID := Color("#060f13")
const COL_IRON_DARK := Color("#18202a")
const COL_IRON_EDGE := Color("#26313e")
const COL_SODIUM_DIM := Color("#9e7832")
const COL_SODIUM_KEY := Color("#f0c46c")
const COL_SODIUM_HOT := Color("#f2c977")
const COL_PARCHMENT := Color("#e8ecef")
const COL_MUTED := Color("#8b97a6")


static func field_finish(box: StyleBoxFlat, state: StringName) -> void:
	match state:
		&"hover":
			box.border_color = COL_SODIUM_HOT
			box.border_width_top = 1
			box.shadow_color = Color(COL_SHADOW_DEEP, 0.65)
			box.shadow_size = 3
			box.shadow_offset = Vector2(0, 2)
		&"pressed", &"hover_pressed":
			box.bg_color = COL_SHADOW_DEEP
			box.border_color = COL_SODIUM_DIM
			box.border_width_bottom = 2
			box.shadow_size = 0
		&"disabled":
			box.bg_color = Color(COL_SHADOW_MID, 0.92)
			box.border_color = COL_IRON_EDGE
			box.shadow_size = 0


static func _make_box(tex_file: String, fallback_bg: Color, fallback_border: Color, left_accent: Color, pad_x: int, pad_y: int) -> StyleBox:
	var full_path := TEX_ROOT + tex_file
	if ResourceLoader.exists(full_path):
		var tex := load(full_path) as Texture2D
		if tex != null:
			var sbt := StyleBoxTexture.new()
			sbt.texture = tex
			sbt.texture_margin_left = 10.0
			sbt.texture_margin_right = 10.0
			sbt.texture_margin_top = 10.0
			sbt.texture_margin_bottom = 10.0
			sbt.content_margin_left = float(pad_x)
			sbt.content_margin_right = float(pad_x)
			sbt.content_margin_top = float(pad_y)
			sbt.content_margin_bottom = float(pad_y)
			return sbt

	var sbf := StyleBoxFlat.new()
	sbf.bg_color = fallback_bg
	sbf.border_color = fallback_border
	sbf.border_width_left = 3 if left_accent.a > 0.0 else 1
	sbf.border_width_top = 1
	sbf.border_width_right = 1
	sbf.border_width_bottom = 1
	if left_accent.a > 0.0:
		sbf.border_color = left_accent
	sbf.corner_radius_top_left = 2
	sbf.corner_radius_top_right = 2
	sbf.corner_radius_bottom_left = 2
	sbf.corner_radius_bottom_right = 2
	sbf.content_margin_left = float(pad_x)
	sbf.content_margin_right = float(pad_x)
	sbf.content_margin_top = float(pad_y)
	sbf.content_margin_bottom = float(pad_y)
	return sbf


static func build_theme(base_font: Font = null) -> Theme:
	var theme := CraftThemeBridge.build()
	if base_font != null:
		theme.default_font = base_font
	theme.default_font_size = 16

	# Visual overhaul v2: the chamfered dark-iron panel (10 px 9-slice, 8 px
	# corner cut) replaces the plain panel chrome while the canonical fonts and
	# type scale are kept by CraftThemeBridge/ThemeProvider above it.
	# Wave 3: the menu-canon panel is the photographic iron plate of the owner's
	# main menu (chamfered corners, a bronze rim, a patina surface). The v2
	# chamfer plate stays as the fallback, so no shipped texture is orphaned.
	var panel_box: StyleBox = _make_box("menu_ui_panel_9slice.webp", Color(COL_SHADOW_MID, 0.92), COL_IRON_EDGE, Color(0, 0, 0, 0), 16, 16)
	if panel_box is StyleBoxFlat:
		# The canon plate is missing: the v2 chamfer plate is the fallback.
		panel_box = _make_box("ui_panel_chamfer_9slice_v2.webp", Color(COL_SHADOW_MID, 0.92), COL_IRON_EDGE, Color(0, 0, 0, 0), 16, 16)
	theme.set_stylebox("panel", "PanelContainer", panel_box)
	theme.set_stylebox("panel", "Panel", panel_box)
	theme.set_color("font_color", "Button", COL_PARCHMENT)
	theme.set_color("font_hover_color", "Button", COL_SODIUM_HOT)
	theme.set_color("font_focus_color", "Button", COL_SODIUM_HOT)
	theme.set_color("font_pressed_color", "Button", COL_SODIUM_KEY)
	theme.set_color("font_disabled_color", "Button", COL_MUTED)
	theme.set_font_size("font_size", "Button", 18)

	theme.set_color("font_color", "Label", COL_PARCHMENT)
	theme.set_color("font_shadow_color", "Label", Color(COL_SHADOW_DEEP, 0.85))
	theme.set_constant("shadow_offset_x", "Label", 1)
	theme.set_constant("shadow_offset_y", "Label", 2)
	return theme


static func apply_main_menu_composition(menu_panel: Control, buttons_box: BoxContainer) -> void:
	if not is_instance_valid(menu_panel):
		return
	# Left-third architectural dock: leaves center/right parallax streetlight art completely clear
	menu_panel.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	menu_panel.anchor_left = 0.045
	menu_panel.anchor_right = 0.34
	menu_panel.anchor_top = 0.14
	menu_panel.anchor_bottom = 0.86
	menu_panel.offset_left = 0.0
	menu_panel.offset_right = 0.0
	menu_panel.offset_top = 0.0
	menu_panel.offset_bottom = 0.0

	if is_instance_valid(buttons_box):
		buttons_box.add_theme_constant_override("separation", 8)
		for child in buttons_box.get_children():
			if child is Button:
				var btn := child as Button
				btn.custom_minimum_size = Vector2(248.0, 56.0)
				btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
				btn.clip_text = false
				btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				apply_button_micro_feel(btn)


const BUTTON_TWEEN := &"_craft_feel_tween"


static func apply_button_micro_feel(btn: BaseButton) -> void:
	if not is_instance_valid(btn) or btn.has_meta("_craft_feel_wired"):
		return
	btn.set_meta("_craft_feel_wired", true)
	# Keep the contact rectangle and parent opacity fixed. Native state
	# styleboxes provide the immediate cue; only the button ink settles.
	btn.mouse_entered.connect(_tween_button.bind(btn, 0.94, 0.10))
	btn.focus_entered.connect(_tween_button.bind(btn, 0.94, 0.10))
	btn.mouse_exited.connect(_tween_button.bind(btn, 0.96, 0.08))
	btn.button_down.connect(_tween_button.bind(btn, 0.88, 0.06))
	btn.button_up.connect(_tween_button.bind(btn, 0.92, 0.10))
	btn.tree_exiting.connect(_reset_button_feel.bind(btn))


static func _tween_button(btn: BaseButton, weight: float, duration: float) -> void:
	if not is_instance_valid(btn) or not btn.is_inside_tree():
		return
	_reset_button_feel(btn)
	if btn.disabled or SettingsManager.get_setting("reduce_ui_motion", false) or SettingsManager.get_setting("reduce_flash", false):
		return
	var opacity := btn.self_modulate.a
	var tween := btn.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tween.set_ignore_time_scale(true).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	btn.set_meta(BUTTON_TWEEN, tween)
	btn.set_meta(&"_craft_alpha", opacity)
	tween.tween_property(btn, "self_modulate:a", opacity, duration).from(weight * opacity)
	tween.tween_callback(btn.remove_meta.bind(&"_craft_alpha"))


static func _reset_button_feel(btn: BaseButton) -> void:
	if is_instance_valid(btn):
		_stop_button_tween(btn)
		if btn.has_meta(&"_craft_alpha"):
			btn.self_modulate.a = float(btn.get_meta(&"_craft_alpha"))
			btn.remove_meta(&"_craft_alpha")


static func _stop_button_tween(btn: BaseButton) -> void:
	if not btn.has_meta(BUTTON_TWEEN):
		return
	var tween := btn.get_meta(BUTTON_TWEEN) as Tween
	if is_instance_valid(tween):
		tween.kill()
	btn.remove_meta(BUTTON_TWEEN)
