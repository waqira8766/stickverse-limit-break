class_name UniverseStyle
extends Resource
## Shared character-art contract for every universe style module (Godot 4.8).
##
## OWNERSHIP: W29 owns this base file. The other four universe workers
## (One Piece, Naruto, JoJo, Bleach) consume it READ-ONLY: subclass it, never
## edit it. Dragon Ball lives in dragonball_style.gd.
##
## Scope: rig-builder contract, canonical geometry-parameter dictionary, and
## generic procedural helpers - tapered limbs, spiked-hair primitives
## (cone + star-shard clusters), torso/armor shells, sash strips and aura
## anchor points. All geometry is built with SurfaceTool only: no imported
## models, no external assets, no PrimitiveMesh resources.
##
## Identity rule (all universes): premium anime-stickman. Clean tapered limbs,
## an expressive head, a strong readable silhouette. Never a generic blocky
## humanoid. Universe subclasses supply the silhouette identity (hair, outfit
## shells, trait gear) through the _build_hair/_build_outfit/_build_traits hooks.
##
## Determinism: pure presentation module. No RNG, no time, no delta. The same
## (style, form) inputs always produce identical geometry, so the rig builder
## can pre-build every form of a fighter and swap meshes deterministically.
##
## The model faces +Z. +X is the character's LEFT side (mirroring the TS rig).
## All sizes are ported 1:1 from src/fighters/Rig.ts so silhouettes match the
## verified browser build.
##
## ----------------------------------------------------------------- contract
## Two consumption modes for the rig-models worker (W6):
##
##   A) Data-only (W6 builds the meshes itself):
##        var style_mod := DragonBallStyle.new()
##        var style := DragonBallStyle.merged_style(json_style)
##        var params := style_mod.resolve(style, form)
##      then build from params: body_bulk -> limb/torso radii, tail, armor,
##      hair geometry, eye_color for the face decal, aura_color for VFX.
##
##   B) Reference build (this module emits the meshes):
##        style_mod.apply(rig, style, form)
##      `rig` is a Dictionary provided by W6 with these keys:
##        "add_mesh": Callable (bone: String, mesh: ArrayMesh, key: String)
##            Binds one procedural part to a rig bone. `key` is the source
##            color as "#rrggbb" - W6 keeps it per-vertex so form tint masks
##            can retint hair/body later (mirrors TS colorHex part keys).
##        "tail_bones": PackedStringArray/Array (optional, default
##            ["tail_1", "tail_2"]). Needed only when params.tail is true;
##            if W6 does not provide these bones the tail binds to "hips".
##      Outputs written back into `rig`:
##        "geometry_params": the canonical params Dictionary (see below).
##        "aura_anchors": named anchor points for the VFX worker (W8).
##
## Canonical geometry-param keys produced by resolve() (W6 + subclasses rely on
## exactly these names; DragonBall refines them per fighter and form):
##   hair_type: String    - archetype key for the hair builder
##   hair_scale: float    - spike radius/size multiplier (form-driven, 1.0 base)
##   hair_length: float   - spike height / mane length multiplier (SSJ3 > 1.4)
##   spike_count: int     - primary hair spikes emitted (silhouette budget)
##   extra_spikes: int    - form refinement spikes to add on top of the base
##   horn_count: int      - cranial horn shards (0, Frieza = 2)
##   mane: bool           - waist-length back mane sheet (Goku SSJ3)
##   body_bulk: float     - limb/torso radius multiplier (Broly up to 1.32)
##   body_scale: float    - rig root scale (height/width, from style.scale)
##   tail: bool           - tail chain meshes required
##   tail_length: float   - tail segment length
##   tail_thick: float    - tail radius multiplier
##   armor: bool          - armor shell meshes required
##   armor_shift: float   - 0..1 form-driven plate slimming/lift (Frieza forms)
##   body_tint: Color     - whole-body tint, WHITE = none (Frieza GOLD)
##   hair_color: Color    - resolved (form-aware) hair color
##   hair_shadow: Color   - inner hair shadow color
##   eye_color: Color     - resolved iris color for the face decal (W6)
##   aura_color: Color    - primary aura/energy color (W8 aura + beam tint)
##   aura_tint: Color     - secondary aura tint (TS aura2)
##   outfit: String       - outfit archetype ("gi" | "armor" | "vest" | ...)
##   traits: Array        - rig trait flags (["tail"], ["shoulderArmor"], ...)
##
## Expected bone rest positions (so local offsets below land correctly) are the
## CONTRACTS.md names ported from the TS BONE_SPECS: hips (0, 0.94, 0), spine
## hips+(0, 0.15, 0), chest spine+(0, 0.18, 0), neck chest+(0, 0.265, 0), head
## neck+(0, 0.095, 0), shoulder_l/r chest+(+/-0.205, 0.22, 0), upperarm
## shoulder+(+/-0.07, 0, 0), lowerarm upperarm+(0, -0.315, 0), hand
## lowerarm+(0, -0.3, 0), thigh_l/r hips+(+/-0.115, -0.05, 0), shin
## thigh+(0, -0.43, 0), foot shin+(0, -0.415, 0). Secondary motion bones:
## hair_1 = head+(0, 0.12, -0.07) back mane, hair_2 = head+(0.11, 0.1, -0.02)
## left tuft, hair_3 = head+(-0.11, 0.1, -0.02) right tuft, hair_4 =
## head+(0, 0.06, -0.115) back-hanging extras (band tails), sash_1 =
## hips+(0.12, -0.02, -0.075) and sash_2 = hips+(-0.12, -0.02, -0.075) hanging
## strips (gi skirt panels), tail_1 = hips+(0, -0.02, -0.1), tail_2 =
## tail_1+(0, -0.34, 0).

# ------------------------------------------------------------------- utils

## Parse "#rrggbb". Bad input falls back to black (data comes from our own
## ported specs, so a silent fallback keeps one bad hex from killing a build).
static func from_hex(hex: String) -> Color:
	return Color.from_string(hex, Color(0.0, 0.0, 0.0))


## Canonical part key: the source color as "#rrggbb" (form tint masks match on
## these strings exactly, like the TS colorHex part keys).
static func key_of(color: Color) -> String:
	return "#" + color.to_html(false)


## Torso width multiplier derived from body_bulk (TS ctx.bw).
static func bulk_width(params: Dictionary) -> float:
	return 1.0 + (float(params.get("body_bulk", 1.0)) - 1.0) * 0.35


## Limb radius multiplier derived from body_bulk (TS ctx.lw).
static func bulk_limb(params: Dictionary) -> float:
	return 1.0 + (float(params.get("body_bulk", 1.0)) - 1.0) * 0.5


static func _rot_x(p: Vector3, a: float) -> Vector3:
	var c := cos(a)
	var s := sin(a)
	return Vector3(p.x, p.y * c - p.z * s, p.y * s + p.z * c)


static func _rot_y(p: Vector3, a: float) -> Vector3:
	var c := cos(a)
	var s := sin(a)
	return Vector3(p.x * c + p.z * s, p.y, -p.x * s + p.z * c)


static func _rot_z(p: Vector3, a: float) -> Vector3:
	var c := cos(a)
	var s := sin(a)
	return Vector3(p.x * c - p.y * s, p.x * s + p.y * c, p.z)


## TS geometry order: rotateX, rotateY, rotateZ, then translate.
static func _rotate(p: Vector3, rx: float, ry: float, rz: float) -> Vector3:
	var q := p
	if rx != 0.0:
		q = _rot_x(q, rx)
	if ry != 0.0:
		q = _rot_y(q, ry)
	if rz != 0.0:
		q = _rot_z(q, rz)
	return q


static func _xform(p: Vector3, rx: float, ry: float, rz: float, pos: Vector3) -> Vector3:
	return _rotate(p, rx, ry, rz) + pos


## One triangle with baked flat normal and vertex color. Winding is
## auto-corrected against `ref` (an outward reference direction), so callers
## never have to think about handedness.
static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, color: Color, ref: Vector3) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1.0e-12:
		n = ref
	else:
		n = n.normalized()
		if n.dot(ref) < 0.0:
			var t := b
			b = c
			c = t
			n = -n
	st.set_color(color)
	st.set_normal(n)
	st.add_vertex(a)
	st.set_color(color)
	st.set_normal(n)
	st.add_vertex(b)
	st.set_color(color)
	st.set_normal(n)
	st.add_vertex(c)


static func _emit_mesh(rig: Dictionary, bone: String, mesh: ArrayMesh, key: String) -> void:
	var add_mesh: Callable = rig.get("add_mesh", Callable())
	if add_mesh.is_valid() and mesh != null:
		add_mesh.call(bone, mesh, key)


# ------------------------------------------------------- mesh primitives
# Every primitive bakes its color and transform into the ArrayMesh vertices
# (SurfaceTool COLOR_0 + normals) so the rig builder can merge all parts into
# one skinned toon mesh, exactly like the TS stripToCore vertex-color pass.

## Cone spike: base circle at the bone origin, apex at (0, height, 0),
## then rotated and offset. The core of every anime hair silhouette.
static func add_cone(rig: Dictionary, bone: String, radius: float, height: float, pos: Vector3, color: Color, rx := 0.0, ry := 0.0, rz := 0.0, segments := 6, key := "") -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var base_center := _xform(Vector3.ZERO, rx, ry, rz, pos)
	var apex := _xform(Vector3(0.0, height, 0.0), rx, ry, rz, pos)
	var ring := PackedVector3Array()
	for i in segments:
		var a := TAU * float(i) / float(segments)
		ring.append(_xform(Vector3(cos(a) * radius, 0.0, sin(a) * radius), rx, ry, rz, pos))
	for i in segments:
		var p0 := ring[i]
		var p1 := ring[(i + 1) % segments]
		_tri(st, p0, p1, apex, color, (p0 + p1) * 0.5 - base_center)
		_tri(st, p0, p1, base_center, color, base_center - apex)
	var mesh := st.commit() as ArrayMesh
	var k := key if key != "" else key_of(color)
	_emit_mesh(rig, bone, mesh, k)
	return mesh


## Star shard: a 4-sided spike with a flat face forward (+Z). Same role as
## add_cone for crystalline/hard-edged silhouettes (other universes).
static func add_shard(rig: Dictionary, bone: String, radius: float, height: float, pos: Vector3, color: Color, rx := 0.0, ry := 0.0, rz := 0.0, twist := 0.0, key := "") -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var base_center := _xform(Vector3.ZERO, rx, ry, rz, pos)
	var apex := _xform(Vector3(0.0, height, 0.0), rx, ry, rz, pos)
	var ring := PackedVector3Array()
	for i in 4:
		var a := TAU * float(i) / 4.0 + PI * 0.5 + twist
		ring.append(_xform(Vector3(cos(a) * radius, 0.0, sin(a) * radius), rx, ry, rz, pos))
	for i in 4:
		var p0 := ring[i]
		var p1 := ring[(i + 1) % 4]
		_tri(st, p0, p1, apex, color, (p0 + p1) * 0.5 - base_center)
		_tri(st, p0, p1, base_center, color, base_center - apex)
	var mesh := st.commit() as ArrayMesh
	var k := key if key != "" else key_of(color)
	_emit_mesh(rig, bone, mesh, k)
	return mesh


## Tapered cylinder along local Y (the premium stickman limb primitive).
## z_scale squashes the cross-section for mane sheets and armor shells.
static func add_taper(rig: Dictionary, bone: String, top_r: float, bottom_r: float, height: float, pos: Vector3, color: Color, rx := 0.0, ry := 0.0, rz := 0.0, segments := 9, open_ended := false, z_scale := 1.0, key := "") -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top_center := _xform(Vector3(0.0, height * 0.5, 0.0), rx, ry, rz, pos)
	var bot_center := _xform(Vector3(0.0, -height * 0.5, 0.0), rx, ry, rz, pos)
	var center := (top_center + bot_center) * 0.5
	var top := PackedVector3Array()
	var bot := PackedVector3Array()
	for i in segments:
		var a := TAU * float(i) / float(segments)
		top.append(_xform(Vector3(cos(a) * top_r, height * 0.5, sin(a) * top_r * z_scale), rx, ry, rz, pos))
		bot.append(_xform(Vector3(cos(a) * bottom_r, -height * 0.5, sin(a) * bottom_r * z_scale), rx, ry, rz, pos))
	for i in segments:
		var i2 := (i + 1) % segments
		_tri(st, top[i], top[i2], bot[i2], color, (top[i] + bot[i2]) * 0.5 - center)
		_tri(st, top[i], bot[i2], bot[i], color, (top[i] + bot[i]) * 0.5 - center)
		if not open_ended:
			_tri(st, top[i], top[i2], top_center, color, top_center - bot_center)
			_tri(st, bot[i], bot[i2], bot_center, color, bot_center - top_center)
	var mesh := st.commit() as ArrayMesh
	var k := key if key != "" else key_of(color)
	_emit_mesh(rig, bone, mesh, k)
	return mesh


## UV sphere joint with per-axis scale (bulky Broly joints, flat head shells).
static func add_bulb(rig: Dictionary, bone: String, radius: float, pos: Vector3, color: Color, sx := 1.0, sy := 1.0, sz := 1.0, key := "") -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 10
	var rings := 6
	var prev := PackedVector3Array()
	for r in rings + 1:
		var ring := PackedVector3Array()
		if r == 0:
			ring.append(pos + Vector3(0.0, radius * sy, 0.0))
		else:
			var phi := PI * float(r) / float(rings)
			for i in segs:
				var th := TAU * float(i) / float(segs)
				ring.append(pos + Vector3(
					sin(phi) * cos(th) * radius * sx,
					cos(phi) * radius * sy,
					sin(phi) * sin(th) * radius * sz))
		if not prev.is_empty():
			for i in segs:
				var i2 := (i + 1) % segs
				if prev.size() == 1:
					_tri(st, prev[0], ring[i], ring[i2], color, (ring[i] + ring[i2]) * 0.5 - pos)
				elif r == rings:
					_tri(st, prev[i], prev[i2], ring[0], color, (prev[i] + prev[i2]) * 0.5 - pos)
				else:
					_tri(st, prev[i], prev[i2], ring[i2], color, (prev[i] + ring[i2]) * 0.5 - pos)
					_tri(st, prev[i], ring[i2], ring[i], color, (prev[i] + ring[i]) * 0.5 - pos)
		prev = ring
	var mesh := st.commit() as ArrayMesh
	var k := key if key != "" else key_of(color)
	_emit_mesh(rig, bone, mesh, k)
	return mesh


## Partial sphere dome (hair cap, smooth skull shells). Open bottom.
static func add_dome(rig: Dictionary, bone: String, radius: float, pos: Vector3, color: Color, sy := 0.96, phi_max := 1.31, rings := 4, segments := 10, key := "") -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var prev := PackedVector3Array()
	for r in rings + 1:
		var ring := PackedVector3Array()
		if r == 0:
			ring.append(pos + Vector3(0.0, radius * sy, 0.0))
		else:
			var phi := phi_max * float(r) / float(rings)
			for i in segments:
				var th := TAU * float(i) / float(segments)
				ring.append(pos + Vector3(
					sin(phi) * cos(th) * radius,
					cos(phi) * radius * sy,
					sin(phi) * sin(th) * radius))
		if not prev.is_empty():
			for i in segments:
				var i2 := (i + 1) % segments
				if prev.size() == 1:
					_tri(st, prev[0], ring[i], ring[i2], color, (ring[i] + ring[i2]) * 0.5 - pos)
				else:
					_tri(st, prev[i], prev[i2], ring[i2], color, (prev[i] + ring[i2]) * 0.5 - pos)
					_tri(st, prev[i], ring[i2], ring[i], color, (prev[i] + ring[i]) * 0.5 - pos)
		prev = ring
	var mesh := st.commit() as ArrayMesh
	var k := key if key != "" else key_of(color)
	_emit_mesh(rig, bone, mesh, k)
	return mesh


## Box slab for armor plates, sash strips, lapels, wraps.
static func add_slab(rig: Dictionary, bone: String, size: Vector3, pos: Vector3, color: Color, rx := 0.0, ry := 0.0, rz := 0.0, key := "") -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var c := PackedVector3Array([
		_xform(Vector3(-hx, -hy, -hz), rx, ry, rz, pos),
		_xform(Vector3(hx, -hy, -hz), rx, ry, rz, pos),
		_xform(Vector3(hx, hy, -hz), rx, ry, rz, pos),
		_xform(Vector3(-hx, hy, -hz), rx, ry, rz, pos),
		_xform(Vector3(-hx, -hy, hz), rx, ry, rz, pos),
		_xform(Vector3(hx, -hy, hz), rx, ry, rz, pos),
		_xform(Vector3(hx, hy, hz), rx, ry, rz, pos),
		_xform(Vector3(-hx, hy, hz), rx, ry, rz, pos),
	])
	var n := [
		_rotate(Vector3(0.0, 0.0, -1.0), rx, ry, rz),
		_rotate(Vector3(0.0, 0.0, 1.0), rx, ry, rz),
		_rotate(Vector3(-1.0, 0.0, 0.0), rx, ry, rz),
		_rotate(Vector3(1.0, 0.0, 0.0), rx, ry, rz),
		_rotate(Vector3(0.0, -1.0, 0.0), rx, ry, rz),
		_rotate(Vector3(0.0, 1.0, 0.0), rx, ry, rz),
	]
	# Face corner quads: (-Z) 0,1,2,3 (+Z) 4,5,6,7 (-X) 0,4,7,3 (+X) 1,2,6,5
	# (-Y) 0,1,5,4 (+Y) 3,7,6,2. _tri auto-orients winding against `ref`.
	var faces := [[0, 1, 2, 3, 0], [4, 5, 6, 7, 1], [0, 4, 7, 3, 2], [1, 2, 6, 5, 3], [0, 1, 5, 4, 4], [3, 7, 6, 2, 5]]
	for f in faces:
		var q: Array = f
		var a: int = q[0]
		var b: int = q[1]
		var cc: int = q[2]
		var d: int = q[3]
		var ref: Vector3 = n[q[4]]
		_tri(st, c[a], c[b], c[cc], color, ref)
		_tri(st, c[a], c[cc], c[d], color, ref)
	var mesh := st.commit() as ArrayMesh
	var k := key if key != "" else key_of(color)
	_emit_mesh(rig, bone, mesh, k)
	return mesh


## Double-sided flat triangle (gi/coat chest V). Both windings emitted.
static func add_fin(rig: Dictionary, bone: String, a: Vector3, b: Vector3, c: Vector3, color: Color, key := "") -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1.0e-12:
		n = Vector3(0.0, 0.0, 1.0)
	else:
		n = n.normalized()
	_tri(st, a, b, c, color, n)
	_tri(st, a, c, b, color, -n)
	var mesh := st.commit() as ArrayMesh
	var k := key if key != "" else key_of(color)
	_emit_mesh(rig, bone, mesh, k)
	return mesh


## Thin disc facing +Z (gi back mark, emblem plates).
static func add_disc(rig: Dictionary, bone: String, radius: float, pos: Vector3, color: Color, key := "") -> ArrayMesh:
	return add_taper(rig, bone, radius, radius, 0.012, pos, color, PI * 0.5, 0.0, 0.0, 12, false, 1.0, key)


# ------------------------------------------------------ composite helpers
# Shared silhouette vocabulary. Universe subclasses call these instead of
# re-deriving sizes, so every fighter keeps the same premium proportions.

## Sphere joint at a bone origin (shoulders, knees, knuckle bases, head).
static func add_joint(rig: Dictionary, bone: String, radius: float, color: Color, sx := 1.0, sy := 1.0, sz := 1.0, key := "") -> void:
	add_bulb(rig, bone, radius, Vector3.ZERO, color, sx, sy, sz, key)


## Tapered limb segment hanging down local -Y from the bone origin (the
## signature clean stickman arm/leg taper, ported from TS addSegment).
static func add_tapered_limb(rig: Dictionary, bone: String, length: float, top_r: float, bottom_r: float, color: Color, segments := 9, key := "") -> void:
	add_taper(rig, bone, top_r, bottom_r, length, Vector3(0.0, -length * 0.5, 0.0), color, 0.0, 0.0, 0.0, segments, false, 1.0, key)


## Domed skullcap bridging the head sphere to any hair silhouette (TS hairCap).
static func add_hair_cap(rig: Dictionary, hair: Color, radius := 0.18, y := 0.09, z := 0.0, key := "") -> void:
	add_dome(rig, "head", radius, Vector3(0.0, y, z), hair, 0.96, 1.31, 4, 10, key)


## Cone spike cluster. Each entry: {"bone": String, "pos": Vector3,
## "rx": float, "rz": float, "radius": float, "height": float,
## "shadow": bool, "tint_shadow": bool, "segments": int}.
## `shadow` adds the inner shadow cone at shadow_ratio; `tint_shadow` emits the
## whole spike in the shadow color instead. Returns the spike count emitted.
static func add_spike_cluster(rig: Dictionary, spikes: Array, hair: Color, shadow: Color, spike_scale := 1.0, spike_length := 1.0, shadow_ratio := 0.52) -> int:
	var count := 0
	for raw in spikes:
		var s: Dictionary = raw
		var bone := String(s.get("bone", "head"))
		var radius := float(s.get("radius", 0.06)) * spike_scale
		var height := float(s.get("height", 0.3)) * spike_scale * spike_length
		var pos: Vector3 = s.get("pos", Vector3.ZERO)
		var rx := float(s.get("rx", 0.0))
		var rz := float(s.get("rz", 0.0))
		var segments := int(s.get("segments", 6))
		var col := shadow if bool(s.get("tint_shadow", false)) else hair
		add_cone(rig, bone, radius, height, pos, col, rx, 0.0, rz, segments)
		count += 1
		if bool(s.get("shadow", false)):
			add_cone(rig, bone, radius * shadow_ratio, height * shadow_ratio, pos, shadow, rx, 0.0, rz, 5)
	return count


## Long tapered hair sheet hanging from a hair bone (SSJ3 mane, wild mane).
static func add_mane_sheet(rig: Dictionary, bone: String, color: Color, length := 0.82, top_r := 0.16, bottom_r := 0.105, z_scale := 0.52, drop := -0.36, z_off := -0.15, key := "") -> void:
	add_taper(rig, bone, top_r, bottom_r, length, Vector3(0.0, drop, z_off), color, 0.0, 0.0, 0.0, 7, false, z_scale, key)


## Hanging cloth strip with a capped tip (sash center strip, scarf ends).
## `tip_drop` is the offset from the strip center to the tip block.
static func add_hanging_strip(rig: Dictionary, bone: String, size: Vector3, pos: Vector3, color: Color, tip_color: Color, tip_drop: float, rz := 0.0, key := "") -> void:
	add_slab(rig, bone, size, pos, color, 0.0, 0.0, rz, key)
	add_slab(rig, bone, Vector3(size.x * 1.15, size.y * 0.13, size.z * 1.07), Vector3(pos.x, pos.y + tip_drop, pos.z), tip_color, 0.0, 0.0, rz, key)


# -------------------------------------------------- outfit palette lookup
# Straight TS ports (armPalette/shinColor). Generic across all universes.

static func arm_palette(style: Dictionary) -> Dictionary:
	var outfit := String(style.get("outfit", "gi"))
	var skin := String(style.get("skin", "#1a1620"))
	var primary := String(style.get("primary", "#e8541e"))
	var secondary := String(style.get("secondary", "#173f8c"))
	match outfit:
		"coat", "suit", "school", "captain", "pirate", "akatsuki":
			return {"shoulder": primary, "upper": primary, "lower": primary}
		"armor":
			return {"shoulder": secondary, "upper": secondary, "lower": skin}
		"shihakusho":
			return {"shoulder": primary, "upper": primary, "lower": skin}
		_:
			return {"shoulder": primary, "upper": skin, "lower": skin}


static func shin_color(style: Dictionary) -> String:
	var outfit := String(style.get("outfit", "gi"))
	match outfit:
		"coat", "suit", "school", "captain", "pirate", "akatsuki", "shihakusho", "armor":
			return String(style.get("primary", "#e8541e"))
		"vest":
			if float(style.get("bulk", 1.0)) > 1.05:
				return String(style.get("primary", "#e8541e"))
			return String(style.get("skin", "#1a1620"))
		_:
			return String(style.get("skin", "#1a1620"))


static func belt_color(style: Dictionary) -> String:
	var outfit := String(style.get("outfit", "gi"))
	if outfit == "shihakusho" or outfit == "captain":
		return String(style.get("trim", "#f6e7ce"))
	return String(style.get("accent", "#ffb21f"))


# --------------------------------------------------------- outfit shells

## Martial-arts gi: lapels, chest V, back mark, belt knot, center sash strip,
## skirt panels on the sash bones, wrist bands, shin wraps, headband + tails.
static func add_gi_shell(rig: Dictionary, style: Dictionary, params: Dictionary) -> void:
	var lw := bulk_limb(params)
	var skin := from_hex(String(style.get("skin", "#1a1620")))
	var primary := from_hex(String(style.get("primary", "#e8541e")))
	var secondary := from_hex(String(style.get("secondary", "#173f8c")))
	var accent := from_hex(String(style.get("accent", "#ffb21f")))
	var trim := from_hex(String(style.get("trim", "#f6e7ce")))
	# Lapels cross the chest in front of the skin V.
	add_slab(rig, "chest", Vector3(0.045, 0.25, 0.018), Vector3(0.07, 0.17, 0.137), secondary, 0.0, 0.0, -0.34)
	add_slab(rig, "chest", Vector3(0.045, 0.25, 0.018), Vector3(-0.07, 0.17, 0.137), secondary, 0.0, 0.0, 0.34)
	add_fin(rig, "chest", Vector3(0.0, 0.29, 0.148), Vector3(-0.1, 0.11, 0.15), Vector3(0.1, 0.11, 0.15), skin)
	add_disc(rig, "chest", 0.06, Vector3(0.0, 0.2, 0.145), accent)
	add_slab(rig, "hips", Vector3(0.09, 0.05, 0.03), Vector3(0.0, 0.0, 0.15), secondary)
	# Center sash strip binds to hips; the two big skirt panels swing on the
	# sash bones (kick/follow-through secondary motion).
	add_hanging_strip(rig, "hips", Vector3(0.06, 0.38, 0.014), Vector3(0.0, -0.19, -0.11), secondary, accent, -0.18)
	for side in ["l", "r"]:
		var sx := 1.0 if side == "l" else -1.0
		var bone := "sash_1" if side == "l" else "sash_2"
		add_slab(rig, bone, Vector3(0.14, 0.32, 0.028), Vector3(sx * 0.01, -0.16, -0.005), primary, 0.0, 0.0, sx * 0.04)
		add_slab(rig, bone, Vector3(0.025, 0.3, 0.014), Vector3(sx * 0.08, -0.155, 0.0), trim, 0.0, 0.0, sx * 0.04)
		# Sleeves, cuffs and shin wraps keep the tapered limbs readable.
		add_taper(rig, "upperarm_" + side, 0.077 * lw, 0.07 * lw, 0.14, Vector3(0.0, -0.055, 0.0), primary, 0.0, 0.0, 0.0, 8)
		add_taper(rig, "upperarm_" + side, 0.079 * lw, 0.079 * lw, 0.025, Vector3(0.0, -0.125, 0.0), secondary, 0.0, 0.0, 0.0, 8)
		add_taper(rig, "lowerarm_" + side, 0.062 * lw, 0.062 * lw, 0.05, Vector3(0.0, -0.24, 0.0), secondary, 0.0, 0.0, 0.0, 8)
		add_slab(rig, "shin_" + side, Vector3(0.018, 0.18, 0.075), Vector3(0.053, -0.305, 0.02), accent)
	add_headband(rig, style, params)


## Armor shell: breastplate dome, trim bands, center ridge, chest plates, hip
## lappets, bracers, shin plates. `armor_shift` (0..1) slims the plates and
## lifts the shoulder caps as a form sheds armor (Frieza FINAL -> GOLD/BLACK).
static func add_armor_shell(rig: Dictionary, style: Dictionary, params: Dictionary) -> void:
	var bw := bulk_width(params)
	var lw := bulk_limb(params)
	var shift := float(params.get("armor_shift", 0.0))
	var shell_z := 0.86 - 0.18 * shift
	var primary := from_hex(String(style.get("primary", "#e9e5da")))
	var secondary := from_hex(String(style.get("secondary", "#1d3f9b")))
	var accent := from_hex(String(style.get("accent", "#e8b64a")))
	var trim := from_hex(String(style.get("trim", "#adc4ec")))
	add_taper(rig, "chest", 0.155 * bw, 0.172 * bw, 0.2, Vector3(0.0, 0.16, 0.0), secondary, 0.0, 0.0, 0.0, 10, false, 0.74)
	add_taper(rig, "chest", 0.228 * bw, 0.205 * bw, 0.23, Vector3(0.0, 0.18, 0.004), primary, 0.0, 0.0, 0.0, 10, false, shell_z)
	add_taper(rig, "chest", 0.232 * bw, 0.232 * bw, 0.025, Vector3(0.0, 0.292, 0.004), trim, 0.0, 0.0, 0.0, 10, false, shell_z)
	add_taper(rig, "chest", 0.208 * bw, 0.208 * bw, 0.02, Vector3(0.0, 0.068, 0.004), trim, 0.0, 0.0, 0.0, 10, false, shell_z)
	add_slab(rig, "chest", Vector3(0.055, 0.21, 0.035), Vector3(0.0, 0.18, 0.186), trim)
	add_slab(rig, "chest", Vector3(0.05, 0.018, 0.02), Vector3(0.0, 0.08, 0.192), accent)
	for side in [1.0, -1.0]:
		add_slab(rig, "chest", Vector3(0.13, 0.05, 0.08), Vector3(side * 0.11, 0.262, 0.125), accent, 0.0, 0.0, side * 0.22)
		add_slab(rig, "chest", Vector3(0.16, 0.075, 0.04), Vector3(side * 0.09, 0.02, 0.147), primary)
		add_slab(rig, "chest", Vector3(0.16, 0.015, 0.045), Vector3(side * 0.09, -0.02, 0.148), trim)
		if shift <= 0.6:
			add_slab(rig, "hips", Vector3(0.17, 0.16, 0.04), Vector3(side * 0.12, -0.085, 0.105), primary, 0.12, side * 0.35, 0.0)
			add_slab(rig, "hips", Vector3(0.18, 0.018, 0.045), Vector3(side * 0.12, -0.165, 0.107), trim, 0.12, side * 0.35, 0.0)
	add_slab(rig, "hips", Vector3(0.19, 0.15, 0.04), Vector3(0.0, -0.08, 0.145), primary, 0.08, 0.0, 0.0)
	add_slab(rig, "hips", Vector3(0.2, 0.018, 0.045), Vector3(0.0, -0.155, 0.148), trim, 0.08, 0.0, 0.0)
	for side in ["l", "r"]:
		add_taper(rig, "lowerarm_" + side, 0.06 * lw, 0.056 * lw, 0.13, Vector3(0.0, -0.13, 0.0), trim, 0.0, 0.0, 0.0, 8)
		add_bulb(rig, "lowerarm_" + side, 0.02, Vector3(0.0, -0.195, 0.04), accent)
		add_slab(rig, "shin_" + side, Vector3(0.105 * lw, 0.2, 0.035), Vector3(0.0, -0.23, 0.055), trim)
		add_bulb(rig, "shin_" + side, 0.03, Vector3(0.0, 0.0, 0.065), accent, 1.0, 0.7, 0.6)


## Fighting vest: side panels, chest V, shoulder caps, back panel, collar.
## Bulk-aware (Broly): the inner fill keeps the huge frame reading as cloth.
static func add_vest_shell(rig: Dictionary, style: Dictionary, params: Dictionary) -> void:
	var bw := bulk_width(params)
	var inner := from_hex(String(style.get("skin", "#241a20")))
	if params.get("traits", []).has("mask"):
		inner = from_hex(String(style.get("secondary", "#26143f")))
	var primary := from_hex(String(style.get("primary", "#5b2c8c")))
	var secondary := from_hex(String(style.get("secondary", "#26143f")))
	var accent := from_hex(String(style.get("accent", "#d8a542")))
	var trim := from_hex(String(style.get("trim", "#c9b3e8")))
	add_taper(rig, "chest", 0.155 * bw, 0.172 * bw, 0.2, Vector3(0.0, 0.16, 0.0), inner, 0.0, 0.0, 0.0, 10, false, 0.74)
	add_fin(rig, "chest", Vector3(0.0, 0.3, 0.15), Vector3(-0.11, 0.08, 0.148), Vector3(0.11, 0.08, 0.148), inner)
	for side in [1.0, -1.0]:
		add_slab(rig, "chest", Vector3(0.095, 0.3, 0.032), Vector3(side * 0.125, 0.15, 0.145), primary, 0.0, 0.0, side * 0.04)
		add_slab(rig, "chest", Vector3(0.024, 0.28, 0.015), Vector3(side * 0.078, 0.15, 0.158), trim, 0.0, 0.0, side * 0.04)
		add_slab(rig, "chest", Vector3(0.075, 0.075, 0.035), Vector3(side * 0.115, 0.045, 0.158), secondary)
		add_slab(rig, "chest", Vector3(0.08, 0.012, 0.04), Vector3(side * 0.115, 0.01, 0.158), accent)
		add_slab(rig, "chest", Vector3(0.08, 0.085, 0.23), Vector3(side * 0.14, 0.25, 0.0), primary, 0.0, side * 0.12, 0.0)
	add_slab(rig, "chest", Vector3(0.33, 0.275, 0.032), Vector3(0.0, 0.15, -0.147), primary)
	add_taper(rig, "chest", 0.125 * bw, 0.15 * bw, 0.09, Vector3(0.0, 0.295, -0.015), trim, 0.0, 0.0, 0.0, 10)


## Cloth headband with two trailing tails on the back-hanging hair_4 bone.
static func add_headband(rig: Dictionary, style: Dictionary, _params: Dictionary) -> void:
	var accent := from_hex(String(style.get("accent", "#ffb21f")))
	var secondary := from_hex(String(style.get("secondary", "#173f8c")))
	add_taper(rig, "head", 0.162, 0.165, 0.05, Vector3(0.0, 0.148, 0.0), accent, 0.0, 0.0, 0.0, 12, true)
	for i in 2:
		var col := accent if i == 0 else secondary
		add_slab(rig, "hair_4", Vector3(0.04, 0.26, 0.012), Vector3(0.0, -0.105, 0.01 + float(i) * 0.022), col)


## Bulbous shoulder armor plates (trait "shoulderArmor", Vegeta). armor_shift
## raises the caps; heavy builds (bulk > 1.07) add a small horn cone.
static func add_shoulder_plates(rig: Dictionary, style: Dictionary, params: Dictionary) -> void:
	var lw := bulk_limb(params)
	var bulk := float(params.get("body_bulk", 1.0))
	var shift := float(params.get("armor_shift", 0.0))
	var primary := from_hex(String(style.get("primary", "#e9e5da")))
	var trim := from_hex(String(style.get("trim", "#adc4ec")))
	var accent := from_hex(String(style.get("accent", "#e8b64a")))
	for side in ["l", "r"]:
		var sx := 1.0 if side == "l" else -1.0
		var bone := "shoulder_" + side
		add_bulb(rig, bone, 0.14, Vector3(sx * 0.01, 0.045 + 0.02 * shift, 0.0), primary, 1.25 * lw, 0.68, 1.15 * lw)
		add_taper(rig, bone, 0.16 * lw, 0.16 * lw, 0.022, Vector3(sx * 0.01, -0.02, 0.0), trim, 0.0, 0.0, 0.0, 10)
		add_slab(rig, bone, Vector3(0.18, 0.025, 0.11), Vector3(sx * 0.01, 0.062 + 0.02 * shift, 0.03), accent, 0.0, 0.0, sx * 0.06)
		if bulk > 1.07:
			add_cone(rig, bone, 0.032, 0.13, Vector3(sx * 0.085, 0.11, 0.0), trim, -0.2, 0.0, sx * 0.35, 5)


## Two-segment tapered tail with a dark tip (traits "tail": Broly, Frieza).
## Binds to rig["tail_bones"] (default ["tail_1", "tail_2"]); falls back to
## "hips" when the rig does not provide tail bones.
static func add_tail(rig: Dictionary, style: Dictionary, params: Dictionary) -> void:
	var tb: Array = []
	var raw: Variant = rig.get("tail_bones", ["tail_1", "tail_2"])
	for b in raw:
		tb.append(String(b))
	while tb.size() < 2:
		tb.append("hips")
	var lw := bulk_limb(params)
	var thick := float(params.get("tail_thick", 1.0))
	var seg_len := float(params.get("tail_length", 0.33))
	var skin := from_hex(String(style.get("skin", "#241a20")))
	var skin_shadow := from_hex(String(style.get("skinShadow", "#100b10")))
	var hair_shadow := from_hex(String(style.get("hairShadow", "#3e6b38")))
	add_taper(rig, tb[0], 0.058 * lw * thick, 0.044 * lw * thick, seg_len, Vector3(0.0, -seg_len * 0.5, 0.0), skin, 0.0, 0.0, 0.0, 7)
	add_taper(rig, tb[1], 0.044 * lw * thick, 0.025 * lw * thick, seg_len, Vector3(0.0, -seg_len * 0.5, 0.0), skin, 0.0, 0.0, 0.0, 7)
	add_bulb(rig, tb[1], 0.032 * lw * thick, Vector3(0.0, -seg_len - 0.01, 0.0), skin_shadow, 1.0, 1.35, 1.0)
	add_taper(rig, tb[1], 0.046 * lw * thick, 0.046 * lw * thick, 0.016, Vector3(0.0, -seg_len, 0.0), skin_shadow, 0.0, 0.0, 0.0, 8)
	if float(params.get("body_bulk", 1.0)) > 1.1:
		add_cone(rig, tb[1], 0.035, 0.11, Vector3(0.0, -seg_len - 0.01, 0.0), hair_shadow, 0.0, 0.0, PI, 5)


# -------------------------------------------------------- aura anchors

## Named aura anchor points for the VFX worker (W8). Each anchor is
## {"bone": String, "offset": Vector3} in bone-local space, plus the resolved
## aura colors. "ground" is the feet ring, "core" the chest flame, "halo" the
## crown glow, "palm_l"/"palm_r" beam-charge points, "tail_tip" when tailed.
static func aura_anchors(style: Dictionary, params: Dictionary) -> Dictionary:
	var anchors := {
		"ground": {"bone": "hips", "offset": Vector3(0.0, -0.92, 0.0)},
		"core": {"bone": "chest", "offset": Vector3(0.0, 0.05, 0.0)},
		"halo": {"bone": "head", "offset": Vector3(0.0, 0.34, 0.0)},
		"palm_l": {"bone": "hand_l", "offset": Vector3(0.05, 0.02, 0.06)},
		"palm_r": {"bone": "hand_r", "offset": Vector3(-0.05, 0.02, 0.06)},
		"color": params.get("aura_color", from_hex(String(style.get("aura", "#ffd34d")))),
		"tint": params.get("aura_tint", from_hex(String(style.get("aura2", "#53b8ff")))),
	}
	if bool(params.get("tail", false)):
		anchors["tail_tip"] = {"bone": "tail_2", "offset": Vector3(0.0, -0.35, 0.0)}
	return anchors


# -------------------------------------------------------------- resolve

## Merge a style Dictionary (TS RigStyle field names) and a form Dictionary
## (fighter JSON form entry: name/shortName/aura/appearance) into the canonical
## geometry params listed in the header contract. Overridable pieces:
##   _form_geometry(style, form) -> per-universe form geometry deltas.
## Idempotent, pure, no RNG. The returned Dictionary is freshly built.
func resolve(style: Dictionary, form: Dictionary = {}) -> Dictionary:
	var bulk := float(style.get("bulk", 1.0))
	var traits: Array = style.get("traits", [])
	var hair_color := from_hex(String(style.get("hair", "#14121a")))
	var hair_shadow := from_hex(String(style.get("hairShadow", "#05050a")))
	var eye_color := from_hex(String(style.get("eye", "#ffe36a")))
	var aura_color := from_hex(String(style.get("aura", "#ffd34d")))
	var aura_tint := from_hex(String(style.get("aura2", String(style.get("aura", "#53b8ff")))))
	var appearance: Dictionary = form.get("appearance", {})
	if appearance.has("hairColor"):
		hair_color = from_hex(String(appearance["hairColor"]))
		hair_shadow = hair_color.darkened(0.55)
	if appearance.has("eyeColor"):
		eye_color = from_hex(String(appearance["eyeColor"]))
	if appearance.has("accent"):
		aura_tint = from_hex(String(appearance["accent"]))
	if form.has("aura"):
		aura_color = from_hex(String(form["aura"]))
	var params := {
		"hair_type": String(style.get("hairType", "short")),
		"hair_scale": 1.0,
		"hair_length": 1.0,
		"spike_count": 0,
		"extra_spikes": 0,
		"horn_count": 0,
		"mane": false,
		"body_bulk": bulk,
		"body_scale": float(style.get("scale", 1.0)),
		"tail": traits.has("tail"),
		"tail_length": float(style.get("tailLength", 0.33)),
		"tail_thick": float(style.get("tailThick", 1.0)),
		"armor": String(style.get("outfit", "gi")) == "armor",
		"armor_shift": 0.0,
		"body_tint": Color.WHITE,
		"hair_color": hair_color,
		"hair_shadow": hair_shadow,
		"eye_color": eye_color,
		"aura_color": aura_color,
		"aura_tint": aura_tint,
		"outfit": String(style.get("outfit", "gi")),
		"traits": traits,
	}
	var delta := _form_geometry(style, form)
	for k in delta:
		params[k] = delta[k]
	# Form body tint (Frieza GOLD/BLACK): string table values become Colors,
	# then hair follows the body so the skull/mane keeps its hue.
	var bt: Variant = params.get("body_tint", Color.WHITE)
	if bt is String:
		params["body_tint"] = from_hex(String(bt))
	if params["body_tint"] != Color.WHITE:
		params["hair_color"] = params["hair_color"] * params["body_tint"]
		params["hair_shadow"] = params["hair_shadow"] * params["body_tint"]
	return params


## Per-universe form geometry deltas (subclass override). Base: none. The
## Dictionary keys overwrite/extend the canonical params (hair_scale,
## hair_length, extra_spikes, mane, body_bulk, armor_shift, body_tint, ...).
func _form_geometry(_style: Dictionary, _form: Dictionary) -> Dictionary:
	return {}


## Cross-module style lookup hook. Returns the full ported style Dictionary
## for `fighter_id`, or {} when the id belongs to another universe / is
## unknown. Universe subclasses override this; sibling universe modules
## (e.g. bleach_style.gd) probe it defensively on this script and only adopt
## keys their own table lacks, so an empty result is a safe no-op.
static func fighter_style(_fighter_id: String) -> Dictionary:
	return {}


## Instance alias of fighter_style for modules probing instance hooks
## (naruto_defaults/get_defaults/defaults_for) on a script instance.
## Base: {} (subclasses override).
func defaults_for(fighter_id: String) -> Dictionary:
	return fighter_style(fighter_id)


# ----------------------------------------------------------------- apply

## Build a complete fighter into `rig` (see the header contract for the rig
## Dictionary). Common premium stickman body first, then the overridable
## hooks. Idempotent per (style, form): same inputs -> same geometry.
func apply(rig: Dictionary, style: Dictionary, form: Dictionary = {}) -> void:
	var params := resolve(style, form)
	# body_tint rewrites the palette copy (skin, outfit, hair) once so every
	# shell below inherits the form tint (Frieza GOLD) for free.
	var s := style.duplicate(true)
	var tint: Color = params.get("body_tint", Color.WHITE)
	if tint != Color.WHITE:
		for k in ["skin", "skinShadow", "primary", "secondary", "trim", "boots", "hair", "hairShadow"]:
			s[k] = key_of(from_hex(String(s.get(k, "#000000"))) * tint)
	rig["geometry_params"] = params
	_build_body(rig, s, params)
	_build_hair(rig, s, params)
	_build_outfit(rig, s, params)
	_build_traits(rig, s, params)
	rig["aura_anchors"] = aura_anchors(s, params)


## Common body: pelvis + belt, tapered torso/neck, expressive head, tapered
## arms with joints, wrapped wrists, knuckled hands, tapered legs, boots.
## Ported 1:1 from the TS buildCommonBody so all universes share proportions.
func _build_body(rig: Dictionary, style: Dictionary, params: Dictionary) -> void:
	var bulk := float(params.get("body_bulk", 1.0))
	var bw := bulk_width(params)
	var lw := bulk_limb(params)
	var outfit := String(params.get("outfit", "gi"))
	var skin := from_hex(String(style.get("skin", "#1a1620")))
	var skin_shadow := from_hex(String(style.get("skinShadow", "#0b0910")))
	var primary := from_hex(String(style.get("primary", "#e8541e")))
	var secondary := from_hex(String(style.get("secondary", "#173f8c")))
	var trim := from_hex(String(style.get("trim", "#f6e7ce")))
	var boots := from_hex(String(style.get("boots", "#16131d")))
	var torso := secondary if outfit == "armor" else primary
	var arms := arm_palette(style)
	var shoulder_col := from_hex(String(arms["shoulder"]))
	var upper_col := from_hex(String(arms["upper"]))
	var lower_col := from_hex(String(arms["lower"]))
	var shin_col := from_hex(shin_color(style))
	var belt := from_hex(belt_color(style))
	add_joint(rig, "hips", 0.155, primary, 1.05 * bw, 0.68, 0.9 * bw)
	add_taper(rig, "hips", 0.152 * bw, 0.152 * bw, 0.032, Vector3(0.0, 0.005, 0.0), belt, 0.0, 0.0, 0.0, 12)
	add_tapered_limb(rig, "spine", 0.2, 0.155 * bw, 0.135 * bw, torso, 10)
	add_tapered_limb(rig, "chest", 0.305, 0.205 * bw, 0.158 * bw, torso, 10)
	add_tapered_limb(rig, "neck", 0.1, 0.05, 0.047, skin, 8)
	add_joint(rig, "head", 0.16, skin, 0.93 * (1.0 + (bulk - 1.0) * 0.15), 1.06, 0.9)
	for side in ["l", "r"]:
		var sx := 1.0 if side == "l" else -1.0
		add_joint(rig, "shoulder_" + side, 0.085 * lw, shoulder_col, 1.15, 0.8, 1.0)
		add_joint(rig, "upperarm_" + side, 0.062 * lw, upper_col)
		add_tapered_limb(rig, "upperarm_" + side, 0.315, 0.06 * lw, 0.047 * lw, upper_col, 8)
		add_joint(rig, "lowerarm_" + side, 0.052 * lw, lower_col)
		add_tapered_limb(rig, "lowerarm_" + side, 0.3, 0.052 * lw, 0.038 * lw, lower_col, 8)
		add_taper(rig, "lowerarm_" + side, 0.056 * lw, 0.052 * lw, 0.09, Vector3(0.0, -0.255, 0.0), trim, 0.0, 0.0, 0.0, 8)
		add_joint(rig, "hand_" + side, 0.065 * lw, skin, 1.05, 1.1, 1.0)
		add_joint(rig, "hand_" + side, 0.055 * lw, trim, 1.0, 0.6, 1.0)
		for f in 3:
			add_bulb(rig, "hand_" + side, 0.018, Vector3(sx * 0.012 * float(f - 1), -0.055, 0.045 + float(f) * 0.008), skin_shadow)
		add_joint(rig, "thigh_" + side, 0.085 * lw, primary, 1.0, 0.92, 1.0)
		add_tapered_limb(rig, "thigh_" + side, 0.43, 0.08 * lw, 0.062 * lw, primary, 9)
		add_joint(rig, "shin_" + side, 0.068 * lw, shin_col)
		add_tapered_limb(rig, "shin_" + side, 0.415, 0.064 * lw, 0.045 * lw, shin_col, 9)
		add_taper(rig, "shin_" + side, 0.062 * lw, 0.058 * lw, 0.18, Vector3(0.0, -0.335, 0.0), boots, 0.0, 0.0, 0.0, 8)
		add_slab(rig, "foot_" + side, Vector3(0.105, 0.085, 0.26), Vector3(0.0, -0.002, 0.065), boots)
		add_bulb(rig, "foot_" + side, 0.062, Vector3(0.0, 0.0, 0.17), boots, 0.9, 0.62, 1.3)


## Silhouette identity hook (hair, hats, masks). Default: nothing. Universe
## subclasses override and read params (hair_color, hair_scale, hair_length,
## extra_spikes, mane, horn_count).
func _build_hair(_rig: Dictionary, _style: Dictionary, _params: Dictionary) -> void:
	pass


## Outfit hook. Default: generic gi/armor/vest shells; other universes
## override for their own outfits (shihakusho, coats, cloaks...).
func _build_outfit(rig: Dictionary, style: Dictionary, params: Dictionary) -> void:
	match String(params.get("outfit", "gi")):
		"gi":
			add_gi_shell(rig, style, params)
		"armor":
			add_armor_shell(rig, style, params)
		"vest":
			add_vest_shell(rig, style, params)
		_:
			pass


## Trait gear hook. Default: tail + shoulder plates from params.traits.
func _build_traits(rig: Dictionary, style: Dictionary, params: Dictionary) -> void:
	if bool(params.get("tail", false)):
		add_tail(rig, style, params)
	if params.get("traits", []).has("shoulderArmor"):
		add_shoulder_plates(rig, style, params)
