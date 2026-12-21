extends SceneTree
## Real-rig attach test for the W7 animation stack:
##   godot --headless -s tests/animation_attach_test.gd
##
## Proves the procedural animator against a REAL Skeleton3D built by
## SkeletonFactory (contract bone names), not a mock:
##   1. attach() binds every contract bone that has a rig counterpart;
##   2. set_locomotion('idle'/'run'/'air') poses >= 3 bones away from rest;
##   3. play_action produces a contact pose on the documented contact tick,
##      distinct from the windup pose (anticipation reads before contact);
##   4. freeze(4) holds the pose for exactly two update(ctx, 2) calls
##      (equivalently four update(ctx, 1) calls) then resumes;
##   5. 200 alternating locomotion+action ticks never leave the arm/leg/spine
##      chain at the rest/T-pose;
##   6. all 25 fighters compile their full clip bank (31 clips each).

const FIGHTER_DIR := "res://data/fighters"
const GOKU := "goku"

var _count := 0
var _failures := 0
var _skeleton: Skeleton3D = null
var _animator: FighterAnimator = null

var _ctx := {
	"vx": 0.0, "vy": 0.0, "speed": 0.0, "facing": 1.0, "energy": 0.5,
	"transformed": false, "opponent_direction": 1.0,
	"time_ticks": 0.0, "time": 0.0,
}


func _initialize() -> void:
	print("=== stickverse animation attach tests (real rig) ===")
	var spec := _load_fighter(GOKU)
	if spec.is_empty():
		print("FAIL  cannot load %s.json — aborting" % GOKU)
		quit(1)
		return
	var moves := _moves_of(spec)
	var profile: Dictionary = PoseLibrary.derive_profile_from_spec(spec)
	var clips: Dictionary = ClipCompiler.compile_set(spec, moves, profile)

	_build_rig(spec["style"])
	_test_attach_binds_contract_bones()
	_test_locomotion_poses()
	_test_action_contact_tick(moves, clips)
	_test_hitstop_freeze()
	_test_two_hundred_tick_soak(clips)
	_test_all_fighters_compile()
	print("RESULT: %d/%d passed" % [_count - _failures, _count])
	quit(1 if _failures > 0 else 0)


func _check(name: String, condition: bool) -> void:
	_count += 1
	if condition:
		print("  ok  ", name)
	else:
		_failures += 1
		print("FAIL  ", name)


# ---------------------------------------------------------------------------
# Rig construction (the real W6 path: contract skeleton + shipped stance)
# ---------------------------------------------------------------------------

func _build_rig(style: Dictionary) -> void:
	_skeleton = SkeletonFactory.build_skeleton(style)
	root.add_child(_skeleton)
	var bones := {}
	for i in _skeleton.get_bone_count():
		bones[_skeleton.get_bone_name(i)] = i
	_animator = FighterAnimator.new()
	_animator.attach({"skeleton": _skeleton, "root": root, "bones": bones})
	var common: Dictionary = ClipCompiler.compile_common(
		PoseLibrary.derive_profile_from_spec({"style": style, "archetype": "balanced", "id": GOKU})
	)
	_animator.bind_clips(common)
	SkeletonFactory.apply_pose_degrees(_skeleton, SkeletonFactory.default_stance())


# ---------------------------------------------------------------------------
# 1. Contract bone binding
# ---------------------------------------------------------------------------

func _test_attach_binds_contract_bones() -> void:
	print("--- attach binds contract bones ---")
	var bm: Array = _animator.bone_map()
	var bound := 0
	var missing: Array[String] = []
	for i in PoseLibrary.BONE_NAMES.size():
		var pose_bone: String = PoseLibrary.BONE_NAMES[i]
		var idx: int = int(bm[i]) if i < bm.size() else -1
		if not PoseLibrary.RIG_BONE.has(pose_bone):
			continue  # coatR/tail1/tail2: no rig counterpart, by design
		if idx >= 0 and idx < _skeleton.get_bone_count():
			bound += 1
		else:
			missing.append(pose_bone)
	_check("attach binds all %d contract bones (no missing-bone gaps)"
		% PoseLibrary.RIG_BONE.size(), missing.is_empty())
	if not missing.is_empty():
		print("       missing: ", ", ".join(missing))
	# The skeleton itself carries the full 27-bone contract.
	var contract_ok := true
	for bone_name in SkeletonFactory.BONE_NAMES:
		if _skeleton.find_bone(String(bone_name)) < 0:
			contract_ok = false
	_check("skeleton exposes all 27 contract bone names", contract_ok)
	# Documented sparse mapping: pose keys with no rig bone stay unbound.
	var sparse_ok := true
	for pose_bone in ["coatR", "tail1", "tail2"]:
		var i := PoseLibrary.BONE_NAMES.find(pose_bone)
		if i >= 0 and int(bm[i]) != -1:
			sparse_ok = false
	_check("coatR/tail1/tail2 map to no bone (documented sparse mapping)", sparse_ok)
	print("       bound pose channels: %d/%d pose bones"
		% [bound, PoseLibrary.BONE_NAMES.size()])


# ---------------------------------------------------------------------------
# 2. Locomotion poses away from rest
# ---------------------------------------------------------------------------

func _angle_from_rest(pose_bone: String) -> float:
	var i := PoseLibrary.BONE_NAMES.find(pose_bone)
	var bm: Array = _animator.bone_map()
	if i < 0 or i >= bm.size() or int(bm[i]) < 0:
		return -1.0
	return rad_to_deg(_skeleton.get_bone_pose_rotation(int(bm[i])).angle_to(Quaternion.IDENTITY))


func _bound_bones_away_from_rest(min_deg: float) -> int:
	var count := 0
	var bm: Array = _animator.bone_map()
	for i in bm.size():
		var idx: int = int(bm[i])
		if idx < 0:
			continue
		if rad_to_deg(_skeleton.get_bone_pose_rotation(idx).angle_to(Quaternion.IDENTITY)) > min_deg:
			count += 1
	return count


func _test_locomotion_poses() -> void:
	print("--- locomotion drives the rig off rest ---")
	var probes := ["upperArmR", "upperArmL", "thighL", "thighR", "spine", "lowerArmR"]
	var modes := [
		["idle", 0.0, 0.0],
		["run", 9.0, 0.0],
		["air", 4.0, 6.0],
	]
	var prev_probe := {}
	for entry in modes:
		var mode: String = entry[0]
		_animator.set_locomotion(mode, float(entry[1]), float(entry[2]))
		for t in 10:
			_ctx["time_ticks"] += 1.0
			_ctx["time"] = _ctx["time_ticks"] / 60.0
			_ctx["speed"] = float(entry[1])
			_ctx["vy"] = float(entry[2])
			_animator.update(_ctx, 1)
		var away := _bound_bones_away_from_rest(5.0)
		_check("set_locomotion('%s') poses >= 3 bones away from rest (got %d)"
			% [mode, away], away >= 3)
		var line := "       %s:" % mode
		for pose_bone in probes:
			line += " %s=%.1f°" % [pose_bone, _angle_from_rest(pose_bone)]
		print(line)
		var moved := 0
		for pose_bone in probes:
			var deg := _angle_from_rest(pose_bone)
			if prev_probe.has(pose_bone) and absf(deg - float(prev_probe[pose_bone])) > 2.0:
				moved += 1
		if not prev_probe.is_empty():
			_check("'%s' visibly differs from the previous mode (%d probe bones moved)"
				% [mode, moved], moved >= 2)
		prev_probe = {}
		for pose_bone in probes:
			prev_probe[pose_bone] = _angle_from_rest(pose_bone)
	_check("base clip id follows locomotion ('%s')" % _animator.current_base(),
		["airUp", "airDown"].has(_animator.current_base()) or _animator.current_base() == "run")


# ---------------------------------------------------------------------------
# 3. Action contact vs windup on the documented contact tick
# ---------------------------------------------------------------------------

func _pose_quat(pose_bone: String) -> Quaternion:
	var i := PoseLibrary.BONE_NAMES.find(pose_bone)
	var bm: Array = _animator.bone_map()
	return _skeleton.get_bone_pose_rotation(int(bm[i]))


func _test_action_contact_tick(moves: Dictionary, clips: Dictionary) -> void:
	print("--- action contact tick ---")
	var move: Dictionary = moves["%s_n0" % GOKU]
	var clip: Dictionary = clips["%s_anim_n0" % GOKU]
	var contact_tick: int = ClipCompiler.hits_for(move)[0]["start"]
	var wind_tick: int = maxi(1, contact_tick - ClipCompiler.anticipation_ticks(contact_tick))
	var key_at_contact := {}
	var key_at_windup := {}
	for key in clip["keys"]:
		if int(key["tick"]) == contact_tick:
			key_at_contact = key
		if int(key["tick"]) == wind_tick:
			key_at_windup = key
	_check("clip keys a pose on the documented contact tick %d" % contact_tick,
		not key_at_contact.is_empty())
	_check("clip keys a windup pose at tick %d (anticipation)" % wind_tick,
		not key_at_windup.is_empty())

	var ok := _animator.play_action(clip, 0, true)
	_check("play_action accepts a compiled clip", ok)
	_check("current_action reports the clip id ('%s')" % _animator.current_action(),
		_animator.current_action() == "%s_anim_n0" % GOKU)
	for t in wind_tick:
		_ctx["time_ticks"] += 1.0
		_animator.update(_ctx, 1)
	var wind_rot := _pose_quat("upperArmR")
	var wind_from_rest := rad_to_deg(wind_rot.angle_to(Quaternion.IDENTITY))
	_check("windup pose reads away from rest (upperArmR %.1f°)" % wind_from_rest,
		wind_from_rest > 5.0)
	for t in range(wind_tick + 1, contact_tick + 1):
		_ctx["time_ticks"] += 1.0
		_animator.update(_ctx, 1)
	var contact_rot := _pose_quat("upperArmR")
	var delta := rad_to_deg(wind_rot.angle_to(contact_rot))
	_check("contact pose on tick %d is distinct from windup (upperArmR %.1f° apart)"
		% [contact_tick, delta], delta > 30.0)
	# Snap easing: the tick before contact should still read as windup.
	for t in 1:
		_ctx["time_ticks"] += 1.0
		_animator.update(_ctx, 1)  # advance to contact_tick + 1 first
	var pre := contact_tick - 1
	# Re-run cleanly: replay to the pre-contact tick for the anticipation check.
	_animator.play_action(clip, 0, true)
	for t in pre:
		_ctx["time_ticks"] += 1.0
		_animator.update(_ctx, 1)
	var pre_rot := _pose_quat("upperArmR")
	_check("tick %d (pre-contact) still holds the windup read"
		% pre, pre_rot.angle_to(wind_rot) < deg_to_rad(1.0))
	# Finish the clip: the animator hands back to locomotion.
	var remaining: int = int(clip["duration_ticks"]) - pre
	for t in remaining:
		_ctx["time_ticks"] += 1.0
		_animator.update(_ctx, 1)
	_check("action finishes and clears (is_finished=%s)" % _animator.is_finished(),
		_animator.is_finished() and _animator.current_action() == "")


# ---------------------------------------------------------------------------
# 4. Hitstop freeze
# ---------------------------------------------------------------------------

func _bound_pose_snapshot() -> Array:
	var out := []
	var bm: Array = _animator.bone_map()
	for i in bm.size():
		var idx: int = int(bm[i])
		out.append(_skeleton.get_bone_pose_rotation(idx) if idx >= 0 else Quaternion())
	return out


func _test_hitstop_freeze() -> void:
	print("--- hitstop freeze ---")
	_animator.clear_action(0)
	_animator.set_locomotion("run", 9.0, 0.0)
	for t in 8:
		_ctx["time_ticks"] += 1.0
		_animator.update(_ctx, 1)

	_animator.freeze(4)
	_check("freeze(4) reports frozen", _animator.is_frozen())
	var frozen_pose := _bound_pose_snapshot()
	_animator.update(_ctx, 2)  # consumes 2 of 4 frozen ticks
	var held_1 := _bound_pose_snapshot()
	var hold_1 := true
	for i in frozen_pose.size():
		if not (frozen_pose[i] as Quaternion).is_equal_approx(held_1[i] as Quaternion):
			hold_1 = false
	_animator.update(_ctx, 2)  # consumes the last 2 -> frozen exhausted
	var held_2 := _bound_pose_snapshot()
	var hold_2 := true
	for i in frozen_pose.size():
		if not (frozen_pose[i] as Quaternion).is_equal_approx(held_2[i] as Quaternion):
			hold_2 = false
	_check("pose held for exactly 2 update(ctx, 2) calls", hold_1 and hold_2)
	_check("frozen cleared after the consumed ticks", not _animator.is_frozen())
	_animator.update(_ctx, 2)  # resumes
	var resumed := _bound_pose_snapshot()
	var moved := 0
	for i in resumed.size():
		var a: Quaternion = frozen_pose[i]
		var b: Quaternion = resumed[i]
		if rad_to_deg(a.angle_to(b)) > 0.5:
			moved += 1
	_check("pose resumes after hitstop (%d bound bones moved)" % moved, moved >= 3)

	# One-tick variant: freeze(4) equals four update(ctx, 1) holds.
	_animator.freeze(4)
	var pose := _bound_pose_snapshot()
	var held_all := true
	for t in 4:
		_animator.update(_ctx, 1)
		var now := _bound_pose_snapshot()
		for i in pose.size():
			if not (pose[i] as Quaternion).is_equal_approx(now[i] as Quaternion):
				held_all = false
	_check("freeze(4) also holds for exactly 4 update(ctx, 1) calls", held_all)
	_animator.update(_ctx, 1)
	var after := _bound_pose_snapshot()
	var resumed_moved := false
	for i in pose.size():
		if rad_to_deg((pose[i] as Quaternion).angle_to(after[i] as Quaternion)) > 0.5:
			resumed_moved = true
	_check("5th single-tick update resumes motion", resumed_moved)


# ---------------------------------------------------------------------------
# 5. 200-tick alternating soak (no T-pose)
# ---------------------------------------------------------------------------

func _test_two_hundred_tick_soak(clips: Dictionary) -> void:
	print("--- 200-tick alternating soak ---")
	var core := ["upperArmR", "upperArmL", "lowerArmR", "lowerArmL",
		"thighR", "thighL", "shinR", "shinL", "spine"]
	var modes := [
		["idle", 0.0, 0.0], ["run", 9.0, 0.0], ["air", 3.0, 6.0],
		["walk", 2.5, 0.0], ["crouch", 0.0, 0.0], ["block", 0.0, 0.0],
		["dash", 12.0, 0.0], ["charge", 0.0, 0.0], ["idle", 0.0, 0.0],
		["air", 2.0, -6.0],
	]
	var actions := ["goku_anim_n0", "goku_anim_n3", "goku_anim_s0",
		"goku_ult_charge", "goku_ult_barrage", "goku_ult_finish", "goku_anim_n5"]
	var min_deg := {}
	for pose_bone in core:
		min_deg[pose_bone] = 999.0
	var min_alive := 999
	var worst_tick := -1
	var debug_lines: Array[String] = []
	for t in 200:
		var slot := t % 25
		if slot == 0:
			var mode_entry: Array = modes[(t / 25) % modes.size()]
			_animator.set_locomotion(String(mode_entry[0]), float(mode_entry[1]), float(mode_entry[2]))
			_ctx["speed"] = float(mode_entry[1])
			_ctx["vy"] = float(mode_entry[2])
		elif slot == 10:
			_animator.play_action(clips[actions[(t / 25) % actions.size()]], 2, true)
		elif slot == 22:
			_animator.clear_action(4)
		_ctx["time_ticks"] += 1.0
		_ctx["time"] = _ctx["time_ticks"] / 60.0
		_animator.update(_ctx, 1)
		if t < 12:
			debug_lines.append("t=%d base=%s fade=%.2f action=%s shinR=%.2f upperArmR=%.2f"
				% [t, _animator.current_base(), _animator.fade_ratio(),
					_animator.current_action(), _angle_from_rest("shinR"),
					_angle_from_rest("upperArmR")])
		var alive := 0
		for pose_bone in core:
			var deg := _angle_from_rest(pose_bone)
			if deg < 0.0:
				continue
			if deg < float(min_deg[pose_bone]):
				min_deg[pose_bone] = deg
			if deg > 5.0:
				alive += 1
		if alive < min_alive:
			min_alive = alive
			worst_tick = t
	var worst_min := 999.0
	var worst_bone := ""
	for pose_bone in core:
		if float(min_deg[pose_bone]) < worst_min:
			worst_min = float(min_deg[pose_bone])
			worst_bone = pose_bone
	_check("no core bone hits the T-pose in 200 ticks (worst: %s at %.2f°, tick %d)"
		% [worst_bone, worst_min, worst_tick], worst_min > 1.0)
	_check(">= 6 of 9 arm/leg/spine bones posed (>5°) at every tick (min %d)" % min_alive,
		min_alive >= 6)
	var line := "       min deviation from rest:"
	for pose_bone in core:
		line += " %s=%.1f°" % [pose_bone, float(min_deg[pose_bone])]
	print(line)


# ---------------------------------------------------------------------------
# 6. Full roster clip compilation
# ---------------------------------------------------------------------------

func _moves_of(spec: Dictionary) -> Dictionary:
	var out := {}
	for entry in spec.get("moves", []):
		if entry is Dictionary:
			out[String((entry as Dictionary).get("id", ""))] = entry
	return out


func _load_fighter(id: String) -> Dictionary:
	return _load_json("%s/%s.json" % [FIGHTER_DIR, id])


func _load_json(path: String) -> Dictionary:
	var fa := FileAccess.open(path, FileAccess.READ)
	if fa == null:
		return {}
	var parsed = JSON.parse_string(fa.get_as_text())
	return parsed if parsed is Dictionary else {}


func _test_all_fighters_compile() -> void:
	print("--- 25-fighter clip compilation ---")
	var ids: Array[String] = []
	var dir := DirAccess.open(FIGHTER_DIR)
	for fname in dir.get_files():
		if fname.ends_with(".json"):
			ids.append(fname.get_basename())
	ids.sort()
	_check("found 25 fighter files", ids.size() == 25)
	var total := 0
	var worst_ms := 0.0
	var worst_id := ""
	var zero_clips: Array[String] = []
	var bad_duration: Array[String] = []
	var missing_common: Array[String] = []
	var expected_common := ["idle", "walk", "run", "crouch", "block", "dash",
		"charge", "airUp", "airDown", "hitLight", "hitHeavy", "launched",
		"intro", "win", "awaken", "land"]
	for id in ids:
		var spec := _load_fighter(id)
		var profile: Dictionary = PoseLibrary.derive_profile_from_spec(spec)
		var moves := _moves_of(spec)
		var t0 := Time.get_ticks_usec()
		var clips: Dictionary = ClipCompiler.compile_set(spec, moves, profile)
		var ms := float(Time.get_ticks_usec() - t0) / 1000.0
		total += clips.size()
		if ms > worst_ms:
			worst_ms = ms
			worst_id = id
		if clips.is_empty():
			zero_clips.append(id)
			continue
		for key in clips.keys():
			var clip: Dictionary = clips[key]
			if int(clip["duration_ticks"]) <= 0 or (clip["keys"] as Array).is_empty():
				bad_duration.append("%s/%s" % [id, key])
		for common_id in expected_common:
			if not clips.has(common_id):
				missing_common.append("%s/%s" % [id, common_id])
	_check("every fighter compiles a non-empty clip bank", zero_clips.is_empty())
	_check("every clip has duration > 0 and keys (%d bad)" % bad_duration.size(),
		bad_duration.is_empty())
	_check("every fighter owns the 16 common clips match_controller targets",
		missing_common.is_empty())
	if not missing_common.is_empty():
		print("       missing common: ", ", ".join(missing_common))
	_check("total clips across 25 fighters == 775 (31 each; got %d)" % total,
		total == 775)
	print("       total clips: %d | worst-case compile: %s %.2f ms"
		% [total, worst_id, worst_ms])
	# Determinism: recompiling a fighter reproduces identical clip data.
	var spec := _load_fighter(GOKU)
	var profile: Dictionary = PoseLibrary.derive_profile_from_spec(spec)
	var moves := _moves_of(spec)
	var again: Dictionary = ClipCompiler.compile_set(spec, moves, profile)
	var first: Dictionary = ClipCompiler.compile_set(spec, moves, profile)
	_check("compile_set is deterministic for a fixed spec", again.hash() == first.hash())
