class_name ArenaMeshUtil
extends RefCounted
## Shared procedural arena building blocks — port of the merge/material helpers
## in src/arenas/themes/shared.ts plus runtime-painted echoes of the canvas
## textures in src/arenas/textures.ts.
##
## Everything is generated in code (no editor import pass, no external assets,
## no network). Meshes merge by material so a stage costs one draw call per
## material family, matching the TS "addStaticBatch" budget. Textures are
## painted per-pixel into PackedByteArrays — deterministic, never randi/randf.

const QUALITY_TIERS := ["low", "medium", "high", "ultra"]
const _PARTICLE_SCALE := [0.38, 0.75, 1.0, 1.4]
const _TERRAIN_DETAIL := [0.45, 0.72, 1.0, 1.0]
const _SHADOW_MAP := [0, 1024, 2048, 2048]


## Quality int (0=low..3=ultra) -> presentation factors. Values mirror
## QualitySettings.PRESETS in scripts/core/settings.gd so UI tiers and arena
## budgets agree. Presentation only — combat never reads these.
static func quality_info(level: int) -> Dictionary:
	var idx := clampi(level, 0, 3)
	return {
		"tier": QUALITY_TIERS[idx],
		"particle_scale": _PARTICLE_SCALE[idx],
		"terrain_detail": _TERRAIN_DETAIL[idx],
		"shadow_map": _SHADOW_MAP[idx],
		"shadows": _SHADOW_MAP[idx] > 0,
	}


## Color("#rrggbb") with a safe fallback so a typo'd data string cannot crash
## a stage build.
static func rgb(hex: String, fallback := Color(0.5, 0.5, 0.5)) -> Color:
	return Color.from_string(hex, fallback)


## Transform helper matching three's Mesh(position, rotation, scale):
## local matrix = T * R * S with XYZ euler in radians.
static func xf(pos: Vector3, euler := Vector3.ZERO, scale := Vector3.ONE) -> Transform3D:
	var b := Basis.from_euler(euler) * Basis.from_scale(scale)
	return Transform3D(b, pos)


# ---------------------------------------------------------------- materials

## Lit material for scenery (stone/wood/metal). Roughness 1 + no specular
## keeps the flat anime read without the ink post-pass (W8's domain).
static func shaded(hex: String, roughness := 1.0, metallic := 0.0, texture: Texture2D = null) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = rgb(hex)
	m.roughness = roughness
	m.metallic = metallic
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	if texture != null:
		m.albedo_texture = texture
	return m


## Emissive/unlit material (windows, sigils, paper — three's MeshBasicMaterial).
static func unshaded(hex: String, opacity := 1.0, texture: Texture2D = null, double_side := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = rgb(hex)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED if double_side else BaseMaterial3D.CULL_BACK
	if opacity < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color.a = opacity
	if texture != null:
		m.albedo_texture = texture
	return m


## Additive glow material (three AdditiveBlending + depthWrite:false analog).
static func additive(hex: String, opacity := 1.0, texture: Texture2D = null, disable_fog := true) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = rgb(hex)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color.a = opacity
	if double_sided_glow():
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if texture != null:
		m.albedo_texture = texture
	if disable_fog:
		m.set_flag(BaseMaterial3D.FLAG_DISABLE_FOG, true)
	return m


## Textured lit material (banners, floor, barrels).
static func textured(hex: String, texture: Texture2D, double_side := false, roughness := 0.9) -> StandardMaterial3D:
	var m := shaded(hex, roughness)
	m.albedo_texture = texture
	if double_side:
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func double_sided_glow() -> bool:
	return true  # glow quads are flat; both sides can face the camera


# ------------------------------------------------------------ mesh building

## Accumulates vertices for one surface. Godot front faces wind clockwise seen
## from the front, so `tri` auto-flips against the supplied outward normal —
## every custom generator below is cull-safe regardless of call order.
class MeshState:
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	var col := PackedColorArray()
	var use_colors := false
	var _has_color := false
	var _color := Color.WHITE

	func begin_color(c: Color) -> void:
		_has_color = true
		_color = c
		use_colors = true

	func tri(a: Vector3, b: Vector3, c: Vector3, outward: Vector3,
			uv_a := Vector2.ZERO, uv_b := Vector2.ZERO, uv_c := Vector2.ZERO) -> void:
		if (b - a).cross(c - a).dot(outward) > 0.0:
			var t := b
			b = c
			c = t
			var tu := uv_b
			uv_b = uv_c
			uv_c = tu
		var n := outward.normalized()
		var base := pos.size()
		pos.append(a)
		pos.append(b)
		pos.append(c)
		nrm.append(n)
		nrm.append(n)
		nrm.append(n)
		uv.append(uv_a)
		uv.append(uv_b)
		uv.append(uv_c)
		idx.append(base)
		idx.append(base + 1)
		idx.append(base + 2)
		if _has_color:
			col.append(_color)
			col.append(_color)
			col.append(_color)

	func commit() -> ArrayMesh:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = pos
		arrays[Mesh.ARRAY_NORMAL] = nrm
		arrays[Mesh.ARRAY_TEX_UV] = uv
		arrays[Mesh.ARRAY_INDEX] = idx
		if use_colors:
			arrays[Mesh.ARRAY_COLOR] = col
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return mesh


## A part is {mesh: Mesh, transform: Transform3D, material: Material,
## color: Color (optional)}. Merging bakes part transforms into vertices.
class Bucket:
	var state := MeshState.new()
	var material: Material = null


static func _part_mesh(part: Dictionary) -> Mesh:
	return part["mesh"] as Mesh


## One MeshInstance3D per material — one draw call per material family.
## Parts list is consumed and not retained. The instances are NOT parented.
static func merge_by_material(parts: Array, cast_shadow := false) -> Array:
	var buckets := {}
	for part: Dictionary in parts:
		var mat: Material = part["material"]
		var bucket: Bucket = buckets.get(mat)
		if bucket == null:
			bucket = Bucket.new()
			bucket.material = mat
			buckets[mat] = bucket
		var color: Color = part.get("color", Color.WHITE)
		_append_mesh(bucket.state, _part_mesh(part), part["transform"] as Transform3D, color, part.has("color"))
	var out: Array = []
	for mat: Material in buckets:
		var bucket: Bucket = buckets[mat]
		var mi := MeshInstance3D.new()
		mi.mesh = bucket.state.commit()
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		out.append(mi)
	return out


## Same merging, but into ONE MeshInstance3D with one surface per material
## (lantern bodies, bell group — few materials, single node each).
static func merge_multi_surface(parts: Array, cast_shadow := false) -> MeshInstance3D:
	var buckets := {}
	var order: Array = []
	for part: Dictionary in parts:
		var mat: Material = part["material"]
		if not buckets.has(mat):
			buckets[mat] = Bucket.new()
			order.append(mat)
		var bucket: Bucket = buckets[mat]
		var color: Color = part.get("color", Color.WHITE)
		_append_mesh(bucket.state, _part_mesh(part), part["transform"] as Transform3D, color, part.has("color"))
	var mesh := ArrayMesh.new()
	var surface := 0
	for mat: Material in order:
		var bucket: Bucket = buckets[mat]
		var arrays := bucket.state.commit().surface_get_arrays(0)
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(surface, mat)
		surface += 1
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


static func _append_mesh(state: MeshState, mesh: Mesh, xf: Transform3D, color: Color, has_color: bool) -> void:
	var arrays: Array = mesh.surface_get_arrays(0)
	var pos: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var nrm: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	if idx.is_empty():
		# Non-indexed source: promote to a sequential triangle soup.
		var soup_base := state.pos.size()
		for i in pos.size():
			state.pos.append(xf * pos[i])
			state.nrm.append((xf.basis * nrm[i]).normalized())
			state.uv.append(uv[i] if uv.size() > i else Vector2.ZERO)
			if has_color:
				state.col.append(color)
		for i in pos.size():
			state.idx.append(soup_base + i)
		state.use_colors = state.use_colors or has_color
		return
	var base := state.pos.size()
	for i in pos.size():
		state.pos.append(xf * pos[i])
		state.nrm.append((xf.basis * nrm[i]).normalized())
		state.uv.append(uv[i] if uv.size() > i else Vector2.ZERO)
		if has_color:
			state.col.append(color)
	for i in idx.size():
		state.idx.append(idx[i] + base)
	state.use_colors = state.use_colors or has_color


## Batched instance field: one draw call for N animated copies
## (petals, debris, leaves, panels, glows).
static func make_multimesh(mesh: Mesh, material: Material, count: int, use_colors := false) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = use_colors
	mm.instance_count = maxfi(count, 0)
	mm.mesh = mesh
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = material
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mmi


static func maxfi(a: int, b: int) -> int:
	return a if a > b else b


# ------------------------------------------------------- primitive factories

static func box(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m


static func cylinder(top_r: float, bottom_r: float, height: float, segments := 16) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top_r
	m.bottom_radius = bottom_r
	m.height = height
	m.radial_segments = segments
	return m


static func cone(radius: float, height: float, segments := 8) -> CylinderMesh:
	return cylinder(0.0, radius, height, segments)


static func sphere(radius: float, segments := 12, rings := 8) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = radius
	m.height = radius * 2.0
	m.radial_segments = segments
	m.rings = rings
	return m


## Godot tori lie flat in the XZ plane (unlike three's XY-plane torus), so the
## TS "-PI/2 on X" flattening rotations are dropped when porting.
static func torus(ring_r: float, tube_r: float, segments := 24) -> TorusMesh:
	var m := TorusMesh.new()
	m.inner_radius = maxf(ring_r - tube_r, 0.01)
	m.outer_radius = ring_r + tube_r
	m.rings = segments
	return m


## Partial torus in the XZ plane swept over `arc_radians` from `start` —
## the TS TorusGeometry(..., arc) equivalent for broken halos.
static func torus_arc(ring_r: float, tube_r: float, arc_radians: float, sides := 4, segments := 48, start := 0.0) -> ArrayMesh:
	var st := MeshState.new()
	var rings := maxi(2, int(round(float(segments) * arc_radians / TAU)) + 1)
	for i in rings - 1:
		var a0 := start + (float(i) / float(rings - 1)) * arc_radians
		var a1 := start + (float(i + 1) / float(rings - 1)) * arc_radians
		var c0 := Vector3(cos(a0) * ring_r, 0.0, sin(a0) * ring_r)
		var c1 := Vector3(cos(a1) * ring_r, 0.0, sin(a1) * ring_r)
		var r0 := Vector3(cos(a0), 0.0, sin(a0))
		var r1 := Vector3(cos(a1), 0.0, sin(a1))
		for s in sides:
			var s1 := (s + 1) % sides
			var t0 := (float(s) / sides) * TAU
			var t1 := (float(s1) / sides) * TAU
			var p00 := c0 + (r0 * cos(t0) + Vector3.UP * sin(t0)) * tube_r
			var p01 := c0 + (r0 * cos(t1) + Vector3.UP * sin(t1)) * tube_r
			var p10 := c1 + (r1 * cos(t0) + Vector3.UP * sin(t0)) * tube_r
			var p11 := c1 + (r1 * cos(t1) + Vector3.UP * sin(t1)) * tube_r
			var outward := (p00 - c0).normalized()
			st.tri(p00, p01, p11, outward)
			st.tri(p00, p11, p10, outward)
	return st.commit()


## XY quad facing +Z (three PlaneGeometry equivalent for vertical dressing).
static func quad(width: float, height: float) -> QuadMesh:
	var m := QuadMesh.new()
	m.size = Vector2(width, height)
	return m


# --------------------------------------------------- custom mesh generators

## Flat star in the XY plane facing +Z (three ShapeGeometry star).
static func star_xy(outer: float, inner: float, points := 5) -> ArrayMesh:
	var st := MeshState.new()
	var ring: Array = []
	for i in points * 2:
		var angle := (float(i) / (points * 2.0)) * TAU - PI / 2.0
		var r := outer if i % 2 == 0 else inner
		ring.append(Vector3(cos(angle) * r, sin(angle) * r, 0.0))
	for i in points:
		st.tri(Vector3.ZERO, ring[i * 2], ring[(i * 2 + 1) % (points * 2)], Vector3.BACK,
			Vector2(0.5, 0.5), Vector2.ZERO, Vector2.ONE)
		st.tri(Vector3.ZERO, ring[(i * 2 + 1) % (points * 2)], ring[(i * 2 + 2) % (points * 2)], Vector3.BACK,
			Vector2(0.5, 0.5), Vector2.ONE, Vector2.ZERO)
	return st.commit()


## Downward pennant triangle in the XY plane (apex at bottom center).
static func pennant_xy(width: float, height: float) -> ArrayMesh:
	var st := MeshState.new()
	st.tri(Vector3.ZERO, Vector3(width, 0, 0), Vector3(width * 0.5, -height, 0), Vector3.BACK,
		Vector2.ZERO, Vector2(1, 0), Vector2(0.5, 1))
	return st.commit()


## Annulus in the XY plane facing +Z (three RingGeometry equivalent).
static func annulus_xy(inner: float, outer: float, segments := 64) -> ArrayMesh:
	var st := MeshState.new()
	for i in segments:
		var a0 := (float(i) / segments) * TAU
		var a1 := (float(i + 1) / segments) * TAU
		var o0 := Vector3(cos(a0) * outer, sin(a0) * outer, 0.0)
		var o1 := Vector3(cos(a1) * outer, sin(a1) * outer, 0.0)
		var i0 := Vector3(cos(a0) * inner, sin(a0) * inner, 0.0)
		var i1 := Vector3(cos(a1) * inner, sin(a1) * inner, 0.0)
		st.tri(i0, o0, o1, Vector3.BACK)
		st.tri(i0, o1, i1, Vector3.BACK)
	return st.commit()


## Unit disc in the XZ plane facing +Y with planar UVs (the stage floor top).
static func disc(segments := 72) -> ArrayMesh:
	var st := MeshState.new()
	for i in segments:
		var a0 := (float(i) / segments) * TAU
		var a1 := (float(i + 1) / segments) * TAU
		var p0 := Vector3(cos(a0), 0.0, sin(a0))
		var p1 := Vector3(cos(a1), 0.0, sin(a1))
		st.tri(Vector3.ZERO, p0, p1, Vector3.UP,
			Vector2(0.5, 0.5), Vector2((p0.x + 1.0) * 0.5, (p0.z + 1.0) * 0.5),
			Vector2((p1.x + 1.0) * 0.5, (p1.z + 1.0) * 0.5))
	return st.commit()


## Lathe of a (radius, y) profile around the Y axis (three LatheGeometry).
static func lathe(profile: Array, segments := 20) -> ArrayMesh:
	var st := MeshState.new()
	var pts: Array = []
	for p: Variant in profile:
		pts.append(p as Vector2)
	for i in segments:
		var a0 := (float(i) / segments) * TAU
		var a1 := (float(i + 1) / segments) * TAU
		for j in pts.size() - 1:
			var r0a: float = (pts[j] as Vector2).x
			var y0a: float = (pts[j] as Vector2).y
			var r1a: float = (pts[j + 1] as Vector2).x
			var y1a: float = (pts[j + 1] as Vector2).y
			var p00 := Vector3(r0a * cos(a0), y0a, r0a * sin(a0))
			var p01 := Vector3(r0a * cos(a1), y0a, r0a * sin(a1))
			var p10 := Vector3(r1a * cos(a0), y1a, r1a * sin(a0))
			var p11 := Vector3(r1a * cos(a1), y1a, r1a * sin(a1))
			var mid := (p00 + p11) * 0.5
			var outward := (mid - Vector3(0.0, mid.y, 0.0)).normalized()
			if outward.length_squared() < 0.001:
				outward = Vector3.UP
			st.tri(p00, p10, p11, outward)
			st.tri(p00, p11, p01, outward)
	return st.commit()


## Tube along a polyline (three TubeGeometry/CatmullRomCurve3 stand-in; the
## arena passes pre-sampled curve points).
static func tube_along(points: Array, radius: float, sides := 5) -> ArrayMesh:
	var st := MeshState.new()
	if points.size() < 2:
		return st.commit()
	var up := Vector3.UP
	for i in points.size() - 1:
		var p0: Vector3 = points[i]
		var p1: Vector3 = points[i + 1]
		var dir := (p1 - p0).normalized()
		if absf(dir.dot(up)) > 0.99:
			up = Vector3.FORWARD
		var right := dir.cross(up).normalized()
		var true_up := right.cross(dir).normalized()
		var ring0: Array[Vector3] = []
		var ring1: Array[Vector3] = []
		for s in sides:
			var a := (float(s) / sides) * TAU
			var offset := (right * cos(a) + true_up * sin(a)) * radius
			ring0.append(p0 + offset)
			ring1.append(p1 + offset)
		for s in sides:
			var s1 := (s + 1) % sides
			var outward := ((ring0[s] + ring0[s1]) * 0.5 - p0).normalized()
			st.tri(ring0[s], ring0[s1], ring1[s], outward)
			st.tri(ring0[s1], ring1[s1], ring1[s], outward)
	return st.commit()


## Icosahedron (non-indexed, flat normals) — three IcosahedronGeometry.
static func icosahedron(radius: float, detail := 0) -> ArrayMesh:
	var t := (1.0 + sqrt(5.0)) / 2.0
	var base: Array = [
		Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0),
		Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t),
		Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1),
	]
	var faces: Array = [
		[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11],
		[1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8],
		[3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9],
		[4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1],
	]
	var verts: Array = []
	for v in base:
		verts.append((v as Vector3).normalized() * radius)
	var tris: Array = []
	for f in faces:
		tris.append(f)
	if detail >= 1:
		var cache := {}
		var mid := func(a: int, b: int) -> int:
			var key := mini(a, b) * 1000 + maxi(a, b)
			if cache.has(key):
				return int(cache[key])
			var m := ((verts[a] as Vector3) + (verts[b] as Vector3)) * 0.5
			m = m.normalized() * radius
			verts.append(m)
			cache[key] = verts.size() - 1
			return verts.size() - 1
		var subdivided: Array = []
		for f in tris:
			var a: int = f[0]
			var b: int = f[1]
			var c: int = f[2]
			var ab: int = mid.call(a, b)
			var bc: int = mid.call(b, c)
			var ca: int = mid.call(c, a)
			subdivided.append([a, ab, ca])
			subdivided.append([b, bc, ab])
			subdivided.append([c, ca, bc])
			subdivided.append([ab, bc, ca])
		tris = subdivided
	var st := MeshState.new()
	for f in tris:
		var a: Vector3 = verts[f[0]]
		var b: Vector3 = verts[f[1]]
		var c: Vector3 = verts[f[2]]
		var outward := (a + b + c).normalized()
		st.tri(a, b, c, outward)
	return st.commit()


## Position-hashed radial jitter (port of themes/shared.ts jitterGeometry —
## shared corners displace identically so rocks stay watertight).
static func jitter(mesh: Mesh, amount: float, seed := 0.0) -> ArrayMesh:
	var arrays: Array = mesh.surface_get_arrays(0)
	var pos: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i in pos.size():
		var v := pos[i]
		var h: float = sin(v.x * 12.9898 + v.y * 78.233 + v.z * 37.719 + seed) * 43758.5453
		var noise: float = h - floorf(h)
		var factor: float = 1.0 + (noise - 0.5) * amount
		pos[i] = Vector3(v.x * factor, v.y * factor, v.z * factor)
	arrays[Mesh.ARRAY_VERTEX] = pos
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return out


## Faceted boulder with a deterministic silhouette (shared.ts rockGeometry).
static func rock(radius: float, detail: int, amount: float, seed: int) -> ArrayMesh:
	return jitter(icosahedron(radius, detail), amount, float(seed))


# --------------------------------------------------------- texture painters

## Deterministic value noise (no RNG objects — pure math, same on every build).
static func hash2(x: float, y: float) -> float:
	var h := sin(x * 127.1 + y * 311.7) * 43758.5453
	return h - floor(h)


static func vnoise(x: float, y: float) -> float:
	var ix := floorf(x)
	var iy := floorf(y)
	var fx := x - ix
	var fy := y - iy
	fx = fx * fx * (3.0 - 2.0 * fx)
	fy = fy * fy * (3.0 - 2.0 * fy)
	var a := hash2(ix, iy)
	var b := hash2(ix + 1.0, iy)
	var c := hash2(ix, iy + 1.0)
	var d := hash2(ix + 1.0, iy + 1.0)
	return lerpf(lerpf(a, b, fx), lerpf(c, d, fx), fy)


static func fbm(x: float, y: float, octaves := 3) -> float:
	var v := 0.0
	var a := 0.5
	for i in octaves:
		v += a * vnoise(x, y)
		x = x * 2.03 + 13.7
		y = y * 2.03 + 7.1
		a *= 0.5
	return v


## Painter receives (x, y) and returns a Color; the result becomes an
## ImageTexture (RGBA8). Deterministic by construction.
static func paint(width: int, height: int, painter: Callable) -> ImageTexture:
	var data := PackedByteArray()
	data.resize(width * height * 4)
	var idx := 0
	for y in height:
		for x in width:
			var c: Color = painter.call(x, y)
			data[idx] = c.r8
			data[idx + 1] = c.g8
			data[idx + 2] = c.b8
			data[idx + 3] = c.a8
			idx += 4
	var img := Image.create_from_data(width, height, false, Image.FORMAT_RGBA8, data)
	return ImageTexture.create_from_image(img)


static func _glow_pixel(x: int, y: int, size: float, color: Color, hold := 0.25) -> Color:
	var dx := (float(x) + 0.5) / size - 0.5
	var dy := (float(y) + 0.5) / size - 0.5
	var d := sqrt(dx * dx + dy * dy) * 2.0
	if d >= 1.0:
		return Color(0, 0, 0, 0)
	var a := clampf((1.0 - d) / maxf(1.0 - hold, 0.001), 0.0, 1.0)
	a = pow(a, 1.4)
	return Color(color.r, color.g, color.b, a)


static var _tex_cache: Dictionary = {}


static func _cache_get(key: String) -> ImageTexture:
	var hit: Variant = _tex_cache.get(key, null)
	return hit as ImageTexture if hit is ImageTexture else null


static func _cache_put(key: String, tex: ImageTexture) -> ImageTexture:
	_tex_cache[key] = tex
	return tex


## Soft radial dot used for energy clouds, bulb glows and particle sprites.
static func soft_dot_texture(size := 128) -> ImageTexture:
	if OS.has_feature("web"):
		size = mini(size, 64)
	var key := "soft_dot:%d" % size
	var cached := _cache_get(key)
	if cached != null:
		return cached
	var white := Color(1, 1, 1, 1)
	return _cache_put(key, paint(size, size, func(x: int, y: int) -> Color:
		var dx := (float(x) + 0.5) / size - 0.5
		var dy := (float(y) + 0.5) / size - 0.5
		var d := sqrt(dx * dx + dy * dy) * 2.0
		if d >= 1.0:
			return Color(0, 0, 0, 0)
		if d < 0.35:
			return white
		var a := clampf((1.0 - d) / 0.65, 0.0, 1.0)
		return Color(1, 1, 1, a * a)))


static func glow_texture(color: Color, size := 128) -> ImageTexture:
	if OS.has_feature("web"):
		size = mini(size, 64)
	var key := "glow:%s:%d" % [color.to_html(true), size]
	var cached := _cache_get(key)
	if cached != null:
		return cached
	return _cache_put(key, paint(size, size, func(x: int, y: int) -> Color:
		return _glow_pixel(x, y, size, color)))


## Hand-painted shrine flagstone echo: moss in the seams, broad shading.
static func floor_texture(size := 256) -> ImageTexture:
	if OS.has_feature("web"):
		size = mini(size, 96)
	var key := "floor:%d" % size
	var cached := _cache_get(key)
	if cached != null:
		return cached
	var k := 256.0 / float(size)
	return _cache_put(key, paint(size, size, func(x: int, y: int) -> Color:
		var sx := float(x) * k
		var sy := float(y) * k
		var n := fbm(sx * 0.02, sy * 0.02, 3)
		var m := fbm(sx * 0.044 + 9.7, sy * 0.044 - 4.1, 3)
		var shade := 0.34 + (n - 0.5) * 0.12 + (m - 0.5) * 0.05
		var moss := clampf((m - 0.55) * 2.0, 0.0, 1.0)
		# Irregular flagstone seams on a jittered 64px grid.
		var tile := 64.0
		var jitter_x := (fbm(sx * 0.03, 3.3, 2) - 0.5) * 10.0
		var jitter_y := (fbm(7.7, sy * 0.03, 2) - 0.5) * 10.0
		var gx := absf(fposmod(sx + jitter_x, tile) - tile * 0.5)
		var gy := absf(fposmod(sy + jitter_y, tile) - tile * 0.5)
		var seam := 1.0
		if minf(gx, gy) < 3.0:
			seam = 0.42
		elif minf(gx, gy) < 5.0:
			seam = 0.78
		var r := (58.0 + shade * 120.0) * (1.0 - moss) + 50.0 * moss
		var g := (54.0 + shade * 108.0) * (1.0 - moss) + 78.0 * moss
		var b := (67.0 + shade * 100.0) * (1.0 - moss) + 46.0 * moss
		return Color(r * seam / 255.0, g * seam / 255.0, b * seam / 255.0, 1.0)))


static func stone_texture(size := 128) -> ImageTexture:
	if OS.has_feature("web"):
		size = mini(size, 64)
	var key := "stone:%d" % size
	var cached := _cache_get(key)
	if cached != null:
		return cached
	var k := 128.0 / float(size)
	return _cache_put(key, paint(size, size, func(x: int, y: int) -> Color:
		var sx := float(x) * k
		var sy := float(y) * k
		var n := fbm(sx * 0.05, sy * 0.05, 3)
		var band := sin(sy * 0.09 + (n - 0.5) * 10.0) * 0.03
		var v := 0.3 + (n - 0.5) * 0.16 + band
		return Color((88.0 + v * 140.0) / 255.0, (82.0 + v * 122.0) / 255.0, (94.0 + v * 122.0) / 255.0, 1.0)))


static func wood_texture(size := 128) -> ImageTexture:
	if OS.has_feature("web"):
		size = mini(size, 64)
	var key := "wood:%d" % size
	var cached := _cache_get(key)
	if cached != null:
		return cached
	var k := 128.0 / float(size)
	return _cache_put(key, paint(size, size, func(x: int, y: int) -> Color:
		var sx := float(x) * k
		var sy := float(y) * k
		var grain := sin((sx + fbm(sy * 0.3, 2.0, 2) * 40.0) * 0.12) * 0.04
		var n := (fbm(sx * 0.06, sy * 0.06, 2) - 0.5) * 0.08
		var v := grain + n
		return Color((122.0 + v * 420.0) / 255.0, (62.0 + v * 250.0) / 255.0, (42.0 + v * 160.0) / 255.0, 1.0)))


## Petal sprite for the drifting instanced petals.
static func petal_texture(size := 64) -> ImageTexture:
	if OS.has_feature("web"):
		size = mini(size, 32)
	var key := "petal:%d" % size
	var cached := _cache_get(key)
	if cached != null:
		return cached
	return _cache_put(key, paint(size, size, func(x: int, y: int) -> Color:
		var dx := (float(x) - size * 0.5) / (size * 0.42)
		var dy := (float(y) - size * 0.5) / (size * 0.46)
		var d := sqrt(dx * dx + dy * dy)
		if d > 1.0:
			return Color(0, 0, 0, 0)
		var edge := clampf((1.0 - d) * 6.0, 0.0, 1.0)
		var t := float(y) / size
		var r := lerpf(1.0, 0.89, t)
		var g := lerpf(0.89, 0.61, t)
		var b := lerpf(0.93, 0.71, t)
		return Color(r, g, b, edge)))


## Original solar sigil (sun rays / void circle) — no copied motifs.
static func sigil_texture(kind: String, color: Color, size := 128) -> ImageTexture:
	if OS.has_feature("web"):
		size = mini(size, 64)
	var key := "sigil:%s:%s:%d" % [kind, color.to_html(true), size]
	var cached := _cache_get(key)
	if cached != null:
		return cached
	var center := size * 0.5
	var k := 128.0 / float(size)
	return _cache_put(key, paint(size, size, func(x: int, y: int) -> Color:
		var dx := (float(x) - center) * k
		var dy := (float(y) - center) * k
		var d := sqrt(dx * dx + dy * dy)
		if kind == "sun":
			# 12 tapered rays.
			var a := atan2(dy, dx)
			var ray := fposmod(a, TAU / 12.0) / (TAU / 12.0)
			var taper := absf(ray - 0.5) * 2.0
			var inner := 16.0 + taper * 8.0
			var outer := 46.0 - taper * 22.0
			if d > inner and d < outer and taper < 0.86:
				return Color(color.r, color.g, color.b, 1.0)
			if d < 10.0:
				return Color(color.r, color.g, color.b, 0.85)
			return Color(0, 0, 0, 0)
		else:
			# Void: ring + core + six shards.
			if absf(d - 34.0) < 3.5:
				return Color(color.r, color.g, color.b, 0.9)
			if d < 16.0:
				return Color(color.r, color.g, color.b, 0.8)
			var a := atan2(dy, dx)
			var shard := fposmod(a, TAU / 6.0) / (TAU / 6.0)
			if d > 40.0 and d < 58.0 and absf(shard - 0.5) < 0.12:
				return Color(color.r, color.g, color.b, 0.85)
			return Color(0, 0, 0, 0)))


## Sun/void shrine banner cloth (128x256 echo of createBannerTexture).
static func banner_texture(side: String) -> ImageTexture:
	var w := 64 if OS.has_feature("web") else 128
	var h := 128 if OS.has_feature("web") else 256
	var key := "banner:%s:%dx%d" % [side, w, h]
	var cached := _cache_get(key)
	if cached != null:
		return cached
	var k := 128.0 / float(w)
	var sun := side == "sun"
	var bg := rgb("#b53b22") if sun else rgb("#191a33")
	var accent := rgb("#f3b23b") if sun else rgb("#8b7dff")
	var fill := rgb("#f6d77a") if sun else rgb("#cfc7ff")
	return _cache_put(key, paint(w, h, func(x: int, y: int) -> Color:
		var sx := float(x) * k
		var sy := float(y) * k
		# Weathering stripes.
		var brush := fbm(0.5, sy * 0.08, 2)
		var weather := 1.0 - clampf(brush * 0.09, 0.0, 0.12)
		var c := bg
		# Border.
		if sx > 7.0 and sx < 120.0 and sy > 7.0 and sy < 248.0:
			if sx < 12.0 or sx > 115.0 or sy < 12.0 or sy > 243.0:
				c = accent
			else:
				# Sigil zone at the top third.
				if sy < 96.0:
					var dx := absf(sx - 64.0)
					if dx < 28.0 + sin(sy * 0.2) * 4.0 and sy > 20.0:
						c = fill
				else:
					# Vertical striping below the sigil.
					if fmod(sx, 16.0) < 2.0:
						c = bg.darkened(0.18)
		return Color(c.r * weather, c.g * weather, c.b * weather, 1.0)))


## Cloud-sea texture painted with the TS CLOUD_FRAG palette; the arena scrolls
## uv1 to drift it (shader-ready: W8 can swap the material for animated noise).
static func cloud_texture(size := 256) -> ImageTexture:
	if OS.has_feature("web"):
		size = mini(size, 96)
	var key := "cloud:%d" % size
	var cached := _cache_get(key)
	if cached != null:
		return cached
	var k := 256.0 / float(size)
	var warm := rgb("#ffd9b7")
	var cool := rgb("#b6a4c8")
	var deep := rgb("#55466d")
	return _cache_put(key, paint(size, size, func(x: int, y: int) -> Color:
		var sx := float(x) * k
		var sy := float(y) * k
		var n := fbm(sx * 0.035, sy * 0.035, 3)
		var n2 := fbm(sx * 0.08 + 5.0, sy * 0.08 - 3.0, 2)
		var cloud := clampf((n - 0.38) / 0.34, 0.0, 1.0)
		var col := cool.lerp(warm, cloud * 0.8)
		col = col.lerp(deep, (1.0 - cloud) * 0.6)
		var contour := clampf((1.0 - absf(n2 - 0.5) * 14.0) * 0.16, 0.0, 1.0)
		col = col.lerp(deep * 0.7, contour)
		return Color(col.r, col.g, col.b, 1.0)))


## Pale moon disc with halo and craters (bleach theme).
static func moon_texture(size := 128) -> ImageTexture:
	var center := size * 0.5
	var disc_radius := 30.0
	# Craters in 256-space like the TS painter, rescaled to this texture.
	var craters: Array = [
		[105.0, 110.0, 9.0], [145.0, 100.0, 6.0], [132.0, 150.0, 12.0],
		[160.0, 138.0, 5.0], [94.0, 142.0, 5.0],
	]
	return paint(size, size, func(x: int, y: int) -> Color:
		var dx := float(x) - center
		var dy := float(y) - center
		var d := sqrt(dx * dx + dy * dy)
		if d > size * 0.5:
			return Color(0, 0, 0, 0)
		if d < disc_radius:
			var disc := Color(1, 1, 1, 1).lerp(rgb("#c4d8f6"), d / disc_radius)
			var nx := float(x) / size * 256.0
			var ny := float(y) / size * 256.0
			for crater: Array in craters:
				var cx := float(crater[0])
				var cy := float(crater[1])
				var cr := float(crater[2])
				var ddx := nx - cx
				var ddy := ny - cy
				if sqrt(ddx * ddx + ddy * ddy) < cr:
					disc = disc.darkened(0.12)
					break
			return disc
		# Soft halo.
		var halo_a := clampf(1.0 - (d - disc_radius) / (size * 0.5 - disc_radius), 0.0, 1.0)
		return Color(0.82, 0.9, 1.0, halo_a * 0.35))


## Ink-dot manga panel (jojo floating set dressing).
static func halftone_panel_texture(size := 128) -> ImageTexture:
	var border := rgb("#171222")
	var panel := rgb("#f6ecd8")
	return paint(size, size, func(x: int, y: int) -> Color:
		var edge := 8.0
		if float(x) < edge or float(x) > size - edge or float(y) < edge or float(y) > size - edge:
			return border
		# Dot grid with a density gradient toward the lower-left.
		var gx := fposmod(float(x) - 14.0, 13.0)
		var gy := fposmod(float(y) - 14.0, 13.0)
		if gx < 7.0 and gy < 7.0:
			var toward := clampf(1.0 - sqrt((float(x) - 20.0) * (float(x) - 20.0) + (float(y) - 110.0) * (float(y) - 110.0)) / 120.0, 0.0, 1.0)
			var radius := 1.1 + toward * 5.2
			var dx := gx - 3.5
			var dy := gy - 3.5
			if dx * dx + dy * dy < radius * radius:
				# Diagonal print gutter.
				var gutter := absf((float(x) - 18.0) + (float(y) - 32.0) * 0.85)
				if gutter > 40.0:
					return rgb("#241c30")
		return panel)


## Black/white split banner with a tattered hem (bleach).
static func split_banner_texture(w := 64, h := 128) -> ImageTexture:
	var white := rgb("#e9e6dd")
	var black := rgb("#141821")
	return paint(w, h, func(x: int, y: int) -> Color:
		# Tattered bottom hem.
		if y > h - 18:
			var notch := sin(float(x) * 0.7) * 6.0
			if float(y) > h - 12.0 + notch:
				return Color(0, 0, 0, 0)
		if x < 3 or x > w - 4 or y < 3 or y > h - 6:
			return white
		var c := black if y < h * 0.45 else white
		# Diamond crest at the split.
		var dx := absf(float(x) - w * 0.5)
		var dy := absf(float(y) - h * 0.5)
		if dx + dy < 16.0:
			c = white if y < h * 0.45 else black
			if dx + dy > 13.0:
				c = black if y < h * 0.45 else white
		return c)


## Vertical water sheet with soft alpha falloff at the sides (naruto).
static func waterfall_texture(w := 64, h := 128) -> ImageTexture:
	return paint(w, h, func(x: int, y: int) -> Color:
		var t := float(y) / h
		var base := rgb("#e1f6ff").lerp(rgb("#96cede"), t)
		var alpha := lerpf(0.95, 0.12, t)
		var side := absf(float(x) - w * 0.5) / (w * 0.5)
		alpha *= clampf((1.0 - side) * 3.0, 0.0, 1.0)
		# Vertical streaks.
		var streak := fposmod(float(x) * 7.0, 11.0)
		if streak < 1.2:
			alpha = clampf(alpha + 0.08, 0.0, 1.0)
			base = base.lightened(0.2)
		return Color(base.r, base.g, base.b, alpha))


## Storm wall gradient, cyan to peach (naruto backdrop).
static func storm_texture(size := 128) -> ImageTexture:
	return paint(size, size, func(x: int, y: int) -> Color:
		var t := float(y) / size
		var col: Color
		if t < 0.28:
			col = rgb("#c97745").lerp(rgb("#f0a25f"), t / 0.28)
		elif t < 0.42:
			col = rgb("#f0a25f").lerp(rgb("#77a3a6"), (t - 0.28) / 0.14)
		elif t < 0.62:
			col = rgb("#77a3a6").lerp(rgb("#3d7783"), (t - 0.42) / 0.2)
		else:
			col = rgb("#3d7783").lerp(rgb("#102b38"), (t - 0.62) / 0.38)
		# Sun glow upper-right.
		var dx := float(x) - size * 0.67
		var dy := float(y) - size * 0.41
		var d := sqrt(dx * dx + dy * dy)
		if d < 40.0:
			col = col.lerp(rgb("#ffd696"), clampf(1.0 - d / 40.0, 0.0, 1.0) * 0.5)
		# Cloud bands.
		var band := fbm(float(x) * 0.03, float(y) * 0.05, 2)
		if band > 0.62 and t < 0.35:
			col = col.darkened(0.18)
		return Color(col.r, col.g, col.b, 0.78))


## Sun glitter streaks on the ocean (onepiece).
static func glitter_texture(w := 128, h := 32) -> ImageTexture:
	return paint(w, h, func(x: int, y: int) -> Color:
		var row := int(fposmod(float(y) * 3.7, 3.0))
		var streak_x := fposmod(float(x) * 1.7 + row * 41.0, 60.0)
		var half := 9.0 + row * 3.0
		var d := absf(streak_x - half)
		if d > half:
			return Color(0, 0, 0, 0)
		var a := pow(clampf(1.0 - d / half, 0.0, 1.0), 1.5) * 0.9
		return Color(1.0, 0.98, 0.88, a))


## Small confetti card sprite (jojo).
static func confetti_texture(size := 32) -> ImageTexture:
	return paint(size, size, func(x: int, y: int) -> Color:
		if x > 9 and x < 23 and y > 7 and y < 25:
			var c := Color(1, 1, 1, 1)
			if y > 15 and y < 18:
				c = Color(0.88, 0.88, 0.88, 1)
			return c
		return Color(0, 0, 0, 0))
