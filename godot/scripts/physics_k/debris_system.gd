class_name DebrisSystem
extends Node3D
## Lantern shard bursts — port of src/physics/DebrisSystem.ts.
##
## spawn_burst() throws 5–13 irregular stone/coral/dark shards: seeded spread,
## spin and impulses per chunk, one RigidBody3D each, rendered through up to
## three MultiMesh families (one per shard silhouette) so a dozen chunks cost
## three draw calls. Chunks auto-sleep, shrink/fade during the last ~1.1 s and
## are removed after 8 s. Live chunks are capped (~53 low / 72 high quality);
## old bursts are retired early when a new burst would exceed the cap.
##
## All variation comes from the supplied Rng — never randi()/randf().

const LIFETIME := 8.0
const FADE_TIME := 1.15
## Below this height a chunk tunnelled out of the arena and is culled.
const KILL_PLANE_Y := -24.0
## Horizontal/vertical escape radius beyond the shell; anything past is culled.
const ESCAPE_RADIUS := 64.0
## Cloned burst materials kept around for reuse (TS MAX_POOLED_MATERIALS).
const MAX_POOLED_MATERIALS := 4
const GEOMETRY_SEED := 0xdeb715a1
## Jolt default density: mass = shape volume × 1000 (TS parity).
const JOLT_DENSITY := 1000.0

## Default lantern palette: stone, rose stone, dark stone, coral, charcoal, warm gold.
const DEFAULT_PALETTE := ["#cbb9ad", "#9b8780", "#756470", "#d4775b", "#453a50", "#e8bb77"]

## Icosahedron faces (canonical 12-vertex icosahedron).
const _ICOSA_FACES := [
	[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11],
	[1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8],
	[3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9],
	[4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1],
]
const _TETRA_FACES := [[0, 1, 3], [0, 3, 2], [0, 2, 1], [1, 2, 3]]
const _OCTA_FACES := [
	[0, 2, 4], [2, 1, 4], [1, 3, 4], [3, 0, 4],
	[2, 0, 5], [0, 3, 5], [3, 1, 5], [1, 2, 5],
]

## One simulated shard; rendered as one instance inside its family MultiMesh.
class Chunk:
	var body: RigidBody3D = null
	var type := 0
	var index := 0
	var multimesh: MultiMesh = null
	var color := Color.WHITE
	var scale := Vector3.ONE
	## Body removed or escaped; its instance is visually collapsed.
	var gone := false

## One spawn_burst: up to three MultiMesh families sharing one material.
class Burst:
	var age := 0.0
	var material: StandardMaterial3D = null
	var meshes: Array[MultiMeshInstance3D] = []
	var chunks: Array[Chunk] = []
	var visual_scale := 1.0

var retired_bursts := 0

var chunk_count: int:
	get:
		var total := 0
		for burst in _bursts:
			total += burst.chunks.size()
		return total
var body_count: int:
	get:
		var total := 0
		for burst in _bursts:
			for chunk in burst.chunks:
				if not chunk.gone:
					total += 1
		return total
var burst_count: int:
	get:
		return _bursts.size()

var _shards: Array[ArrayMesh] = []
var _bursts: Array[Burst] = []
var _pool: Array[StandardMaterial3D] = []
var _max_chunks := 72
var _min_per_burst := 8
var _max_per_burst := 13
var _cast_shadows := true
var _layer := 2
var _mask := 7
var _gravity_scale := 1.0
var _disposed := false

## Budgets are presentation-only (TS: quality changes shard counts and shadow
## casting, never simulation timing). Called by PhysicsWorld.create.
func configure(cast_shadows: bool, max_chunks: int, min_per_burst: int, max_per_burst: int, layer: int, mask: int, gravity_scale: float) -> void:
	_cast_shadows = cast_shadows
	_max_chunks = maxi(1, max_chunks)
	_max_per_burst = clampi(max_per_burst, 1, _max_chunks)
	_min_per_burst = clampi(min_per_burst, 1, _max_per_burst)
	_layer = layer
	_mask = mask
	_gravity_scale = gravity_scale
	name = "physics-debris"
	# Faceted shard silhouettes, built in the exact TS order so the seeded
	# per-face shading stream matches the browser build.
	var rng := Rng.new(GEOMETRY_SEED)
	_shards = [
		_faceted_shard(_icosa_verts(), _ICOSA_FACES, true, 1.0, Vector3(1.0, 0.72, 0.52), rng),
		_faceted_shard(_tetra_verts(), _TETRA_FACES, false, 1.08 / 1.7320508, Vector3(0.82, 1.0, 0.55), rng),
		_faceted_shard(_octa_verts(), _OCTA_FACES, false, 1.0, Vector3(0.66, 0.9, 0.58), rng),
	]

## Spawns one burst of shards. `impulse` is gameplay-scale (roughly 0..12);
## per-chunk spread and spin are added from `rng` (a dedicated stream).
func spawn_burst(position: Vector3, impulse: Vector3, palette: Array = [], rng: Rng = null) -> void:
	if _disposed:
		return
	if not (_is_finite_vec(position) and _is_finite_vec(impulse)):
		return
	var stream: Rng = rng if rng != null and is_instance_valid(rng) else Rng.new(Rng.hash_text("debris"))
	var colors: Array = palette if not palette.is_empty() else DEFAULT_PALETTE
	var count := mini(_max_chunks, stream.int_in(_min_per_burst, _max_per_burst + 1))
	_ensure_budget(count)

	var material := _acquire_material()
	var burst := Burst.new()
	burst.material = material
	var buckets: Array[Array] = [[], [], []]

	for i in count:
		var type := stream.int_in(0, _shards.size())
		var chunk_scale := Vector3(stream.range(0.11, 0.28), stream.range(0.09, 0.22), stream.range(0.09, 0.24))
		var half := chunk_scale * 0.78
		var spawn_pos := Vector3(
			position.x + stream.range(-0.42, 0.42),
			maxf(0.14 + half.y, position.y + stream.range(-0.35, 0.95)),
			position.z + stream.range(-0.42, 0.42))
		var angle := stream.range(0.0, TAU)
		var axis := Vector3(stream.range(-1.0, 1.0), stream.range(-1.0, 1.0), stream.range(-1.0, 1.0))
		if axis.length_squared() < 1e-5:
			axis = Vector3.UP
		axis = axis.normalized()

		var body := RigidBody3D.new()
		body.name = "debris-chunk"
		body.position = spawn_pos
		body.quaternion = Quaternion(axis, angle)
		body.collision_layer = _layer
		body.collision_mask = _mask
		body.can_sleep = true  # chunks auto-sleep once settled (TS allowSleep)
		body.linear_damp = 0.05
		body.angular_damp = stream.range(0.2, 0.42)
		body.gravity_scale = _gravity_scale
		body.mass = half.x * half.y * half.z * 8.0 * JOLT_DENSITY
		var physics_material := PhysicsMaterial.new()
		physics_material.friction = 0.78
		physics_material.bounce = stream.range(0.05, 0.28)
		body.physics_material_override = physics_material
		var collider := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = half * 2.0
		collider.shape = box
		body.add_child(collider)
		add_child(body)

		body.apply_central_impulse(Vector3(
			impulse.x + stream.range(-2.3, 2.3),
			impulse.y + stream.range(0.5, 3.6),
			impulse.z + stream.range(-2.3, 2.3)))
		body.apply_torque_impulse(Vector3(
			stream.range(-2.6, 2.6),
			stream.range(-2.6, 2.6),
			stream.range(-2.6, 2.6)))

		var chunk := Chunk.new()
		chunk.body = body
		chunk.type = type
		chunk.scale = chunk_scale
		chunk.color = _tint(Color.from_string(str(stream.pick(colors)), Color(0.796, 0.725, 0.678)), stream)
		buckets[type].append(chunk)
		burst.chunks.append(chunk)

	if burst.chunks.is_empty():
		_release_material(material)
		return

	# Up to three MultiMesh families per burst (one per shard silhouette).
	for type in buckets.size():
		var bucket: Array = buckets[type]
		if bucket.is_empty():
			continue
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.use_colors = true
		multimesh.mesh = _shards[type]
		multimesh.instance_count = bucket.size()
		var visual := MultiMeshInstance3D.new()
		visual.name = "physics-debris-" + str(type)
		visual.multimesh = multimesh
		visual.material_override = material
		visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if _cast_shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(visual)
		burst.meshes.append(visual)
		for i in bucket.size():
			var chunk: Chunk = bucket[i]
			chunk.multimesh = multimesh
			chunk.index = i
			multimesh.set_instance_color(i, chunk.color)
	_bursts.append(burst)
	_sync_burst(burst)

## Copies every live body transform into its instance matrix.
func sync() -> void:
	if _disposed:
		return
	for burst in _bursts:
		_sync_burst(burst)

## Ages bursts, applies the fade/shrink tail and removes expired debris.
func tick(dt: float) -> void:
	if _disposed:
		return
	var step := clampf(dt, 0.0, 0.1)
	for i in range(_bursts.size() - 1, -1, -1):
		var burst: Burst = _bursts[i]
		burst.age += step
		if burst.age >= LIFETIME:
			_bursts.remove_at(i)
			_dispose_burst(burst)
			continue
		var fade := 1.0
		if burst.age > LIFETIME - FADE_TIME:
			fade = clampf((LIFETIME - burst.age) / FADE_TIME, 0.0, 1.0)
		burst.visual_scale = 0.78 + 0.22 * fade
		burst.material.albedo_color = Color(1.0, 1.0, 1.0, fade)
	sync()

## Removes every burst (round transition); shards and bodies all go.
func clear() -> void:
	for burst in _bursts:
		_dispose_burst(burst)
	_bursts.clear()

func dispose() -> void:
	if _disposed:
		return
	_disposed = true
	clear()
	_shards.clear()
	_pool.clear()

# ---------------------------------------------------------------------------
# Internals
# ---------------------------------------------------------------------------

func _sync_burst(burst: Burst) -> void:
	for chunk in burst.chunks:
		if chunk.gone:
			continue
		if not is_instance_valid(chunk.body):
			chunk.gone = true
			_collapse(chunk)
			continue
		var xf := chunk.body.global_transform
		var p := xf.origin
		# A chunk below the arena or beyond the escape radius can never come
		# back: free the body and collapse the instance so nothing invisible
		# keeps simulating (TS isRunaway).
		if p.y < KILL_PLANE_Y or p.y > ESCAPE_RADIUS or absf(p.x) > ESCAPE_RADIUS or absf(p.z) > ESCAPE_RADIUS:
			chunk.body.free()
			chunk.gone = true
			_collapse(chunk)
			continue
		if chunk.multimesh != null:
			var s := chunk.scale * burst.visual_scale
			chunk.multimesh.set_instance_transform(chunk.index, Transform3D(xf.basis * Basis().scaled(s), p))

func _collapse(chunk: Chunk) -> void:
	if chunk.multimesh == null:
		return
	chunk.multimesh.set_instance_transform(chunk.index, Transform3D(Basis().scaled(Vector3.ZERO), Vector3.ZERO))

func _ensure_budget(additional: int) -> void:
	var total := chunk_count
	while total + additional > _max_chunks and not _bursts.is_empty():
		var oldest: Burst = _bursts.pop_front()
		total -= oldest.chunks.size()
		_dispose_burst(oldest)
		retired_bursts += 1

func _dispose_burst(burst: Burst) -> void:
	for visual in burst.meshes:
		if is_instance_valid(visual):
			visual.free()
	burst.meshes.clear()
	for chunk in burst.chunks:
		if not chunk.gone and is_instance_valid(chunk.body):
			chunk.body.free()
		chunk.gone = true
	burst.chunks.clear()
	_release_material(burst.material)
	burst.material = null

## Reuses a burst material when possible; every clone is a fresh shader.
func _acquire_material() -> StandardMaterial3D:
	if not _pool.is_empty():
		var pooled: StandardMaterial3D = _pool.pop_back()
		pooled.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
		return pooled
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 0.9
	material.metallic = 0.02
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.emission_enabled = true
	material.emission = Color(0.165, 0.082, 0.047)
	material.emission_energy_multiplier = 0.55
	return material

func _release_material(material: StandardMaterial3D) -> void:
	if material == null:
		return
	material.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
	if _pool.size() < MAX_POOLED_MATERIALS:
		_pool.append(material)
	# else: dropped reference — Godot refcounting frees it.

## Small seeded HSL nudge, approximated in HSV (presentation-only).
static func _tint(color: Color, rng: Rng) -> Color:
	var h := fposmod(color.h + rng.range(-0.02, 0.02), 1.0)
	var s := clampf(color.s + rng.range(-0.05, 0.03), 0.0, 1.0)
	var v := clampf(color.v + rng.range(-0.07, 0.06), 0.0, 1.0)
	return Color.from_hsv(h, s, v, 1.0)

static func _is_finite_vec(v: Vector3) -> bool:
	return is_finite(v.x) and is_finite(v.y) and is_finite(v.z)

## Bakes per-face brightness into vertex colours (TS facetedShard): one
## instance colour then tints the whole shard from a single geometry.
func _faceted_shard(verts: Array, faces: Array, normalize: bool, unit_scale: float, family: Vector3, rng: Rng) -> ArrayMesh:
	var positions := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	for face in faces:
		var a: Vector3 = verts[face[0]]
		var b: Vector3 = verts[face[1]]
		var c: Vector3 = verts[face[2]]
		if normalize:
			a = a.normalized()
			b = b.normalized()
			c = c.normalized()
		a = a * unit_scale * family
		b = b * unit_scale * family
		c = c * unit_scale * family
		var normal := (b - a).cross(c - a).normalized()
		var shade := 0.48 + rng.next() * 0.58
		var tint := Color(shade, shade, shade, 1.0)
		for v in [a, b, c]:
			positions.append(v)
			normals.append(normal)
			colors.append(tint)
	var mesh := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

static func _icosa_verts() -> Array:
	var t := 1.6180339887498948
	return [
		Vector3(-1.0, t, 0.0), Vector3(1.0, t, 0.0), Vector3(-1.0, -t, 0.0), Vector3(1.0, -t, 0.0),
		Vector3(0.0, -1.0, t), Vector3(0.0, 1.0, t), Vector3(0.0, -1.0, -t), Vector3(0.0, 1.0, -t),
		Vector3(t, 0.0, -1.0), Vector3(t, 0.0, 1.0), Vector3(-t, 0.0, -1.0), Vector3(-t, 0.0, 1.0),
	]

static func _tetra_verts() -> Array:
	return [
		Vector3(1.0, 1.0, 1.0), Vector3(-1.0, -1.0, 1.0),
		Vector3(-1.0, 1.0, -1.0), Vector3(1.0, -1.0, -1.0),
	]

static func _octa_verts() -> Array:
	return [
		Vector3(1.0, 0.0, 0.0), Vector3(-1.0, 0.0, 0.0), Vector3(0.0, 1.0, 0.0),
		Vector3(0.0, -1.0, 0.0), Vector3(0.0, 0.0, 1.0), Vector3(0.0, 0.0, -1.0),
	]
