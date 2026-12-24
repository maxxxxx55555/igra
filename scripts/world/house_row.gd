extends RefCounted
## The cottages of the suburbs and the park. One gabled box repeated forty times read as a board game, so here every lot of
## the ring has a front, eaves, a roof, a chimney and a side porch of its own, in a cadence written by hand: no two
## neighbours match, and every eighth lot is a flat-roofed shop that carries the district's signs.
## All of it is boxes of the skyline's one opaque batch (one draw call whatever their number) and nothing here draws from
## the skyline's random streams, so the lots, the footprints on the map and the colours stay where they were.

enum Roof { GABLE, LONG, MANSARD, LEAN, SHOP }
## What a box is made of. It rides in the whole part of the instance's seed (assets/shaders/soviet_facade.gdshader).
enum Stuff { WALL, RAKED, SHEET, PLANK, PALE, BRICK }

const DISTRICTS: Array[StringName] = [&"suburbs", &"park"]
## The middle of the ground-floor windows, the next floor, and the distance between two window axes.
const FIRST_ROW := 1.75
const STOREY := 2.6
const AXIS := 2.2
const SHOP_H := 4.3
## The glass of a cottage window over the skyline's quad (0.9 m by 1.3 m), its painted casing included.
const SASH := Vector3(1.24, 1.10, 1.0)
const SHEET_T := 0.10
## Window axes, floors, roof, pitch in degrees, metres behind the fence, a side porch.
const CADENCE := {
	&"suburbs": [
		[3, 1, Roof.GABLE, 39.0, 1.4, true],
		[4, 1, Roof.LONG, 34.0, 0.9, false],
		[2, 2, Roof.GABLE, 43.0, 2.3, true],
		[0, 1, Roof.SHOP, 0.0, 0.0, false],
		[3, 1, Roof.MANSARD, 63.0, 1.2, true],
		[4, 1, Roof.GABLE, 27.0, 0.8, false],
		[3, 2, Roof.LONG, 29.0, 2.0, true],
		[2, 1, Roof.LEAN, 13.0, 1.0, true],
	],
	&"park": [
		[3, 1, Roof.LONG, 31.0, 1.2, true],
		[2, 1, Roof.GABLE, 44.0, 2.2, true],
		[0, 1, Roof.SHOP, 0.0, 0.0, false],
		[3, 1, Roof.LEAN, 12.0, 0.9, false],
		[2, 1, Roof.MANSARD, 63.0, 1.7, true],
		[3, 1, Roof.GABLE, 30.0, 1.0, false],
	],
}

var blocks: Array[Transform3D] = []
var tints: Array[Color] = []
var customs: Array[Color] = []
## The boxes that stop a bullet: bodies, gables, porches and fences, never a roof sheet, a board or an aerial.
var solids: Array[Transform3D] = []
var panes: Array[Transform3D] = []
## Per pane: boarded, painted casing, how readily its household lights a lamp.
var pane_traits: Array[Vector3] = []
var trim: Array[Transform3D] = []
var sills: Array[Transform3D] = []
var pipes: Array[Transform3D] = []
var boards: Array[Transform3D] = []
## The shops alone face the public: the signs hang on them.
var fronts: Array[Transform3D] = []
var widths: Array[float] = []
## Where a cable from the street reaches a house: under its eaves.
var anchors := PackedVector3Array()

var _district: StringName
var _frontage: Node3D
var _rng := RandomNumberGenerator.new()
var _tint := Color.BLACK
var _seed := 0.0
var _house := Vector2.ONE
var _household := 0.0

func begin(district_id: StringName, frontage: Node3D) -> void:
	_district = district_id
	_frontage = frontage

## One lot of the ring: `lot` stands on the middle of its street line with z towards the street, `gap` is the alley after it.
## `low` lots keep the landmark's sightline open.
func raise(lot: Transform3D, w: float, d: float, gap: float, side: int, bay: int, low: bool, tint: Color, seed_value: float) -> void:
	var beats: Array = CADENCE[_district]
	var plan: Array = beats[(bay + side * 3) % beats.size()]
	_rng.seed = hash("house_%s_%d_%d" % [_district, side, bay])
	_tint = tint
	_seed = clampf(seed_value, 0.002, 0.995)
	_household = _rng.randf()
	if int(plan[2]) == Roof.SHOP:
		_shop(lot, w - 0.3, d)
		_fence(lot, w * 0.5 - 0.15, w * 0.5 + gap + 0.15, true)
		return
	var axes := int(plan[0])
	while float(axes) * AXIS + 0.2 > w - 0.8:
		axes -= 1
	var front := float(axes) * AXIS + 0.2
	var floors := 1 if low else int(plan[1])
	var roof := int(plan[2]) as Roof
	var pitch := deg_to_rad(minf(float(plan[3]), 26.0) if low and roof != Roof.MANSARD else float(plan[3]) + _rng.randf_range(-1.5, 1.5))
	var eaves := (3.24 if floors == 1 else 5.84) + _rng.randf_range(0.0, 0.26)
	var back := float(plan[4]) + _rng.randf_range(-0.2, 0.3)
	var porch := clampf(w - front - 0.4, 0.0, 3.1) if bool(plan[5]) else 0.0
	if porch < 1.7:
		porch = 0.0
	var hand := -1.0 if _rng.randf() < 0.5 else 1.0
	var from := (w - front - porch) * _rng.randf() - w * 0.5
	var x := from + front * 0.5 + (porch if hand < 0.0 else 0.0)
	var depth := minf(d, 9.0)
	if roof == Roof.LONG:
		depth = 5.2 if low else _rng.randf_range(6.4, 7.4)
	var house := lot.translated_local(Vector3(x, 0.0, -back))
	_house = Vector2(front, eaves)
	_put(house, Vector3(0.0, eaves * 0.5, -depth * 0.5), Vector3(front, eaves, depth), Stuff.WALL)
	var ridge := eaves
	match roof:
		Roof.GABLE: ridge = _gable(house, front * 0.5, eaves, depth, pitch)
		Roof.LONG: ridge = _long_roof(house, front, eaves, depth, pitch)
		Roof.MANSARD: ridge = _mansard(house, front * 0.5, eaves, depth, pitch)
		Roof.LEAN: ridge = _lean(house, front, eaves, depth, pitch, -hand)
	_stack(house, front, eaves, ridge, depth, hand)
	for storey in floors:
		for axis in axes:
			_window(house, Vector3((float(axis) - float(axes - 1) * 0.5) * AXIS, FIRST_ROW + float(storey) * STOREY, 0.0), SASH)
	if floors == 2 and roof == Roof.LONG:
		_balcony(house)
	if porch > 0.0:
		_side_porch(house, hand, front, porch, depth)
	# A low fence before the windows, tall boards round the yard and across the alley: the street ends at a fence, not at nothing.
	var left := x - front * 0.5 - 0.1
	var right := x + front * 0.5 + 0.1
	_fence(lot, -w * 0.5 - 0.1, left, true)
	_fence(lot, left, right, false)
	_fence(lot, right, w * 0.5 + gap + 0.1, true)
	anchors.append(house * Vector3(hand * front * 0.42, eaves - 0.12, 0.10))

## The wall of a gable is two boxes sunk into the body, so that neither end shows a hollow triangle; the sheets lie on them and
## cross at the ridge. Returns the height of the ridge.
func _gable(house: Transform3D, half: float, eaves: float, depth: float, pitch: float) -> float:
	var rise := half * tan(pitch)
	for side: float in [-1.0, 1.0]:
		var up := Vector3(side * sin(pitch), cos(pitch), 0.0)
		var fill := rise * cos(pitch) + 0.04
		_put(house, Vector3(side * half * 0.5, eaves + rise * 0.5, -depth * 0.5) - up * fill * 0.5, Vector3(half / cos(pitch), fill, depth - 0.04), Stuff.RAKED, Vector3(0.0, 0.0, -side * pitch))
		_slope(house, Vector3(0.0, eaves + rise, 0.0), side, pitch, (half + 0.36) / cos(pitch), depth)
	if rise > 1.5:
		_window(house, Vector3(0.0, eaves + rise * 0.36, -0.02), Vector3(0.78, 0.68, 1.0))
	return eaves + rise

## One slope of a roof whose ridge runs away from the street, from its top at `ridge`, with a painted board along the front edge.
func _slope(house: Transform3D, ridge: Vector3, side: float, pitch: float, run: float, depth: float) -> void:
	var lap := SHEET_T * tan(minf(pitch, 1.0))
	var up := Vector3(side * sin(pitch), cos(pitch), 0.0)
	var along := Vector3(side * cos(pitch), -sin(pitch), 0.0)
	var middle := ridge + along * (run * 0.5 - lap * 0.5) + up * SHEET_T * 0.5
	var tilt := Vector3(0.0, 0.0, -side * pitch)
	var length := depth + 0.70
	_put(house, middle + Vector3(0.0, 0.0, 0.44 - length * 0.5), Vector3(run + lap, SHEET_T, length), Stuff.SHEET, tilt, false)
	_put(house, middle - up * 0.06 + Vector3(0.0, 0.0, 0.455), Vector3(run + lap, 0.21, 0.05), Stuff.PALE, tilt, false)

## A roof along the street: its whole slope faces the lamps. A dormer breaks it on every wide house.
func _long_roof(house: Transform3D, front: float, eaves: float, depth: float, pitch: float) -> float:
	var half := depth * 0.5
	var rise := half * tan(pitch)
	var fill := rise * cos(pitch) + 0.04
	for side: float in [-1.0, 1.0]:
		var up := Vector3(0.0, cos(pitch), side * sin(pitch))
		var along := Vector3(0.0, -sin(pitch), side * cos(pitch))
		var tilt := Vector3(side * pitch, 0.0, 0.0)
		_put(house, Vector3(0.0, eaves + rise * 0.5, -half + side * half * 0.5) - up * fill * 0.5, Vector3(front - 0.04, fill, half / cos(pitch)), Stuff.RAKED, tilt)
		var run := (half + 0.42) / cos(pitch)
		var lap := SHEET_T * tan(pitch)
		_put(house, Vector3(0.0, eaves + rise, -half) + along * (run - lap) * 0.5 + up * SHEET_T * 0.5, Vector3(front + 0.62, SHEET_T, run + lap), Stuff.SHEET, tilt, false, true)
	_put(house, Vector3(0.0, eaves - 0.42 * tan(pitch) + 0.02, 0.43), Vector3(front + 0.62, 0.17, 0.05), Stuff.PALE, Vector3.ZERO, false)
	if front > 6.0:
		var x := _rng.randf_range(-0.16, 0.16) * front
		var z := -0.95
		var foot := eaves + 0.95 * tan(pitch)
		var dormer := house.translated_local(Vector3(x, 0.0, z))
		var wide := 0.86
		_put(dormer, Vector3(0.0, foot + 0.42, -1.0), Vector3(wide * 2.0, 1.36, 2.0), Stuff.RAKED)
		var peak := foot + 1.10
		for side: float in [-1.0, 1.0]:
			_slope(dormer, Vector3(0.0, peak + wide * 0.62, 0.0), side, atan(0.62), (wide + 0.2) / cos(atan(0.62)), 2.0)
			var up := Vector3(side * 0.527, 0.850, 0.0)
			_put(dormer, Vector3(side * wide * 0.5, peak + wide * 0.31, -1.0) - up * 0.24, Vector3(wide * 1.17, 0.48, 1.96), Stuff.RAKED, Vector3(0.0, 0.0, -side * atan(0.62)))
		_window(dormer, Vector3(0.0, foot + 0.52, 0.0), Vector3(0.92, 0.72, 1.0))
	return eaves + rise

## A broken roof: steep below, shallow above, and a whole room of windows between them.
func _mansard(house: Transform3D, half: float, eaves: float, depth: float, pitch: float) -> float:
	var steep := 1.62
	var inset := steep / tan(pitch)
	var top := half - inset
	var crown := deg_to_rad(25.0)
	var rise := top * tan(crown)
	_put(house, Vector3(0.0, eaves + steep * 0.5, -depth * 0.5), Vector3(top * 2.0, steep, depth - 0.04), Stuff.RAKED)
	for side: float in [-1.0, 1.0]:
		var up := Vector3(side * sin(pitch), cos(pitch), 0.0)
		_put(house, Vector3(side * (top + inset * 0.5), eaves + steep * 0.5, -depth * 0.5) - up * inset * 0.45, Vector3(steep / sin(pitch), inset * 0.9, depth - 0.05), Stuff.RAKED, Vector3(0.0, 0.0, -side * pitch))
		_slope(house, Vector3(side * top, eaves + steep, 0.0), side, pitch, steep / sin(pitch) + 0.30, depth)
		var flat := Vector3(side * sin(crown), cos(crown), 0.0)
		var fill := rise * cos(crown) + 0.04
		_put(house, Vector3(side * top * 0.5, eaves + steep + rise * 0.5, -depth * 0.5) - flat * fill * 0.5, Vector3(top / cos(crown), fill, depth - 0.06), Stuff.RAKED, Vector3(0.0, 0.0, -side * crown))
		_slope(house, Vector3(0.0, eaves + steep + rise, 0.0), side, crown, (top + 0.10) / cos(crown), depth)
	for x: float in ([-0.72, 0.72] if top > 1.7 else [0.0]):
		_window(house, Vector3(x, eaves + 0.86, -0.02), Vector3(0.98, 0.86, 1.0))
	return eaves + steep + rise

## One slope from flank to flank, high on the side of `hand`.
func _lean(house: Transform3D, front: float, eaves: float, depth: float, pitch: float, hand: float) -> float:
	var rise := front * tan(pitch)
	var up := Vector3(-hand * sin(pitch), cos(pitch), 0.0)
	var fill := rise * cos(pitch) + 0.04
	_put(house, Vector3(0.0, eaves + rise * 0.5, -depth * 0.5) - up * fill * 0.5, Vector3(front / cos(pitch), fill, depth - 0.04), Stuff.RAKED, Vector3(0.0, 0.0, hand * pitch))
	_slope(house, Vector3(hand * (front * 0.5 + 0.3), eaves + rise + 0.3 * tan(pitch), 0.0), -hand, pitch, (front + 0.65) / cos(pitch), depth)
	return eaves + rise

## A brick stack beside the ridge, and an aerial on one house in two: the only things that stand up from a row of roofs.
func _stack(house: Transform3D, front: float, eaves: float, ridge: float, depth: float, hand: float) -> void:
	var at := Vector3(hand * front * _rng.randf_range(0.10, 0.24), 0.0, -depth * _rng.randf_range(0.34, 0.60))
	var top := ridge + _rng.randf_range(0.55, 1.15)
	var girth := 0.56 if _rng.randf() < 0.7 else 0.84
	_put(house, Vector3(at.x, (eaves + top) * 0.5, at.z), Vector3(girth, top - eaves, 0.56), Stuff.BRICK)
	_put(house, Vector3(at.x, top - 0.10, at.z), Vector3(girth + 0.16, 0.16, 0.72), Stuff.BRICK, Vector3.ZERO, false)
	_frontage.add_flue(house, Vector3(at.x, top, at.z), girth)
	if _rng.randf() > 0.55:
		return
	var foot := Vector3(-hand * front * 0.22, eaves, -depth * 0.45)
	var tall := ridge + _rng.randf_range(1.7, 2.6)
	var turn := _rng.randf_range(-0.9, 0.9)
	var mast := house.translated_local(foot).rotated_local(Vector3.UP, turn)
	_put(mast, Vector3(0.0, (tall - eaves) * 0.5, 0.0), Vector3(0.06, tall - eaves, 0.06), Stuff.PLANK, Vector3.ZERO, false)
	_put(mast, Vector3(0.0, tall - eaves - 0.12, 0.0), Vector3(0.05, 0.05, 1.5), Stuff.PLANK, Vector3.ZERO, false)
	for bar in 4:
		_put(mast, Vector3(0.0, tall - eaves - 0.12, -0.62 + 0.40 * float(bar)), Vector3(1.05 - 0.16 * float(bar), 0.045, 0.045), Stuff.PLANK, Vector3.ZERO, false)

## A lean-to of boards or masonry at the flank with the door of the house in it.
func _side_porch(house: Transform3D, hand: float, front: float, wide: float, depth: float) -> void:
	var z := -_rng.randf_range(0.9, 2.2)
	var long := minf(depth + z, _rng.randf_range(3.2, 4.8))
	var high := 2.46
	var pitch := deg_to_rad(16.0)
	var porch := house.translated_local(Vector3(hand * (front + wide) * 0.5, 0.0, z))
	var skin := Stuff.PLANK if _rng.randf() < 0.6 else Stuff.RAKED
	var rise := wide * tan(pitch)
	var up := Vector3(hand * sin(pitch), cos(pitch), 0.0)
	var fill := rise * cos(pitch) + 0.04
	_put(porch, Vector3(0.0, high * 0.5, -long * 0.5), Vector3(wide, high, long), skin)
	_put(porch, Vector3(0.0, high + rise * 0.5, -long * 0.5) - up * fill * 0.5, Vector3(wide / cos(pitch), fill, long - 0.04), skin, Vector3(0.0, 0.0, -hand * pitch))
	_slope(porch, Vector3(-hand * wide * 0.5, high + rise, 0.0), hand, pitch, (wide + 0.25) / cos(pitch), long)
	_frontage.add_door(porch, -hand * wide * 0.18)
	if wide > 2.4:
		_window(porch, Vector3(hand * wide * 0.30, FIRST_ROW, 0.0), Vector3(0.72, 0.72, 1.0))

func _balcony(house: Transform3D) -> void:
	var y := FIRST_ROW + STOREY
	_put(house, Vector3(0.0, y - 0.78, 0.46), Vector3(2.0, 0.12, 0.92), Stuff.PALE, Vector3.ZERO, false)
	_put(house, Vector3(0.0, y - 0.38, 0.90), Vector3(2.0, 0.66, 0.05), Stuff.PLANK, Vector3.ZERO, false)
	for side: float in [-0.97, 0.97]:
		_put(house, Vector3(side, y - 0.38, 0.46), Vector3(0.05, 0.66, 0.86), Stuff.PLANK, Vector3.ZERO, false)
		_put(house, Vector3(side, (y - 0.84) * 0.5, 0.84), Vector3(0.12, y - 0.84, 0.12), Stuff.PLANK, Vector3.ZERO, false)

## The shop: a flat brick pavilion with an awning, a door and a run of display windows. Its sign hangs above the awning.
func _shop(lot: Transform3D, front: float, d: float) -> void:
	_house = Vector2(front, SHOP_H)
	_put(lot, Vector3(0.0, SHOP_H * 0.5, -d * 0.5), Vector3(front, SHOP_H, d), Stuff.WALL)
	_put(lot, Vector3(0.0, SHOP_H + 0.06, -0.14), Vector3(front + 0.22, 0.17, 0.46), Stuff.PALE, Vector3.ZERO, false)
	_put(lot, Vector3(front * _rng.randf_range(-0.3, 0.3), SHOP_H + 0.55, -d * 0.4), Vector3(1.3, 1.1, 1.0), Stuff.BRICK)
	_put(lot, Vector3(0.0, 2.66, 0.44), Vector3(front - 0.7, 0.07, 0.98), Stuff.SHEET, Vector3(deg_to_rad(9.0), 0.0, 0.0), false, true)
	_put(lot, Vector3(0.0, 2.57, 0.93), Vector3(front - 0.7, 0.13, 0.05), Stuff.PALE, Vector3.ZERO, false)
	var door := 1.55 - front * 0.5
	_frontage.add_door(lot, door, false)
	var from := door + 1.05
	var span := front * 0.5 - 0.35 - from
	var count := maxi(1, int(span / 2.3))
	for i in count:
		_window(lot, Vector3(from + (float(i) + 0.5) * span / float(count), 1.52, 0.0), Vector3(2.12, 1.12, 1.0), 0.0)
	pipes.append(lot * Transform3D(Basis.from_scale(Vector3(1.0, SHOP_H - 0.5, 1.0)), Vector3(front * 0.5 - 0.16, SHOP_H * 0.5, 0.09)))
	trim.append(lot * Transform3D(Basis.from_scale(Vector3(front + 0.06, 0.30, 0.20)), Vector3(0.0, 0.15, 0.06)))
	fronts.append(lot.translated_local(Vector3(0.0, 2.14, 0.02)))
	widths.append(front)

## Glass in a painted casing; one in nine is boarded up. The head board and the sill are the two parts that throw a shadow.
func _window(house: Transform3D, at: Vector3, sash: Vector3, casing := 1.0) -> void:
	var frame := house.translated_local(at)
	panes.append(frame.translated_local(Vector3(0.0, 0.0, 0.05)).scaled_local(sash))
	var boarded := casing > 0.0 and _rng.randf() < 0.11
	pane_traits.append(Vector3(1.0 if boarded else 0.0, casing, _household))
	var wide := 0.9 * sash.x
	var high := 1.3 * sash.y
	if boarded:
		for plank in 3:
			boards.append(frame * Transform3D(Basis.from_euler(Vector3(0.0, 0.0, _rng.randf_range(-0.16, 0.16))) * Basis.from_scale(Vector3(wide * 1.04, 0.19, 0.04)), Vector3(0.0, (float(plank) - 1.0) * high * 0.31, 0.085)))
	if casing <= 0.0:
		return
	trim.append(frame * Transform3D(Basis.from_scale(Vector3(wide + 0.12, 0.09, 0.17)), Vector3(0.0, high * 0.5 + 0.03, 0.08)))
	sills.append(frame * Transform3D(Basis.from_scale(Vector3(wide + 0.08, 0.07, 0.20)), Vector3(0.0, -high * 0.5 - 0.02, 0.10)))

## Boards on posts, a section at a time: each has sagged a little on its own.
func _fence(lot: Transform3D, from: float, to: float, tall: bool) -> void:
	if to - from < 0.25:
		return
	var count := maxi(1, roundi((to - from) / 2.5))
	var span := (to - from) / float(count)
	for i in count:
		var high := (1.74 if tall else 1.0) + _rng.randf_range(-0.07, 0.07)
		var x := from + (float(i) + 0.5) * span
		_put(lot, Vector3(x, high * 0.5, -0.12), Vector3(span - 0.03, high, 0.06), Stuff.PLANK, Vector3(_rng.randf_range(-0.03, 0.02), 0.0, _rng.randf_range(-0.012, 0.012)))
		_put(lot, Vector3(x + span * 0.5, high * 0.5 + 0.05, -0.17), Vector3(0.13, high + 0.10, 0.13), Stuff.PLANK, Vector3.ZERO, false)

func _put(frame: Transform3D, at: Vector3, size: Vector3, skin: Stuff, tilt := Vector3.ZERO, solid := true, waves_along_x := false) -> void:
	var pose := frame * Transform3D(Basis.from_euler(tilt) * Basis.from_scale(size), at)
	blocks.append(pose)
	tints.append(_tint)
	# A roof sheet tells the shader which way its waves run; a wall carries its house, as every other block of the ring does.
	var part := Vector3(1.0 if waves_along_x else 0.0, 0.0, 0.0) if skin == Stuff.SHEET else Vector3(_house.x, _house.y, at.x)
	customs.append(Color(part.x, part.y, part.z, float(skin) + _seed))
	if solid:
		solids.append(pose)
