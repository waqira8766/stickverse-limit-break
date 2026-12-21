class_name PhysicsWorld
extends Node3D
## Cosmetic physics world — port of src/physics/PhysicsWorld.ts plus the arena
## and lifecycle half of JoltAdapter.ts.
##
## Godot 4.8 runs Jolt Physics natively, so this Node3D *is* the adapter: the
## arena shell, lantern debris and KO ragdolls are plain Godot bodies parented
## under this node. Physics stays downstream of combat — positions, hitboxes
## and frame data are authored elsewhere and are never read back from physics,
## so this world cannot desync the deterministic 60 Hz simulation.
##
## The node must remain untransformed at the scene origin (ragdoll/debris
## effects are captured and authored in world space).
##
## KO/ragdoll contract (corrected TS behavior): spawn_ragdoll() returns null
## when no ragdoll can spawn — the caller keeps the fighter rig VISIBLE then;
## the rig hides ONLY when a ragdoll actually spawns and is restored when
## leaving the ko state.

## Fixed step length; identical to SimConst.FIXED_DT (kept local so the module
## is self-contained before the global class cache refreshes).
const FIXED_DT := 1.0 / 60.0
## Cap the catch-up work per call; a stalled frame drops excess time instead
## of spiralling (TS MAX_STEPS_PER_CALL).
const MAX_STEPS_PER_CALL := 4
const DEFAULT_SEED := 0x5eed9a12

## Collision layers shared with DebrisSystem and Ragdoll.
const LAYER_ARENA := 1
const LAYER_DEBRIS := 2
const LAYER_RAGDOLL := 4
const MASK_WORLD := 7

## Anime-tuned gravity (TS JoltAdapter GRAVITY = −24 m/s²), applied per body
## as a gravity_scale so the project gravity setting stays orchestrator-owned.
const GRAVITY := 24.0
const ARENA_WALL_HEIGHT := 8.4
const ARENA_THICKNESS := 1.0

const RagdollScript := preload("res://scripts/physics_k/ragdoll.gd")
const DebrisScript := preload("res://scripts/physics_k/debris_system.gd")

## False only when created without a usable scene root; every effect method
## is then a safe no-op (TS ready === false fallback).
var is_ready := false
## Number of 1/60 slices consumed by the last step() call (tests/debug).
var last_substeps := 0
## Total 1/60 slices ever submitted (tests/debug).
var total_substeps := 0

var debris_count: int:
	get:
		return _debris.chunk_count if _debris != null else 0
var debris_retired_bursts: int:
	get:
		return _debris.retired_bursts if _debris != null else 0
var ragdoll_count: int:
	get:
		return _ragdolls.size()
## Live bodies: arena shell + debris chunks + ragdoll parts (TS bodyCount).
var body_count: int:
	get:
		if not is_ready:
			return 0
		var total := _arena_bodies.size()
		if _debris != null:
			total += _debris.body_count
		for ragdoll in _ragdolls:
			total += ragdoll.part_count
		return total

var _rng: Rng = null
var _debris: DebrisScript = null
var _ragdolls: Array[RagdollScript] = []
var _arena_bodies: Array[StaticBody3D] = []
var _accumulator := 0.0
var _disposed := false
var _gravity_scale := 1.0
var _max_ragdolls := 2
var _cast_shadows := true
var _outlines := true

## Factory (TS PhysicsWorld.create). Never fails: without a usable scene root
## the returned instance has is_ready === false and every method is a no-op.
## `rng` should be a dedicated stream — deriving from it advances it by one
## uint (the TS port peeked state instead; Rng exposes no state getter).
static func create(scene_root: Node, rng: Rng = null, quality: Dictionary = {}) -> PhysicsWorld:
	var world := PhysicsWorld.new()
	world._setup(scene_root, rng, quality)
	return world

## Rebuilds the static floor (top exactly y = 0), four invisible walls and a
## ceiling around the requested half extents. Calling again rebuilds the shell.
## No meshes are created — the arena draws its own stage.
func add_arena_colliders(half_x: float, half_z: float) -> void:
	if not is_ready:
		return
	if not (is_finite(half_x) and is_finite(half_z)):
		return
	for body in _arena_bodies:
		if is_instance_valid(body):
			body.free()
	_arena_bodies.clear()
	var hx := maxf(1.0, absf(half_x))
	var hz := maxf(1.0, absf(half_z))
	var height := ARENA_WALL_HEIGHT
	var t := ARENA_THICKNESS
	# Floor top surface sits exactly at y = 0 to match ARENA.FLOOR_Y. The
	# shell is deliberately thick so fast debris/ragdoll parts cannot tunnel.
	_arena_box(Vector3(hx * 2.0, t * 2.0, hz * 2.0), Vector3(0.0, -t, 0.0), 0.92)
	_arena_box(Vector3(t * 2.0, height, (hz + t) * 2.0), Vector3(hx + t, height * 0.5, 0.0), 0.35)
	_arena_box(Vector3(t * 2.0, height, (hz + t) * 2.0), Vector3(-(hx + t), height * 0.5, 0.0), 0.35)
	_arena_box(Vector3((hx + t) * 2.0, height, t * 2.0), Vector3(0.0, height * 0.5, hz + t), 0.35)
	_arena_box(Vector3((hx + t) * 2.0, height, t * 2.0), Vector3(0.0, height * 0.5, -(hz + t)), 0.35)
	_arena_box(Vector3((hx + t) * 2.0, t, (hz + t) * 2.0), Vector3(0.0, height + t, 0.0), 0.2)

## Spawns one short burst of stone/coral/dark shards (delegates to DebrisSystem).
## `impulse` is gameplay-scale, roughly 0..12; spread/spin are added internally.
func spawn_debris(position: Vector3, impulse: Vector3, palette: Array = []) -> void:
	if _disposed or not is_ready or _debris == null:
		return
	if not (_is_finite_vec(position) and _is_finite_vec(impulse)):
		return
	_debris.spawn_burst(position, impulse, palette, _rng.derive(Rng.hash_text("debris")))

## Captures the skeleton's current pose into a dynamic ragdoll. Returns null
## when the skeleton is missing a required bone — the caller must keep the
## fighter rig visible in that case (KO/ragdoll rule). Retires the oldest
## ragdoll when the active cap (2, or 1 at low quality) is exceeded.
func spawn_ragdoll(skeleton: Skeleton3D, bone_names: Array, style: Dictionary, impulse: Vector3) -> RagdollScript:
	if _disposed or not is_ready:
		return null
	if skeleton == null or not is_instance_valid(skeleton):
		return null
	if style.is_empty() or not _is_finite_vec(impulse):
		return null
	var safety := 0
	while _ragdolls.size() >= _max_ragdolls and safety < 16:
		var before := _ragdolls.size()
		_ragdolls[0].dispose()
		if _ragdolls.size() >= before:
			_ragdolls.remove_at(0)
		safety += 1

	var ragdoll := RagdollScript.spawn(
		skeleton, bone_names, style, impulse,
		_rng.derive(Rng.hash_text("ragdoll")),
		_cast_shadows, _outlines, _gravity_scale, LAYER_RAGDOLL, MASK_WORLD)
	if ragdoll == null:
		return null
	ragdoll.on_dispose = Callable(self, "_forget_ragdoll")
	_ragdolls.append(ragdoll)
	add_child(ragdoll.root)
	ragdoll.activate()  # pin joints + KO impulse, now that bodies are live
	return ragdoll

## Advances the fixed-step accumulator by whole 1/60 slices (max 4 per call,
## excess dropped — TS PhysicsWorld.step). Godot's Jolt server integrates the
## bodies on its own 60 Hz tick, so each consumed slice refreshes presentation
## sync; the accumulator still guarantees the pacing contract and prevents
## unbounded catch-up. Also syncs transforms so presentation stays correct
## even without calling update().
func step(dt: float) -> void:
	last_substeps = 0
	if not is_ready or _disposed:
		return
	var delta := 0.0
	if is_finite(dt):
		delta = clampf(dt, 0.0, 0.25)
	if delta <= 0.0:
		_sync_all()
		return
	_accumulator += delta
	var steps := 0
	while _accumulator + 1e-8 >= FIXED_DT and steps < MAX_STEPS_PER_CALL:
		_substep()
		_accumulator -= FIXED_DT
		steps += 1
	# Drop excess time after a long stall rather than running a catch-up spiral.
	if steps >= MAX_STEPS_PER_CALL and _accumulator >= FIXED_DT:
		_accumulator = 0.0
	last_substeps = steps
	total_substeps += steps
	if steps == 0:
		_sync_all()

## Presentation tick: ages debris/ragdolls, drives fade-out and removes
## expired effects. Physics itself is not stepped here; call step() for that.
func update(dt: float) -> void:
	if not is_ready or _disposed:
		return
	var delta := 0.0
	if is_finite(dt):
		delta = clampf(dt, 0.0, 0.1)
	if delta <= 0.0:
		_sync_all()
		return
	if _debris != null:
		_debris.tick(delta)
	for ragdoll in _ragdolls.duplicate():
		ragdoll.tick(delta)
	_sync_all()

## Removes debris and ragdolls (round transition); arena colliders stay.
func clear() -> void:
	if _disposed:
		return
	_clear_effects()

## Destroys every body, joint, mesh and this node itself.
func dispose() -> void:
	if _disposed:
		return
	_disposed = true
	is_ready = false
	_clear_effects()
	if _debris != null:
		_debris.dispose()
		_debris = null
	for body in _arena_bodies:
		if is_instance_valid(body):
			body.free()
	_arena_bodies.clear()
	# The empty node shell is left to its owner; queue_free covers the normal
	# in-tree case (freed at frame end, so repeated dispose() calls on a
	# still-valid instance hit the _disposed guard instead of a freed object).
	if is_inside_tree():
		queue_free()

# ---------------------------------------------------------------------------
# Internals
# ---------------------------------------------------------------------------

func _setup(scene_root: Node, rng: Rng, quality: Dictionary) -> void:
	# Derive a dedicated presentation stream (TS hashes the caller's state;
	# Rng has no state getter, so derive() — one uint — is the closest port).
	if rng != null and is_instance_valid(rng):
		_rng = rng.derive(Rng.hash_text("physics-v1"))
	else:
		_rng = Rng.new(DEFAULT_SEED)

	var terrain := clampf(_quality(quality, "terrain_detail", 1.0), 0.3, 1.3)
	var particles := clampf(_quality(quality, "particle_scale", 1.0), 0.3, 1.5)
	var shadow_map := int(_quality(quality, "shadow_map", 2048.0))
	_outlines = _quality_flag(quality, "outlines", true)
	_cast_shadows = shadow_map > 0
	_max_ragdolls = 1 if terrain <= 0.5 else 2
	_gravity_scale = _gravity_scale_for_project()
	name = "physics-world"

	if scene_root != null and is_instance_valid(scene_root) and scene_root is Node:
		scene_root.add_child(self)
		var max_chunks := int(round(38.0 + 34.0 * terrain))
		var min_per_burst := maxi(4, int(round(4.0 + 4.0 * particles)))
		var max_per_burst := mini(max_chunks, maxi(6, int(round(7.0 + 6.0 * particles))))
		_debris = DebrisScript.new()
		add_child(_debris)
		_debris.configure(_cast_shadows, max_chunks, min_per_burst, max_per_burst, LAYER_DEBRIS, MASK_WORLD, _gravity_scale)
		is_ready = true
	else:
		# Safe no-op world: the game keeps running without cosmetic physics.
		push_warning("[physics] No scene root; cosmetic physics disabled (no-op world).")

func _clear_effects() -> void:
	if _debris != null:
		_debris.clear()
	for ragdoll in _ragdolls.duplicate():
		ragdoll.dispose()
	_ragdolls.clear()
	_accumulator = 0.0

## One consumed 1/60 slice: the engine has advanced physics by exactly one
## tick, so refresh the presentation transforms (TS ran adapter.step + sync).
func _substep() -> void:
	_sync_all()

func _sync_all() -> void:
	if _debris != null:
		_debris.sync()
	for ragdoll in _ragdolls:
		ragdoll.sync()

func _forget_ragdoll(ragdoll: RagdollScript) -> void:
	_ragdolls.erase(ragdoll)

func _arena_box(size: Vector3, position: Vector3, friction: float) -> void:
	if not (_is_finite_vec(size) and _is_finite_vec(position)):
		return
	var body := StaticBody3D.new()
	body.name = "arena-shell"
	body.collision_layer = LAYER_ARENA
	body.collision_mask = MASK_WORLD
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	collider.shape = box
	body.add_child(collider)
	var material := PhysicsMaterial.new()
	material.friction = friction
	material.bounce = 0.0
	body.physics_material_override = material
	body.position = position
	add_child(body)
	_arena_bodies.append(body)

func _gravity_scale_for_project() -> float:
	var project_gravity := 9.8
	if ProjectSettings.has_setting("physics/3d/default_gravity"):
		project_gravity = absf(float(ProjectSettings.get_setting("physics/3d/default_gravity")))
	return GRAVITY / maxf(0.1, project_gravity)

## Quality lookup accepting snake_case and camelCase keys (both presets in the
## wild use either spelling).
func _quality(quality: Dictionary, key: String, fallback: float) -> float:
	if quality.has(key):
		return float(quality[key])
	var camel := _camel(key)
	if quality.has(camel):
		return float(quality[camel])
	return fallback

func _quality_flag(quality: Dictionary, key: String, fallback: bool) -> bool:
	if quality.has(key):
		return bool(quality[key])
	var camel := _camel(key)
	if quality.has(camel):
		return bool(quality[camel])
	return fallback

static func _camel(key: String) -> String:
	var parts := key.split("_")
	var out := ""
	for i in parts.size():
		var part: String = parts[i]
		out += part if i == 0 else part.capitalize()
	return out

static func _is_finite_vec(v: Vector3) -> bool:
	return is_finite(v.x) and is_finite(v.y) and is_finite(v.z)
