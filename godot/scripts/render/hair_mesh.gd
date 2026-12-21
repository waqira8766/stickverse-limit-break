class_name HairMesh
extends RefCounted
## Recognisable hairstyles and headwear, parented to `head` plus the
## `hair_1..hair_4` secondary-motion chain.
##
## Chain layout: hair_1 (upper back mass) -> hair_2 (lower back mass), with
## hair_3 / hair_4 as the left/right side locks. Every style routes its long
## elements through those bones so the animator's hair lag actually moves the
## silhouette instead of only the skullcap.
##
## Form support: build() takes the form hair colour (and a `form_active` flag).
## A transformed rig gets the same style with longer signature strands — the
## Super-Saiyan length cue — while the untransformed call is untouched.

const SLOT := &"hair"

var _s: RigStyleData
var _skel: Skeleton3D
var _quality := 1
var _segs := 8
var _form := false

var _hair := Color.BLACK
var _shadow := Color.BLACK
var _bucket: MeshBucket

var _head := 0
var _hair1 := 0
var _hair2 := 0
var _hair3 := 0
var _hair4 := 0


func _init(style: RigStyleData, skeleton: Skeleton3D, quality: int = 1) -> void:
	_s = style
	_skel = skeleton
	_quality = clampi(quality, 0, 2)
	_segs = 6 + _quality * 2
	_hair = _s.color_of(&"hair")
	_shadow = _s.color_of(&"hair_shadow")
	_head = SkeletonFactory.index_of(&"head")
	_hair1 = SkeletonFactory.index_of(&"hair_1")
	_hair2 = SkeletonFactory.index_of(&"hair_2")
	_hair3 = SkeletonFactory.index_of(&"hair_3")
	_hair4 = SkeletonFactory.index_of(&"hair_4")


## `hair_override` lets a form repaint the whole style (alpha = keep base).
func build(hair_override: Color = Color(0.0, 0.0, 0.0, 0.0), form_active: bool = false) -> MeshBucket:
	_b = MeshBucket.new()
	_form = form_active
	if hair_override.a > 0.0:
		_hair = hair_override
		_shadow = RigStyleData.shadow_of(hair_override)
	match _s.hair_type:
		"spiky":
			_spiky()
		"swept":
			_swept()
		"wavy":
			_wavy()
		"long":
			_long()
		"hood":
			_hood()
		"helm":
			_helm()
		"upright":
			_upright()
		"flame":
			_flame()
		"wild":
			_wild()
		"ponytail":
			_ponytail()
		"pompadour":
			_pompadour()
		"bald":
			_bald()
		_:
			_short()
	_hats()
	return _b


# helpers ------------------------------------------------------------------

func _dome(center: Vector3 = Vector3(0.0, 0.112, -0.006), scale: float = 1.0,
		phi_end: float = 1.82, colour: Color = Color.TRANSPARENT) -> void:
	var col := _hair if colour == Color.TRANSPARENT else colour
	var hw := 1.0 + (_s.bulk - 1.0) * 0.14
	GeoKit.dome(_b, SLOT, _head, center, Vector3(0.120, 0.131, 0.127) * hw * scale,
		col, phi_end, 5, _segs + 2)


func _shard(bone: int, base: Vector3, dir: Vector3, length: float, radius: float,
		colour: Color = Color.TRANSPARENT, curl: Vector3 = Vector3.ZERO,
		sides: int = 5) -> void:
	var col := _hair if colour == Color.TRANSPARENT else colour
	GeoKit.shard(_b, SLOT, bone, base, dir, length, radius, col, sides, curl)
	# A darker inner shard adds the two-tone read anime hair needs.
	GeoKit.shard(_b, SLOT, bone, base + dir.normalized() * 0.012, dir,
		length * 0.58, radius * 0.46, _shadow, maxi(4, sides - 1), curl * 0.5)


func _fringe(amount: float = 1.0) -> void:
	var y := 0.118
	for i in range(3):
		var sx := -0.075 + float(i) * 0.075
		var length := (0.085 + 0.020 * float(i % 2)) * amount
		_shard(_head, Vector3(sx, y, 0.100), Vector3(0.18 * float(i) - 0.18, -0.86, 0.20),
			length, 0.030, _hair, Vector3(0.0, -0.012, 0.014), 4)
	# Sideburn slabs frame the jaw without covering the eyes.
	for side in [-1.0, 1.0]:
		GeoKit.box(_b, SLOT, _head, Vector3(side * 0.098, 0.082, 0.062),
			Vector3(0.026, 0.092, 0.056), _shadow,
			Basis(Vector3.BACK, deg_to_rad(side * 6.0)))


func _back_sheet(bone: int, length: float, width: float, colour: Color = Color.TRANSPARENT) -> void:
	var col := _hair if colour == Color.TRANSPARENT else colour
	GeoKit.ribbon(_b, SLOT, bone, Vector3(0.0, 0.0, 0.0), Vector3(0.0, -length, -0.045),
		width, 0.040, col, 0.62, 0.0)
	GeoKit.ribbon(_b, SLOT, bone, Vector3(-width * 0.24, 0.004, 0.010),
		Vector3(-width * 0.20, -length * 0.88, 0.002), width * 0.34, 0.024,
		_shadow, 0.7, deg_to_rad(-5.0))


func _metal_colors() -> Array:
	return [_s.color_of(&"metal"), _s.color_of(&"trim")]


# styles -------------------------------------------------------------------

func _spiky() -> void:
	_dome(Vector3(0.0, 0.108, -0.010), 1.02, 1.80)
	# Crown cluster: star-shards radiating up and back, the signature read.
	var crown := [
		[Vector3(0.0, 0.200, -0.020), Vector3(0.05, 0.94, -0.34), 0.40, 0.058],
		[Vector3(0.070, 0.180, -0.045), Vector3(0.42, 0.86, -0.28), 0.33, 0.050],
		[Vector3(-0.070, 0.180, -0.045), Vector3(-0.42, 0.86, -0.28), 0.33, 0.050],
		[Vector3(0.040, 0.196, 0.052), Vector3(0.26, 0.90, 0.34), 0.30, 0.046],
		[Vector3(-0.040, 0.196, 0.052), Vector3(-0.26, 0.90, 0.34), 0.30, 0.046],
		[Vector3(0.0, 0.176, 0.088), Vector3(0.0, 0.62, 0.78), 0.22, 0.040],
	]
	for i in range(crown.size()):
		if _quality == 0 and i > 2:
			continue
		var c = crown[i]
		_shard(_head, c[0], c[1], float(c[2]), float(c[3]), _hair,
			Vector3(0.0, 0.02, -0.03), 5)
	# Back mass splits across the chain so hair lag reads.
	for i in range(3):
		if _quality == 0 and i > 1:
			continue
		var side := -1.0 + float(i)
		_shard(_hair1, Vector3(side * 0.045, 0.010, -0.010),
			Vector3(side * 0.30, 0.42, -0.86), 0.26 + 0.03 * float(i), 0.046)
	_shard(_hair2, Vector3(0.0, 0.0, 0.0), Vector3(0.0, -0.28, -0.96), 0.20, 0.040)
	for side in [-1.0, 1.0]:
		_shard(_hair3 if side > 0.0 else _hair4, Vector3.ZERO,
			Vector3(side * 0.86, 0.62, -0.30), 0.24, 0.040)
	_fringe()
	if _form:
		# Super-Saiyan length: the transformed silhouette grows upward.
		_shard(_hair1, Vector3(0.0, 0.02, -0.02), Vector3(0.0, 0.86, -0.50), 0.60, 0.070)
		_shard(_hair2, Vector3(0.0, 0.04, 0.0), Vector3(0.0, 0.30, -0.95), 0.46, 0.060)
		_shard(_hair3, Vector3.ZERO, Vector3(0.72, 0.66, -0.22), 0.34, 0.048)
		_shard(_hair4, Vector3.ZERO, Vector3(-0.72, 0.66, -0.22), 0.34, 0.048)


func _swept() -> void:
	_dome(Vector3(0.0, 0.112, -0.002), 1.0, 1.78)
	# Side part: a fringe mass sweeping from the right temple over the brow.
	for i in range(3):
		var t := float(i)
		GeoKit.shard(_b, SLOT, _head,
			Vector3(-0.085 + t * 0.020, 0.166 - t * 0.006, 0.096),
			Vector3(0.72, -0.40, 0.34), 0.20 + t * 0.03, 0.040, _hair, 5,
			Vector3(0.03, -0.03, 0.02))
	GeoKit.ribbon(_b, SLOT, _head, Vector3(-0.060, 0.188, 0.046),
		Vector3(0.108, 0.120, 0.100), 0.070, 0.022, _hair, 0.7, deg_to_rad(-24.0))
	_back_sheet(_hair1, 0.26, 0.150)
	_back_sheet(_hair2, 0.18, 0.120)
	for side in [-1.0, 1.0]:
		GeoKit.ribbon(_b, SLOT, _hair3 if side > 0.0 else _hair4,
			Vector3.ZERO, Vector3(side * 0.030, -0.150, 0.008), 0.070, 0.026,
			_hair, 0.66, deg_to_rad(side * 8.0))
	_fringe(0.9)


func _wavy() -> void:
	_dome(Vector3(0.0, 0.110, -0.004), 1.01, 1.80)
	# Layered wave locks: each shard curls outward then back in, so the mass
	# reads as stacked waves instead of one helmet.
	for layer in range(3):
		var y := 0.170 - float(layer) * 0.055
		for i in range(4):
			if _quality == 0 and i % 2 == 1:
				continue
			var a := -1.0 + float(i) * 0.66
			GeoKit.shard(_b, SLOT, _head, Vector3(a * 0.086, y, 0.070 - float(layer) * 0.020),
				Vector3(a * 0.55, 0.36 - float(layer) * 0.5, 0.74),
				0.16 + float(layer) * 0.02, 0.036 + float(layer) * 0.004, _hair, 5,
				Vector3(a * 0.04, -0.03, 0.05))
	GeoKit.ribbon(_b, SLOT, _hair1, Vector3.ZERO, Vector3(0.0, -0.26, -0.055),
		0.170, 0.048, _hair, 0.6, 0.0)
	GeoKit.ribbon(_b, SLOT, _hair2, Vector3.ZERO, Vector3(0.0, -0.30, -0.030),
		0.140, 0.044, _hair, 0.5, 0.0)
	GeoKit.shard(_b, SLOT, _hair3, Vector3.ZERO, Vector3(0.20, -0.86, 0.10),
		0.30, 0.042, _hair, 5, Vector3(0.05, 0.0, 0.04))
	GeoKit.shard(_b, SLOT, _hair4, Vector3.ZERO, Vector3(-0.20, -0.86, 0.10),
		0.30, 0.042, _hair, 5, Vector3(-0.05, 0.0, 0.04))
	_fringe(1.0)


func _long() -> void:
	_dome(Vector3(0.0, 0.110, -0.006), 1.02, 1.82)
	# Waist-length back sheet in two chain segments, with a darker inner sheet.
	_back_sheet(_hair1, 0.34, 0.200)
	GeoKit.ribbon(_b, SLOT, _hair2, Vector3(0.0, 0.02, 0.0), Vector3(0.0, -0.52, -0.050),
		0.190, 0.046, _hair, 0.55, 0.0)
	GeoKit.ribbon(_b, SLOT, _hair2, Vector3(-0.04, 0.01, 0.012), Vector3(-0.05, -0.46, 0.002),
		0.070, 0.028, _shadow, 0.6, deg_to_rad(-4.0))
	for side in [-1.0, 1.0]:
		GeoKit.shard(_b, SLOT, _hair3 if side > 0.0 else _hair4, Vector3.ZERO,
			Vector3(side * 0.10, -0.96, 0.06), 0.46, 0.048, _hair, 6,
			Vector3(side * 0.03, -0.02, 0.03))
	_fringe(0.85)
	if _form:
		GeoKit.ribbon(_b, SLOT, _hair2, Vector3(0.0, 0.0, 0.0), Vector3(0.0, -0.72, -0.02),
			0.170, 0.040, _hair, 0.45, 0.0)


func _hood() -> void:
	# Hood shell over the skull, open at the face, plus a neck drape on the chain.
	var primary := _s.color_of(&"primary")
	var trim := _s.color_of(&"trim")
	var hw := 1.0 + (_s.bulk - 1.0) * 0.14
	GeoKit.dome(_b, SLOT, _head, Vector3(0.0, 0.118, -0.016),
		Vector3(0.142, 0.158, 0.150) * hw, primary, 2.05, 6, _segs + 2)
	GeoKit.torus(_b, SLOT, _head, Vector3(0.0, 0.086, 0.052), 0.126,
		0.020, trim, 16, 5, Vector3.BACK, Vector2(1.0, 1.0))
	# Inner shadow so the face sits inside the hood instead of on it.
	GeoKit.dome(_b, SLOT, _head, Vector3(0.0, 0.112, 0.006),
		Vector3(0.104, 0.116, 0.108) * hw, _shadow.darkened(0.4), 1.55, 4, _segs)
	GeoKit.ribbon(_b, SLOT, _hair1, Vector3.ZERO, Vector3(0.0, -0.26, -0.030),
		0.300, 0.060, primary, 0.86, 0.0)
	GeoKit.ribbon(_b, SLOT, _hair2, Vector3.ZERO, Vector3(0.0, -0.24, -0.020),
		0.330, 0.055, primary, 0.78, 0.0)
	for side in [-1.0, 1.0]:
		GeoKit.ribbon(_b, SLOT, _hair3 if side > 0.0 else _hair4, Vector3.ZERO,
			Vector3(side * 0.020, -0.200, 0.010), 0.110, 0.030, primary, 0.7, 0.0)


func _helm() -> void:
	var metal := _s.color_of(&"metal")
	var trim := _s.color_of(&"trim")
	var accent := _s.color_of(&"accent")
	var hw := 1.0 + (_s.bulk - 1.0) * 0.14
	GeoKit.dome(_b, SLOT, _head, Vector3(0.0, 0.112, -0.004),
		Vector3(0.126, 0.136, 0.132) * hw, metal, 1.70, 6, _segs + 2)
	GeoKit.torus(_b, SLOT, _head, Vector3(0.0, 0.086, 0.010), 0.124,
		0.014, trim, 16, 5, Vector3.UP, Vector2(1.0, 1.0))
	# Crest fin along the sagittal plane, brow visor and cheek guards.
	GeoKit.box(_b, SLOT, _head, Vector3(0.0, 0.196, -0.010), Vector3(0.020, 0.090, 0.170),
		accent, Basis(Vector3.RIGHT, deg_to_rad(-12.0)))
	GeoKit.box(_b, SLOT, _head, Vector3(0.0, 0.104, 0.112), Vector3(0.190, 0.032, 0.052), trim,
		Basis(Vector3.RIGHT, deg_to_rad(-16.0)))
	for side in [-1.0, 1.0]:
		GeoKit.box(_b, SLOT, _head, Vector3(side * 0.108, 0.040, 0.038),
			Vector3(0.026, 0.110, 0.110), metal, Basis(Vector3.BACK, deg_to_rad(side * 6.0)))
		GeoKit.shard(_b, SLOT, _head, Vector3(side * 0.086, 0.150, -0.030),
			Vector3(side * 0.62, 0.76, -0.20), 0.120, 0.024, trim, 4)
	GeoKit.ribbon(_b, SLOT, _hair1, Vector3.ZERO, Vector3(0.0, -0.20, -0.030),
		0.190, 0.040, _s.color_of(&"primary"), 0.7, 0.0)


func _upright() -> void:
	_dome(Vector3(0.0, 0.110, -0.006), 1.01, 1.78)
	var spikes := [
		[Vector3(0.0, 0.190, 0.010), Vector3(0.02, 0.99, -0.12), 0.52, 0.058],
		[Vector3(0.075, 0.186, -0.020), Vector3(0.24, 0.96, -0.14), 0.44, 0.050],
		[Vector3(-0.075, 0.186, -0.020), Vector3(-0.24, 0.96, -0.14), 0.44, 0.050],
		[Vector3(0.040, 0.176, -0.070), Vector3(0.16, 0.86, -0.48), 0.36, 0.044],
		[Vector3(-0.045, 0.176, -0.070), Vector3(-0.16, 0.86, -0.48), 0.36, 0.044],
	]
	for i in range(spikes.size()):
		if _quality == 0 and i > 2:
			continue
		var sp = spikes[i]
		_shard(_head, sp[0], sp[1], float(sp[2]), float(sp[3]))
	_fringe(0.7)


func _flame() -> void:
	_dome(Vector3(0.0, 0.106, -0.010), 1.02, 1.74)
	var flames := [
		[Vector3(0.0, 0.178, 0.030), Vector3(0.0, 0.80, 0.60), 0.34, 0.062, Vector3(0.0, 0.02, 0.10)],
		[Vector3(0.0, 0.196, -0.030), Vector3(0.0, 0.96, -0.28), 0.50, 0.058, Vector3(0.0, 0.04, -0.08)],
		[Vector3(0.070, 0.184, -0.040), Vector3(0.40, 0.88, -0.26), 0.40, 0.048, Vector3(0.04, 0.0, -0.06)],
		[Vector3(-0.070, 0.184, -0.040), Vector3(-0.40, 0.88, -0.26), 0.40, 0.048, Vector3(-0.04, 0.0, -0.06)],
	]
	for i in range(flames.size()):
		var fl = flames[i]
		_shard(_head, fl[0], fl[1], float(fl[2]), float(fl[3]), _hair, fl[4])
	_shard(_hair1, Vector3.ZERO, Vector3(0.0, 0.52, -0.86), 0.34, 0.052)
	_shard(_hair2, Vector3.ZERO, Vector3(0.0, 0.10, -0.99), 0.26, 0.046)
	for side in [-1.0, 1.0]:
		_shard(_hair3 if side > 0.0 else _hair4, Vector3.ZERO,
			Vector3(side * 0.80, 0.52, -0.30), 0.30, 0.044)
	_fringe(0.8)
	if _form:
		_shard(_hair1, Vector3(0.0, 0.04, 0.0), Vector3(0.0, 0.96, -0.28), 0.58, 0.064,
			_hair, Vector3(0.0, 0.02, -0.06))
		_shard(_hair2, Vector3.ZERO, Vector3(0.0, 0.20, -0.98), 0.42, 0.052)


func _wild() -> void:
	_dome(Vector3(0.0, 0.106, -0.012), 1.03, 1.72)
	var mane := [
		[Vector3(0.0, 0.170, -0.060), Vector3(0.0, 0.62, -0.78), 0.42, 0.070],
		[Vector3(0.090, 0.150, -0.050), Vector3(0.72, 0.50, -0.48), 0.38, 0.060],
		[Vector3(-0.090, 0.150, -0.050), Vector3(-0.72, 0.50, -0.48), 0.38, 0.060],
		[Vector3(0.050, 0.180, 0.050), Vector3(0.36, 0.84, 0.40), 0.30, 0.050],
		[Vector3(-0.050, 0.180, 0.050), Vector3(-0.36, 0.84, 0.40), 0.30, 0.050],
	]
	for i in range(mane.size()):
		if _quality == 0 and i > 2:
			continue
		var m = mane[i]
		_shard(_head, m[0], m[1], float(m[2]), float(m[3]))
	# Long mane on the chain: three overlapping sheets.
	GeoKit.ribbon(_b, SLOT, _hair1, Vector3.ZERO, Vector3(0.0, -0.30, -0.090), 0.240, 0.060,
		_hair, 0.72, 0.0)
	GeoKit.ribbon(_b, SLOT, _hair2, Vector3.ZERO, Vector3(0.0, -0.34, -0.060), 0.210, 0.052,
		_hair, 0.55, 0.0)
	for side in [-1.0, 1.0]:
		_shard(_hair3 if side > 0.0 else _hair4, Vector3.ZERO,
			Vector3(side * 0.34, -0.90, 0.06), 0.34, 0.048)
	_fringe(1.0)


func _ponytail() -> void:
	_dome(Vector3(0.0, 0.110, -0.006), 1.0, 1.80)
	# Tied knot at the nape with a two-segment tail on the chain.
	GeoKit.sphere(_b, SLOT, _head, Vector3(0.0, 0.140, -0.104),
		Vector3(0.050, 0.044, 0.048), _shadow, 4, 8)
	GeoKit.torus(_b, SLOT, _head, Vector3(0.0, 0.132, -0.112), 0.046,
		0.012, _s.color_of(&"accent"), 12, 4, Vector3.BACK)
	GeoKit.ribbon(_b, SLOT, _hair1, Vector3.ZERO, Vector3(0.0, -0.28, -0.020),
		0.090, 0.045, _hair, 0.62, deg_to_rad(6.0))
	GeoKit.ribbon(_b, SLOT, _hair2, Vector3.ZERO, Vector3(0.020, -0.34, 0.030),
		0.075, 0.040, _hair, 0.40, deg_to_rad(-4.0))
	GeoKit.shard(_b, SLOT, _hair2, Vector3(0.0, -0.30, 0.020), Vector3(0.20, -0.80, 0.24),
		0.12, 0.026, _hair, 4)
	_fringe(0.9)


func _pompadour() -> void:
	_dome(Vector3(0.0, 0.110, -0.004), 1.0, 1.72)
	# Tall rounded front roll with a visible side part and a swept tip.
	GeoKit.sphere(_b, SLOT, _head, Vector3(0.0, 0.228, 0.028),
		Vector3(0.104, 0.086, 0.088), _hair, 6, _segs + 2)
	GeoKit.sphere(_b, SLOT, _head, Vector3(0.012, 0.236, 0.078),
		Vector3(0.084, 0.056, 0.064), _hair, 5, _segs)
	GeoKit.sphere(_b, SLOT, _head, Vector3(0.0, 0.212, 0.088),
		Vector3(0.076, 0.040, 0.052), _shadow, 4, _segs)
	GeoKit.shard(_b, SLOT, _head, Vector3(0.080, 0.196, 0.030), Vector3(0.86, 0.24, 0.44),
		0.16, 0.036)
	GeoKit.shard(_b, SLOT, _head, Vector3(-0.080, 0.196, 0.030), Vector3(-0.86, 0.24, 0.44),
		0.16, 0.036)
	GeoKit.box(_b, SLOT, _head, Vector3(0.030, 0.238, 0.058), Vector3(0.014, 0.110, 0.030),
		_shadow, Basis(Vector3.BACK, deg_to_rad(10.0)))
	_fringe(0.4)
	_back_sheet(_hair1, 0.16, 0.130)


func _short() -> void:
	_dome(Vector3(0.0, 0.108, -0.004), 0.99, 1.74)
	# Slight nape mass and a couple of fringe tufts; no long chain needed.
	GeoKit.sphere(_b, SLOT, _hair1, Vector3(0.0, 0.010, 0.010),
		Vector3(0.098, 0.070, 0.070), _hair, 4, _segs)
	GeoKit.box(_b, SLOT, _hair1, Vector3(0.0, -0.040, -0.020), Vector3(0.150, 0.100, 0.120),
		_hair, Basis(Vector3.RIGHT, deg_to_rad(8.0)))
	_fringe(0.7)
	for side in [-1.0, 1.0]:
		GeoKit.box(_b, SLOT, _head, Vector3(side * 0.104, 0.100, 0.010),
			Vector3(0.024, 0.090, 0.060), _hair, Basis(Vector3.BACK, deg_to_rad(side * 4.0)))


func _bald() -> void:
	# No hair shell: the skull and brow carry the read. A soft scalp highlight
	# in the hair-shadow tone keeps the head from looking unfinished.
	GeoKit.sphere(_b, SLOT, _head, Vector3(0.0, 0.168, 0.014),
		Vector3(0.070, 0.030, 0.060), _shadow.lightened(0.08), 4, 8)


func _hats() -> void:
	if _s.has_trait("strawHat"):
		var straw := _s.color_of(&"accent")
		var band := _s.color_of(&"primary")
		GeoKit.torus(_b, SLOT, _head, Vector3(0.0, 0.196, 0.0), 0.290,
			0.014, straw, 20, 4, Vector3.UP)
		GeoKit.dome(_b, SLOT, _head, Vector3(0.0, 0.190, 0.0),
			Vector3(0.300, 0.030, 0.300), straw, 1.20, 3, 20)
		GeoKit.tube(_b, SLOT, _head, Vector3(0.0, 0.196, 0.0), Vector3(0.0, 0.268, 0.0),
			0.150, 0.116, straw, 14, Vector2(1.0, 1.0), false)
		GeoKit.torus(_b, SLOT, _head, Vector3(0.0, 0.216, 0.0), 0.146,
			0.014, band, 16, 4, Vector3.UP)
	if _s.has_trait("cap"):
		var cap := _s.color_of(&"primary")
		var accent := _s.color_of(&"accent")
		GeoKit.dome(_b, SLOT, _head, Vector3(0.0, 0.150, -0.004),
			Vector3(0.130, 0.110, 0.132), cap, 1.55, 4, _segs + 2)
		GeoKit.box(_b, SLOT, _head, Vector3(0.0, 0.146, 0.142), Vector3(0.230, 0.022, 0.130),
			cap, Basis(Vector3.RIGHT, deg_to_rad(-12.0)))
		GeoKit.torus(_b, SLOT, _head, Vector3(0.0, 0.116, 0.0), 0.130,
			0.012, accent, 16, 4, Vector3.UP)
		GeoKit.box(_b, SLOT, _head, Vector3(0.0, 0.150, 0.196), Vector3(0.070, 0.030, 0.012), accent)
	if _s.has_trait("spottedHat"):
		var base := _s.color_of(&"secondary")
		var spots := _s.color_of(&"primary")
		GeoKit.dome(_b, SLOT, _head, Vector3(0.0, 0.126, -0.004),
			Vector3(0.142, 0.130, 0.144), base, 1.70, 5, _segs + 2)
		GeoKit.torus(_b, SLOT, _head, Vector3(0.0, 0.130, 0.0), 0.194,
			0.014, _s.color_of(&"accent"), 20, 4, Vector3.UP)
		for i in range(5):
			var a := TAU * float(i) / 5.0
			GeoKit.sphere(_b, SLOT, _head,
				Vector3(cos(a) * 0.086, 0.180 - 0.010 * float(i % 2), sin(a) * 0.086),
				Vector3(0.030, 0.012, 0.030), spots, 3, 7)
