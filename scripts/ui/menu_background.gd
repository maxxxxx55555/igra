extends Control
## T14: 2 динамических фона меню (NIGHT/GENERATOR) с параллаксом; дня в игре нет (GDD §11.1).
##
## Ассетов нет и не будет (assets/** — чужая зона), поэтому силуэт города
## рисуется процедурно в ImageTexture, как и остальной UI этого проекта
## (см. shot_tool/pointer texture в damage_indicator.gd).

enum BgTheme { NIGHT, GENERATOR }

const CYCLE_TIME: float = 24.0
const CROSSFADE_TIME: float = 2.5
const TEX_W: int = 640
const TEX_H: int = 360
const FAR_SPEED: float = 6.0
const NEAR_SPEED: float = 16.0

const _SKY := {
	BgTheme.NIGHT: Color(0.043, 0.055, 0.082),
	BgTheme.GENERATOR: Color(0.071, 0.055, 0.043),
}
const _WINDOW := {
	BgTheme.NIGHT: Color(0.788, 0.635, 0.290),
	BgTheme.GENERATOR: Color(0.752941, 0.223529, 0.168627),
}
const _LIT_CHANCE := {BgTheme.NIGHT: 0.5, BgTheme.GENERATOR: 0.85}

var _layers: Array = []  # [{"far": [TextureRect,TextureRect], "near": [...]}] per active container
var _containers: Array[Control] = []
var _active: int = 0
var _theme: int = BgTheme.NIGHT
var _timer: float = 0.0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in 2:
		var c := Control.new()
		c.name = "BGLayer%d" % i
		c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		c.modulate.a = 0.0
		add_child(c)
		_containers.append(c)
		_layers.append({"far": [], "near": []})
	# Всегда стартуем с NIGHT: у игры нет дня (GDD §11.1, «Дня нет»); смена
	# тем чередует только NIGHT и GENERATOR.
	_theme = BgTheme.NIGHT
	_build_theme(0, _theme)
	_containers[0].modulate.a = 1.0
	_timer = CYCLE_TIME

func _build_theme(container_idx: int, bg_theme: int) -> void:
	var c := _containers[container_idx]
	var far_tex := _make_skyline(bg_theme, 11, 0.35, 0.6)
	var near_tex := _make_skyline(bg_theme, 6, 0.6, 1.0)
	_layers[container_idx]["far"] = _make_scroll_pair(c, far_tex, 0.45)
	_layers[container_idx]["near"] = _make_scroll_pair(c, near_tex, 0.85)

## Сколько копий 640px-тайла нужно, чтобы непрерывно закрыть весь экран
## при скролле. Раньше их было ровно 2 (1280 px) — на экране 1920 px и шире
## справа оставалась голая заливка фона без силуэта города.
func _tile_count() -> int:
	var vw := get_viewport().get_visible_rect().size.x
	return maxi(2, ceili(vw / float(TEX_W)) + 1)

func _make_scroll_pair(parent: Control, tex: ImageTexture, y_scale: float) -> Array:
	var out: Array = []
	for i in _tile_count():
		var t := TextureRect.new()
		t.texture = tex
		t.stretch_mode = TextureRect.STRETCH_KEEP
		t.size = Vector2(TEX_W, TEX_H * y_scale)
		t.position = Vector2(float(i) * TEX_W, 0)
		t.mouse_filter = Control.MOUSE_FILTER_IGNORE
		parent.add_child(t)
		out.append(t)
	return out

## Силуэт зданий со случайными окнами; seed привязан к теме+слою, чтобы
## два слоя параллакса не выглядели одинаково.
func _make_skyline(bg_theme: int, building_count: int, min_h: float, max_h: float) -> ImageTexture:
	var img := Image.create(TEX_W, TEX_H, false, Image.FORMAT_RGBA8)
	img.fill(_SKY[bg_theme])
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(bg_theme) + "_" + str(building_count))
	var x := 0
	var win_color: Color = _WINDOW[bg_theme]
	var lit_chance: float = _LIT_CHANCE[bg_theme]
	while x < TEX_W:
		var bw: int = rng.randi_range(28, 60)
		var bh: int = int(TEX_H * rng.randf_range(min_h, max_h))
		var top: int = TEX_H - bh
		_fill_rect(img, x, top, bw, bh, Color(0.06, 0.055, 0.05))
		if bg_theme == BgTheme.GENERATOR and rng.randf() < 0.2:
			_fill_rect(img, x, top, bw, 4, _WINDOW[BgTheme.GENERATOR])
		var wx := x + 4
		while wx < x + bw - 6:
			var wy := top + 6
			while wy < TEX_H - 6:
				if rng.randf() < lit_chance:
					_fill_rect(img, wx, wy, 3, 4, win_color)
				wy += 10
			wx += 8
		x += bw + rng.randi_range(4, 12)
	return ImageTexture.create_from_image(img)

func _fill_rect(img: Image, x: int, y: int, w: int, h: int, c: Color) -> void:
	var x0 := clampi(x, 0, TEX_W - 1)
	var y0 := clampi(y, 0, TEX_H - 1)
	var x1 := clampi(x + w, 0, TEX_W)
	var y1 := clampi(y + h, 0, TEX_H)
	for py in range(y0, y1):
		for px in range(x0, x1):
			img.set_pixel(px, py, c)

func _process(delta: float) -> void:
	var active_layers: Dictionary = _layers[_active]
	_scroll(active_layers["far"], FAR_SPEED * delta)
	_scroll(active_layers["near"], NEAR_SPEED * delta)
	_timer -= delta
	if _timer <= 0.0:
		_timer = CYCLE_TIME
		_advance_theme()

func _scroll(pair: Array, dx: float) -> void:
	if pair.is_empty():
		return
	for t in pair:
		t.position.x -= dx
	if pair[0].position.x <= -TEX_W:
		for t in pair:
			t.position.x += TEX_W

func _advance_theme() -> void:
	_theme = BgTheme.GENERATOR if _theme == BgTheme.NIGHT else BgTheme.NIGHT
	var from_idx := _active
	var next_idx := 1 - from_idx
	_build_theme(next_idx, _theme)
	var from_c := _containers[from_idx]
	var to_c := _containers[next_idx]
	to_c.modulate.a = 0.0
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(to_c, "modulate:a", 1.0, CROSSFADE_TIME)
	tw.tween_property(from_c, "modulate:a", 0.0, CROSSFADE_TIME)
	tw.chain().tween_callback(func():
		for t in _layers[from_idx]["far"] + _layers[from_idx]["near"]:
			t.queue_free()
		_layers[from_idx] = {"far": [], "near": []})
	_active = next_idx
