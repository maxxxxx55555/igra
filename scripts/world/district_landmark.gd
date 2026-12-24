extends RefCounted
## The landmark of each district (docs/DISTRICT_SIGNATURES.md): a tall silhouette of primitive meshes behind the skyline ring, north of the street grid, so the
## horizon of every district has a shape of its own. Visual only: no collision, no navigation. All its geometry is merged into one mesh, the body with its
## lit parts, and a soft halo of light stands behind it, so a landmark costs two draw calls (three where it steams). The glow, the halo and the body follow the power stage of
## the district like the windows of the skyline do: dark at DARK, a silhouette against the halo at FULL.
## A part is [kind, size, position, tilt in degrees, glows]; kind "box": size is the extent; "cyl": size is (top radius, bottom radius, height);
## "ring": size is (inner radius, outer radius, 0) of a ring that stands in the XY plane.

const PBR := preload("res://scripts/world/pbr_sets.gd")
const GLOW_COLOR := Color("#d4a94e")
const BODY_SELF_GLOW := Color(0.024, 0.059, 0.075)
## Per power stage (DARK, PARTIAL, STREETS, FULL): the emission energy of the glowing parts, the share of the body's self-glow, the opacity of the halo.
const GLOW_BY_STAGE: Array[float] = [0.0, 0.05, 0.11, 0.19]
const BODY_BY_STAGE: Array[float] = [0.0, 0.05, 0.12, 0.22]
const HALO_BY_STAGE: Array[float] = [0.0, 0.030, 0.050, 0.075]
## A halo that hugs the silhouette: the 110 m quad of the first version filled a third of the sky with flat brass (decision HALO-27).
const HALO_SIZE := Vector2(31.0, 26.0)
const HALO_BEHIND_M: float = 16.0
## The crown that carries the halo, where it does not stand on the axis of the landmark.
const HALO_X := {&"power_station": 8.4}
## Floodlights at the foot of the landmark, and the vapour over the cooling towers: the station breathes again when its town has power.
const FLOOD_BY_STAGE: Array[float] = [0.0, 0.22, 0.62, 0.95]
const STEAM_BY_STAGE: Array[float] = [0.0, 0.0, 0.55, 0.85]
## Red obstruction lights on what a pilot has to see.
const BEACONS := {
	&"power_station": [Vector3(-17.3, 33.3, -0.25), Vector3(-5.1, 33.3, -0.25), Vector3(1.3, 40.4, 0.0), Vector3(15.5, 40.4, 0.0), Vector3(23.7, 47.3, -1.0)],
	&"industrial": [Vector3(-7.15, 38.6, 0.0), Vector3(6.24, 33.1, 0.0)],
	&"residential": [Vector3(-1.65, 40.6, 0.0)],
	&"police": [Vector3(2.05, 32.2, 0.0)],
}
## The horizon keeps its landmark beyond the far plane of the camera (assets/shaders/far_plane.gdshaderinc).
const REACH_M: float = 160.0

static var _glow_texture: GradientTexture2D = null
## The dressing also enforces a minimum setback of 17 m past the north wall.
const NORTH_M: float = 58.0

const PARTS := {
	&"suburbs": [  # Broad tank, flared skirt and open X-braced trestle.
		["box", Vector3(0.65, 17.9, 0.65), Vector3(-3.1, 8.95, -2.2), Vector3.ZERO, false],
		["box", Vector3(0.65, 17.9, 0.65), Vector3(-3.1, 8.95, 2.2), Vector3.ZERO, false],
		["box", Vector3(0.65, 17.9, 0.65), Vector3(3.1, 8.95, -2.2), Vector3.ZERO, false],
		["box", Vector3(0.65, 17.9, 0.65), Vector3(3.1, 8.95, 2.2), Vector3.ZERO, false],
		["box", Vector3(9.925, 0.42, 0.46), Vector3(0.0, 13.975, 2.25), Vector3(0.0, 0.0, 128.66), false],
		["box", Vector3(9.925, 0.42, 0.46), Vector3(0.0, 13.975, 2.25), Vector3(0.0, 0.0, 51.34), false],
		["box", Vector3(6.6, 0.48, 0.48), Vector3(0.0, 10.1, 2.25), Vector3.ZERO, false],
		["cyl", Vector3(5.4, 5.0, 0.58), Vector3(0.0, 18.0, 0.0), Vector3.ZERO, false],
		["cyl", Vector3(4.35, 4.35, 5.8), Vector3(0.0, 21.1, 0.0), Vector3.ZERO, false],
		["cyl", Vector3(4.48, 4.48, 0.58), Vector3(0.0, 21.3, 0.0), Vector3.ZERO, true],
		["cyl", Vector3(0.34, 4.95, 2.1), Vector3(0.0, 25.0, 0.0), Vector3.ZERO, false],
		["cyl", Vector3(0.4, 0.53, 1.0), Vector3(0.0, 26.45, 0.0), Vector3.ZERO, true],
	],
	&"residential": [  # Offset lift shaft, set-back terrace and rooftop aerial.
		["box", Vector3(14.0, 30.7, 9.0), Vector3(0.8, 15.35, 0.0), Vector3.ZERO, false],
		["box", Vector3(3.2, 35.0, 5.0), Vector3(-7.5, 17.5, 0.8), Vector3.ZERO, false],
		["box", Vector3(4.9, 0.72, 5.9), Vector3(-7.5, 35.1, 0.8), Vector3.ZERO, false],
		["box", Vector3(5.0, 22.8, 6.0), Vector3(8.4, 11.4, -1.0), Vector3.ZERO, false],
		["box", Vector3(6.1, 2.4, 6.0), Vector3(-1.7, 31.85, 0.0), Vector3.ZERO, false],
		["box", Vector3(6.8, 0.4, 6.4), Vector3(-1.7, 33.15, 0.0), Vector3.ZERO, false],
		["cyl", Vector3(0.18, 0.35, 6.4), Vector3(-1.65, 36.4, 0.0), Vector3.ZERO, false],
		["box", Vector3(4.8, 0.28, 0.4), Vector3(-1.65, 37.5, 0.0), Vector3.ZERO, false],
		["box", Vector3(2.7, 0.26, 0.4), Vector3(-1.65, 38.7, 0.0), Vector3.ZERO, false],
		["cyl", Vector3(0.31, 0.45, 0.8), Vector3(-1.65, 39.95, 0.0), Vector3.ZERO, true],
		["box", Vector3(10.65, 0.46, 0.18), Vector3(0.0, 23.0, 4.56), Vector3.ZERO, true],
		["box", Vector3(10.65, 0.46, 0.18), Vector3(0.0, 28.0, 4.56), Vector3.ZERO, true],
	],
	&"park": [  # Round rim and eight hanging gondolas, sky visible through the spokes.
		["ring", Vector3(10.55, 11.32, 0.0), Vector3(0.0, 18.0, 0.0), Vector3.ZERO, true],
		["ring", Vector3(4.6, 5.02, 0.0), Vector3(0.0, 18.0, 0.07), Vector3.ZERO, false],
		["box", Vector3(21.72, 0.32, 0.35), Vector3(0.0, 18.0, 0.0), Vector3.ZERO, false],
		["box", Vector3(21.72, 0.32, 0.35), Vector3(0.0, 18.0, 0.0), Vector3(0.0, 0.0, 45.0), false],
		["box", Vector3(21.72, 0.32, 0.35), Vector3(0.0, 18.0, 0.0), Vector3(0.0, 0.0, 90.0), false],
		["box", Vector3(21.72, 0.32, 0.35), Vector3(0.0, 18.0, 0.0), Vector3(0.0, 0.0, 135.0), false],
		["cyl", Vector3(1.1, 1.1, 3.8), Vector3(0.0, 18.0, 0.0), Vector3(90.0, 0.0, 0.0), false],
		["box", Vector3(18.974, 0.7, 0.72), Vector3(-3.0, 9.0, 1.42), Vector3(0.0, 0.0, -108.435), false],
		["box", Vector3(18.974, 0.7, 0.72), Vector3(3.0, 9.0, 1.42), Vector3(0.0, 0.0, -71.565), false],
		["box", Vector3(1.85, 0.31, 1.56), Vector3(11.28, 17.65, 0.12), Vector3.ZERO, true],
		["box", Vector3(1.85, 0.31, 1.56), Vector3(7.976, 25.626, 0.12), Vector3.ZERO, false],
		["box", Vector3(1.85, 0.31, 1.56), Vector3(0.0, 28.93, 0.12), Vector3.ZERO, false],
		["box", Vector3(1.85, 0.31, 1.56), Vector3(-7.976, 25.626, 0.12), Vector3.ZERO, true],
		["box", Vector3(1.85, 0.31, 1.56), Vector3(-11.28, 17.65, 0.12), Vector3.ZERO, false],
		["box", Vector3(1.85, 0.31, 1.56), Vector3(-7.976, 9.674, 0.12), Vector3.ZERO, false],
		["box", Vector3(1.85, 0.31, 1.56), Vector3(0.0, 6.37, 0.12), Vector3.ZERO, true],
		["box", Vector3(1.85, 0.31, 1.56), Vector3(7.976, 9.674, 0.12), Vector3.ZERO, false],
	],
	&"school": [  # Open clock dial, paired piers, projecting eaves and needle spire.
		["box", Vector3(5.25, 19.0, 4.6), Vector3(0.0, 9.5, 0.0), Vector3.ZERO, false],
		["box", Vector3(8.2, 0.65, 6.3), Vector3(0.0, 19.0, 0.0), Vector3.ZERO, false],
		["box", Vector3(0.74, 6.14, 1.1), Vector3(-3.37, 22.22, 0.0), Vector3.ZERO, false],
		["box", Vector3(0.74, 6.14, 1.1), Vector3(3.37, 22.22, 0.0), Vector3.ZERO, false],
		["ring", Vector3(2.42, 3.05, 0.0), Vector3(0.0, 22.2, 0.15), Vector3.ZERO, true],
		["box", Vector3(0.38, 2.65, 0.4), Vector3(0.0, 23.4, 0.15), Vector3.ZERO, false],
		["box", Vector3(2.563, 0.38, 0.4), Vector3(1.11, 21.56, 0.15), Vector3(0.0, 0.0, -29.967), false],
		["box", Vector3(8.3, 0.67, 6.45), Vector3(0.0, 25.38, 0.0), Vector3.ZERO, false],
		["cyl", Vector3(0.18, 4.34, 4.95), Vector3(0.0, 28.1, 0.0), Vector3.ZERO, false],
		["cyl", Vector3(0.13, 0.32, 1.99), Vector3(0.0, 31.44, 0.0), Vector3.ZERO, false],
	],
	&"hospital": [  # Winged ward slab, cantilevered helipad and a cross above the roofline.
		["box", Vector3(11.6, 24.8, 8.2), Vector3(-1.0, 12.4, 0.0), Vector3.ZERO, false],
		["box", Vector3(8.8, 17.4, 6.2), Vector3(-11.0, 8.7, 0.0), Vector3.ZERO, false],
		["box", Vector3(7.3, 19.9, 6.2), Vector3(8.2, 9.95, 0.0), Vector3.ZERO, false],
		["box", Vector3(15.0, 0.52, 8.8), Vector3(0.0, 24.86, 0.0), Vector3.ZERO, false],
		["box", Vector3(2.04, 8.74, 1.08), Vector3(-1.3, 29.3, 0.0), Vector3.ZERO, true],
		["box", Vector3(3.24, 2.03, 1.08), Vector3(-3.92, 29.77, 0.0), Vector3.ZERO, true],
		["box", Vector3(3.24, 2.03, 1.08), Vector3(1.32, 29.77, 0.0), Vector3.ZERO, true],
		["cyl", Vector3(5.65, 5.45, 0.84), Vector3(9.1, 21.8, 0.0), Vector3.ZERO, false],
		["cyl", Vector3(5.82, 5.82, 0.26), Vector3(9.1, 22.28, 0.0), Vector3.ZERO, true],
		["box", Vector3(3.6, 1.65, 3.05), Vector3(8.45, 20.65, 0.0), Vector3.ZERO, false],
		["box", Vector3(4.81, 0.52, 0.52), Vector3(12.1, 19.85, 1.9), Vector3(0.0, 0.0, 46.685), false],
	],
	&"gas_station": [  # Open price slats above a cantilevered highway canopy.
		["box", Vector3(1.38, 17.4, 1.38), Vector3(3.8, 8.7, 0.0), Vector3.ZERO, false],
		["box", Vector3(0.6, 9.65, 0.9), Vector3(0.35, 21.1, 0.0), Vector3.ZERO, false],
		["box", Vector3(0.6, 9.65, 0.9), Vector3(7.25, 21.1, 0.0), Vector3.ZERO, false],
		["box", Vector3(7.9, 0.9, 1.24), Vector3(3.8, 16.98, 0.0), Vector3.ZERO, false],
		["box", Vector3(6.65, 1.37, 0.74), Vector3(3.8, 18.95, 0.0), Vector3.ZERO, true],
		["box", Vector3(6.65, 1.37, 0.74), Vector3(3.8, 21.46, 0.0), Vector3.ZERO, true],
		["box", Vector3(6.65, 1.37, 0.74), Vector3(3.8, 23.97, 0.0), Vector3.ZERO, true],
		["box", Vector3(9.6, 1.08, 1.96), Vector3(3.8, 25.68, 0.0), Vector3.ZERO, false],
		["box", Vector3(18.3, 1.06, 6.2), Vector3(-8.65, 13.35, 0.0), Vector3.ZERO, false],
		["box", Vector3(18.3, 0.54, 0.18), Vector3(-8.65, 13.54, 3.15), Vector3.ZERO, true],
		["box", Vector3(1.36, 12.94, 1.28), Vector3(-14.25, 6.47, 1.9), Vector3.ZERO, false],
		["box", Vector3(1.36, 12.94, 1.28), Vector3(-3.45, 6.47, 1.9), Vector3.ZERO, false],
	],
	&"police": [  # Headquarters, twin staggered microwave dishes and a forked radio mast.
		["box", Vector3(15.0, 15.2, 9.0), Vector3(-6.4, 7.6, 0.0), Vector3.ZERO, false],
		["box", Vector3(16.0, 0.77, 9.55), Vector3(-6.4, 15.55, 0.0), Vector3.ZERO, false],
		["box", Vector3(6.1, 3.02, 5.9), Vector3(-5.4, 17.2, 0.0), Vector3.ZERO, false],
		["box", Vector3(6.4, 0.39, 6.1), Vector3(-5.4, 18.74, 0.0), Vector3.ZERO, true],
		["cyl", Vector3(0.31, 0.94, 34.0), Vector3(2.05, 17.0, 0.0), Vector3.ZERO, false],
		["box", Vector3(6.7, 0.46, 0.76), Vector3(2.05, 31.58, 0.0), Vector3.ZERO, false],
		["box", Vector3(0.45, 3.1, 0.57), Vector3(-0.97, 32.96, 0.0), Vector3.ZERO, false],
		["box", Vector3(0.45, 3.1, 0.57), Vector3(5.07, 32.96, 0.0), Vector3.ZERO, false],
		["cyl", Vector3(0.14, 0.25, 3.15), Vector3(2.05, 35.5, 0.0), Vector3.ZERO, false],
		["cyl", Vector3(0.42, 0.5, 0.85), Vector3(2.05, 37.25, 0.0), Vector3.ZERO, true],
		["box", Vector3(3.44, 0.55, 0.7), Vector3(0.41, 22.26, 0.0), Vector3.ZERO, false],
		["box", Vector3(3.43, 0.54, 0.67), Vector3(3.74, 27.24, 0.0), Vector3.ZERO, false],
		["cyl", Vector3(1.85, 1.28, 1.3), Vector3(-1.57, 22.26, 0.0), Vector3(80.0, 0.0, 0.0), false],
		["cyl", Vector3(2.3, 1.78, 1.32), Vector3(5.55, 27.24, 0.0), Vector3(73.0, 0.0, 0.0), false],
	],
	&"warehouses": [  # Portal crane, asymmetric cab and suspended load.
		["box", Vector3(1.32, 23.2, 1.5), Vector3(-10.35, 11.6, 0.0), Vector3.ZERO, false],
		["box", Vector3(7.057, 0.79, 0.94), Vector3(-7.855, 20.445, 0.0), Vector3(0.0, 0.0, 45.0), false],
		["box", Vector3(1.32, 23.2, 1.5), Vector3(10.35, 11.6, 0.0), Vector3.ZERO, false],
		["box", Vector3(7.057, 0.79, 0.94), Vector3(7.855, 20.445, 0.0), Vector3(0.0, 0.0, 135.0), false],
		["box", Vector3(25.35, 1.5, 2.35), Vector3(0.0, 23.58, 0.0), Vector3.ZERO, false],
		["box", Vector3(4.55, 3.0, 3.14), Vector3(-7.5, 25.8, 0.0), Vector3.ZERO, false],
		["box", Vector3(5.49, 0.5, 3.67), Vector3(-7.5, 27.43, 0.0), Vector3.ZERO, true],
		["box", Vector3(4.0, 1.65, 2.52), Vector3(3.85, 22.02, 0.0), Vector3.ZERO, false],
		["box", Vector3(0.32, 6.67, 0.52), Vector3(2.33, 18.0, 0.0), Vector3.ZERO, false],
		["box", Vector3(0.32, 6.67, 0.52), Vector3(5.37, 18.0, 0.0), Vector3.ZERO, false],
		["box", Vector3(5.14, 2.93, 3.0), Vector3(3.85, 14.07, 0.0), Vector3.ZERO, false],
		["box", Vector3(0.86, 0.78, 0.86), Vector3(10.35, 24.61, 0.0), Vector3.ZERO, true],
	],
	&"industrial": [  # Two unequal flues, maintenance collars and a high transfer bridge.
		["cyl", Vector3(1.73, 2.62, 38.2), Vector3(-7.15, 19.1, 0.0), Vector3.ZERO, false],
		["cyl", Vector3(1.9, 1.9, 1.18), Vector3(-7.15, 37.61, 0.0), Vector3.ZERO, true],
		["cyl", Vector3(2.42, 2.42, 0.7), Vector3(-7.15, 32.7, 0.0), Vector3.ZERO, false],
		["cyl", Vector3(1.94, 1.94, 0.36), Vector3(-7.15, 33.2, 0.0), Vector3.ZERO, true],
		["cyl", Vector3(1.73, 2.62, 32.7), Vector3(6.24, 16.35, 0.0), Vector3.ZERO, false],
		["cyl", Vector3(1.9, 1.9, 1.18), Vector3(6.24, 32.11, 0.0), Vector3.ZERO, true],
		["cyl", Vector3(2.42, 2.42, 0.7), Vector3(6.24, 27.2, 0.0), Vector3.ZERO, false],
		["cyl", Vector3(1.94, 1.94, 0.36), Vector3(6.24, 27.7, 0.0), Vector3.ZERO, true],
		["box", Vector3(13.42, 1.47, 2.36), Vector3(-0.48, 23.35, 0.0), Vector3.ZERO, false],
		["box", Vector3(13.42, 0.34, 0.65), Vector3(-0.48, 25.3, 0.0), Vector3.ZERO, false],
		["box", Vector3(0.29, 1.69, 0.52), Vector3(-4.0, 24.69, 0.0), Vector3.ZERO, false],
		["box", Vector3(0.29, 1.69, 0.52), Vector3(0.0, 24.69, 0.0), Vector3.ZERO, false],
		["box", Vector3(0.29, 1.69, 0.52), Vector3(4.0, 24.69, 0.0), Vector3.ZERO, false],
	],
	&"substation": [  # Paired lattice pylons: X stays, stepped arms, hanging insulators and busbars.
		["box", Vector3(35.287, 0.66, 0.89), Vector3(-10.955, 17.5, 0.0), Vector3(0.0, 0.0, 82.69), false],
		["box", Vector3(10.74, 0.42, 0.5), Vector3(-8.85, 15.5, 0.0), Vector3(0.0, 0.0, 56.931), false],
		["box", Vector3(8.748, 0.41, 0.5), Vector3(-8.71, 24.0, 0.0), Vector3(0.0, 0.0, 66.131), false],
		["box", Vector3(0.5, 2.78, 0.65), Vector3(-14.38, 23.59, 0.0), Vector3.ZERO, false],
		["box", Vector3(35.287, 0.66, 0.89), Vector3(-5.445, 17.5, 0.0), Vector3(0.0, 0.0, 97.31), false],
		["box", Vector3(10.74, 0.42, 0.5), Vector3(-7.55, 15.5, 0.0), Vector3(0.0, 0.0, 123.069), false],
		["box", Vector3(8.748, 0.41, 0.5), Vector3(-7.69, 24.0, 0.0), Vector3(0.0, 0.0, 113.869), false],
		["box", Vector3(0.5, 2.78, 0.65), Vector3(-2.02, 23.59, 0.0), Vector3.ZERO, false],
		["box", Vector3(14.08, 0.77, 1.07), Vector3(-8.2, 25.0, 0.0), Vector3.ZERO, false],
		["box", Vector3(10.75, 0.76, 1.03), Vector3(-8.2, 29.68, 0.0), Vector3.ZERO, false],
		["box", Vector3(7.24, 0.72, 0.89), Vector3(-8.2, 34.11, 0.0), Vector3.ZERO, true],
		["box", Vector3(31.818, 0.66, 0.89), Vector3(5.445, 15.75, 0.0), Vector3(0.0, 0.0, 81.888), false],
		["box", Vector3(10.74, 0.42, 0.5), Vector3(7.55, 15.5, 0.0), Vector3(0.0, 0.0, 56.931), false],
		["box", Vector3(8.748, 0.41, 0.5), Vector3(7.69, 24.0, 0.0), Vector3(0.0, 0.0, 66.131), false],
		["box", Vector3(0.5, 2.78, 0.65), Vector3(2.02, 20.09, 0.0), Vector3.ZERO, false],
		["box", Vector3(31.818, 0.66, 0.89), Vector3(10.955, 15.75, 0.0), Vector3(0.0, 0.0, 98.112), false],
		["box", Vector3(10.74, 0.42, 0.5), Vector3(8.85, 15.5, 0.0), Vector3(0.0, 0.0, 123.069), false],
		["box", Vector3(8.748, 0.41, 0.5), Vector3(8.71, 24.0, 0.0), Vector3(0.0, 0.0, 113.869), false],
		["box", Vector3(0.5, 2.78, 0.65), Vector3(14.38, 20.09, 0.0), Vector3.ZERO, false],
		["box", Vector3(14.08, 0.77, 1.07), Vector3(8.2, 21.5, 0.0), Vector3.ZERO, false],
		["box", Vector3(10.75, 0.76, 1.03), Vector3(8.2, 26.18, 0.0), Vector3.ZERO, false],
		["box", Vector3(7.24, 0.72, 0.89), Vector3(8.2, 30.61, 0.0), Vector3.ZERO, true],
		["box", Vector3(22.4, 0.5, 0.62), Vector3(0.0, 15.65, 0.0), Vector3.ZERO, true],
		["box", Vector3(22.4, 0.65, 0.65), Vector3(0.0, 13.8, 0.0), Vector3.ZERO, false],
	],
	&"power_station": [  # Offset cooling towers: flared skirts, narrow throats and a separate turbine stack.
		["shell", Vector3(8.695, 4.08, 30.0), Vector3(-11.2, 17.95, -0.25), Vector3.ZERO, false],
		["collar", Vector3(5.80, 6.36, 0), Vector3(-11.2, 32.95, -0.25), Vector3.ZERO, true],
		["shell", Vector3(10.175, 4.774, 37.0), Vector3(8.4, 21.50, 0.0), Vector3.ZERO, false],
		["collar", Vector3(6.87, 7.45, 0), Vector3(8.4, 40.00, 0.0), Vector3.ZERO, true],
		["cyl", Vector3(1.4, 2.45, 46.9), Vector3(23.7, 23.45, -1.0), Vector3.ZERO, false],
		["cyl", Vector3(1.62, 1.62, 1.76), Vector3(23.7, 46.18, -1.0), Vector3.ZERO, true],
		["cyl", Vector3(1.91, 1.91, 0.69), Vector3(23.7, 40.3, -1.0), Vector3.ZERO, false],
	],
}

## The landmark of `district_id`: a Node3D whose one opaque mesh carries the body and its lit parts, `at` its place. Its materials are kept in the
## metas "body" and "halo" (and "steam" over the cooling towers) for apply_stage().
static func build(district_id: StringName, at: Vector3) -> Node3D:
	var iron := district_id in [&"suburbs", &"park", &"gas_station", &"police", &"warehouses", &"substation"]
	var flat := SurfaceTool.new()
	var lit := SurfaceTool.new()
	flat.begin(Mesh.PRIMITIVE_TRIANGLES)
	lit.begin(Mesh.PRIMITIVE_TRIANGLES)
	var whole := SurfaceTool.new()
	whole.begin(Mesh.PRIMITIVE_TRIANGLES)
	var parts: Array = PARTS.get(district_id, PARTS[&"suburbs"])
	for part: Array in parts:
		var tilt: Vector3 = part[3]
		var basis := Basis.from_euler(Vector3(deg_to_rad(tilt.x), deg_to_rad(tilt.y), deg_to_rad(tilt.z)))
		var xform := Transform3D(basis, part[2])
		var kind := String(part[0])
		var piece: Mesh = _mesh(kind, part[1])
		if kind == "collar":
			_measure(whole, piece, xform, 1.0, Vector4(part[2].x, part[2].z, roundf(TAU * maxf(part[1].x, part[1].y) / 1.9), 1.0))
		elif bool(part[4]):
			lit.append_from(piece, 0, xform)
		elif kind == "shell" or (kind == "cyl" and maxf(part[1].x, part[1].y) > 1.2 and tilt == Vector3.ZERO):
			# A round wall is measured round its own axis: a whole number of form panels, so that it has no joint of its own.
			_measure(whole, piece, xform, 0.0, Vector4(part[2].x, part[2].z, roundf(TAU * (part[1].x + part[1].y) * 0.5 / 1.9), 1.0))
		else:
			flat.append_from(piece, 0, xform)
	_structure(district_id, flat, lit)
	_measure(whole, flat.commit(), Transform3D.IDENTITY, 0.0)
	_measure(whole, lit.commit(), Transform3D.IDENTITY, 1.0)
	for spot: Vector3 in BEACONS.get(district_id, []):
		_measure(whole, _mesh("box", Vector3.ONE * 0.62), Transform3D(Basis.IDENTITY, spot), 0.5)
	var root := Node3D.new()
	root.name = "Landmark"
	root.position = at
	# The arrival tree and a school wing overlap the north-axis clock face.
	if district_id == &"school":
		root.position.x += 14.0
	elif district_id == &"residential":
		# Frame the stepped crown against the brighter western sky, not the
		# black roofline. The tower stays outside the north wall.
		root.position += Vector3(-48.0, 0.0, -7.0)
	var body_mat := ShaderMaterial.new()
	body_mat.shader = preload("res://assets/shaders/landmark_body.gdshader")
	body_mat.set_shader_parameter(&"scan", load(PBR.DIR + ("rusted_metal" if iron else "panel_facade") + "_albedo.webp"))
	body_mat.set_shader_parameter(&"iron", 1.0 if iron else 0.0)
	body_mat.set_shader_parameter(&"night", Vector3(BODY_SELF_GLOW.r, BODY_SELF_GLOW.g, BODY_SELF_GLOW.b))
	body_mat.set_shader_parameter(&"lamp", GLOW_COLOR)
	var halo_mat := ShaderMaterial.new()
	halo_mat.shader = preload("res://assets/shaders/landmark_halo.gdshader")
	halo_mat.set_shader_parameter("tint", GLOW_COLOR)
	root.set_meta(&"body", body_mat)
	root.set_meta(&"halo", halo_mat)
	whole.index()
	var hull := _add(root, "Body", whole.commit(), body_mat)
	var halo := QuadMesh.new()
	halo.size = HALO_SIZE
	# Follow the crown, not the foot behind the buildings. Never enlarge the halo.
	var crest := hull.get_aabb().end.y
	_add(root, "Halo", halo, halo_mat).position = Vector3(HALO_X.get(district_id, 0.0), crest * 0.91, -HALO_BEHIND_M)
	if district_id == &"power_station" and int(SettingsManager.get_setting("graphics_tier", 2)) > 0:
		var steam_mat := ShaderMaterial.new()
		steam_mat.shader = preload("res://assets/shaders/landmark_steam.gdshader")
		root.set_meta(&"steam", steam_mat)
		_add(root, "Steam", _plumes([Vector3(-11.2, 32.4, -0.25), Vector3(8.4, 39.4, 0.0)], [11.6, 13.7]), steam_mat)
	var wake := Wake.new()
	wake.name = "Wake"
	wake.district = district_id
	wake.burn = _burn
	root.add_child(wake)
	# Never expose a bright frame while the district owner is still restoring its saved stage.
	apply_stage(root, DistrictData.Stage.DARK)
	return root

## A sheet of vapour over each mouth, one mesh. UV2.x is the number of the plume.
static func _plumes(mouths: Array[Vector3], widths: Array[float]) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in mouths.size():
		var across := widths[i] * 2.9
		var tall := widths[i] * 3.0
		for c: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]:
			st.set_uv(c)
			st.set_uv2(Vector2(i, 0))
			st.add_vertex(mouths[i] + Vector3((c.x - 0.30) * across, (1.0 - c.y) * tall, 0.0))
	return st.commit()

## Structural joinery goes into the original two opaque surfaces, never a
## script or draw per rung. Endpoints are landing points, not tilt guesses.
static func _strut(st: SurfaceTool, a: Vector3, b: Vector3, width: float, depth: float = 0.0) -> void:
	var axis := b - a
	var side := Vector3.BACK.cross(axis).normalized()
	if side.length_squared() < 0.01:
		side = Vector3.RIGHT
	var up := axis.normalized()
	var piece := BoxMesh.new()
	piece.size = Vector3(width, axis.length(), depth if depth > 0.0 else width)
	st.append_from(piece, 0, Transform3D(Basis(side, up, side.cross(up)), (a + b) * 0.5))

static func _rim(st: SurfaceTool, at: Vector3, inner: float, outer: float) -> void:
	st.append_from(_mesh("collar", Vector3(inner, outer, 0)), 0, Transform3D(Basis.IDENTITY, at))

static func _structure(id: StringName, body: SurfaceTool, trim: SurfaceTool) -> void:
	match id:
		&"suburbs":
			# The tank's perimeter walk has a continuous handrail and a ladder
			# tied into the lower brace and upper deck.
			_rim(body, Vector3(0, 18.36, 0), 4.26, 5.22)
			_rim(body, Vector3(0, 19.28, 0), 5.00, 5.16)
			for i in 12:
				var p := Vector3(cos(TAU * i / 12.0), 0, sin(TAU * i / 12.0)) * 5.07
				_strut(body, p + Vector3.UP * 18.35, p + Vector3.UP * 19.30, 0.13)
			for side: float in [-1.0, 1.0]:
				_strut(body, Vector3(3.10 * side, 0.32, 2.2), Vector3(-3.10 * side, 10.10, 2.2), 0.25)
				_strut(body, Vector3(3.10 * side, 10.1, -2.20), Vector3(3.10 * side, 17.86, 2.20), 0.23)
				_strut(body, Vector3(3.10 + side * 0.39, 10.0, 2.57), Vector3(3.10 + side * 0.39, 18.24, 2.57), 0.11)
			for row in 11:
				var y := 10.4 + row * 0.70
				_strut(body, Vector3(2.71, y, 2.57), Vector3(3.49, y, 2.57), 0.12)
		&"residential":
			# Stacked projecting loggias give the shaft a scale reference.
			for floor_no in 6:
				var y := 6.3 + floor_no * 4.20
				_strut(body, Vector3(2.10, y, 4.97), Vector3(7.45, y, 4.97), 0.35, 1.43)
				_strut(body, Vector3(2.15, y + 0.51, 5.56), Vector3(7.40, y + 0.51, 5.56), 0.88, 0.22)
		&"park":
			# Open cabins hang upright. The silhouette shows sky between
			# canopy and seat instead of eight solid luminous cubes.
			for i in 8:
				var ang := TAU * i / 8.0
				var p := Vector3(cos(ang) * 11.28, 17.65 + sin(ang) * 11.28, 0.12)
				_strut(body, p + Vector3(-1.0, 1.25, 0), p + Vector3(1.0, 1.25, 0), 0.19, 1.64)
				for side: float in [-0.78, 0.78]:
					_strut(body, p + Vector3(side, 0.08, 0.54), p + Vector3(side * 0.68, 1.25, 0.54), 0.12)
				_strut(body, p + Vector3(0, 0.22, -0.72), p + Vector3(0, 1.25, -0.72), 0.15)
		&"school":
			var face := CylinderMesh.new()
			face.top_radius = 2.58
			face.bottom_radius = 2.58
			face.height = 0.20
			face.radial_segments = 24
			face.rings = 0
			body.append_from(face, 0, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 22.2, -0.20)))
			for hour in 12:
				var tip := Vector3(sin(hour * TAU / 12.0), cos(hour * TAU / 12.0), 0)
				var center := Vector3(0, 22.2, 0.13)
				_strut(trim, center + tip * 2.08, center + tip * 2.42, 0.15 if hour % 3 else 0.24, 0.11)
		&"hospital":
			for side: float in [-1.0, 1.0]:
				_strut(body, Vector3(-1.30 + side * 5.9, 24.90, 3.96), Vector3(-1.30, 27.48, 3.96), 0.46, 1.05)
			_strut(body, Vector3(-7.25, 24.94, 4.00), Vector3(4.69, 24.94, 4.00), 0.43, 1.05)
		&"gas_station":
			_strut(body, Vector3(-17.6, 13.99, 2.95), Vector3(0.38, 13.99, 2.95), 0.22, 0.45)
			# Pair the forecourt piers with a raked rear leg: the canopy load
			# now reaches the pump islands in front, profile and three-quarter views.
			for x: float in [-14.25, -3.45]:
				_strut(body, Vector3(x, 0.0, 0.10), Vector3(x, 0.65, 0.10), 2.08, 5.10)
				_strut(body, Vector3(x, 0.42, -1.80), Vector3(x, 12.95, -0.36), 1.05, 1.12)
				for side: float in [-1.0, 1.0]:
					_strut(body, Vector3(x, 9.15, 1.9), Vector3(x + side * 3.05, 12.96, 1.9), 0.63, 0.87)
		&"police":
			var center := Vector3(2.05, 0, 0)
			for level in 6:
				var y := float(level) * 5.2
				var r := 2.12 - 0.245 * level
				var top := r - 0.245
				for side: float in [-1.0, 1.0]:
					var foot_y := y + 0.16 if level == 0 else y
					var a := center + Vector3(side * r, foot_y, 0.42)
					if level == 0:
						_strut(body, a - Vector3.UP * foot_y, a + Vector3.UP * 0.13, 0.43, 0.47)
					_strut(body, a, center + Vector3(side * top, y + 5.2, 0.42), 0.22)
					_strut(body, a, center + Vector3(-side * top, y + 5.2, 0.42), 0.14)
		&"warehouses":
			_strut(body, Vector3(-12.60, 26.40, 0.83), Vector3(12.60, 26.40, 0.83), 0.35, 0.49)
			for panel in 8:
				var x := -12.60 + 3.15 * panel
				var y0 := 24.23 if panel % 2 == 0 else 26.40
				var y1 := 26.40 if panel % 2 == 0 else 24.23
				_strut(body, Vector3(x, y0, 0.83), Vector3(x + 3.15, y1, 0.83), 0.34)
		&"industrial":
			for x: float in [-7.15, 6.24]:
				var h := 38.2 if x < 0.0 else 32.7
				for band: float in [0.39, 0.65, 0.83]:
					var r := lerpf(2.62, 1.73, band)
					_rim(trim, Vector3(x, h * band, 0), r - 0.08, r + 0.19)
		&"substation":
			for hand: float in [-1.0, 1.0]:
				var top := 24.72 if hand < 0.0 else 21.22
				for side: float in [-1.0, 1.0]:
					var x := 8.20 * hand + 6.18 * side
					for bell in 5:
						var disc := _mesh("cyl", Vector3(0.40, 0.67, 0.28))
						trim.append_from(disc, 0, Transform3D(Basis.IDENTITY, Vector3(x, top - 0.48 - 0.42 * bell, 0)))
		&"power_station":
			for station in 2:
				var center := Vector3(-11.2, 0, -0.25) if station == 0 else Vector3(8.4, 0, 0)
				var radius := 8.695 if station == 0 else 10.175
				var landing := 2.95 if station == 0 else 3.0
				for i in 12:
					var ang := TAU * i / 12.0
					var foot := center + Vector3(cos(ang), 0, sin(ang)) * (radius - 0.12)
					_strut(body, foot, foot + Vector3.UP * 0.45, 0.82, 0.82)
					for side: float in [-1.0, 1.0]:
						var high := ang + side * PI / 12.0
						var crown := center + Vector3(cos(high) * radius, landing + 0.08, sin(high) * radius)
						_strut(body, foot + Vector3.UP * 0.28, crown, 0.47, 0.55)
				_rim(body, center + Vector3.UP * landing, radius - 0.22, radius + 0.17)

## Adds a piece to the one surface of the landmark with what landmark_body.gdshader reads: metres in UV, the axis of a round wall in UV2 and
## the number of its form panels in UV.x, and in COLOR the contact shade of the foot, the light (`glow`), round or flat, and the share of the height.
static func _measure(out: SurfaceTool, mesh: Mesh, xform: Transform3D, glow: float, round_wall := Vector4.ZERO) -> void:
	if mesh == null or mesh.get_surface_count() == 0:
		return
	var arrays := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	var box := xform * mesh.get_aabb()
	for tri in range(0, indices.size() if not indices.is_empty() else vertices.size(), 3):
		var at := PackedInt32Array([tri, tri + 1, tri + 2])
		if not indices.is_empty():
			at = PackedInt32Array([indices[tri], indices[tri + 1], indices[tri + 2]])
		# Select one projection per triangle so a curved shell never
		# interpolates one planar seam across a different UV axis.
		var face := (xform.basis * (normals[at[0]] + normals[at[1]] + normals[at[2]])).abs()
		var u := Vector3.RIGHT
		var v := Vector3.UP
		if face.y >= maxf(face.x, face.z):
			v = Vector3.BACK
		elif face.x > face.z:
			u = Vector3.BACK
		for i: int in at:
			var pos := xform * vertices[i]
			out.set_uv(Vector2(round_wall.z, pos.y) if round_wall.w > 0.0 else Vector2(pos.dot(u), pos.dot(v)))
			out.set_uv2(Vector2(round_wall.x, round_wall.y))
			out.set_normal((xform.basis * normals[i]).normalized())
			out.set_color(Color(lerpf(0.62, 1.0, smoothstep(0.0, 2.8, pos.y)), glow, round_wall.w, clampf((pos.y - box.position.y) / maxf(box.size.y, 0.1), 0.0, 1.0)))
			out.add_vertex(pos)

## A soft round gradient, white at the middle and clear at the edge: the pool of light under a lamp and the halo behind a landmark are quads that carry it.
static func glow_texture() -> GradientTexture2D:
	if _glow_texture == null:
		var gradient := Gradient.new()
		gradient.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
		gradient.colors = PackedColorArray([Color(1.0, 1.0, 1.0, 1.0), Color(1.0, 1.0, 1.0, 0.3), Color(1.0, 1.0, 1.0, 0.0)])
		_glow_texture = GradientTexture2D.new()
		_glow_texture.gradient = gradient
		_glow_texture.fill = GradientTexture2D.FILL_RADIAL
		_glow_texture.fill_from = Vector2(0.5, 0.5)
		_glow_texture.fill_to = Vector2(1.0, 0.5)
		_glow_texture.width = 64
		_glow_texture.height = 64
	return _glow_texture

## The glow, the body and the halo for a power stage (DARK, PARTIAL, STREETS, FULL).
static func apply_stage(root: Node3D, stage: int) -> void:
	var shares := _shares(stage)
	_burn(root, shares)
	var wake := root.get_node_or_null(^"Wake") as Wake
	if wake != null:
		wake.settle(shares)

static func _shares(stage: int) -> PackedFloat32Array:
	var i: int = clampi(stage, 0, GLOW_BY_STAGE.size() - 1)
	return PackedFloat32Array([BODY_BY_STAGE[i], GLOW_BY_STAGE[i], FLOOD_BY_STAGE[i], HALO_BY_STAGE[i], STEAM_BY_STAGE[i]])

## Shows the landmark by five shares: its night glow, its lit parts, the floodlights, the halo and the vapour.
static func _burn(root: Node3D, shares: PackedFloat32Array) -> void:
	var body_mat := root.get_meta(&"body") as ShaderMaterial
	body_mat.set_shader_parameter(&"night_share", shares[0])
	body_mat.set_shader_parameter(&"lamp_share", shares[1])
	body_mat.set_shader_parameter(&"flood", shares[2])
	var halo_mat := root.get_meta(&"halo") as ShaderMaterial
	halo_mat.set_shader_parameter("strength", shares[3])
	var halo := root.get_node_or_null("Halo") as Node3D
	if halo != null:
		halo.visible = shares[3] > 0.0
	var steam := root.get_node_or_null("Steam") as Node3D
	if steam != null:
		(root.get_meta(&"steam") as ShaderMaterial).set_shader_parameter(&"strength", shares[4])
		steam.visible = shares[4] > 0.0

## Brings the landmark up last, behind the wave of the street lamps, when a switch returns the power. A loaded save stands lit at once.
class Wake extends Node:
	## When each share of the landmark starts and ends to come up, in seconds after the switch.
	const COMES := [Vector2(0.6, 5.0), Vector2(3.4, 4.1), Vector2(2.8, 4.6), Vector2(3.6, 6.4), Vector2(3.8, 8.6)]
	var district: StringName
	var burn: Callable  # _burn() of the landmark
	var _from := PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 0.0])
	var _shown := PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 0.0])
	var _to := PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 0.0])
	var _age := 0.0

	func _ready() -> void:
		set_process(false)
		EventBus.district_powered.connect(_on_power_returned)

	func settle(shares: PackedFloat32Array) -> void:
		_from = _shown.duplicate()
		_to = shares
		_shown = shares.duplicate()
		set_process(false)

	func _on_power_returned(id: StringName) -> void:
		if id != district or not GameManager.is_playing():
			return
		_age = 0.0
		_step()
		set_process(true)

	func _process(delta: float) -> void:
		_age += delta
		_step()

	func _step() -> void:
		var done := true
		for i in COMES.size():
			var come := smoothstep(COMES[i].x, COMES[i].y, _age)
			_shown[i] = lerpf(_from[i], _to[i], come)
			done = done and come >= 1.0
		burn.call(get_parent(), _shown)
		if done:
			set_process(false)

static func _add(root: Node3D, node_name: String, mesh: Mesh, material: Material) -> MeshInstance3D:
	if mesh == null or mesh.get_surface_count() == 0:
		return null
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.extra_cull_margin = REACH_M
	instance.add_to_group(&"rehearsed")
	root.add_child(instance)
	return instance

static func _mesh(kind: String, size: Vector3) -> Mesh:
	match kind:
		"shell":
			# An open hyperboloid with smooth analytic normals, not capped
			# stacked cylinders. The lip is a separate narrow rolled rim.
			var blank := CylinderMesh.new()
			blank.radial_segments = 40
			blank.rings = 13
			blank.height = size.z
			blank.top_radius = 1.0
			blank.bottom_radius = 1.0
			blank.cap_top = false
			blank.cap_bottom = false
			var arrays := blank.surface_get_arrays(0)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			for i in verts.size():
				var at := verts[i]
				var axis := Vector3(at.x, 0, at.z).normalized()
				var t := at.y / size.z + 0.5
				var top := t > 0.66
				var span := 0.34 if top else 0.66
				var edge := size.x * (0.70 if top else 1.0)
				var k := (edge * edge - size.y * size.y) / (span * span)
				var dt := t - 0.66
				var radius := sqrt(size.y * size.y + k * dt * dt)
				verts[i] = axis * radius + Vector3.UP * at.y
				norms[i] = (axis - Vector3.UP * (k * dt / (size.z * radius))).normalized()
			arrays[Mesh.ARRAY_VERTEX] = verts
			arrays[Mesh.ARRAY_NORMAL] = norms
			var shell := ArrayMesh.new()
			shell.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			return shell
		"collar":
			var lip := TorusMesh.new()
			lip.inner_radius = size.x
			lip.outer_radius = size.y
			lip.rings = 40
			lip.ring_segments = 4
			return lip
		"cyl":
			var cylinder := CylinderMesh.new()
			cylinder.top_radius = size.x
			cylinder.bottom_radius = size.y
			cylinder.height = size.z
			cylinder.radial_segments = 8 if maxf(size.x, size.y) <= 0.8 else (16 if size.z < 20.0 else 20)
			cylinder.rings = 0
			return cylinder
		"ring":
			var ring := TorusMesh.new()
			ring.inner_radius = size.x
			ring.outer_radius = size.y
			ring.rings = 16 if size.y < 5.0 else 28
			ring.ring_segments = 4
			return _stood_up(ring)
		_:
			var box := BoxMesh.new()
			box.size = size
			return box

## A torus lies in the XZ plane; the ring of a wheel stands in the XY plane.
static func _stood_up(torus: TorusMesh) -> Mesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.append_from(torus, 0, Transform3D(Basis(Vector3.RIGHT, deg_to_rad(90.0)), Vector3.ZERO))
	return tool.commit()
