extends RefCounted
## The player's own hands: gloves closed on the exact shape of each gun and of the torch, in jacket sleeves that run out of the
## picture. Both hands of a weapon are one mesh and one draw. The supporting hand is the part that the shader moves with `support`:
## it rides the slide handle of the shotgun, and in a reload it leaves for the magazine and comes back. Its sleeve moves with `forearm`,
## which keeps pointing at the elbow.

const _Sculpts := preload("res://scripts/art/monster_meshes.gd")
const _SHADER := preload("res://assets/shaders/viewmodel_glove.gdshader")

## Where the supporting hand holds a long gun, against the place it was sculpted at: nearer the receiver, so that its arm can come in from
## the side of the player.
const GRIP: Dictionary = {&"rifle": Vector3(0.0, 0.0, 0.05), &"shotgun": Vector3(0.0, 0.0, 0.02)}
## The way of the supporting hand through a reload: share of the reload, shift in metres, turn about the wrist in radians. It lets go,
## takes the old magazine down out of the picture, brings the new one up and seats it, and closes on the gun again. The shotgun is fed
## three shells, one at a time.
const RELOAD: Dictionary = {
	&"pistol": [
		[0.00, Vector3.ZERO, Vector3.ZERO],
		[0.10, Vector3(-0.030, -0.030, 0.012), Vector3(0.10, 0.10, 0.30)],
		[0.22, Vector3(-0.012, -0.085, 0.020), Vector3(-0.15, 0.05, 0.45)],
		[0.36, Vector3(-0.120, -0.330, 0.130), Vector3(-0.50, 0.20, 0.60)],
		[0.52, Vector3(-0.100, -0.320, 0.110), Vector3(-0.50, 0.10, 0.60)],
		[0.66, Vector3(-0.004, -0.092, 0.022), Vector3(-0.10, 0.00, 0.42)],
		[0.73, Vector3(-0.004, -0.050, 0.014), Vector3(-0.06, 0.00, 0.36)],
		[0.79, Vector3(-0.020, -0.056, 0.014), Vector3(0.05, 0.05, 0.30)],
		[0.93, Vector3.ZERO, Vector3.ZERO]],
	&"rifle": [
		[0.00, GRIP[&"rifle"], Vector3.ZERO],
		[0.13, Vector3(-0.030, -0.075, 0.150), Vector3(0.25, 0.10, 0.10)],
		[0.22, Vector3(0.012, -0.085, 0.225), Vector3(0.45, 0.10, 0.00)],
		[0.38, Vector3(-0.110, -0.400, 0.330), Vector3(0.20, 0.30, 0.20)],
		[0.52, Vector3(-0.100, -0.390, 0.320), Vector3(0.20, 0.30, 0.20)],
		[0.66, Vector3(0.012, -0.112, 0.228), Vector3(0.50, 0.10, 0.00)],
		[0.73, Vector3(0.012, -0.082, 0.222), Vector3(0.42, 0.10, 0.00)],
		[0.79, Vector3(-0.026, -0.088, 0.200), Vector3(0.30, 0.10, 0.05)],
		[0.94, GRIP[&"rifle"], Vector3.ZERO]],
	&"shotgun": [
		[0.00, GRIP[&"shotgun"], Vector3.ZERO],
		[0.11, Vector3(-0.050, -0.210, 0.240), Vector3(0.10, 0.20, 0.20)],
		[0.21, Vector3(0.010, -0.052, 0.170), Vector3(0.20, 0.05, 0.00)],
		[0.27, Vector3(0.012, -0.036, 0.128), Vector3(0.14, 0.05, 0.00)],
		[0.37, Vector3(-0.050, -0.210, 0.240), Vector3(0.10, 0.20, 0.20)],
		[0.47, Vector3(0.010, -0.052, 0.170), Vector3(0.20, 0.05, 0.00)],
		[0.53, Vector3(0.012, -0.036, 0.128), Vector3(0.14, 0.05, 0.00)],
		[0.63, Vector3(-0.050, -0.210, 0.240), Vector3(0.10, 0.20, 0.20)],
		[0.73, Vector3(0.010, -0.052, 0.170), Vector3(0.20, 0.05, 0.00)],
		[0.79, Vector3(0.012, -0.036, 0.128), Vector3(0.14, 0.05, 0.00)],
		[0.94, GRIP[&"shotgun"], Vector3.ZERO]],
}
## The part of a reload in which the magazine travels with the hand, and the hand's place when it lets the new one go.
const MAGAZINE: Dictionary = {&"pistol": Vector2(0.22, 0.73), &"rifle": Vector2(0.22, 0.73)}

## A wrist gives this much before it looks broken.
const WRIST_MOST_RAD: float = 0.85

static var _kits: Dictionary = {}


## Unpacks a pose once; it is shared by every weapon that asks for it again.
static func kit(pack: Resource, id: StringName) -> Dictionary:
	if not _kits.has(id):
		_kits[id] = _Sculpts.hands(pack, String(id))
	return _kits[id]


static func material(pack: Resource, id: StringName) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = _SHADER
	mat.set_shader_parameter(&"relief", kit(pack, id).get("relief"))
	mat.set_shader_parameter(&"fill", 0.0)
	mat.set_shader_parameter(&"lamp_near", Vector4(0.0, 1.0, 0.0, 0.0))
	mat.set_shader_parameter(&"support", Transform3D.IDENTITY)
	mat.set_shader_parameter(&"forearm", Transform3D.IDENTITY)
	# Wrists first, the far ends of the sleeves after them; the torch is held in one hand.
	var pivots: PackedVector3Array = kit(pack, id).get("pivots", PackedVector3Array())
	var hands := pivots.size() >> 1
	if hands > 0:
		var last := hands - 1
		mat.set_shader_parameter(&"wrist", PackedVector3Array([pivots[0], pivots[last]]))
		mat.set_shader_parameter(&"bone", PackedVector3Array([(pivots[hands] - pivots[0]).normalized(), (pivots[hands + last] - pivots[last]).normalized()]))
	return mat


## Where the supporting hand is, against its place on the gun, at this share of the reload.
static func support(pack: Resource, id: StringName, progress: float) -> Transform3D:
	var way: Array = RELOAD.get(id, [])
	var held := Transform3D(Basis.IDENTITY, GRIP.get(id, Vector3.ZERO))
	if way.is_empty() or progress <= 0.0 or not is_finite(progress):
		return held
	for i in way.size() - 1:
		if progress < float(way[i + 1][0]):
			var t := smoothstep(float(way[i][0]), float(way[i + 1][0]), progress)
			return _about(pack, id, (way[i][1] as Vector3).lerp(way[i + 1][1], t), (way[i][2] as Vector3).lerp(way[i + 1][2], t))
	return held


## The wrist of the supporting hand carried by `hand`, in the space of the hands.
static func wrist(pack: Resource, id: StringName, hand: Transform3D) -> Vector3:
	var pivots: PackedVector3Array = kit(pack, id).get("pivots", PackedVector3Array())
	return hand * pivots[1] if pivots.size() > 1 else hand.origin


## The supporting sleeve, for a hand carried by `hand`: turned about the wrist until it runs to `elbow`, in the space of the hands.
static func forearm(pack: Resource, id: StringName, hand: Transform3D, elbow: Vector3) -> Transform3D:
	var pivots: PackedVector3Array = kit(pack, id).get("pivots", PackedVector3Array())
	if pivots.size() < 4 or not elbow.is_finite():
		return hand
	var pivot := hand * pivots[1]
	var made := hand.basis * (pivots[3] - pivots[1])
	var axis := made.cross(elbow - pivot)
	if axis.length_squared() < 1e-10:
		return hand
	var spin := Basis(axis.normalized(), minf(made.angle_to(elbow - pivot), WRIST_MOST_RAD))
	return Transform3D(spin, pivot - spin * pivot) * hand


## The magazine leaves in the old hand and comes back in the new one: its shift against its well.
static func magazine(pack: Resource, id: StringName, progress: float) -> Transform3D:
	if not MAGAZINE.has(id):
		return Transform3D.IDENTITY
	var span: Vector2 = MAGAZINE[id]
	if progress <= span.x or progress >= span.y:
		return Transform3D.IDENTITY
	# Seated at both ends: from the grip of the hand that pulls it to the grip of the hand that pushes it home.
	return support(pack, id, progress) * support(pack, id, span.x if progress < 0.45 else span.y).affine_inverse()


static func _about(pack: Resource, id: StringName, shift: Vector3, turn: Vector3) -> Transform3D:
	var pivots: PackedVector3Array = kit(pack, id).get("pivots", PackedVector3Array())
	var wrist := pivots[1] if pivots.size() > 1 else Vector3.ZERO
	var spin := Basis.from_euler(turn)
	return Transform3D(spin, wrist + shift - spin * wrist)
