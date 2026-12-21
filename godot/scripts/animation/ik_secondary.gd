class_name IkSecondary
extends RefCounted
## Grounded leg IK, verlet cloth/hair chains and weapon sway — the secondary
## motion layer that runs after FighterAnimator has written its bone rotations.
##
## The combat plane is flat (arena floor y=0), so foot placement is analytic:
## no physics raycast, no state reads. Everything here is presentation-only and
## advances on integer ticks, never on a frame delta or wall clock.

const HAIR_CHAIN_BONES := ["hairBack", "hairL", "hairR", "bandTail"]
const SASH_CHAIN_BONES := ["sash", "coatL"]


# ---------------------------------------------------------------------------
# Analytic two-bone IK
# ---------------------------------------------------------------------------

## Solve a two-bone chain (thigh->shin, upperarm->lowerarm, ...) analytically.
## `pole` is a world-space hint the joint bends toward. Returns
## {joint, end, reachable, distance, max_reach, bend}.
static func solve_two_bone(root: Vector3, target: Vector3, len_a: float, len_b: float, pole: Vector3) -> Dictionary:
	var delta := target - root
	var distance := delta.length()
	var max_reach := maxf(0.0001, len_a + len_b)
	var min_reach := absf(len_a - len_b)
	var reachable := distance <= max_reach + 0.00001 and distance >= min_reach - 0.00001
	var clamped := clampf(distance, min_reach + 0.0001, max_reach)
	var direction := delta.normalized() if distance > 0.00001 else Vector3.DOWN

	# Distance from root to the joint's projection on the root->target axis.
	var along := (len_a * len_a - len_b * len_b + clamped * clamped) / (2.0 * clamped)
	var height := sqrt(maxf(0.0, len_a * len_a - along * along))
	var axis_point := root + direction * along

	# Perpendicular bend direction from the pole hint.
	var pole_offset := pole - root
	var perpendicular := pole_offset - direction * pole_offset.dot(direction)
	if perpendicular.length_squared() < 0.000001:
		perpendicular = direction.cross(Vector3.RIGHT)
		if perpendicular.length_squared() < 0.000001:
			perpendicular = direction.cross(Vector3.FORWARD)
	perpendicular = perpendicular.normalized()

	var joint := axis_point + perpendicular * height
	var end := root + direction * clamped
	var upper := (root - joint).normalized()
	var lower := (end - joint).normalized()
	# Interior angle is PI for a straight limb, so bend = PI - interior.
	var bend := PI - acos(clampf(upper.dot(lower), -1.0, 1.0))
	return {
		"joint": joint,
		"end": end,
		"reachable": reachable,
		"distance": distance,
		"max_reach": max_reach,
		"bend": bend,
	}


# ---------------------------------------------------------------------------
# Rig binding
# ---------------------------------------------------------------------------

var _skeleton: Skeleton3D = null
var _bone_map: Array = []     # pose bone index -> skeleton bone index (-1)
var _legs: Dictionary = {}    # "L"/"R" -> {thigh:int, shin:int, foot:int, len_a:float, len_b:float}
var _chains: Dictionary = {}  # chain name -> VerletChain
var _sway_angle: float = 0.0
var _sway_velocity: float = 0.0


class VerletChain:
	var root: Vector3 = Vector3.ZERO
	var points: PackedVector3Array = PackedVector3Array()
	var previous: PackedVector3Array = PackedVector3Array()
	var segment: float = 0.12
	var gravity: float = -9.0
	var damping: float = 0.86

	func _init(root_position: Vector3, count: int, segment_length: float) -> void:
		root = root_position
		segment = segment_length
		for i in count:
			points.append(root_position + Vector3(0.0, -segment_length * float(i), 0.0))
			previous.append(points[i])

	## Advance one fixed step. `drift` is the world-space motion of the anchor
	## this tick (velocity * dt), which is what makes cloth trail movement.
	func step_ticks(ticks: int, anchor: Vector3, drift: Vector3) -> void:
		var dt := float(ticks) / 60.0
		if dt <= 0.0:
			return
		root = anchor
		points[0] = anchor
		previous[0] = anchor
		var gravity_step := Vector3(0.0, gravity * dt * dt, 0.0)
		for i in range(1, points.size()):
			var current := points[i]
			var velocity := (current - previous[i]) * damping - drift
			previous[i] = current
			points[i] = current + velocity + gravity_step
		# Two relaxation passes keep segment lengths stiff without a solver.
		for _pass in 2:
			points[0] = anchor
			for i in range(1, points.size()):
				var dir := points[i] - points[i - 1]
				var length := dir.length()
				if length <= 0.00001:
					dir = Vector3.DOWN
					length = 0.00001
				points[i] = points[i - 1] + dir * (segment / length)

	func directions() -> Array:
		var out := []
		for i in range(1, points.size()):
			out.append((points[i] - points[i - 1]).normalized())
		return out


func attach(rig: Dictionary) -> void:
	_skeleton = rig.get("skeleton", null) as Skeleton3D
	var bones: Dictionary = rig.get("bones", {}) if rig.get("bones") is Dictionary else {}
	_bone_map.clear()
	_bone_map.resize(PoseLibrary.BONE_NAMES.size())
	for i in PoseLibrary.BONE_NAMES.size():
		var rig_name := String(PoseLibrary.RIG_BONE.get(PoseLibrary.BONE_NAMES[i], ""))
		var idx := -1
		if rig_name != "":
			if bones.has(rig_name):
				idx = int(bones[rig_name])
			elif _skeleton != null:
				idx = _skeleton.find_bone(rig_name)
		_bone_map[i] = idx
	_legs.clear()
	for side in ["L", "R"]:
		var thigh := _bone_index("thigh%s" % side)
		var shin := _bone_index("shin%s" % side)
		var foot := _bone_index("foot%s" % side)
		if thigh < 0 or shin < 0:
			continue
		_legs[side] = {
			"thigh": thigh,
			"shin": shin,
			"foot": foot,
			"len_a": _bone_length(thigh),
			"len_b": _bone_length(shin),
		}
	_chains.clear()


func _bone_index(pose_bone: String) -> int:
	var i := PoseLibrary.BONE_NAMES.find(pose_bone)
	if i < 0 or i >= _bone_map.size():
		return -1
	return int(_bone_map[i])


func _bone_length(idx: int) -> float:
	if _skeleton == null:
		return 0.4
	for child in _skeleton.get_bone_count():
		if _skeleton.get_bone_parent(child) == idx:
			return maxf(0.02, _skeleton.get_bone_rest(child).origin.length())
	return 0.4


# ---------------------------------------------------------------------------
# Leg planting
# ---------------------------------------------------------------------------

## Plant both feet on the ground plane. `hips_world` is the hip joint position;
## `stride` offsets one foot forward and the other back (walk/run phasing).
## Returns the two solve results for debugging.
func plant_feet(hips_world: Vector3, stride: float = 0.0, ground_y: float = 0.0) -> Dictionary:
	var results := {}
	if _skeleton == null:
		return results
	for side in ["L", "R"]:
		if not _legs.has(side):
			continue
		var leg: Dictionary = _legs[side]
		var sign_x := 1.0 if side == "L" else -1.0
		var hip := hips_world + Vector3(sign_x * 0.12, 0.0, 0.0)
		var target := Vector3(hips_world.x + sign_x * 0.16 + stride * sign_x * 0.5, ground_y + 0.08, hips_world.z)
		var solved := solve_two_bone(hip, target, float(leg["len_a"]), float(leg["len_b"]), Vector3(0.0, 0.0, 1.0))
		results[side] = solved
		_aim_bone(int(leg["thigh"]), (solved["joint"] as Vector3) - hip)
		_aim_bone(int(leg["shin"]), (solved["end"] as Vector3) - (solved["joint"] as Vector3))
		if int(leg["foot"]) >= 0:
			_aim_bone(int(leg["foot"]), Vector3.FORWARD)
	return results


# ---------------------------------------------------------------------------
# Verlet chains
# ---------------------------------------------------------------------------

## Build the hair (4 segments) and sash (2 segments) chains. Anchor is resolved
## from the head/hips bone each update, so callers only pass the drift.
func build_chains(head_world: Vector3, hips_world: Vector3) -> void:
	_chains["hair"] = VerletChain.new(head_world + Vector3(0.0, 0.08, -0.06), 4, 0.11)
	_chains["sash"] = VerletChain.new(hips_world + Vector3(0.0, 0.06, -0.08), 2, 0.16)


func step_chains(ticks: int, head_world: Vector3, hips_world: Vector3, drift: Vector3) -> void:
	if _chains.is_empty():
		build_chains(head_world, hips_world)
	(_chains["hair"] as VerletChain).step_ticks(ticks, head_world + Vector3(0.0, 0.08, -0.06), drift)
	(_chains["sash"] as VerletChain).step_ticks(ticks, hips_world + Vector3(0.0, 0.06, -0.08), drift * 0.6)


## Aim the rig's hair_1..4 / sash_1..2 bones along the simulated chains.
func apply_chains() -> void:
	if _skeleton == null or _chains.is_empty():
		return
	var hair_dirs: Array = (_chains["hair"] as VerletChain).directions()
	var sash_dirs: Array = (_chains["sash"] as VerletChain).directions()
	for i in mini(hair_dirs.size(), 4):
		var idx := _skeleton.find_bone("hair_%d" % (i + 1))
		if idx >= 0:
			_aim_bone(idx, hair_dirs[i] as Vector3)
	for i in mini(sash_dirs.size(), 2):
		var idx := _skeleton.find_bone("sash_%d" % (i + 1))
		if idx >= 0:
			_aim_bone(idx, sash_dirs[i] as Vector3)


func chain_points(which: String) -> PackedVector3Array:
	if not _chains.has(which):
		return PackedVector3Array()
	return (_chains[which] as VerletChain).points


# ---------------------------------------------------------------------------
# Weapon sway
# ---------------------------------------------------------------------------

## Damped spring: the weapon lags acceleration, then settles. Returns the angle.
func step_weapon_sway(ticks: int, speed: float, vy: float, stiffness: float = 42.0, damping: float = 9.0) -> float:
	var dt := float(ticks) / 60.0
	if dt <= 0.0:
		return _sway_angle
	var target := clampf(-speed * 0.06 - vy * 0.015, -0.55, 0.55)
	var accel := (target - _sway_angle) * stiffness - _sway_velocity * damping
	_sway_velocity += accel * dt
	_sway_angle += _sway_velocity * dt
	_sway_angle = clampf(_sway_angle, -0.8, 0.8)
	return _sway_angle


func weapon_angle() -> float:
	return _sway_angle


func apply_weapon_sway(side: String = "R") -> void:
	if _skeleton == null:
		return
	var idx := _skeleton.find_bone("weapon_%s" % side.to_lower())
	if idx >= 0:
		_aim_bone(idx, Vector3(0.0, -1.0, 0.0).rotated(Vector3.RIGHT, _sway_angle))


# ---------------------------------------------------------------------------
# Bone aiming helper
# ---------------------------------------------------------------------------

## Rotate `bone_idx` so its +Y (Godot's bone axis) points along `world_dir`,
## expressed in the parent's posed space. Never mutates rest transforms.
func _aim_bone(bone_idx: int, world_dir: Vector3) -> void:
	if _skeleton == null or bone_idx < 0 or bone_idx >= _skeleton.get_bone_count():
		return
	if world_dir.length_squared() < 0.000001:
		return
	var y := world_dir.normalized()
	var reference := Vector3.UP if absf(y.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var x := reference.cross(y)
	if x.length_squared() < 0.000001:
		x = Vector3.FORWARD.cross(y)
	x = x.normalized()
	var z := x.cross(y).normalized()
	var world_basis := Basis(x, y, z)
	var parent_idx := _skeleton.get_bone_parent(bone_idx)
	var parent_basis := Basis()
	if parent_idx >= 0:
		parent_basis = _skeleton.get_bone_global_pose(parent_idx).basis
	var local := parent_basis.inverse() * world_basis
	_skeleton.set_bone_pose_rotation(bone_idx, local.get_rotation_quaternion())
