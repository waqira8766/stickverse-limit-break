extends SceneTree
## W18 physics_k contract test — headless, no editor/import required.
## Run from godot/:  godot --headless -s scripts/physics_k/ragdoll_test.gd
##
## Covers the binding behaviors of the physics_k module:
##   1. fixed stepping only consumes whole 1/60 slices (≤4 per call, excess dropped)
##   2. debris global caps enforced (~72 high / ~53 low) with old-burst retirement
##   3. ragdoll spawn returns null on a missing bone — the KO rig stays visible
##   4. ragdoll dispose removes every joint/body/mesh

const PhysicsWorldScript := preload("res://scripts/physics_k/physics_world.gd")
const RagdollScript := preload("res://scripts/physics_k/ragdoll.gd")

var _failures := 0
var _count := 0


func _initialize() -> void:
	# In -s mode the root joins the tree on the first frame; wait so
	# get_global_transform() is valid.
	await process_frame
	print("=== physics_k contract tests ===")
	_test_noop_fallback()
	_test_fixed_stepping()
	_test_debris_caps()
	_test_debris_lifetime_and_determinism()
	_test_ragdoll_spawn_and_dispose()
	_test_ragdoll_null_on_missing_bone()
	_test_ragdoll_caps_and_lifetime()
	_test_clear_and_dispose()
	print("RESULT: %d/%d passed" % [_count - _failures, _count])
	quit(1 if _failures > 0 else 0)


func _check(name: String, condition: bool) -> void:
	_count += 1
	if condition:
		print("  ok  ", name)
	else:
		_failures += 1
		print("FAIL  ", name)


func _test_noop_fallback() -> void:
	var world := PhysicsWorldScript.create(null, Rng.new("fallback"), {})
	_check("no-op world when scene root missing", world != null and not world.is_ready)
	world.add_arena_colliders(10.0, 5.0)
	world.step(0.5)
	world.update(0.5)
	world.spawn_debris(Vector3.ZERO, Vector3.ONE)
	var rag := world.spawn_ragdoll(null, [], _make_style(), Vector3.ONE)
	_check("no-op world spawns no ragdoll", rag == null)
	_check("no-op world has no bodies", world.body_count == 0)
	world.clear()
	world.dispose()
	world.dispose()  # double dispose must stay safe
	_check("no-op world survives dispose", true)


func _test_fixed_stepping() -> void:
	var world := PhysicsWorldScript.create(root, Rng.new("step"), {})
	_check("world ready with scene root", world.is_ready)
	world.add_arena_colliders(12.5, 2.6)
	_check("arena shell is 6 static bodies", world.body_count == 6)
	world.step(0.5)  # 30 ticks available → only 4 consumed
	_check("0.5s delta submits at most 4 substeps", world.last_substeps == 4)
	world.step(0.5)
	_check("excess time dropped (no catch-up spiral)", world.last_substeps == 4 and world.total_substeps == 8)
	world.step(1.0 / 60.0)
	_check("exact 1/60 delta submits one substep", world.last_substeps == 1)
	world.step(0.001)
	_check("sub-tick delta submits nothing", world.last_substeps == 0)
	world.step(NAN)
	world.step(-3.0)
	_check("non-finite and negative deltas are safe", world.last_substeps == 0)
	world.dispose()


func _test_debris_caps() -> void:
	var high := PhysicsWorldScript.create(root, Rng.new("debris-high"), {"terrain_detail": 1.0, "particle_scale": 1.0, "shadow_map": 2048, "outlines": true})
	high.add_arena_colliders(12.5, 2.6)
	high.spawn_debris(Vector3(0.0, 1.5, 0.0), Vector3(2.0, 6.0, 0.5))
	_check("high burst within 8..13 shards", high.debris_count >= 8 and high.debris_count <= 13)
	var within_cap := true
	for i in 30:
		high.spawn_debris(Vector3(0.0, 1.5, 0.0), Vector3(2.0, 6.0, 0.5))
		if high.debris_count > 72:
			within_cap = false
	_check("high debris cap enforced (≤72)", within_cap and high.debris_count <= 72)
	_check("old bursts retired under pressure", high.debris_retired_bursts > 0)
	high.dispose()

	var low := PhysicsWorldScript.create(root, Rng.new("debris-low"), {"terrain_detail": 0.45, "particle_scale": 0.38, "shadow_map": 0, "outlines": true})
	low.add_arena_colliders(12.5, 2.6)
	low.spawn_debris(Vector3(0.0, 1.5, 0.0), Vector3(2.0, 6.0, 0.5))
	_check("low burst within 5..9 shards", low.debris_count >= 5 and low.debris_count <= 9)
	var low_within := true
	for i in 30:
		low.spawn_debris(Vector3(0.0, 1.5, 0.0), Vector3(2.0, 6.0, 0.5))
		if low.debris_count > 53:
			low_within = false
	_check("low debris cap enforced (≤53)", low_within and low.debris_count <= 53)
	low.dispose()


func _test_debris_lifetime_and_determinism() -> void:
	var a := PhysicsWorldScript.create(root, Rng.new("same-seed"), {})
	var b := PhysicsWorldScript.create(root, Rng.new("same-seed"), {})
	a.spawn_debris(Vector3(0.0, 1.5, 0.0), Vector3(1.0, 4.0, 0.0))
	b.spawn_debris(Vector3(0.0, 1.5, 0.0), Vector3(1.0, 4.0, 0.0))
	_check("debris counts deterministic per seed", a.debris_count == b.debris_count)
	_check("burst alive before lifetime", a.debris_count > 0)
	for i in 82:
		a.update(0.1)  # 8.2 s > 8 s lifetime (update clamps dt to 0.1)
	_check("debris auto-removed after 8 s", a.debris_count == 0)
	a.dispose()
	b.dispose()


func _test_ragdoll_spawn_and_dispose() -> void:
	var world := PhysicsWorldScript.create(root, Rng.new("ragdoll"), {})
	world.add_arena_colliders(12.5, 2.6)
	var handle := world.spawn_ragdoll(_make_skeleton(true), [], _make_style(), Vector3(2.4, 1.6, 0.3))
	_check("ragdoll spawns from complete skeleton", handle != null)
	if handle != null:
		_check("handle active with 12 parts and 11 joints", handle.active and handle.part_count == 12 and handle.joint_count == 11)
		_check("handle root is a Node3D", handle.root != null and handle.root is Node3D)
		_check("world tracks the ragdoll", world.ragdoll_count == 1 and world.body_count == 6 + 12)
		handle.dispose()
		_check("dispose deactivates handle", not handle.active)
		_check("dispose removes all ragdoll bodies", world.ragdoll_count == 0 and world.body_count == 6)
	world.dispose()


func _test_ragdoll_null_on_missing_bone() -> void:
	var world := PhysicsWorldScript.create(root, Rng.new("ragdoll-missing"), {})
	world.add_arena_colliders(12.5, 2.6)
	var complete := _make_skeleton(true)
	var missing := _make_skeleton(false)  # skeleton without foot_l / foot_r
	var names := _bone_name_array()

	_check("explicit bone mapping spawns", world.spawn_ragdoll(complete, names, _make_style(), Vector3(1.0, 1.0, 0.0)) != null)
	# The corrected KO/ragdoll rule: null means NO ragdoll exists, so the
	# fighter rig must stay visible instead of being hidden.
	_check("missing bone returns null (rig stays visible)", world.spawn_ragdoll(missing, names, _make_style(), Vector3(1.0, 1.0, 0.0)) == null)
	_check("failed spawns are not tracked", world.ragdoll_count == 1)
	var direct: RagdollScript = RagdollScript.spawn(missing, [], _make_style(), Vector3(1.0, 1.0, 0.0))
	_check("Ragdoll.spawn null on missing bone (direct)", direct == null)
	var bogus := names.duplicate()
	bogus[0] = "not_a_bone"
	_check("unknown bone name returns null", world.spawn_ragdoll(complete, bogus, _make_style(), Vector3(1.0, 1.0, 0.0)) == null)
	_check("short bone array returns null", world.spawn_ragdoll(complete, ["hips"], _make_style(), Vector3(1.0, 1.0, 0.0)) == null)
	world.dispose()


func _test_ragdoll_caps_and_lifetime() -> void:
	var high := PhysicsWorldScript.create(root, Rng.new("cap-high"), {"terrain_detail": 1.0, "particle_scale": 1.0})
	high.add_arena_colliders(12.5, 2.6)
	var skeleton := _make_skeleton(true)
	for i in 3:
		if high.spawn_ragdoll(skeleton, [], _make_style(), Vector3(1.0, 1.0, 0.0)) == null:
			break
	_check("high quality caps ragdolls at 2", high.ragdoll_count == 2)
	for i in 62:
		high.update(0.1)  # 6.2 s > 6 s lifetime
	_check("ragdolls auto-removed after 6 s", high.ragdoll_count == 0)
	high.dispose()

	var low := PhysicsWorldScript.create(root, Rng.new("cap-low"), {"terrain_detail": 0.45, "particle_scale": 0.38})
	low.add_arena_colliders(12.5, 2.6)
	for i in 2:
		low.spawn_ragdoll(skeleton, [], _make_style(), Vector3(1.0, 1.0, 0.0))
	_check("low quality caps ragdolls at 1", low.ragdoll_count == 1)
	low.dispose()


func _test_clear_and_dispose() -> void:
	var world := PhysicsWorldScript.create(root, Rng.new("clear"), {})
	world.add_arena_colliders(12.5, 2.6)
	world.spawn_debris(Vector3(0.0, 1.5, 0.0), Vector3(1.0, 4.0, 0.0))
	world.spawn_ragdoll(_make_skeleton(true), [], _make_style(), Vector3(1.0, 1.0, 0.0))
	_check("effects tracked before clear", world.debris_count > 0 and world.ragdoll_count == 1)
	world.clear()
	_check("clear removes debris and ragdolls", world.debris_count == 0 and world.ragdoll_count == 0)
	_check("clear keeps arena colliders", world.body_count == 6)
	world.step(0.5)
	_check("clear resets the step accumulator", world.last_substeps == 4)
	world.dispose()
	_check("dispose tears down the arena", world.body_count == 0 and not world.is_ready)
	world.spawn_debris(Vector3.ZERO, Vector3.ONE)
	world.step(0.5)
	_check("post-dispose calls are no-ops", world.last_substeps == 0)


# --- fixtures ----------------------------------------------------------------

## Style palette mirroring the fighter JSON schema (snake_case keys).
func _make_style() -> Dictionary:
	return {
		"id": "goku", "skin": "#f3c9a5", "skin_shadow": "#d9a06b", "hair": "#231a10",
		"hair_shadow": "#160f08", "primary": "#1a56db", "secondary": "#f59e0b",
		"accent": "#fbbf24", "trim": "#e8e2d8", "boots": "#2a2a35", "eye": "#7dd87d",
		"aura": "#ffcf5c", "energy": "#ffcf5c", "hair_type": "spiky", "outfit": "gi",
		"scale": 1.0,
	}

## Skeleton using the Godot rig contract bone names (TS BONE_SPECS positions).
## With `complete == false` the foot bones are omitted.
func _make_skeleton(complete: bool) -> Skeleton3D:
	var skeleton := Skeleton3D.new()
	root.add_child(skeleton)
	skeleton.clear_bones()
	var defs := [
		["hips", "", Vector3(0.0, 0.94, 0.0)],
		["spine", "hips", Vector3(0.0, 0.15, 0.0)],
		["chest", "spine", Vector3(0.0, 0.18, 0.0)],
		["neck", "chest", Vector3(0.0, 0.265, 0.0)],
		["head", "neck", Vector3(0.0, 0.095, 0.0)],
		["shoulder_l", "chest", Vector3(0.205, 0.22, 0.0)],
		["upperarm_l", "shoulder_l", Vector3(0.07, 0.0, 0.0)],
		["lowerarm_l", "upperarm_l", Vector3(0.0, -0.315, 0.0)],
		["hand_l", "lowerarm_l", Vector3(0.0, -0.3, 0.0)],
		["shoulder_r", "chest", Vector3(-0.205, 0.22, 0.0)],
		["upperarm_r", "shoulder_r", Vector3(-0.07, 0.0, 0.0)],
		["lowerarm_r", "upperarm_r", Vector3(0.0, -0.315, 0.0)],
		["hand_r", "lowerarm_r", Vector3(0.0, -0.3, 0.0)],
		["thigh_l", "hips", Vector3(0.115, -0.05, 0.0)],
		["shin_l", "thigh_l", Vector3(0.0, -0.43, 0.0)],
		["foot_l", "shin_l", Vector3(0.0, -0.415, 0.0)],
		["thigh_r", "hips", Vector3(-0.115, -0.05, 0.0)],
		["shin_r", "thigh_r", Vector3(0.0, -0.43, 0.0)],
		["foot_r", "shin_r", Vector3(0.0, -0.415, 0.0)],
		# Extra secondary-motion bone: proves non-required bones are ignored.
		["hair_1", "head", Vector3(0.0, 0.12, -0.07)],
	]
	var index := {}
	for def in defs:
		var bone_name := str(def[0])
		if not complete and (bone_name == "foot_l" or bone_name == "foot_r"):
			continue
		skeleton.add_bone(bone_name)
		index[bone_name] = skeleton.get_bone_count() - 1
	for def in defs:
		var bone_name := str(def[0])
		if not index.has(bone_name):
			continue
		var parent_name := str(def[1])
		var parent_idx := int(index[parent_name]) if index.has(parent_name) else -1
		skeleton.set_bone_parent(int(index[bone_name]), parent_idx)
		var pos: Vector3 = def[2]
		skeleton.set_bone_pose_position(int(index[bone_name]), pos)
	return skeleton

## Explicit bone mapping parallel to Ragdoll.ROLE_ORDER.
func _bone_name_array() -> Array:
	return [
		"hips", "spine", "chest", "neck", "head",
		"upperarm_l", "upperarm_r", "lowerarm_l", "lowerarm_r",
		"hand_l", "hand_r", "thigh_l", "thigh_r", "shin_l", "shin_r",
		"foot_l", "foot_r",
	]
