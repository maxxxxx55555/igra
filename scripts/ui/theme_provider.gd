# Shared quiet controls and bundled natural-case typography.
class_name ThemeProvider
extends RefCounted

# One palette (owner canon 2026-10-29): inventory, shop, menus and HUD read these tokens; InvKit takes them too.
const COLOR_BG_DARK   := Color("#070a0f")   # bg-deep (owner canon 2026-10-29, docs/STYLE_GUIDE.md section 8)
const COLOR_BG_PANEL  := Color("#060f13")   # panel
const COLOR_BG_PANEL2 := Color("#18202a")   # panel-hover (чуть светлее)
const COLOR_BORDER    := Color("#26313e")   # cold steel frame; brass is reserved for active edges
const COLOR_AMBER     := Color("#f0c46c")   # brass — акцент, активное
const COLOR_AMBER_DIM := Color("#9e8645")   # brass-dim — неактивное; doubles as the essential focus-edge token
# Accessibility settings preserve the existing bone subtitle preset and
# the two-pixel keyboard focus tone independently of the active button fill.
const COLOR_BRASS_WORN := Color("#7d6336")   # tarnished brass: scroll grabbers, the held flashlight
const COLOR_CAPTION_WHITE := Color("#d8d5cc")
const COLOR_FOCUS := Color("#c9a24a")
const COLOR_PATRON := Color("#f0c46c")
const COLOR_AMBER_HI  := Color("#f2c977")   # bone — заголовки
const COLOR_TEXT      := Color("#e8ecef")   # bone-text
const COLOR_TEXT_DIM  := Color("#8b97a6")   # steel-text
const COLOR_DANGER    := Color("#c24848")   # ember (fills only)
const COLOR_DANGER_TEXT := Color("#e8695a") # ember lifted for small danger/requirement text on dark fills: #c24848 fails 3:1 there
const COLOR_IRON      := Color("#18202a")   # Wave 2: dark-iron action fill, never a flat amber slab
const COLOR_SODIUM    := Color("#f0c46c")   # Wave 2: sodium key for the 3-4 px left accent and press glow
const COLOR_TEXT_LIGHT := Color("#e8ecef")  # Wave 2: legible parchment on iron

const FONT_SIZE_BODY: int = 16
const SCROLLBAR_MARGIN: float = 5.0
const FONT_SIZE_TITLE: int = 22
const FONT_SIZE_BUTTON: int = 20
const FULL_BODY_FONT: String = "res://assets/fonts/RobotoCondensed-Full-VF.ttf"

## The owner reserves Bebas for the menu wordmark; controls use bundled medium Roboto.
const HEADING_EMBOLDEN: float = 0.35

## Snap responsive sizes to the same steps as the authored scenes.
const SIZE_LADDER := [8, 9, 10, 11, 12, 13, 14, 15, 16, 18, 20, 22, 24, 28, 30, 32, 36, 44, 64]

static func size_step(px: float) -> int:
	var best: int = SIZE_LADDER[0]
	for candidate: int in SIZE_LADDER:
		if absf(candidate - px) > absf(best - px):
			break
		best = candidate
	return best


static func _bold(base: Font) -> Font:
	var f := FontVariation.new()
	f.base_font = base
	f.variation_embolden = HEADING_EMBOLDEN
	f.spacing_glyph = 1  # Bebas is set tight; a pixel of tracking lets the capitals breathe
	return f

static var _heading: Font
static var _mono: Font
static var _fonts: Dictionary = {}

## Reuse bundled font caches; private copies disable operating-system substitution.
static func _font_set() -> Dictionary:
	if _fonts.is_empty():
		var body := load(FULL_BODY_FONT) as FontFile
		body = body.duplicate() as FontFile
		body.allow_system_fallback = false
		# Bitmap oversampling preserves scaled text without MSDF contour artifacts.
		body.oversampling = 2.0
		body.fallbacks = []
		var display := load("res://assets/fonts/BebasNeue-Regular.ttf") as FontFile
		display = display.duplicate() as FontFile
		display.allow_system_fallback = false
		display.oversampling = 2.0
		display.fallbacks = []
		var heading: Font = _bold(display)
		heading.fallbacks = [body]
		# Numbers: the face of the interface with figures of one width. A typewriter face made the corner of the screen look like an old terminal.
		var mono := FontVariation.new()
		mono.base_font = body
		mono.variation_opentype = {"wght": 560.0}
		mono.opentype_features = {"tnum": 1}
		var medium := FontVariation.new()
		medium.base_font = body
		medium.variation_opentype = {"wght": 500.0}
		var strong := FontVariation.new()
		strong.base_font = body
		strong.variation_opentype = {"wght": 600.0}
		_fonts = {"body": body, "heading": strong, "button": medium, "wordmark": heading, "mono": mono}
	return _fonts

## Quiet control hierarchy: emphasis belongs to the action, not its frame.
static func button_style(state: StringName = &"normal", kind: StringName = &"ghost", active: bool = false) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color.TRANSPARENT
	# Insets never change between states: a press must not move the caption.
	box.content_margin_left = 18.0
	box.content_margin_right = 18.0
	box.content_margin_top = 10.0
	box.content_margin_bottom = 10.0
	var raised := kind == &"primary"
	var accent := COLOR_DANGER_TEXT if kind == &"danger" else COLOR_SODIUM
	if raised:
		box.bg_color = COLOR_IRON
		box.shadow_color = Color(COLOR_BG_DARK, 0.52)
		box.shadow_size = 4
		box.shadow_offset = Vector2(0, 2)
	elif kind == &"row":
		box.border_width_bottom = 1
		box.border_color = Color(COLOR_TEXT_DIM, 0.2)
	if raised or active:
		box.border_width_left = 3
		box.border_color = accent
	if state == &"hover":
		box.bg_color = COLOR_BORDER if raised else COLOR_BG_PANEL2
		box.border_width_left = 4 if raised else 2
		box.border_color = accent
	elif state in [&"pressed", &"hover_pressed"]:
		box.shadow_size = 0
		box.bg_color = COLOR_BG_DARK
		box.border_width_left = 4
		box.border_color = accent
	elif state == &"focus":
		box.draw_center = false
		box.shadow_size = 0
		box.set_border_width_all(2)
		box.border_color = COLOR_FOCUS
	elif state == &"disabled":
		box.bg_color = Color.TRANSPARENT
		box.shadow_size = 0
		box.set_border_width_all(0)
	return box

static func style_control(button: Button, kind: StringName = &"ghost", active: bool = false) -> void:
	for state: StringName in [&"normal", &"hover", &"pressed", &"hover_pressed", &"disabled", &"focus"]:
		button.add_theme_stylebox_override(state, button_style(state, kind, active))
	var ink := COLOR_AMBER if active else COLOR_TEXT_LIGHT
	var hot := COLOR_DANGER_TEXT if kind == &"danger" else COLOR_AMBER_HI
	button.add_theme_color_override("font_color", hot if kind == &"danger" else ink)
	button.add_theme_color_override("font_hover_color", hot)
	button.add_theme_color_override("font_focus_color", hot)
	button.add_theme_color_override("font_pressed_color", hot)
	button.add_theme_color_override("font_hover_pressed_color", hot)
	AntiSlopThemeDirector.apply_button_micro_feel(button)
	button.custom_minimum_size.y = maxf(button.custom_minimum_size.y, 48.0)
	button.focus_mode = Control.FOCUS_ALL

static func wordmark_font() -> Font:
	return _font_set()["wordmark"]

## The face of the buttons, for a Label that heads a screen (v10 N016): a plain Label takes the body face of its theme.
static func heading_font() -> Font:
	if _heading == null:
		_heading = _font_set()["heading"]
	return _heading

static func mono_font() -> Font:
	if _mono == null:
		_mono = _font_set()["mono"]
	return _mono

static func build_theme() -> Theme:
	var theme := Theme.new()
	var fonts: Dictionary = _font_set()
	var font_body: Font = fonts["body"]
	var font_heading: Font = fonts["heading"]
	var font_panel: Font = fonts["button"]
	var font_mono: Font = fonts["mono"]
	theme.default_font = font_body
	theme.set_font(&"font", &"Label", font_body)
	theme.set_font(&"font", &"Button", font_panel)
	theme.set_font(&"font", &"PanelContainer", font_panel)
	theme.set_font(&"font", &"RichTextLabel", font_body)
	theme.set_font(&"font", &"LineEdit", font_mono)
	theme.set_font(&"font", &"TextEdit", font_mono)
	theme.set_font(&"font", &"OptionButton", font_panel)
	theme.set_font(&"font", &"TabBar", font_panel)

	# Reading surfaces use spacing and tone, without a frame around every region.
	var panel_sb := StyleBoxFlat.new()
	panel_sb.bg_color = COLOR_BG_PANEL
	panel_sb.border_color = COLOR_BORDER
	panel_sb.set_border_width_all(1)
	panel_sb.shadow_color = Color(COLOR_BG_DARK, 0.56)
	panel_sb.shadow_size = 8
	panel_sb.shadow_offset = Vector2(0, 4)
	panel_sb.set_corner_radius_all(0)
	panel_sb.set_content_margin_all(12)
	theme.set_stylebox("panel", "Panel", panel_sb)
	theme.set_stylebox("panel", "PanelContainer", panel_sb)
	var panel2 := panel_sb.duplicate() as StyleBoxFlat
	panel2.bg_color = COLOR_BG_PANEL2
	theme.set_stylebox("panel", "Frame", panel2)
	theme.set_color("font_color", "Label", COLOR_TEXT)
	theme.set_font_size("font_size", "Label", FONT_SIZE_BODY)

	# Ordinary actions are quiet; explicit primary actions carry the emphasis.
	var btn_n := button_style(&"normal")
	var btn_h := button_style(&"hover")
	var btn_p := button_style(&"pressed")
	# Focus outlines cannot cover the underlying action label.
	var btn_focus := button_style(&"focus")
	var btn_d := button_style(&"disabled")
	theme.set_stylebox("normal", "Button", btn_n)
	theme.set_stylebox("hover", "Button", btn_h)
	theme.set_stylebox("pressed", "Button", btn_p)
	theme.set_stylebox("hover_pressed", "Button", btn_p)
	theme.set_stylebox("focus", "Button", btn_focus)
	theme.set_stylebox("disabled", "Button", btn_d)
	theme.set_stylebox("focus", "LineEdit", btn_focus)
	theme.set_color("font_color", "Button", COLOR_TEXT)
	theme.set_color("font_hover_color", "Button", COLOR_AMBER_HI)
	theme.set_color("font_disabled_color", "Button", COLOR_TEXT_DIM)
	theme.set_color("font_pressed_color", "Button", COLOR_TEXT)
	theme.set_font_size("font_size", "Button", FONT_SIZE_BUTTON)

	# Keep the native popups and knob icons, then set geometry for our own rails.
	UnslopThemeStyler.apply_instrument_skin(theme)
	# Functional progress retains its status colour.
	var pb_bg := StyleBoxFlat.new()
	pb_bg.bg_color = COLOR_BG_DARK
	pb_bg.border_color = COLOR_BORDER
	pb_bg.set_border_width_all(1)
	pb_bg.set_corner_radius_all(2)
	var pb_fill := StyleBoxFlat.new()
	pb_fill.bg_color = COLOR_AMBER
	pb_fill.set_corner_radius_all(2)
	theme.set_stylebox("background", "ProgressBar", pb_bg)
	theme.set_stylebox("fill", "ProgressBar", pb_fill)

	# The drag lane remains 48 px. Paint a slim 4 px worn-brass spine right-aligned near the panel edge.
	for axis: StringName in [&"VScrollBar", &"HScrollBar"]:
		var ink := {&"scroll": Color(COLOR_IRON, 0.42), &"scroll_focus": COLOR_BORDER, &"grabber": COLOR_BRASS_WORN,
			&"grabber_highlight": COLOR_AMBER_DIM, &"grabber_pressed": COLOR_AMBER}
		for state: StringName in ink:
			var rail := StyleBoxFlat.new()
			rail.bg_color = ink[state]
			rail.set_corner_radius_all(2)
			rail.set_content_margin_all(SCROLLBAR_MARGIN)
			if axis == &"VScrollBar":
				rail.content_margin_left = 40.0
				rail.content_margin_right = 8.0
				rail.expand_margin_left = -38.0
				rail.expand_margin_right = -6.0
			else:
				rail.content_margin_top = 40.0
				rail.content_margin_bottom = 8.0
				rail.expand_margin_top = -38.0
				rail.expand_margin_bottom = -6.0
			theme.set_stylebox(state, axis, rail)
	for state: StringName in [&"slider", &"grabber_area", &"grabber_area_highlight"]:
		var track := StyleBoxFlat.new()
		track.bg_color = COLOR_BORDER if state == &"slider" else (COLOR_SODIUM if state == &"grabber_area" else COLOR_AMBER_HI)
		track.set_corner_radius_all(2)
		track.content_margin_top = 2.0
		track.content_margin_bottom = 2.0
		theme.set_stylebox(state, &"HSlider", track)
	return _scale(theme, font_heading, font_mono)

## W9 of docs/VISUAL_PASS.md section 8: the type scale (Display 44, Huge 30, Title 22, Body 16, Small 13, Mono 15) as label variations that a screen picks by name (theme_type_variation), the titles on the heading face, and the
## option buttons given the brass focus ring and the dimmed disabled fill of the buttons.
const FONT_SIZE_DISPLAY: int = 44
const FONT_SIZE_HUGE: int = 30
const FONT_SIZE_SMALL: int = 13
const FONT_SIZE_MONO: int = 15

static func _scale(theme: Theme, heading: Font, mono: Font) -> Theme:
	var scale: Dictionary = {
		&"DisplayLabel": [FONT_SIZE_DISPLAY, heading], &"HugeLabel": [FONT_SIZE_HUGE, heading], &"TitleLabel": [FONT_SIZE_TITLE, heading],
		&"SmallLabel": [FONT_SIZE_SMALL, null], &"MonoLabel": [FONT_SIZE_MONO, mono]}
	for variation: StringName in scale:
		theme.set_type_variation(variation, &"Label")
		theme.set_font_size(&"font_size", variation, int(scale[variation][0]))
		if scale[variation][1] != null:
			theme.set_font(&"font", variation, scale[variation][1])
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
		theme.set_stylebox(state, "OptionButton", theme.get_stylebox(state, "Button"))
	theme.set_font_size("font_size", "OptionButton", FONT_SIZE_BUTTON)
	# the tabs: the selected one stands on the panel fill over a brass rule, the others rest dark in steel (the engine's grey rounded tabs were the last default look)
	var tab := StyleBoxFlat.new()
	tab.bg_color = Color.TRANSPARENT
	tab.border_color = COLOR_BORDER
	tab.border_width_bottom = 0
	tab.set_content_margin_all(14)
	var tab_hover := tab.duplicate() as StyleBoxFlat
	tab_hover.border_color = COLOR_AMBER_DIM
	var tab_on := tab.duplicate() as StyleBoxFlat
	tab_on.bg_color = Color.TRANSPARENT
	tab_on.border_color = COLOR_AMBER
	tab_on.border_width_bottom = 2
	for type: StringName in [&"TabBar", &"TabContainer"]:
		theme.set_stylebox(&"tab_unselected", type, tab)
		theme.set_stylebox(&"tab_disabled", type, tab)
		theme.set_stylebox(&"tab_hovered", type, tab_hover)
		theme.set_stylebox(&"tab_selected", type, tab_on)
		theme.set_stylebox(&"tab_focus", type, theme.get_stylebox(&"focus", &"Button"))
		theme.set_color(&"font_selected_color", type, COLOR_AMBER)
		theme.set_color(&"font_hovered_color", type, COLOR_TEXT)
		theme.set_color(&"font_unselected_color", type, COLOR_TEXT_DIM)
	theme.set_font(&"font", &"TabContainer", heading)
	theme.set_stylebox(&"panel", &"TabContainer", theme.get_stylebox(&"panel", &"PanelContainer"))
	return theme
