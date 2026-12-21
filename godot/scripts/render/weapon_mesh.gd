class_name WeaponMesh
extends RefCounted
## Procedural weapons, parented to the `weapon_l` / `weapon_r` bones (children
## of the hands) so the animator can swing the weapon independently of the fist.
##
## Weapon-bone frame is identity/world-aligned like every other bone, with the
## grip at the palm: blades point +Z (forward) and shafts +Y (up). A per-weapon
## rest pitch raises the tip so an idle guard does not drag the blade on the
## floor. Kinds: none, katana, nodachi, dual blades, three swords, staff,
## trident, scythe, gunbai (war fan).

const SLOT_METAL := &"metal"
const SLOT_TRIM := &"trim"

var _s: RigStyleData
var _skel: Skeleton3D
var _quality := 1
var _b: MeshBucket
var _metal := Color.WHITE
var _trim := Color.WHITE
var _accent := Color.WHITE
var _grip := Color.BLACK


func _init(style: RigStyleData, skeleton: Skeleton3D, quality: int = 1) -> void:
	_s = style
	_skel = skeleton
	_quality = clampi(quality, 0, 2)
	_metal = _s.color_of(&"metal")
	_trim = _s.color_of(&"trim")
	_accent = _s.color_of(&"accent")
	_grip = _s.color_of(&"secondary")


func build() -> MeshBucket:
	_b = MeshBucket.new()
	match _s.weapon:
		"katana":
			_sword(_bone(&"weapon_r"), 1.0)
			_scabbard(1.0)
		"nodachi":
			_sword(_bone(&"weapon_r"), 1.55)
			_scabbard(1.48)
		"dual":
			_sword(_bone(&"weapon_r"), 0.72)
			_sword(_bone(&"weapon_l"), 0.72)
		"threeSwords":
			_sword(_bone(&"weapon_r"), 0.66)
			_sword(_bone(&"weapon_l"), 0.66)
			_mouth_blade()
		"staff":
			_staff(_bone(&"weapon_r"))
		"trident":
			_trident(_bone(&"weapon_r"))
		"scythe":
			_scythe(_bone(&"weapon_r"))
		"gunbai":
			_gunbai(_bone(&"weapon_r"))
		_:
			pass
	return _b


func _bone(bone_name: StringName) -> int:
	return SkeletonFactory.index_of(bone_name)


func _pitch(degrees: float, yaw: float = 0.0) -> Basis:
	return Basis(Vector3.UP, deg_to_rad(yaw)) * Basis(Vector3.RIGHT, deg_to_rad(-degrees))


func _xf(basis: Basis, origin: Vector3) -> Transform3D:
	return Transform3D(basis, origin)


## Katana/nodachi. `size` scales blade length and width together.
func _sword(bone: int, size: float) -> void:
	var frame := _xf(_pitch(24.0, -8.0), Vector3.ZERO)
	var blade_len := 0.78 * size
	var blade_w := 0.034 * (1.0 + (size - 1.0) * 0.35)
	var blade_t := 0.012 * (1.0 + (size - 1.0) * 0.3)
	var grip_len := 0.21 + 0.06 * (size - 1.0)

	# Grip, wrap bands and pommel.
	_w_tube(frame, SLOT_TRIM, bone, Vector3(0.0, 0.0, -grip_len * 0.55),
		Vector3(0.0, 0.0, grip_len * 0.45), 0.019, 0.017, _grip, 8)
	for i in range(3 if _quality > 0 else 2):
		var z := -grip_len * 0.45 + float(i) * grip_len * 0.34
		_w_torus(frame, SLOT_TRIM, bone, Vector3(0.0, 0.0, z), 0.020, 0.004, _accent,
			10, 4, Vector3.BACK)
	_w_sphere(frame, SLOT_TRIM, bone, Vector3(0.0, 0.0, -grip_len * 0.58),
		Vector3(0.024, 0.024, 0.012), _accent, 5)

	# Tsuba (guard) as a flattened ring plus a squared collar.
	_w_torus(frame, SLOT_TRIM, bone, Vector3(0.0, 0.0, grip_len * 0.48), 0.048 + size * 0.008,
		0.008, _accent, 14, 4, Vector3.BACK, Vector2(1.0, 1.0))
	_w_box(frame, SLOT_TRIM, bone, Vector3(0.0, 0.0, grip_len * 0.48 - 0.012),
		Vector3(0.036, 0.030, 0.018), _trim)

	# Blade: curved segments so the spine reads as a katana sori.
	var segments := 6 if _quality > 0 else 4
	var z0 := grip_len * 0.52
	var curve := 0.0
	for i in range(segments):
		var t0 := float(i) / float(segments)
		var t1 := float(i + 1) / float(segments)
		var lift0 := curve * t0 * t0
		var lift1 := curve * t1 * t1
		var width := lerpf(blade_w, blade_w * 0.72, t0)
		_w_box(frame, SLOT_METAL, bone,
			Vector3(0.0, lift0 + 0.5 * (lift1 - lift0), z0 + blade_len * (t0 + t1) * 0.5),
			Vector3(width, blade_t, blade_len / float(segments) * 1.04), _metal,
			Basis(Vector3.RIGHT, deg_to_rad(6.0 * float(i) / float(segments))))
		# Edge highlight on the cutting side.
		_w_box(frame, SLOT_METAL, bone,
			Vector3(width * 0.42, lift0 + 0.5 * (lift1 - lift0) + 0.004,
				z0 + blade_len * (t0 + t1) * 0.5),
			Vector3(0.006, blade_t + 0.004, blade_len / float(segments) * 0.96),
			_trim.lightened(0.18), Basis.IDENTITY)
		curve += 0.012 * size
	var tip_z := z0 + blade_len
	_w_cone(frame, SLOT_METAL, bone, Vector3(0.0, curve, tip_z),
		Vector3(0.10, 0.06, 1.0), 0.075, blade_w * 0.80, _metal, 4)


func _scabbard(size: float) -> void:
	var hips := _bone(&"hips")
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(-28.0)) * Basis(Vector3.BACK, deg_to_rad(14.0))
	var origin := Vector3(0.150, -0.250, -0.030)
	var length := 0.88 * size
	GeoKit.tube(_b, SLOT_TRIM, hips, origin, origin + tilt * Vector3(0.0, 0.0, -length),
		0.030, 0.024, _s.color_of(&"primary"), 7, Vector2(1.0, 0.72), true)
	GeoKit.torus(_b, SLOT_TRIM, hips, origin, 0.030, 0.008, _accent, 10, 4, tilt * Vector3.BACK)
	GeoKit.torus(_b, SLOT_TRIM, hips, origin + tilt * Vector3(0.0, 0.0, -length * 0.92),
		0.026, 0.007, _accent, 10, 4, tilt * Vector3.BACK)


func _mouth_blade() -> void:
	var head := _bone(&"head")
	var frame := _xf(_pitch(6.0, 6.0), Vector3(0.0, -0.010, 0.120))
	var blade_len := 0.74
	_w_tube(frame, SLOT_TRIM, head, Vector3(0.0, 0.0, -0.16), Vector3(0.0, 0.0, 0.02),
		0.020, 0.022, _grip, 7)
	_w_torus(frame, SLOT_TRIM, head, Vector3(0.0, 0.0, 0.024), 0.038, 0.007, _accent, 12, 4, Vector3.BACK)
	_w_box(frame, SLOT_METAL, head, Vector3(0.0, 0.010, 0.030 + blade_len * 0.5),
		Vector3(0.030, 0.011, blade_len), _metal)
	_w_cone(frame, SLOT_METAL, head, Vector3(0.0, 0.010, 0.030 + blade_len),
		Vector3(0.0, 0.02, 1.0), 0.070, 0.022, _metal, 4)


func _staff(bone: int) -> void:
	# Staff held vertically through the fist, with metal ferrules and a crescent.
	var top := Vector3(0.0, 0.98, 0.0)
	var bottom := Vector3(0.0, -0.92, 0.0)
	GeoKit.tube(_b, SLOT_METAL, bone, bottom, top, 0.022, 0.025, _metal, 8, Vector2(1.0, 1.0), true)
	for y in [0.62, 0.18, -0.28, -0.66]:
		GeoKit.torus(_b, SLOT_TRIM, bone, Vector3(0.0, y, 0.0), 0.028, 0.007, _accent,
			12, 4, Vector3.UP)
	GeoKit.sphere(_b, SLOT_TRIM, bone, top, Vector3(0.040, 0.036, 0.040), _accent, 5, 8)
	GeoKit.sphere(_b, SLOT_TRIM, bone, bottom, Vector3(0.032, 0.034, 0.032), _metal, 4, 7)
	if _quality > 0:
		GeoKit.torus(_b, SLOT_TRIM, bone, Vector3(0.0, top.y + 0.070, 0.0), 0.058,
			0.010, _accent, 14, 4, Vector3.BACK, Vector2(1.0, 1.0))


func _trident(bone: int) -> void:
	var bottom := Vector3(0.0, -0.94, 0.0)
	var shoulder := Vector3(0.0, 0.56, 0.0)
	GeoKit.tube(_b, SLOT_METAL, bone, bottom, shoulder, 0.022, 0.026, _metal, 8)
	GeoKit.torus(_b, SLOT_TRIM, bone, Vector3(0.0, 0.30, 0.0), 0.030, 0.008, _accent, 12, 4, Vector3.UP)
	GeoKit.torus(_b, SLOT_TRIM, bone, Vector3(0.0, -0.10, 0.0), 0.030, 0.008, _accent, 12, 4, Vector3.UP)
	# Crossbar and three prongs: centre longer, side prongs angled outward.
	GeoKit.box(_b, SLOT_METAL, bone, shoulder, Vector3(0.300, 0.032, 0.030), _metal)
	for side in [-1.0, 1.0]:
		var base := shoulder + Vector3(side * 0.140, 0.010, 0.0)
		GeoKit.tube(_b, SLOT_METAL, bone, base, base + Vector3(side * 0.020, 0.300, 0.0),
			0.020, 0.014, _metal, 6)
		GeoKit.cone(_b, SLOT_METAL, bone, base + Vector3(side * 0.020, 0.300, 0.0),
			Vector3(side * 0.06, 1.0, 0.0), 0.100, 0.020, _metal, 5)
	GeoKit.tube(_b, SLOT_METAL, bone, shoulder, shoulder + Vector3(0.0, 0.430, 0.0),
		0.024, 0.016, _metal, 7)
	GeoKit.cone(_b, SLOT_METAL, bone, shoulder + Vector3(0.0, 0.430, 0.0),
		Vector3(0.0, 1.0, 0.0), 0.150, 0.024, _metal, 5)
	GeoKit.torus(_b, SLOT_TRIM, bone, shoulder + Vector3(0.0, 0.030, 0.0), 0.056,
		0.010, _accent, 14, 4, Vector3.UP)


func _scythe(bone: int) -> void:
	var bottom := Vector3(0.0, -0.98, 0.0)
	var top := Vector3(0.0, 0.72, 0.0)
	GeoKit.tube(_b, SLOT_TRIM, bone, bottom, top, 0.026, 0.030, _grip, 8)
	GeoKit.torus(_b, SLOT_TRIM, bone, Vector3(0.0, 0.20, 0.0), 0.034, 0.008, _accent, 12, 4, Vector3.UP)
	GeoKit.cone(_b, SLOT_METAL, bone, bottom, Vector3(0.0, -1.0, 0.0), 0.090, 0.026, _metal, 5)
	# Curved blade: an arc of tapered boxes sweeping forward then down.
	var pivot := top
	for i in range(6):
		var t0 := float(i) / 6.0
		var t1 := float(i + 1) / 6.0
		var a0 := lerpf(0.10, 2.05, t0)
		var a1 := lerpf(0.10, 2.05, t1)
		var p0 := pivot + Vector3(0.0, cos(a0) * 0.20, sin(a0) * 0.52)
		var p1 := pivot + Vector3(0.0, cos(a1) * 0.20, sin(a1) * 0.52)
		GeoKit.tube(_b, SLOT_METAL, bone, p0, p1, 0.034 - t0 * 0.020, 0.034 - t1 * 0.020,
			_metal, 4, Vector2(1.0, 0.34), true)
	GeoKit.sphere(_b, SLOT_TRIM, bone, pivot, Vector3(0.044, 0.044, 0.044), _accent, 5, 8)


func _gunbai(bone: int) -> void:
	var frame := _xf(_pitch(10.0, -12.0), Vector3.ZERO)
	_w_tube(frame, SLOT_TRIM, bone, Vector3(0.0, 0.0, -0.28), Vector3(0.0, 0.0, 0.06),
		0.018, 0.022, _grip, 7)
	_w_sphere(frame, SLOT_METAL, bone, Vector3(0.0, 0.020, 0.52),
		Vector3(0.230, 0.300, 0.036), _metal, 6, 14)
	_w_torus(frame, SLOT_TRIM, bone, Vector3(0.0, 0.020, 0.545), 0.300,
		0.012, _accent, 20, 4, Vector3.BACK, Vector2(0.78, 1.0))
	_w_sphere(frame, SLOT_TRIM, bone, Vector3(0.0, 0.020, 0.552),
		Vector3(0.060, 0.060, 0.020), _accent, 5, 10)


/* --- frame-aware primitive wrappers -------------------------------------- */

func _w_tube(frame: Transform3D, slot: StringName, bone: int, a: Vector3, b: Vector3,
		r0: float, r1: float, colour: Color, sides: int) -> void:
	GeoKit.tube(_b, slot, bone, frame * a, frame * b, r0, r1, colour, sides)


func _w_box(frame: Transform3D, slot: StringName, bone: int, centre: Vector3,
		size: Vector3, colour: Color, rot: Basis = Basis.IDENTITY) -> void:
	GeoKit.box(_b, slot, bone, frame * centre, size, colour, frame.basis * rot)


func _w_sphere(frame: Transform3D, slot: StringName, bone: int, centre: Vector3,
		radii: Vector3, colour: Color, rings: int, segs: int = 8) -> void:
	GeoKit.sphere(_b, slot, bone, frame * centre, radii, colour, rings, segs)


func _w_torus(frame: Transform3D, slot: StringName, bone: int, centre: Vector3,
		radius: float, tube_r: float, colour: Color, segs: int, sides: int,
		axis: Vector3, squash: Vector2 = Vector2.ONE) -> void:
	GeoKit.torus(_b, slot, bone, frame * centre, radius, tube_r, colour, segs, sides,
		frame.basis * axis, squash)


func _w_cone(frame: Transform3D, slot: StringName, bone: int, base: Vector3,
		dir: Vector3, length: float, radius: float, colour: Color, sides: int) -> void:
	GeoKit.cone(_b, slot, bone, frame * base, frame.basis * dir, length, radius,
		colour, sides)
