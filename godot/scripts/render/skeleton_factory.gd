class_name SkeletonFactory
extends RefCounted
## Builds the contract humanoid skeleton (CONTRACTS.md bone names, 27 bones).
##
## Frame convention (matches the TS rig so ported pose data keeps its meaning):
##   * bone rest ROTATIONS are identity, i.e. local axes are world-aligned
##     (Godot Y-up, character faces +Z like the browser build);
##   * rest translations carry the anatomy: joint positions, not joint angles;
##   * hinge joints rotate about local X — arms flex NEGATIVE X (hand travels
##     forward, elbow points back), knees flex POSITIVE X (heel travels back,
##     knee points forward). Euler poses use XYZ degrees, same as
##     src/animation/Pose.ts, via apply_pose_degrees().
##
## Proportions (scale 1): total ~1.84 m, hip joint 0.90 (≈48.5 % of height),
## fingertips at mid-thigh, chest broader than waist, shoulder spread 0.212,
## hip sockets 0.105. Bulk widens the torso/limb radii and the shoulder spread
## without changing the height; every joint stays on the limb chain so rotation
## pivots where an anatomy diagram would put them.

const CONTRACT_BONE_COUNT := 27

## Contract order: axis chain, then arm pair, leg pair, secondary chains.
const BONE_NAMES = [
	&"hips", &"spine", &"chest", &"neck", &"head",
	&"shoulder_l", &"shoulder_r",
	&"upperarm_l", &"upperarm_r",
	&"lowerarm_l", &"lowerarm_r",
	&"hand_l", &"hand_r",
	&"thigh_l", &"thigh_r",
	&"shin_l", &"shin_r",
	&"foot_l", &"foot_r",
	&"hair_1", &"hair_2", &"hair_3", &"hair_4",
	&"sash_1", &"sash_2",
	&"weapon_l", &"weapon_r",
]

const BONE_PARENTS = {
	&"hips": &"",
	&"spine": &"hips",
	&"chest": &"spine",
	&"neck": &"chest",
	&"head": &"neck",
	&"shoulder_l": &"chest",
	&"shoulder_r": &"chest",
	&"upperarm_l": &"shoulder_l",
	&"upperarm_r": &"shoulder_r",
	&"lowerarm_l": &"upperarm_l",
	&"lowerarm_r": &"upperarm_r",
	&"hand_l": &"lowerarm_l",
	&"hand_r": &"lowerarm_r",
	&"thigh_l": &"hips",
	&"thigh_r": &"hips",
	&"shin_l": &"thigh_l",
	&"shin_r": &"thigh_r",
	&"foot_l": &"shin_l",
	&"foot_r": &"shin_r",
	&"hair_1": &"head",
	&"hair_2": &"hair_1",
	&"hair_3": &"head",
	&"hair_4": &"head",
	&"sash_1": &"hips",
	&"sash_2": &"sash_1",
	&"weapon_l": &"hand_l",
	&"weapon_r": &"hand_r",
}

const HEAD_CROWN := 0.25  # head joint → top of skull, before hair
const HIP_HEIGHT := 0.90

static var _index_cache: Dictionary = {}


static func index_of(bone_name: StringName) -> int:
	if _index_cache.is_empty():
		for i in range(BONE_NAMES.size()):
			_index_cache[BONE_NAMES[i]] = i
	var cached: Variant = _index_cache.get(bone_name, null)
	if cached == null:
		return -1
	return int(cached)


## Joint positions in skeleton space (feet at y=0), bulk/scale applied.
static func joint_positions(data: RigStyleData) -> Dictionary:
	var s := data.scale
	var bw := data.body_width()
	var pos := {}
	var hip := Vector3(0.0, HIP_HEIGHT, 0.0) * s
	pos[&"hips"] = hip
	pos[&"spine"] = hip + Vector3(0.0, 0.15, 0.0) * s
	pos[&"chest"] = hip + Vector3(0.0, 0.33, 0.0) * s
	pos[&"neck"] = hip + Vector3(0.0, 0.595, 0.0) * s
	pos[&"head"] = hip + Vector3(0.0, 0.69, 0.0) * s
	for side in ["l", "r"]:
		var sx := 1.0 if side == "l" else -1.0
		pos[StringName("shoulder_" + side)] = hip + Vector3(sx * 0.058 * bw, 0.558, -0.004) * s
		pos[StringName("upperarm_" + side)] = hip + Vector3(sx * 0.212 * bw, 0.557, 0.0) * s
		pos[StringName("lowerarm_" + side)] = hip + Vector3(sx * 0.222 * bw, 0.237, -0.006) * s
		pos[StringName("hand_" + side)] = hip + Vector3(sx * 0.229 * bw, -0.078, 0.010) * s
		pos[StringName("thigh_" + side)] = hip + Vector3(sx * 0.105 * bw, -0.045, 0.0) * s
		pos[StringName("shin_" + side)] = hip + Vector3(sx * 0.113 * bw, -0.455, 0.014) * s
		pos[StringName("foot_" + side)] = hip + Vector3(sx * 0.120 * bw, -0.845, -0.004) * s
		pos[StringName("weapon_" + side)] = pos[StringName("hand_" + side)] + Vector3(0.0, -0.060, 0.020) * s
	pos[&"hair_1"] = pos[&"head"] + Vector3(0.0, 0.105, -0.088) * s
	pos[&"hair_2"] = pos[&"head"] + Vector3(0.0, 0.015, -0.176) * s
	pos[&"hair_3"] = pos[&"head"] + Vector3(0.126, 0.070, -0.020) * s
	pos[&"hair_4"] = pos[&"head"] + Vector3(-0.126, 0.070, -0.020) * s
	pos[&"sash_1"] = hip + Vector3(0.0, -0.025, -0.132) * s
	pos[&"sash_2"] = hip + Vector3(0.0, -0.225, -0.196) * s
	return pos


## Builds the Skeleton3D. Bones are added in contract order so tests and the
## animation layer can address them by index as well as by name.
static func build_skeleton(style: Dictionary = {}) -> Skeleton3D:
	var data := RigStyleData.from_style(style)
	var joints := joint_positions(data)
	var skeleton := Skeleton3D.new()
	skeleton.name = "Skeleton3D"
	for i in range(BONE_NAMES.size()):
		skeleton.add_bone(String(BONE_NAMES[i]))
	for i in range(BONE_NAMES.size()):
		var parent_name: StringName = BONE_PARENTS[BONE_NAMES[i]]
		if parent_name != &"":
			skeleton.set_bone_parent(i, index_of(parent_name))
	for i in range(BONE_NAMES.size()):
		var bone_name: StringName = BONE_NAMES[i]
		var origin: Vector3 = joints[bone_name]
		var parent_name: StringName = BONE_PARENTS[bone_name]
		var local := origin
		if parent_name != &"":
			var parent_origin: Vector3 = joints[parent_name]
			local = origin - parent_origin
		skeleton.set_bone_rest(i, Transform3D(Basis.IDENTITY, local))
	skeleton.reset_bone_poses()
	return skeleton


## Child joint position expressed in the parent bone's local space. With
## identity rests this equals the rest origin of the child bone.
static func child_offset(skeleton: Skeleton3D, parent_name: StringName, child_name: StringName) -> Vector3:
	var parent_idx := index_of(parent_name)
	var child_idx := index_of(child_name)
	if parent_idx < 0 or child_idx < 0:
		return Vector3.ZERO
	if skeleton.get_bone_parent(child_idx) != parent_idx:
		return Vector3.ZERO
	return skeleton.get_bone_rest(child_idx).origin


## Applies an XYZ-degree pose (partial or full) exactly like Pose.ts. Bones not
## listed keep their current pose, so a partial stance reads as a stance.
static func apply_pose_degrees(skeleton: Skeleton3D, pose: Dictionary) -> void:
	for key in pose.keys():
		var idx := index_of(StringName(str(key)))
		if idx < 0:
			continue
		var raw: Variant = pose[key]
		if not (raw is Array) or raw.size() < 3:
			continue
		var deg := Vector3(float(raw[0]), float(raw[1]), float(raw[2]))
		var euler := Vector3(deg_to_rad(deg.x), deg_to_rad(deg.y), deg_to_rad(deg.z))
		var basis := Basis.from_euler(euler, EULER_ORDER_XYZ)
		skeleton.set_bone_pose_rotation(idx, basis.get_rotation_quaternion())


static func clear_pose(skeleton: Skeleton3D) -> void:
	skeleton.reset_bone_poses()


## Skeleton-space pose transform computed from rest + pose rotations. Engine
## global poses only refresh on the skeleton's own update pass, which makes
## them unreliable inside one synchronous test/build step; this helper is exact
## for the rotations the animation layer and the rig test use (pose position is
## always zero here).
static func global_pose(skeleton: Skeleton3D, idx: int) -> Transform3D:
	if idx < 0 or idx >= skeleton.get_bone_count():
		return Transform3D.IDENTITY
	var chain: Array[int] = []
	var cursor := idx
	while cursor >= 0:
		chain.push_front(cursor)
		cursor = skeleton.get_bone_parent(cursor)
	var out := Transform3D.IDENTITY
	for bone_idx in chain:
		var rest := skeleton.get_bone_rest(bone_idx)
		var spin := Basis(skeleton.get_bone_pose_rotation(bone_idx))
		out = out * Transform3D(rest.basis * spin, rest.origin)
	return out


## Neutral guard stance. Rest is the bind pose (straight mannequin); every rig
## ships in this stance so nothing stands in a T-pose, and the elbow/knee
## flexion directions are visibly anatomical.
static func default_stance() -> Dictionary:
	return {
		"spine": [-3.0, 0.0, 0.0],
		"chest": [3.0, 0.0, 0.0],
		"neck": [-2.0, 0.0, 0.0],
		"shoulder_l": [0.0, 0.0, -2.0],
		"shoulder_r": [0.0, 0.0, 2.0],
		"upperarm_l": [-8.0, 0.0, 13.0],
		"upperarm_r": [-8.0, 0.0, -13.0],
		"lowerarm_l": [-18.0, 0.0, -7.0],
		"lowerarm_r": [-18.0, 0.0, 7.0],
		"hand_l": [0.0, 0.0, 5.0],
		"hand_r": [0.0, 0.0, -5.0],
		"thigh_l": [-5.0, 0.0, 5.0],
		"thigh_r": [-5.0, 0.0, -5.0],
		"shin_l": [11.0, 0.0, 0.0],
		"shin_r": [11.0, 0.0, 0.0],
		"foot_l": [-6.0, 0.0, 0.0],
		"foot_r": [-6.0, 0.0, 0.0],
		"hair_1": [3.0, 0.0, 0.0],
		"hair_2": [2.0, 0.0, 0.0],
		"sash_1": [3.0, 0.0, 0.0],
		"sash_2": [4.0, 0.0, 0.0],
	}


## Height of the rig for camera framing / HUD anchors (hair excluded).
static func rig_height(style: Dictionary = {}) -> float:
	var data := RigStyleData.from_style(style)
	return (HIP_HEIGHT + 0.69 + HEAD_CROWN) * data.scale
