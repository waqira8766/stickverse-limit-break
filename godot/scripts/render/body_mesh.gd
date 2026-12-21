class_name BodyMesh
extends RefCounted
## Refined procedural body for the anime-stickman rig.
##
## Built in bone-local space and weighted rigidly per bone; joints are covered
## by overlapping spheres so a hinge rotation never opens a hole. The language
## stays limb-based (premium stickman): tapered limbs with distinct proximal /
## distal radii, shaped oval torso (chest wider than waist), believable skull
## with jaw + brow + glowing eyes, chunky hands and boots.
##
## Outfit families (gi / armor / coat / robe / cloak / tactical) change the
## silhouette — sleeves, pauldrons, haori panels, obi, mantle, pouches — never
## the bone set or the hitbox-relevant proportions.

const SLOT_SKIN := &"skin"
const SLOT_OUTFIT := &"outfit"
const SLOT_TRIM := &"trim"
const SLOT_EYES := &"eyes"
const SLOT_GLOW := &"glow"

const SIDES := ["l", "r"]

var _s: RigStyleData
var _skel: Skeleton3D
var _quality := 1
var _sides := 8
var _b: MeshBucket

var _skin := Color.WHITE
var _shadow := Color.BLACK
var _hair := Color.BLACK


func _init(style: RigStyleData, skeleton: Skeleton3D, quality: int = 1) -> void:
	_s = style
	_skel = skeleton
	_quality = clampi(quality, 0, 2)
	_sides = 6 + _quality * 2
	_skin = _s.color_of(&"skin")
	_shadow = _s.color_of(&"skin_shadow")
	_hair = _s.color_of(&"hair")


func build() -> MeshBucket:
	_b = MeshBucket.new()
	_torso()
	_head()
	for side in SIDES:
		_arm(side)
		_leg(side)
		_outfit_arm(side)
		_outfit_leg(side)
	_outfit_torso()
	_cloth()
	_traits()
	return _b


# helpers

func _idx(bone_name: StringName) -> int:
	return SkeletonFactory.index_of(bone_name)


func _col(role: StringName) -> Color:
	return _s.color_of(role)


func _seg(parent_name: StringName, child_name: StringName) -> Vector3:
	return SkeletonFactory.child_offset(_skel, parent_name, child_name)


func _bone_of(side: String, prefix: String) -> StringName:
	return StringName(prefix + "_" + side)


func _side_sign(side: String) -> float:
	return 1.0 if side == "l" else -1.0


# torso

func _torso() -> void:
	var bw := _s.body_width()
	var lw := _s.limb_width()
	var torso := _s.torso_color()
	var hip := _idx(&"hips")
	var spine := _idx(&"spine")
	var chest := _idx(&"chest")
	var neck := _idx(&"neck")

	# Pelvis: oval block narrowing into the crotch, with hip sockets that keep
	# the thigh seam closed under high kicks.
	GeoKit.tube(_b, SLOT_OUTFIT, hip, Vector3(0.0, 0.062, 0.0), Vector3(0.0, -0.100, 0.004),
		0.146 * bw, 0.100 * bw, torso, _sides, Vector2(1.0, 0.74), true)
	for side in SIDES:
		var sx := _side_sign(side)
		# Socket cap lives on the pelvis so a high kick pivots inside cloth
		# instead of opening a hole between pelvis and thigh.
		GeoKit.sphere(_b, SLOT_OUTFIT, hip, Vector3(sx * 0.090 * bw, -0.040, 0.0),
			Vector3(0.084, 0.092, 0.082) * lw, torso, 5, _sides)

	# Waist: the narrowest point of the silhouette, then the ribcage flare.
	GeoKit.tube(_b, SLOT_OUTFIT, spine, Vector3(0.0, -0.030, 0.0), Vector3(0.0, 0.170, 0.0),
		0.122 * bw, 0.146 * bw, torso, _sides, Vector2(1.0, 0.78), true)
	GeoKit.tube(_b, SLOT_OUTFIT, chest, Vector3(0.0, -0.052, 0.0), Vector3(0.0, 0.115, 0.006),
		0.140 * bw, 0.194 * bw, torso, _sides, Vector2(1.0, 0.80), true)
	GeoKit.tube(_b, SLOT_OUTFIT, chest, Vector3(0.0, 0.115, 0.006), Vector3(0.0, 0.268, -0.004),
		0.194 * bw, 0.120 * bw, torso, _sides, Vector2(1.0, 0.80), true)

	# Neck + trapezius wedge so the head never floats off the collar.
	GeoKit.tube(_b, SLOT_SKIN, neck, Vector3(0.0, -0.012, 0.0), Vector3(0.0, 0.100, 0.002),
		0.056, 0.049, _skin, _sides, Vector2(1.0, 0.98), true)
	GeoKit.sphere(_b, SLOT_OUTFIT, chest, Vector3(0.0, 0.238, -0.012),
		Vector3(0.140 * bw, 0.062, 0.108 * bw), torso, 4, _sides)
	# Collar ring at the neck base: no bare "floating head" seam in any outfit.
	GeoKit.tube(_b, SLOT_OUTFIT, chest, Vector3(0.0, 0.258, -0.004), Vector3(0.0, 0.300, -0.004),
		0.078, 0.068, torso, _sides, Vector2(1.0, 0.94), false)

	# Belt: a solid band plus a knot, the anchor every outfit reads from.
	var belt := _s.belt_color()
	GeoKit.tube(_b, SLOT_TRIM, hip, Vector3(0.0, 0.030, 0.0), Vector3(0.0, -0.034, 0.0),
		0.151 * bw, 0.149 * bw, belt, _sides, Vector2(1.0, 0.76), false)
	GeoKit.box(_b, SLOT_TRIM, hip, Vector3(0.0, 0.0, 0.110), Vector3(0.086, 0.044, 0.030), belt)


# head

func _head() -> void:
	var head := _idx(&"head")
	var hw := 1.0 + (_s.bulk - 1.0) * 0.14
	var glow := Color(1.0, 1.0, 1.0)

	# Cranium, tapered jaw, small chin: round skull with an angular front plane.
	GeoKit.sphere(_b, SLOT_SKIN, head, Vector3(0.0, 0.108, 0.0),
		Vector3(0.112, 0.124, 0.116) * hw, _skin, 9, _sides + 2)
	GeoKit.tube(_b, SLOT_SKIN, head, Vector3(0.0, 0.042, 0.008), Vector3(0.0, -0.040, 0.024),
		0.090 * hw, 0.050 * hw, _skin, _sides, Vector2(1.0, 0.92), true)
	GeoKit.sphere(_b, SLOT_SKIN, head, Vector3(0.0, -0.040, 0.026),
		Vector3(0.036, 0.022, 0.028) * hw, _skin, 4, _sides)

	# Small nose wedge; ears tucked under the hair cap.
	GeoKit.box(_b, SLOT_SKIN, head, Vector3(0.0, 0.030, 0.094),
		Vector3(0.018, 0.026, 0.020), _skin, Basis(Vector3.RIGHT, deg_to_rad(-12.0)))
	for side in SIDES:
		var sx := _side_sign(side)
		GeoKit.sphere(_b, SLOT_SKIN, head, Vector3(sx * 0.110 * hw, 0.070, -0.008),
			Vector3(0.013, 0.028, 0.017) * hw, _skin, 4, 6)

	# Eyes: recessed socket, unshaded sclera, additive iris (form-tintable),
	# dark pupil, specular dot, then a lash line and a brow above. Sized for
	# a 3/4 fight camera, not for a portrait render.
	for side in SIDES:
		var sx := _side_sign(side)
		var ex := 0.043 * sx
		var centre := Vector3(ex, 0.058, 0.094)
		GeoKit.lens(_b, SLOT_EYES, head, centre + Vector3(0.0, 0.0, -0.005),
			Vector3(0.038, 0.027, 0.007), _shadow.darkened(0.45), 8)
		GeoKit.lens(_b, SLOT_EYES, head, centre,
			Vector3(0.028, 0.019, 0.010), Color(0.93, 0.91, 0.85), 8)
		GeoKit.lens(_b, SLOT_GLOW, head, centre + Vector3(0.0, 0.0, 0.006),
			Vector3(0.0145, 0.0165, 0.006), glow, 8)
		GeoKit.lens(_b, SLOT_EYES, head, centre + Vector3(0.0, 0.0005, 0.011),
			Vector3(0.0055, 0.0105, 0.0045), Color(0.05, 0.04, 0.07), 6)
		GeoKit.lens(_b, SLOT_EYES, head, centre + Vector3(0.0045 * sx, 0.0065, 0.013),
			Vector3(0.0042, 0.0042, 0.003), Color(1.0, 1.0, 1.0), 5)
		GeoKit.box(_b, SLOT_EYES, head, Vector3(ex, 0.0775, 0.104),
			Vector3(0.060, 0.0085, 0.012), _hair,
			Basis(Vector3.BACK, deg_to_rad(-10.0 * sx)))
		GeoKit.box(_b, SLOT_EYES, head, Vector3(ex, 0.0925, 0.102),
			Vector3(0.048, 0.0075, 0.010), _hair,
			Basis(Vector3.BACK, deg_to_rad(-7.0 * sx)))

	# Mouth line sits on the jaw surface, not in front of it.
	GeoKit.box(_b, SLOT_EYES, head, Vector3(0.0, -0.002, 0.081),
		Vector3(0.030, 0.0055, 0.008), _shadow.darkened(0.25))

	if _s.has_trait("beard"):
		# Beard: wedge under the chin in the hair colour.
		GeoKit.tube(_b, SLOT_OUTFIT, head, Vector3(0.0, -0.030, 0.040), Vector3(0.0, -0.150, 0.060),
			0.070, 0.020, _hair, _sides, Vector2(1.0, 0.8), true)

	# The iris is white geometry on purpose: its tint lives on the glow material
	# so apply_form retints the eyes without rebuilding the head.


# arms

func _arm(side: String) -> void:
	var sh_name := _bone_of(side, "shoulder")
	var ua_name := _bone_of(side, "upperarm")
	var la_name := _bone_of(side, "lowerarm")
	var hd_name := _bone_of(side, "hand")
	var sh := _idx(sh_name)
	var ua := _idx(ua_name)
	var la := _idx(la_name)
	var hd := _idx(hd_name)
	var sx := _side_sign(side)
	var lw := _s.limb_width()
	var arms := _s.arm_colors()
	var outfit := _s.torso_color()
	var clav := _seg(sh_name, ua_name)
	var upper := _seg(ua_name, la_name)
	var fore := _seg(la_name, hd_name)
	var hand_len := 0.108

	# Clavicle + deltoid: the shoulder shelf that gives every stance a width.
	GeoKit.tube(_b, SLOT_OUTFIT, sh, Vector3.ZERO, clav, 0.050 * lw, 0.070 * lw,
		outfit, _sides, Vector2(1.0, 0.94), true)
	GeoKit.sphere(_b, SLOT_OUTFIT, ua, upper * 0.02,
		Vector3(0.078, 0.080, 0.078) * lw, arms.shoulder, 6, _sides)
	GeoKit.sphere(_b, SLOT_SKIN, ua, upper * 0.05,
		Vector3(0.052, 0.046, 0.052) * lw, _skin, 4, 6)

	# Upper arm: biceps bulge then taper into the elbow. Distinct end radii are
	# what separate this from a capsule mannequin.
	GeoKit.tube(_b, SLOT_SKIN, ua, Vector3.ZERO, upper, 0.058 * lw, 0.044 * lw,
		arms.upper, _sides, Vector2(1.0, 0.94), true)
	GeoKit.sphere(_b, SLOT_SKIN, la, Vector3.ZERO, Vector3(0.049, 0.051, 0.049) * lw,
		arms.lower, 4, _sides)
	GeoKit.tube(_b, SLOT_SKIN, la, Vector3.ZERO, fore, 0.050 * lw, 0.034 * lw,
		arms.lower, _sides, Vector2(1.0, 0.92), true)
	# Wrist wrap reads as cloth and hides the hand seam.
	GeoKit.tube(_b, SLOT_TRIM, la, fore * 0.80, fore * 0.965, 0.043 * lw, 0.040 * lw,
		_col(&"trim"), _sides, Vector2(1.0, 0.96), true)

	# Hand: palm block, knuckle mass, thumb, finger block. Slight prefer for a
	# loose fighting fist rather than a splayed mannequin hand.
	var palm := Vector3(0.0, -hand_len * 0.42, 0.004)
	GeoKit.box(_b, SLOT_SKIN, hd, palm, Vector3(0.056, hand_len * 0.62, 0.070) * lw,
		_skin, Basis(Vector3.RIGHT, deg_to_rad(-6.0)))
	GeoKit.sphere(_b, SLOT_SKIN, hd, Vector3(0.0, -hand_len * 0.70, 0.010),
		Vector3(0.030, 0.028, 0.036) * lw, _skin, 4, 6)
	GeoKit.tube(_b, SLOT_SKIN, hd, Vector3(-sx * 0.018, -hand_len * 0.30, 0.026),
		Vector3(-sx * 0.036, -hand_len * 0.52, 0.048), 0.014 * lw, 0.011 * lw,
		_skin, 5, Vector2(1.0, 1.0), true)
	GeoKit.tube(_b, SLOT_SKIN, hd, Vector3(0.0, -hand_len * 0.74, 0.010),
		Vector3(0.0, -hand_len * 1.02, 0.016), 0.029 * lw, 0.024 * lw,
		_skin, 6, Vector2(1.0, 0.86), true)
	if _quality > 0:
		for f in range(3):
			GeoKit.box(_b, SLOT_SKIN, hd,
				Vector3((float(f) - 1.0) * 0.017 * lw, -hand_len * 0.80, 0.030),
				Vector3(0.004, 0.030, 0.010), _shadow.darkened(0.22))


# legs

func _leg(side: String) -> void:
	var thigh_name := _bone_of(side, "thigh")
	var shin_name := _bone_of(side, "shin")
	var foot_name := _bone_of(side, "foot")
	var thigh := _idx(thigh_name)
	var shin := _idx(shin_name)
	var foot := _idx(foot_name)
	var lw := _s.limb_width()
	var pelvis_col := _s.torso_color()
	var shin_col := _s.shin_color()
	var thigh_vec := _seg(thigh_name, shin_name)
	var shin_vec := _seg(shin_name, foot_name)
	var boots := _col(&"boots")

	# Hip -> knee: quad mass at the top, taper to the knee. Knee sphere is on
	# the shin bone so the joint stays solid through deep crouches.
	GeoKit.sphere(_b, SLOT_OUTFIT, thigh, Vector3.ZERO, Vector3(0.080, 0.090, 0.080) * lw,
		pelvis_col, 5, _sides)
	GeoKit.tube(_b, SLOT_OUTFIT, thigh, Vector3.ZERO, thigh_vec, 0.081 * lw, 0.057 * lw,
		pelvis_col, _sides, Vector2(1.0, 0.96), true)
	GeoKit.sphere(_b, SLOT_OUTFIT, shin, Vector3.ZERO, Vector3(0.058, 0.062, 0.060) * lw,
		shin_col, 4, _sides)
	# Calf bulge then ankle taper: two radii pairs, not one straight cone.
	var calf := shin_vec * 0.32
	GeoKit.tube(_b, SLOT_OUTFIT, shin, Vector3.ZERO, calf, 0.060 * lw, 0.053 * lw,
		shin_col, _sides, Vector2(1.0, 0.98), true)
	GeoKit.tube(_b, SLOT_OUTFIT, shin, calf, shin_vec * 0.97, 0.053 * lw, 0.038 * lw,
		shin_col, _sides, Vector2(1.0, 0.98), true)
	GeoKit.tube(_b, SLOT_TRIM, shin, shin_vec * 0.845, shin_vec * 0.985,
		0.045 * lw, 0.042 * lw, boots, _sides, Vector2(1.0, 0.98), true)

	# Boot: sole slab + toe cap + heel. Built forward of the ankle joint.
	# Boot sits on y=0 in the guard stance: heel is the contact point, toe is
	# 7 mm proud so the sole never sinks through the arena floor.
	GeoKit.box(_b, SLOT_TRIM, foot, Vector3(0.0, -0.018, 0.058), Vector3(0.094, 0.050, 0.232) * lw,
		boots, Basis(Vector3.RIGHT, deg_to_rad(-2.0)))
	GeoKit.sphere(_b, SLOT_TRIM, foot, Vector3(0.0, -0.014, 0.165),
		Vector3(0.047, 0.034, 0.052) * lw, boots, 4, _sides)
	GeoKit.sphere(_b, SLOT_TRIM, foot, Vector3(0.0, -0.016, -0.052),
		Vector3(0.044, 0.038, 0.048) * lw, boots, 4, _sides)
	GeoKit.box(_b, SLOT_TRIM, foot, Vector3(0.0, -0.040, 0.060), Vector3(0.100, 0.014, 0.244) * lw,
		_col(&"trim").darkened(0.35))


# outfit: torso

func _outfit_torso() -> void:
	var chest := _idx(&"chest")
	var hip := _idx(&"hips")
	var bw := _s.body_width()
	var lw := _s.limb_width()
	var primary := _col(&"primary")
	var secondary := _col(&"secondary")
	var accent := _col(&"accent")
	var trim := _col(&"trim")

	match _s.outfit_family:
		"armor":
			GeoKit.tube(_b, SLOT_OUTFIT, chest, Vector3(0.0, -0.008, 0.002), Vector3(0.0, 0.238, -0.002),
				0.202 * bw, 0.142 * bw, primary, _sides + 2, Vector2(1.0, 0.84), true)
			GeoKit.torus(_b, SLOT_TRIM, chest, Vector3(0.0, 0.232, -0.002), 0.148 * bw,
				0.016, trim, 16, 5, Vector3.UP, Vector2(1.0, 0.86))
			GeoKit.torus(_b, SLOT_TRIM, chest, Vector3(0.0, 0.020, 0.002), 0.192 * bw,
				0.014, trim, 16, 5, Vector3.UP, Vector2(1.0, 0.84))
			GeoKit.box(_b, SLOT_TRIM, chest, Vector3(0.0, 0.130, 0.152),
				Vector3(0.050, 0.190, 0.030), trim)
			GeoKit.box(_b, SLOT_TRIM, chest, Vector3(0.0, 0.130, 0.168),
				Vector3(0.020, 0.150, 0.018), accent)
			for side in SIDES:
				var sx := _side_sign(side)
				# Layered pauldron on the shoulder bone so it follows the arm.
				var sh := _idx(_bone_of(side, "shoulder"))
				GeoKit.sphere(_b, SLOT_OUTFIT, sh, Vector3(sx * 0.010, 0.030, 0.0),
					Vector3(0.105, 0.062, 0.098) * lw, primary, 5, _sides)
				GeoKit.torus(_b, SLOT_TRIM, sh, Vector3(sx * 0.010, 0.005, 0.0), 0.092 * lw,
					0.011, trim, 14, 4, Vector3.UP, Vector2(1.0, 0.94))
				GeoKit.box(_b, SLOT_TRIM, sh, Vector3(sx * 0.012, 0.070, 0.018),
					Vector3(0.140, 0.020, 0.086) * lw, accent, Basis(Vector3.BACK, deg_to_rad(sx * 8.0)))
			# Waist tassets and the front apron plate.
			GeoKit.box(_b, SLOT_OUTFIT, hip, Vector3(0.0, -0.086, 0.116),
				Vector3(0.170, 0.150, 0.036) * bw, primary, Basis(Vector3.RIGHT, deg_to_rad(8.0)))
			GeoKit.box(_b, SLOT_TRIM, hip, Vector3(0.0, -0.158, 0.119),
				Vector3(0.174, 0.016, 0.040) * bw, trim)
		"coat", "cloak":
			GeoKit.tube(_b, SLOT_OUTFIT, chest, Vector3(0.0, 0.120, 0.0), Vector3(0.0, 0.300, -0.010),
				0.130 * bw, 0.150 * bw, secondary, _sides, Vector2(1.0, 0.92), true)
			GeoKit.torus(_b, SLOT_TRIM, chest, Vector3(0.0, 0.286, -0.006), 0.152 * bw,
				0.014, secondary, 14, 4, Vector3.UP, Vector2(1.0, 0.90))
			# Open front: two lapel slabs meeting at the sternum, skin gap.
			for side in SIDES:
				var sx := _side_sign(side)
				GeoKit.box(_b, SLOT_OUTFIT, chest, Vector3(sx * 0.070, 0.150, 0.140),
					Vector3(0.060, 0.250, 0.030) * bw, primary,
					Basis(Vector3.BACK, deg_to_rad(-sx * 7.0)))
				GeoKit.box(_b, SLOT_TRIM, chest, Vector3(sx * 0.104, 0.150, 0.146),
					Vector3(0.016, 0.240, 0.020) * bw, trim)
			GeoKit.box(_b, SLOT_SKIN, chest, Vector3(0.0, 0.196, 0.138),
				Vector3(0.086, 0.150, 0.026) * bw, _skin)
			# Back panel + sigil ring, read from the fight camera's 3/4 view.
			GeoKit.box(_b, SLOT_OUTFIT, chest, Vector3(0.0, 0.150, -0.152),
				Vector3(0.300, 0.280, 0.028) * bw, primary)
			GeoKit.torus(_b, SLOT_TRIM, chest, Vector3(0.0, 0.170, -0.170), 0.050,
				0.010, accent, 14, 4, Vector3.BACK)
			GeoKit.torus(_b, SLOT_TRIM, hip, Vector3(0.0, 0.006, 0.114), 0.045,
				0.009, accent, 12, 4, Vector3.BACK)
			if _s.outfit_family == "cloak":
				GeoKit.tube(_b, SLOT_OUTFIT, chest, Vector3(0.0, 0.120, -0.004), Vector3(0.0, 0.300, -0.020),
					0.214 * bw, 0.168 * bw, primary, _sides + 2, Vector2(1.0, 0.86), true)
				GeoKit.sphere(_b, SLOT_TRIM, chest, Vector3(0.0, 0.258, 0.132),
					Vector3(0.034, 0.030, 0.020), accent, 4, 8)
		"robe":
			# Crossed kimono collar, obi and the wide sleeve are the silhouette.
			for side in SIDES:
				var sx := _side_sign(side)
				GeoKit.box(_b, SLOT_TRIM, chest, Vector3(sx * 0.048, 0.172, 0.140),
					Vector3(0.056, 0.286, 0.024) * bw, trim,
					Basis(Vector3.BACK, deg_to_rad(-sx * 26.0)))
			GeoKit.box(_b, SLOT_OUTFIT, chest, Vector3(0.0, 0.040, 0.130),
				Vector3(0.230, 0.150, 0.040) * bw, primary)
			GeoKit.tube(_b, SLOT_TRIM, hip, Vector3(0.0, 0.052, 0.0), Vector3(0.0, -0.070, 0.0),
				0.168 * bw, 0.164 * bw, secondary, _sides, Vector2(1.0, 0.78), false)
			GeoKit.box(_b, SLOT_TRIM, hip, Vector3(0.0, -0.008, 0.128),
				Vector3(0.110, 0.076, 0.036) * bw, accent)
			GeoKit.box(_b, SLOT_OUTFIT, hip, Vector3(0.0, -0.150, 0.112),
				Vector3(0.230, 0.190, 0.032) * bw, primary, Basis(Vector3.RIGHT, deg_to_rad(6.0)))
		"tactical":
			# Plate vest with pouches and a diagonal strap.
			for side in SIDES:
				var sx := _side_sign(side)
				GeoKit.box(_b, SLOT_OUTFIT, chest, Vector3(sx * 0.062, 0.152, 0.140),
					Vector3(0.108, 0.240, 0.036) * bw, primary)
				GeoKit.box(_b, SLOT_TRIM, chest, Vector3(sx * 0.062, 0.058, 0.148),
					Vector3(0.086, 0.068, 0.034) * bw, secondary)
				GeoKit.box(_b, SLOT_TRIM, chest, Vector3(sx * 0.062, 0.020, 0.150),
					Vector3(0.090, 0.014, 0.036) * bw, accent)
			GeoKit.box(_b, SLOT_TRIM, chest, Vector3(0.0, 0.160, 0.150),
				Vector3(0.044, 0.260, 0.024) * bw, trim, Basis(Vector3.BACK, deg_to_rad(28.0)))
			GeoKit.box(_b, SLOT_OUTFIT, chest, Vector3(0.0, 0.150, -0.150),
				Vector3(0.286, 0.280, 0.030) * bw, primary)
			GeoKit.box(_b, SLOT_OUTFIT, hip, Vector3(0.0, -0.030, 0.0),
				Vector3(0.300, 0.060, 0.228) * bw, _col(&"boots"))
		_:
			# Gi: crossed V lapels with a skin chest, back emblem, belt knot.
			for side in SIDES:
				var sx := _side_sign(side)
				GeoKit.box(_b, SLOT_OUTFIT, chest, Vector3(sx * 0.060, 0.164, 0.140),
					Vector3(0.044, 0.252, 0.026) * bw, secondary,
					Basis(Vector3.BACK, deg_to_rad(-sx * 26.0)))
				GeoKit.box(_b, SLOT_TRIM, chest, Vector3(sx * 0.080, 0.164, 0.150),
					Vector3(0.010, 0.240, 0.016) * bw, trim,
					Basis(Vector3.BACK, deg_to_rad(-sx * 26.0)))
			GeoKit.box(_b, SLOT_SKIN, chest, Vector3(0.0, 0.196, 0.136),
				Vector3(0.086, 0.120, 0.022) * bw, _skin)
			GeoKit.torus(_b, SLOT_TRIM, chest, Vector3(0.0, 0.176, -0.150), 0.052,
				0.010, accent, 14, 4, Vector3.BACK)
			GeoKit.box(_b, SLOT_TRIM, hip, Vector3(0.0, -0.004, 0.126),
				Vector3(0.096, 0.052, 0.032) * bw, secondary)


# outfit: limbs

func _outfit_arm(side: String) -> void:
	var ua := _idx(_bone_of(side, "upperarm"))
	var la := _idx(_bone_of(side, "lowerarm"))
	var hd := _idx(_bone_of(side, "hand"))
	var ua_name := _bone_of(side, "upperarm")
	var la_name := _bone_of(side, "lowerarm")
	var upper := _seg(ua_name, la_name)
	var fore := _seg(la_name, _bone_of(side, "hand"))
	var lw := _s.limb_width()
	var primary := _col(&"primary")
	var trim := _col(&"trim")
	var accent := _col(&"accent")

	match _s.outfit_family:
		"robe":
			# Wide kimono sleeve: flared tube over the upper arm, trim cuff.
			GeoKit.tube(_b, SLOT_OUTFIT, ua, Vector3.ZERO, upper * 1.02, 0.072 * lw, 0.104 * lw,
				primary, _sides, Vector2(1.0, 1.0), false)
			GeoKit.torus(_b, SLOT_TRIM, ua, upper * 0.98, 0.100 * lw, 0.014, trim, 12, 4, Vector3.UP)
			GeoKit.tube(_b, SLOT_TRIM, la, fore * 0.16, fore * 0.62, 0.048 * lw, 0.045 * lw,
				trim, _sides, Vector2(1.0, 0.96), true)
		"armor":
			GeoKit.tube(_b, SLOT_TRIM, la, fore * 0.18, fore * 0.86, 0.052 * lw, 0.049 * lw,
				trim, _sides, Vector2(1.0, 0.96), true)
			GeoKit.sphere(_b, SLOT_TRIM, la, fore * 0.94, Vector3(0.030, 0.030, 0.030) * lw,
				accent, 4, 6)
			GeoKit.sphere(_b, SLOT_TRIM, la, Vector3.ZERO, Vector3(0.054, 0.048, 0.054) * lw,
				primary, 4, _sides)
		"coat", "cloak":
			GeoKit.tube(_b, SLOT_TRIM, la, fore * 0.86, fore * 0.98, 0.044 * lw, 0.042 * lw,
				trim, _sides, Vector2(1.0, 0.96), true)
			GeoKit.sphere(_b, SLOT_TRIM, hd, Vector3(0.0, -0.048, 0.004),
				Vector3(0.036, 0.044, 0.040) * lw, GeoKit.dim(primary, 0.30), 4, 6)
		"tactical":
			GeoKit.tube(_b, SLOT_TRIM, la, fore * 0.10, fore * 0.86, 0.049 * lw, 0.046 * lw,
				primary, _sides, Vector2(1.0, 0.96), true)
			GeoKit.sphere(_b, SLOT_TRIM, la, Vector3.ZERO, Vector3(0.052, 0.046, 0.052) * lw,
				trim, 4, _sides)
			GeoKit.box(_b, SLOT_TRIM, hd, Vector3(0.0, -0.052, 0.004),
				Vector3(0.062, 0.070, 0.076) * lw, primary)
		_:
			# Gi: short sleeve cap, band and wrist wrap.
			GeoKit.tube(_b, SLOT_OUTFIT, ua, Vector3.ZERO, upper * 0.34, 0.066 * lw, 0.060 * lw,
				primary, _sides, Vector2(1.0, 1.0), true)
			GeoKit.torus(_b, SLOT_TRIM, ua, upper * 0.34, 0.060 * lw, 0.011, accent, 12, 4, Vector3.UP)
			GeoKit.tube(_b, SLOT_TRIM, la, fore * 0.80, fore * 0.95, 0.044 * lw, 0.042 * lw,
				accent, _sides, Vector2(1.0, 0.96), true)


func _outfit_leg(side: String) -> void:
	var thigh := _idx(_bone_of(side, "thigh"))
	var shin := _idx(_bone_of(side, "shin"))
	var thigh_name := _bone_of(side, "thigh")
	var shin_name := _bone_of(side, "shin")
	var thigh_vec := _seg(thigh_name, shin_name)
	var shin_vec := _seg(shin_name, _bone_of(side, "foot"))
	var lw := _s.limb_width()
	var primary := _col(&"primary")
	var trim := _col(&"trim")
	var accent := _col(&"accent")

	match _s.outfit_family:
		"armor":
			GeoKit.tube(_b, SLOT_TRIM, shin, shin_vec * 0.10, shin_vec * 0.66, 0.062 * lw, 0.054 * lw,
				trim, _sides, Vector2(1.0, 0.98), true)
			GeoKit.box(_b, SLOT_TRIM, shin, shin_vec * 0.44 + Vector3(0.0, 0.0, 0.052),
				Vector3(0.092, 0.150, 0.030) * lw, primary)
			GeoKit.sphere(_b, SLOT_TRIM, shin, Vector3(0.0, 0.010, 0.052),
				Vector3(0.040, 0.034, 0.030) * lw, accent, 4, 6)
		"tactical":
			GeoKit.box(_b, SLOT_TRIM, shin, Vector3(0.0, -0.010, 0.050),
				Vector3(0.086, 0.110, 0.040) * lw, primary)
			GeoKit.box(_b, SLOT_TRIM, shin, Vector3(0.0, -0.058, 0.052),
				Vector3(0.090, 0.020, 0.044) * lw, accent)
			GeoKit.box(_b, SLOT_TRIM, thigh, Vector3(0.0, -0.250, 0.070),
				Vector3(0.070, 0.090, 0.036) * lw, primary)
		"robe":
			GeoKit.tube(_b, SLOT_OUTFIT, shin, shin_vec * 0.02, shin_vec * 0.52, 0.070 * lw, 0.086 * lw,
				primary, _sides, Vector2(1.0, 0.98), false)
			GeoKit.torus(_b, SLOT_TRIM, shin, shin_vec * 0.52, 0.082 * lw, 0.012, trim, 12, 4, Vector3.UP)
		"coat", "cloak":
			GeoKit.tube(_b, SLOT_TRIM, shin, shin_vec * 0.88, shin_vec * 0.99, 0.044 * lw, 0.042 * lw,
				trim, _sides, Vector2(1.0, 0.96), true)
		_:
			# Gi: ankle wrap plus a shin plate so the leg silhouette has weight.
			GeoKit.box(_b, SLOT_TRIM, shin, shin_vec * 0.80 + Vector3(0.0, 0.0, 0.042),
				Vector3(0.022, 0.130, 0.020) * lw, accent)
			GeoKit.box(_b, SLOT_SKIN, shin, shin_vec * 0.42 + Vector3(0.0, 0.0, 0.046),
				Vector3(0.030, 0.120, 0.014) * lw, _skin)


# cloth chain

func _cloth() -> void:
	var sash1 := _idx(&"sash_1")
	var sash2 := _idx(&"sash_2")
	var primary := _col(&"primary")
	var secondary := _col(&"secondary")
	var accent := _col(&"accent")
	var trim := _col(&"trim")
	var lengths: Array[float] = [0.0, 0.0]
	var widths: Array[float] = [0.0, 0.0]
	var colours: Array[Color] = [primary, primary]

	match _s.outfit_family:
		"cloak":
			lengths = [0.36, 0.30]
			widths = [0.190, 0.210]
			colours = [primary, GeoKit.dim(primary, 0.30)]
		"coat":
			lengths = [0.34, 0.28]
			widths = [0.170, 0.180]
			colours = [primary, GeoKit.dim(primary, 0.30)]
		"robe":
			lengths = [0.30, 0.26]
			widths = [0.165, 0.175]
			colours = [primary, primary]
		"armor":
			lengths = [0.22, 0.16]
			widths = [0.150, 0.150]
			colours = [primary, primary]
		"tactical":
			lengths = [0.18, 0.12]
			widths = [0.140, 0.140]
			colours = [trim, trim]
		_:
			lengths = [0.20, 0.14]
			widths = [0.135, 0.140]
			colours = [primary, primary]

	# Two panels per tier: back-left/back-right plus an off-centre tail so the
	# cloth never looks like a symmetric skirt. Cloth hangs behind the hips.
	for i in range(2):
		var sx := -1.0 if i == 0 else 1.0
		var top := Vector3(sx * 0.062, -0.010, 0.108)
		var bottom := Vector3(sx * 0.086, -lengths[0], 0.104)
		GeoKit.ribbon(_b, SLOT_OUTFIT, sash1, top, bottom, widths[0], 0.026,
			colours[0], 0.82, deg_to_rad(sx * 5.0))
		GeoKit.ribbon(_b, SLOT_TRIM, sash1, top + Vector3(sx * widths[0] * 0.44, 0.0, 0.014),
			bottom + Vector3(sx * widths[0] * 0.46, 0.016, 0.014), 0.020, 0.012,
			trim if _s.outfit_family != "gi" else accent, 0.9, deg_to_rad(sx * 5.0))
	for i in range(2):
		var sx := -1.0 if i == 0 else 1.0
		var top := Vector3(sx * 0.070, 0.010, 0.100)
		var bottom := Vector3(sx * 0.096, -lengths[1], 0.090)
		GeoKit.ribbon(_b, SLOT_OUTFIT, sash2, top, bottom, widths[1], 0.024,
			colours[1], 0.72, deg_to_rad(sx * 3.0))
	# Sash knot + two short tails in the belt colour for gi/robe silhouettes.
	if _s.outfit_family == "gi" or _s.outfit_family == "robe":
		for side in SIDES:
			var sx := _side_sign(side)
			GeoKit.ribbon(_b, SLOT_TRIM, sash1, Vector3(sx * 0.078, 0.010, 0.066),
				Vector3(sx * 0.104, -0.210, 0.052), 0.052, 0.014, accent, 0.66,
				deg_to_rad(sx * 6.0))


# traits

func _traits() -> void:
	var head := _idx(&"head")
	var chest := _idx(&"chest")
	var neck := _idx(&"neck")
	var accent := _col(&"accent")
	var primary := _col(&"primary")
	var trim := _col(&"trim")
	var shadow := _col(&"hair_shadow")

	if _s.has_trait("headband") or _s.outfit == "gi":
		# Sits ON the hair cap (tapered to the cap radius) rather than floating
		# as a ring above it.
		GeoKit.tube(_b, SLOT_TRIM, head, Vector3(0.0, 0.144, 0.0), Vector3(0.0, 0.172, 0.0),
			0.121, 0.112, accent, _sides + 2, Vector2(1.0, 1.0), false)
		for i in range(2):
			GeoKit.ribbon(_b, SLOT_TRIM, head, Vector3(0.0, 0.164, -0.116),
				Vector3(0.026 + float(i) * 0.016, 0.020, -0.186), 0.030, 0.009,
				accent if i == 0 else shadow, 0.7, deg_to_rad(12.0 * float(i) - 6.0))
	if _s.has_trait("glasses"):
		for side in SIDES:
			var sx := _side_sign(side)
			GeoKit.torus(_b, SLOT_TRIM, head, Vector3(sx * 0.052, 0.070, 0.112), 0.034,
				0.005, trim, 12, 4, Vector3.BACK)
		GeoKit.box(_b, SLOT_TRIM, head, Vector3(0.0, 0.070, 0.114), Vector3(0.040, 0.006, 0.006), trim)
	if _s.has_trait("scarf"):
		GeoKit.torus(_b, SLOT_TRIM, neck, Vector3(0.0, 0.040, 0.0), 0.078,
			0.030, accent, 14, 5, Vector3.UP, Vector2(1.0, 0.92))
		GeoKit.ribbon(_b, SLOT_TRIM, neck, Vector3(0.0, 0.030, -0.070),
			Vector3(0.060, -0.320, -0.120), 0.090, 0.022, accent, 0.8, deg_to_rad(8.0))
	if _s.has_trait("shoulderArmor") or _s.has_trait("shoulder_pads"):
		for side in SIDES:
			var sx := _side_sign(side)
			var sh := _idx(_bone_of(side, "shoulder"))
			GeoKit.sphere(_b, SLOT_TRIM, sh, Vector3(sx * 0.010, 0.026, 0.0),
				Vector3(0.100, 0.056, 0.096), primary, 5, _sides)
			GeoKit.torus(_b, SLOT_TRIM, sh, Vector3(sx * 0.010, 0.0, 0.0), 0.088,
				0.010, accent, 14, 4, Vector3.UP)
	if _s.has_trait("cape"):
		GeoKit.box(_b, SLOT_OUTFIT, chest, Vector3(0.0, 0.160, -0.196),
			Vector3(0.360, 0.300, 0.030), primary)
		GeoKit.torus(_b, SLOT_TRIM, chest, Vector3(0.0, 0.282, -0.010), 0.104,
			0.014, accent, 14, 4, Vector3.UP, Vector2(1.0, 0.9))
	if _s.has_trait("halo"):
		GeoKit.torus(_b, SLOT_GLOW, head, Vector3(0.0, 0.300, 0.0), 0.150,
			0.010, accent, 20, 4, Vector3.UP)
