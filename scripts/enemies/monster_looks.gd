extends RefCounted
## Look and gait of the thirteen monsters (the ids of data/monsters/*.tres). Metres, y up from the feet, forward is -Z; monster_rig.gd builds and moves it.
## body, head: [shape, a, b, c, centre y, centre z]; cyl = top radius, bottom radius, height; box = width, height, depth; sph = radius.
## legs, arms: [count, thickness, length, spread x, joint y, joint z]; four legs stand at z = -joint z and +joint z (a quadruped), two at 0.
## form: optional, read by scripts/art/monster_meshes.gd (shoulder, pelvis, depth, waist, belly, hunch, plates of a torso; loin, chest, abdomen, arch of a quadruped; jaw, eye, faceless of a head; arm_bend, leg_bend, claw, fist of the limbs; cloak, hem of a funnel body).
## gait: s stride in m per cycle, kl and ka leg and arm swing (kl x the angle that plants the foot, ka in rad), pitch lean, roll shoulder roll, list permanent tilt (rad),
## bob in m, jit phase jitter, asym the second leg's share of the swing, hold pose plateau 0..1, air tuck in rad, rest the arms' angle at rest, stagger a lurch every n seconds.

const LOOKS: Dictionary = {
	&"rotter": {"tint": Color(0.10, 0.10, 0.08), "form": {"ribs": 3, "vertebrae": 3, "cant": -0.22, "cut": &"ribs", "shoulder": 1.28, "depth": 0.75, "waist": 0.78, "hunch": 0.3, "jaw": 0.35, "arm_bend": 0.35, "claw": 0.1, "leg_bend": 0.3}, "body": ["cyl", 0.33, 0.32, 1.06, 1.03, 0.0], "head": ["sph", 0.21, 0.0, 0.0, 1.64, -0.34],
		"legs": [2, 0.16, 0.75, 0.19, 0.75, 0.0], "arms": [2, 0.12, 1.05, 0.36, 1.46, -0.14],
		"gait": {"s": 1.1, "kl": 1.0, "ka": 0.5, "pitch": 0.3, "list": 0.14, "bob": 0.02, "asym": 0.4}},
	&"crawler": {"tint": Color(0.07, 0.07, 0.09), "form": {"ribs": 5, "vertebrae": 5, "cant": 0.12, "cut": &"molt", "loin": 0.6, "abdomen": 1.25, "chest": 0.8, "arch": 0.35, "jaw": 0.5, "leg_bend": 1.6}, "body": ["box", 0.55, 0.28, 0.95, 0.38, 0.0], "head": ["box", 0.26, 0.2, 0.26, 0.34, -0.58],
		"legs": [4, 0.07, 0.38, 0.3, 0.38, 0.28], "arms": [0, 0.0, 0.0, 0.0, 0.0, 0.0],
		"gait": {"s": 0.8, "kl": 1.7, "pitch": 0.35, "bob": 0.012}},
	&"hound": {"tint": Color(0.09, 0.08, 0.07), "form": {"ribs": 4, "vertebrae": 4, "cant": 0.06, "cut": &"hackles", "loin": 0.55, "chest": 1.1, "abdomen": 0.75, "arch": 0.12, "leg_bend": 1.1}, "body": ["box", 0.38, 0.38, 0.95, 0.62, 0.0], "head": ["box", 0.22, 0.22, 0.4, 0.7, -0.66],
		"legs": [4, 0.1, 0.46, 0.14, 0.46, 0.32], "arms": [0, 0.0, 0.0, 0.0, 0.0, 0.0],
		"gait": {"s": 2.4, "kl": 1.3, "pitch": 0.04, "bob": 0.07, "air": 0.7}},
	&"hunter": {"tint": Color(0.06, 0.07, 0.09), "form": {"ribs": 3, "vertebrae": 4, "cant": -0.31, "cut": &"sickle", "shoulder": 1.3, "depth": 0.7, "waist": 0.85, "hunch": 0.06, "jaw": 0.15, "arm_bend": 0.15, "claw": 0.06, "leg_bend": 0.15}, "body": ["cyl", 0.2, 0.24, 0.8, 1.1, 0.0], "head": ["box", 0.19, 0.24, 0.255, 1.60, -0.15],
		"legs": [2, 0.12, 0.72, 0.15, 0.72, 0.0], "arms": [2, 0.09, 0.9, 0.3, 1.4, 0.0],
		"gait": {"s": 1.9, "kl": 0.9, "ka": 0.8, "pitch": 0.05, "bob": 0.015}},
	&"brute": {"tint": Color(0.09, 0.07, 0.06), "form": {"ribs": 3, "vertebrae": 3, "cant": 0.12, "cut": &"scutes", "shoulder": 1.25, "pelvis": 0.5, "depth": 0.85, "waist": 0.9, "hunch": 0.2, "jaw": 0.3, "arm_bend": 0.2, "fist": 1.6, "leg_bend": 0.1}, "body": ["box", 1.1, 1.0, 0.65, 1.3, 0.0], "head": ["sph", 0.22, 0.0, 0.0, 1.95, -0.20],
		"legs": [2, 0.26, 0.8, 0.28, 0.8, 0.0], "arms": [2, 0.24, 1.0, 0.7, 1.75, 0.0],
		"gait": {"s": 1.3, "kl": 0.7, "ka": 0.6, "pitch": 0.06, "roll": 0.07, "bob": 0.04}},
	&"shadow": {"tint": Color(0.025, 0.025, 0.035), "form": {"ribs": 2, "vertebrae": 2, "cant": -0.12, "cut": &"streamers", "cloak": 1, "hem": 0.18, "jaw": 0.1, "arm_bend": 0.5, "claw": 0.2}, "body": ["cyl", 0.04, 0.4, 1.0, 0.78, 0.0], "head": ["sph", 0.16, 0.0, 0.0, 1.22, -0.05],
		"legs": [2, 0.05, 0.3, 0.12, 0.3, 0.0], "arms": [2, 0.05, 0.8, 0.3, 1.05, 0.0],
		"gait": {"s": 3.0, "kl": 0.5, "ka": 0.1, "bob": 0.0}},
	&"watcher": {"tint": Color(0.08, 0.07, 0.07), "form": {"ribs": 2, "vertebrae": 3, "cant": 0.18, "cut": &"collar", "shoulder": 1.1, "depth": 0.7, "waist": 0.9, "eye": 1, "arm_bend": 0.3, "claw": 0.12}, "body": ["cyl", 0.16, 0.2, 0.9, 1.25, 0.0], "head": ["sph", 0.34, 0.0, 0.0, 1.7, 0.0],
		"legs": [2, 0.08, 0.8, 0.14, 0.8, 0.0], "arms": [2, 0.05, 0.6, 0.26, 1.55, 0.0],
		"gait": {"s": 2.0, "kl": 0.1, "ka": 0.05, "bob": 0.005}},
	&"burner": {"tint": Color(0.14, 0.07, 0.04), "form": {"ribs": 3, "vertebrae": 5, "cant": -0.16, "cut": &"cinder", "shoulder": 1.25, "hunch": 0.22, "waist": 0.8, "arm_bend": 0.3, "claw": 0.12}, "body": ["cyl", 0.22, 0.26, 0.8, 1.2, 0.0], "head": ["sph", 0.18, 0.0, 0.0, 1.68, 0.0],
		"legs": [2, 0.12, 0.8, 0.18, 0.8, 0.0], "arms": [2, 0.1, 0.8, 0.34, 1.5, 0.0],
		"gait": {"s": 1.0, "kl": 1.1, "ka": 1.0, "pitch": 0.1, "jit": 0.3, "bob": 0.03}},
	&"sharpshooter": {"tint": Color(0.07, 0.08, 0.07), "form": {"ribs": 2, "vertebrae": 4, "cant": 0.36, "cut": &"visor", "shoulder": 1.3, "depth": 0.65, "waist": 0.85, "arm_bend": 0.1, "leg_bend": 0.12}, "body": ["cyl", 0.17, 0.21, 0.8, 1.2, 0.0], "head": ["box", 0.2, 0.22, 0.2, 1.72, 0.0],
		"legs": [2, 0.11, 0.8, 0.14, 0.8, 0.0], "arms": [2, 0.07, 0.85, 0.26, 1.5, 0.0],
		"gait": {"s": 1.7, "kl": 0.8, "ka": 0.0, "pitch": 0.03, "rest": -1.2}},
	&"tvar": {"tint": Color(0.09, 0.06, 0.06), "form": {"ribs": 4, "vertebrae": 3, "cant": 0.28, "cut": &"cleft", "shoulder": 1.1, "depth": 0.9, "waist": 1.0, "belly": 0.3, "hunch": 0.28, "arm_bend": 0.4, "claw": 0.12, "leg_bend": 0.2}, "body": ["cyl", 0.5, 0.58, 1.0, 1.4, 0.0], "head": ["sph", 0.3, 0.0, 0.0, 2.1, -0.2],
		"legs": [2, 0.26, 0.9, 0.3, 0.9, 0.0], "arms": [2, 0.2, 1.3, 0.7, 1.8, 0.0],
		"gait": {"s": 1.4, "kl": 0.9, "ka": 0.7, "pitch": 0.25, "list": 0.1, "asym": 0.6, "stagger": 2.5, "bob": 0.04}},
	&"destroyer": {"tint": Color(0.07, 0.07, 0.08), "form": {"ribs": 3, "vertebrae": 4, "cant": -0.19, "cut": &"pauldrons", "shoulder": 1.3, "pelvis": 0.55, "depth": 0.9, "waist": 0.95, "plates": 1, "arm_bend": 0.1, "leg_bend": 0.05, "jaw": 0.0}, "body": ["box", 1.0, 1.0, 0.7, 1.2, 0.0], "head": ["box", 0.34, 0.3, 0.34, 1.82, 0.0],
		"legs": [2, 0.28, 0.7, 0.28, 0.7, 0.0], "arms": [2, 0.26, 1.0, 0.65, 1.6, 0.0],
		"gait": {"s": 2.2, "kl": 0.5, "ka": 0.4, "hold": 0.6, "bob": 0.06}},
	&"boss": {"tint": Color(0.03, 0.03, 0.05), "form": {"ribs": 3, "vertebrae": 5, "cant": -0.08, "cut": &"crown", "shoulder": 1.45, "depth": 0.55, "waist": 0.7, "arm_bend": 0.25, "claw": 0.22, "leg_bend": 0.2, "jaw": 0.0, "faceless": 1}, "body": ["cyl", 0.42, 0.55, 1.4, 1.7, 0.0], "head": ["sph", 0.3, 0.0, 0.0, 2.53, -0.17],
		"legs": [2, 0.3, 1.0, 0.3, 1.0, 0.0], "arms": [2, 0.16, 1.70, 0.68, 2.34, -0.06],
		"gait": {"s": 2.6, "kl": 0.5, "ka": 0.4, "roll": 0.08, "bob": 0.03}},
	# Sculpted whole (scripts/enemies/starukha_rig.gd): what stands here is the pivots that aim, the weak spot and the gait need.
	&"starukha": {"tint": Color(0.08, 0.07, 0.06), "form": {"ribs": 0, "vertebrae": 0, "cant": 0.0, "cut": &"none"}, "body": ["cyl", 0.16, 0.18, 0.36, 0.42, 0.0], "head": ["sph", 0.12, 0.0, 0.0, 0.63, -0.40],
		"legs": [0, 0.0, 0.0, 0.0, 0.0, 0.0], "arms": [0, 0.0, 0.70, 0.0, 0.0, 0.0],
		"gait": {"s": 1.2}},
}

const DEFAULT_GAIT: Dictionary = {"s": 1.6, "kl": 1.0, "ka": 0.5, "pitch": 0.0, "roll": 0.0, "list": 0.0, "bob": 0.02, "jit": 0.0, "asym": 1.0, "hold": 0.0, "air": 0.0, "rest": 0.0, "stagger": 0.0}

# Shoulder bank, unilateral loss of cheek/temple, mandibular shift, and snout
# projection. These are sculpt coefficients, never offsets to a physics joint.
const SCULPT := {
	&"rotter": Vector4(-0.73, 0.78, -0.38, 0.12),
	&"crawler": Vector4(0.20, 0.24, 0.34, 0.68),
	&"starukha": Vector4.ZERO,
	&"hound": Vector4(0.14, 0.14, -0.16, 0.92),
	&"hunter": Vector4(0.48, 0.61, 0.46, 0.46),
	&"brute": Vector4(0.94, 0.36, -0.47, 0.30),
	&"shadow": Vector4(-0.38, 0.83, 0.14, 0.12),
	&"watcher": Vector4(0.19, 0.42, -0.07, 0.19),
	&"burner": Vector4(-0.46, 0.56, -0.23, 0.16),
	&"sharpshooter": Vector4(0.67, 0.54, 0.29, 0.46),
	&"tvar": Vector4(-0.86, 0.69, 0.70, 0.28),
	&"destroyer": Vector4(0.63, 0.31, -0.28, 0.32),
	&"boss": Vector4(-0.40, 0.87, 0.28, 0.69),
}
# What the skin shader is told about each sculpted hide: pigment gain, how readily it soaks, the gloss of a wet patch,
# depth of the relief and the sway of loose cloth in metres; "carry" and "reach" keep a small or black body readable at fighting and at
# spotting range, "sheen" gives a black one its lit side there and "sleek" melts its relief into one wet skin. "veins", "sinew", "bruise" and "ichor" are
# what lies under the skin and what has run over it. "ember" and "moon" are the only terms that give off light;
# monster_rig.gd holds both at zero until the street has power or a beam is on the body.
const HIDES := {
	# P1-04.07: Differentiated species surface finishes (matte cloth/ash/plate vs damp flesh vs slick chitin).
	&"rotter": {"pigment": 1.18, "damp": 0.72, "gloss": 0.38, "bump": 1.18, "grime": -0.02, "caked": 0.64, "flutter": 0.02, "moon": 0.15, "carry": 0.32, "reach": 1.4, "veins": 0.75, "sinew": 0.15, "bruise": 0.75, "ichor": 0.55},
	&"starukha": {"pigment": 0.95, "knee": 5.0, "damp": 0.50, "gloss": 0.24, "bump": 1.0, "chroma": 0.85, "moon": 0.14, "carry": 0.34, "reach": 1.3, "veins": 0.0, "sinew": 0.0, "bruise": 0.0, "ichor": 0.0, "detail_tile": 15.0, "detail_depth": 0.45},
	&"hound": {"pigment": 1.35, "damp": 0.52, "gloss": 0.28, "bump": 1.12, "caked": 0.68, "moon": 0.17, "carry": 0.52, "reach": 1.35, "veins": 0.25, "sinew": 0.85, "bruise": 0.45, "ichor": 0.48},
	&"brute": {"pigment": 0.90, "damp": 0.40, "gloss": 0.24, "bump": 1.28, "grime": -0.22, "caked": 0.82, "chroma": 0.62, "flutter": 0.014, "moon": 0.15, "veins": 0.55, "sinew": 0.45, "bruise": 0.65, "ichor": 0.30},
	&"burner": {"pigment": 1.05, "damp": 0.18, "gloss": 0.14, "bump": 1.32, "caked": 0.85, "flutter": 0.016, "ember": 0.17, "moon": 0.15, "carry": 0.50, "reach": 1.5, "sheen": 0.95, "veins": 0.00, "sinew": 0.35, "bruise": 0.12, "ichor": 0.00},
	&"sharpshooter": {"pigment": 1.32, "damp": 0.26, "gloss": 0.18, "bump": 1.02, "grime": -0.10, "caked": 0.80, "flutter": 0.024, "moon": 0.17, "carry": 0.32, "reach": 1.4, "veins": 0.28, "sinew": 0.18, "bruise": 0.32, "ichor": 0.20},
	&"shadow": {"pigment": 1.55, "damp": 0.30, "gloss": 0.16, "bump": 0.92, "caked": 0.78, "flutter": 0.05, "moon": 0.30, "carry": 0.58, "reach": 1.1, "sheen": 0.85, "sleek": 1.0, "veins": 0.00, "sinew": 0.00, "bruise": 0.00, "ichor": 0.25},
	&"watcher": {"pigment": 1.42, "damp": 0.48, "gloss": 0.30, "bump": 1.08, "grime": -0.06, "caked": 0.72, "flutter": 0.02, "moon": 0.26, "carry": 0.40, "reach": 1.5, "veins": 0.85, "sinew": 0.30, "bruise": 0.55, "ichor": 0.45},
	&"tvar": {"pigment": 1.18, "damp": 0.82, "gloss": 0.52, "bump": 1.42, "caked": 0.68, "chroma": 0.34, "moon": 0.19, "veins": 0.40, "sinew": 0.55, "bruise": 0.50, "ichor": 0.62},
	&"crawler": {"pigment": 1.15, "damp": 0.58, "gloss": 0.34, "bump": 1.18, "grime": -0.14, "caked": 0.66, "chroma": 0.48, "flutter": 0.022, "moon": 0.16, "veins": 0.72, "sinew": 0.58, "bruise": 0.65, "ichor": 0.50},
	&"hunter": {"pigment": 1.28, "damp": 0.60, "gloss": 0.36, "bump": 1.25, "grime": -0.14, "caked": 0.64, "chroma": 0.52, "flutter": 0.022, "moon": 0.16, "veins": 0.50, "sinew": 0.92, "bruise": 0.58, "ichor": 0.48},
	&"destroyer": {"pigment": 1.02, "damp": 0.28, "gloss": 0.22, "bump": 1.18, "grime": -0.12, "caked": 0.84, "chroma": 0.54, "flutter": 0.012, "moon": 0.16, "veins": 0.20, "sinew": 0.22, "bruise": 0.32, "ichor": 0.20},
	&"boss": {"pigment": 1.22, "damp": 0.36, "gloss": 0.24, "bump": 1.14, "grime": -0.08, "caked": 0.74, "chroma": 0.52, "flutter": 0.030, "moon": 0.19, "veins": 0.72, "sinew": 0.30, "bruise": 0.60, "ichor": 0.36},
}
# What shines back out of an eye when a beam is on it, and how strongly: the green gold of what hunts by night, the milk of what is dead,
# the cold white of what was never alive.
const EYES := {
	&"rotter": [Color("#c9cbb4"), 0.55],
	&"crawler": [Color("#d6e2a0"), 1.0],
	&"hound": [Color("#b9dc7e"), 1.25],
	&"starukha": [Color("#c8d0cc"), 0.5],
	&"hunter": [Color("#e2cf7c"), 1.0],
	&"brute": [Color("#d98f5a"), 0.8],
	&"shadow": [Color("#dfe9f4"), 1.35],
	&"watcher": [Color("#cfe6e8"), 1.2],
	&"burner": [Color("#f0a85a"), 0.9],
	&"sharpshooter": [Color("#cfdcd0"), 1.0],
	&"tvar": [Color("#d8b26a"), 1.1],
	&"destroyer": [Color("#d7c9b4"), 0.8],
	&"boss": [Color("#eef2ea"), 1.3],
}
static var _shapes: Dictionary = {}

## The look of a monster id; an id that has none (a scene built for a test) gets the rotter's.
static func look(id: StringName) -> Dictionary:
	if not LOOKS.has(id):
		id = &"rotter"
	if _shapes.has(id):
		return _shapes[id]
	var shape: Dictionary = LOOKS[id].duplicate(true)
	var body: Array = shape["body"]
	var head: Array = shape["head"]
	var form: Dictionary = shape["form"]
	form["sculpt"] = SCULPT[id]
	var center := Vector3(0.0, body[4], body[5])
	form["neck_target"] = Vector3(0.0, head[4], head[5]) - center
	form["head_width"] = float(head[1]) * (1.0 if head[0] == "sph" else 0.5)
	# Use the rig's authored joint coordinates verbatim. A motionless torso
	# carries only the proximal socket; the independent limb owns the shaft.
	var sockets: Array = []
	for tag: String in ["legs", "arms"]:
		var limb: Array = shape[tag]
		for i in int(limb[0]):
			var side := -1.0 if i % 2 == 0 else 1.0
			var z := float(limb[5]) * (-1.0 if int(limb[0]) == 4 and i < 2 else 1.0)
			sockets.append([Vector3(side * float(limb[3]), limb[4], z) - center, float(limb[1]), tag == "arms"])
	form["sockets"] = sockets
	_shapes[id] = shape
	return shape

static func gait(id: StringName) -> Dictionary:
	return DEFAULT_GAIT.merged(look(id).get("gait", {}), true)
