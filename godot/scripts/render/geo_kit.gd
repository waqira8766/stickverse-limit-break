class_name GeoKit
extends RefCounted
## Procedural primitive kit shared by the body/hair/weapon builders.
##
## Every vertex is written in BONE-LOCAL space (rest space) with weight 1 on the
## owning bone, so the matching Skin can use identity bind poses. Triangle
## winding is auto-oriented from the supplied vertex normals, which removes a
## whole class of inside-out bugs; `FLIP_WINDING` encodes Godot's global
## front-face convention (clockwise front faces) and is verified by the render
## probe: with the flip off, the inverted-hull outline covers the body.
##
## Style: everything is stylised anime-stickman volume — tapered limbs, soft
## joint spheres, flat-shaded cloth. Nothing here is a generic realistic human.

const FLIP_WINDING := true


static func _emit(bucket: MeshBucket, slot: StringName, bone: int, color: Color, p: Vector3, n: Vector3) -> void:
	var st := bucket.tool(slot)
	# Vertex colours are authored to land on screen exactly as the palette hex
	# (verified by the render probe); do not gamma-convert them here.
	st.set_color(color)
	st.set_normal(n)
	st.set_uv(Vector2.ZERO)
	bucket.bind_bone(st, slot, bone)
	st.add_vertex(p)
	bucket.mark_vertex(slot, 1)


## Emits one triangle whose winding faces along the averaged vertex normal.
static func tri(bucket: MeshBucket, slot: StringName, bone: int, color: Color,
		p0: Vector3, p1: Vector3, p2: Vector3,
		n0: Vector3, n1: Vector3, n2: Vector3) -> void:
	var facing := (p1 - p0).cross(p2 - p0).dot(n0 + n1 + n2)
	var flip := facing < 0.0
	if FLIP_WINDING:
		flip = not flip
	if flip:
		_emit(bucket, slot, bone, color, p0, n0)
		_emit(bucket, slot, bone, color, p2, n2)
		_emit(bucket, slot, bone, color, p1, n1)
	else:
		_emit(bucket, slot, bone, color, p0, n0)
		_emit(bucket, slot, bone, color, p1, n1)
		_emit(bucket, slot, bone, color, p2, n2)


static func quad(bucket: MeshBucket, slot: StringName, bone: int, color: Color,
		p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, normal: Vector3) -> void:
	tri(bucket, slot, bone, color, p0, p1, p2, normal, normal, normal)
	tri(bucket, slot, bone, color, p0, p2, p3, normal, normal, normal)


## Orthonormal frame: x = right, y = dir, z = forward. Right-handed.
static func frame_from_dir(dir: Vector3, roll: float = 0.0) -> Basis:
	var d := dir.normalized()
	var hint := Vector3.UP
	if absf(d.dot(hint)) > 0.985:
		hint = Vector3.BACK
	var right := d.cross(hint).normalized()
	var fwd := right.cross(d).normalized()
	var basis := Basis(right, d, fwd)
	if not is_zero_approx(roll):
		basis = basis * Basis(Vector3.UP, roll)
	return basis


## Tapered tube from a to b. `squash` shapes the cross-section (x = width,
## y = depth) so torsos read as chest-broader-than-waist ovals, not pipes.
static func tube(bucket: MeshBucket, slot: StringName, bone: int,
		a: Vector3, b: Vector3, r0: float, r1: float, color: Color,
		sides: int = 8, squash: Vector2 = Vector2.ONE, caps: bool = true,
		roll: float = 0.0) -> void:
	var length := a.distance_to(b)
	if length < 0.0006 or r0 <= 0.0:
		return
	var count := maxi(3, sides)
	var dir := (b - a) / length
	var frame := frame_from_dir(dir, roll)
	var right := frame.x
	var axis := frame.y
	var fwd := frame.z
	var slope := (r1 - r0) / length
	var pa: Array[Vector3] = []
	var pb: Array[Vector3] = []
	var na: Array[Vector3] = []
	var nb: Array[Vector3] = []
	for i in range(count):
		var ang := TAU * float(i) / float(count)
		var ca := cos(ang)
		var sa := sin(ang)
		pa.append(a + right * ca * r0 * squash.x + fwd * sa * r0 * squash.y)
		pb.append(b + right * ca * r1 * squash.x + fwd * sa * r1 * squash.y)
		var radial := (right * (ca / maxf(squash.x, 0.05)) + fwd * (sa / maxf(squash.y, 0.05))).normalized()
		var nrm := (radial - dir * slope).normalized()
		na.append(nrm)
		nb.append(nrm)
	for i in range(count):
		var j := (i + 1) % count
		tri(bucket, slot, bone, color, pa[i], pb[i], pb[j], na[i], nb[i], nb[j])
		tri(bucket, slot, bone, color, pa[i], pb[j], pa[j], na[i], nb[j], na[j])
	if caps:
		var n0 := -dir
		var n1 := dir
		for i in range(count):
			var j := (i + 1) % count
			tri(bucket, slot, bone, color, a, pa[i], pa[j], n0, n0, n0)
			tri(bucket, slot, bone, color, b, pb[j], pb[i], n1, n1, n1)


## Tube with rounded ends — the stickman limb language.
static func capsule(bucket: MeshBucket, slot: StringName, bone: int,
		a: Vector3, b: Vector3, r0: float, r1: float, color: Color,
		sides: int = 8, squash: Vector2 = Vector2.ONE) -> void:
	tube(bucket, slot, bone, a, b, r0, r1, color, sides, squash, false)
	sphere(bucket, slot, bone, a, Vector3(r0 * squash.x, r0, r0 * squash.y), color, 4, sides)
	sphere(bucket, slot, bone, b, Vector3(r1 * squash.x, r1, r1 * squash.y), color, 4, sides)


## UV ellipsoid. `radii` lets one call shape skulls, deltoids, kneecaps, orbs.
static func sphere(bucket: MeshBucket, slot: StringName, bone: int, center: Vector3,
		radii: Vector3, color: Color, rings: int = 6, segs: int = 10) -> void:
	if radii.x <= 0.0 or radii.y <= 0.0 or radii.z <= 0.0:
		return
	var rows := maxi(3, rings)
	var cols := maxi(4, segs)
	var points: Array = []
	var normals: Array = []
	for r in range(rows + 1):
		var phi := PI * float(r) / float(rows)
		var ring_y := cos(phi)
		var ring_r := sin(phi)
		var row_p: Array[Vector3] = []
		var row_n: Array[Vector3] = []
		for i in range(cols):
			var theta := TAU * float(i) / float(cols)
			var unit := Vector3(cos(theta) * ring_r, ring_y, sin(theta) * ring_r)
			var p := center + Vector3(unit.x * radii.x, unit.y * radii.y, unit.z * radii.z)
			var nrm := Vector3(
				unit.x / maxf(radii.x, 0.0001),
				unit.y / maxf(radii.y, 0.0001),
				unit.z / maxf(radii.z, 0.0001)).normalized()
			row_p.append(p)
			row_n.append(nrm)
		points.append(row_p)
		normals.append(row_n)
	for r in range(rows):
		var row0: Array[Vector3] = points[r]
		var row1: Array[Vector3] = points[r + 1]
		var nr0: Array[Vector3] = normals[r]
		var nr1: Array[Vector3] = normals[r + 1]
		for i in range(cols):
			var j := (i + 1) % cols
			tri(bucket, slot, bone, color, row0[i], row1[i], row1[j], nr0[i], nr1[i], nr1[j])
			tri(bucket, slot, bone, color, row0[i], row1[j], row0[j], nr0[i], nr1[j], nr0[j])


## Partial ellipsoid shell (skullcaps, hoods, helmet domes, hat brims).
## phi runs from the pole (0) toward the equator (PI/2) and below.
static func dome(bucket: MeshBucket, slot: StringName, bone: int, center: Vector3,
		radii: Vector3, color: Color, phi_end: float = 1.8, rings: int = 5,
		segs: int = 10, phi_start: float = 0.0) -> void:
	if radii.x <= 0.0 or radii.y <= 0.0 or radii.z <= 0.0:
		return
	var rows := maxi(2, rings)
	var cols := maxi(4, segs)
	var pe := clampf(phi_end, 0.06, PI)
	var points: Array = []
	var normals: Array = []
	for r in range(rows + 1):
		var phi := lerpf(phi_start, pe, float(r) / float(rows))
		var ring_y := cos(phi)
		var ring_r := sin(phi)
		var row_p: Array[Vector3] = []
		var row_n: Array[Vector3] = []
		for i in range(cols):
			var theta := TAU * float(i) / float(cols)
			var unit := Vector3(cos(theta) * ring_r, ring_y, sin(theta) * ring_r)
			row_p.append(center + Vector3(unit.x * radii.x, unit.y * radii.y, unit.z * radii.z))
			row_n.append(Vector3(
				unit.x / maxf(radii.x, 0.0001),
				unit.y / maxf(radii.y, 0.0001),
				unit.z / maxf(radii.z, 0.0001)).normalized())
		points.append(row_p)
		normals.append(row_n)
	for r in range(rows):
		var row0: Array[Vector3] = points[r]
		var row1: Array[Vector3] = points[r + 1]
		var nr0: Array[Vector3] = normals[r]
		var nr1: Array[Vector3] = normals[r + 1]
		for i in range(cols):
			var j := (i + 1) % cols
			tri(bucket, slot, bone, color, row0[i], row1[i], row1[j], nr0[i], nr1[i], nr1[j])
			tri(bucket, slot, bone, color, row0[i], row1[j], row0[j], nr0[i], nr1[j], nr0[j])


## Oriented box. `rot` is applied around `center` (armour plates, pouches,
## brow ridges, blade blanks).
static func box(bucket: MeshBucket, slot: StringName, bone: int, center: Vector3,
		size: Vector3, color: Color, rot: Basis = Basis.IDENTITY) -> void:
	var h := size * 0.5
	if h.x <= 0.0 or h.y <= 0.0 or h.z <= 0.0:
		return
	var corner: Array[Vector3] = []
	for zi in [-1.0, 1.0]:
		for yi in [-1.0, 1.0]:
			for xi in [-1.0, 1.0]:
				corner.append(center + rot * Vector3(xi * h.x, yi * h.y, zi * h.z))
	# -Z, +Z, -X, +X, -Y, +Y
	quad(bucket, slot, bone, color, corner[0], corner[2], corner[3], corner[1], rot * Vector3.BACK * -1.0)
	quad(bucket, slot, bone, color, corner[4], corner[5], corner[7], corner[6], rot * Vector3.BACK)
	quad(bucket, slot, bone, color, corner[0], corner[4], corner[6], corner[2], rot * Vector3.RIGHT * -1.0)
	quad(bucket, slot, bone, color, corner[1], corner[3], corner[7], corner[5], rot * Vector3.RIGHT)
	quad(bucket, slot, bone, color, corner[0], corner[1], corner[5], corner[4], rot * Vector3.UP * -1.0)
	quad(bucket, slot, bone, color, corner[2], corner[6], corner[7], corner[3], rot * Vector3.UP)


## Pyramid/cone from `base` along `dir`. Used for hair shards, coat lapels,
## blade tips, scythe teeth.
static func cone(bucket: MeshBucket, slot: StringName, bone: int, base: Vector3,
		dir: Vector3, length: float, radius: float, color: Color, sides: int = 5,
		roll: float = 0.0) -> void:
	tube(bucket, slot, bone, base, base + dir.normalized() * length, radius, 0.006, color, sides, Vector2.ONE, true, roll)


## Anime hair shard: two tapered segments with a curl, so clusters read as
## star-shards instead of party hats.
static func shard(bucket: MeshBucket, slot: StringName, bone: int, base: Vector3,
		dir: Vector3, length: float, radius: float, color: Color,
		sides: int = 5, curl: Vector3 = Vector3.ZERO) -> void:
	var d := dir.normalized()
	var mid := base + d * length * 0.56 + curl * 0.45
	var tip := base + d * length + curl
	tube(bucket, slot, bone, base, mid, radius, radius * 0.54, color, sides, Vector2.ONE, true)
	tube(bucket, slot, bone, mid, tip, radius * 0.52, 0.010, color, sides, Vector2.ONE, false)
	sphere(bucket, slot, bone, base, Vector3(radius, radius, radius) * 0.92, color, 3, sides)


## Flat cloth strip (coat tail, sash, scarf, sleeve drape) with thickness.
static func ribbon(bucket: MeshBucket, slot: StringName, bone: int,
		a: Vector3, b: Vector3, width: float, thickness: float, color: Color,
		taper: float = 0.72, twist: float = 0.0) -> void:
	var length := a.distance_to(b)
	if length < 0.001:
		return
	var d := (b - a) / length
	var frame := frame_from_dir(d, twist)
	# Use a four-sided tube so the strip has real thickness from every angle.
	var r0 := width * 0.5
	var r1 := r0 * clampf(taper, 0.05, 1.0)
	var seg := 3
	var prev_p: Array[Vector3] = []
	var prev_n: Array[Vector3] = []
	for s in range(seg + 1):
		var t := float(s) / float(seg)
		var c := a.lerp(b, t)
		var rr := lerpf(r0, r1, t)
		var th := thickness * lerpf(1.0, 0.55, t)
		var p: Array[Vector3] = [
			c - frame.x * rr - frame.z * th,
			c + frame.x * rr - frame.z * th,
			c + frame.x * rr + frame.z * th,
			c - frame.x * rr + frame.z * th,
		]
		var n: Array[Vector3] = [-frame.z, -frame.z, frame.z, frame.z]
		if s > 0:
			for i in range(4):
				var j := (i + 1) % 4
				tri(bucket, slot, bone, color, prev_p[i], p[i], p[j], prev_n[i], n[i], n[j])
				tri(bucket, slot, bone, color, prev_p[i], p[j], prev_p[j], prev_n[i], n[j], prev_n[j])
		prev_p = p
		prev_n = n
	# End caps keep the silhouette solid when the cloth swings.
	tri(bucket, slot, bone, color, prev_p[0], prev_p[1], prev_p[2], frame.y, frame.y, frame.y)
	tri(bucket, slot, bone, color, prev_p[0], prev_p[2], prev_p[3], frame.y, frame.y, frame.y)


## Ring/band (belts, collars, seals, halo). Squash shapes the ellipse.
static func torus(bucket: MeshBucket, slot: StringName, bone: int, center: Vector3,
		radius: float, tube_r: float, color: Color, segs: int = 14, sides: int = 5,
		axis: Vector3 = Vector3.UP, squash: Vector2 = Vector2.ONE) -> void:
	var rings := maxi(6, segs)
	var cols := maxi(3, sides)
	var frame := frame_from_dir(axis)
	var right := frame.x
	var fwd := frame.z
	var up := frame.y
	var ring_p: Array = []
	var ring_n: Array = []
	for i in range(rings):
		var ang := TAU * float(i) / float(rings)
		var radial := (right * cos(ang) * squash.x + fwd * sin(ang) * squash.y).normalized()
		var rc := center + right * cos(ang) * radius * squash.x + fwd * sin(ang) * radius * squash.y
		var row_p: Array[Vector3] = []
		var row_n: Array[Vector3] = []
		for j in range(cols):
			var b := TAU * float(j) / float(cols)
			var nrm := (radial * cos(b) + up * sin(b)).normalized()
			row_p.append(rc + radial * tube_r * cos(b) + up * tube_r * sin(b))
			row_n.append(nrm)
		ring_p.append(row_p)
		ring_n.append(row_n)
	for i in range(rings):
		var ip := (i + 1) % rings
		var p0: Array[Vector3] = ring_p[i]
		var p1: Array[Vector3] = ring_p[ip]
		var n0: Array[Vector3] = ring_n[i]
		var n1: Array[Vector3] = ring_n[ip]
		for j in range(cols):
			var jp := (j + 1) % cols
			tri(bucket, slot, bone, color, p0[j], p1[j], p1[jp], n0[j], n1[j], n1[jp])
			tri(bucket, slot, bone, color, p0[j], p1[jp], p0[jp], n0[j], n1[jp], n0[jp])


## Flat lens used for eyes / glow washes. Real depth so no zero-size AABBs.
static func lens(bucket: MeshBucket, slot: StringName, bone: int, center: Vector3,
		radii: Vector3, color: Color, segs: int = 8) -> void:
	sphere(bucket, slot, bone, center, radii, color, 4, segs)


static func rgb(hex: String, fallback: Color = Color.WHITE) -> Color:
	return Color.from_string(hex, fallback)


static func tint(color: Color, amount: float) -> Color:
	return color.lerp(Color.WHITE, clampf(amount, 0.0, 1.0))


static func dim(color: Color, amount: float) -> Color:
	return color.lerp(Color.BLACK, clampf(amount, 0.0, 1.0))
