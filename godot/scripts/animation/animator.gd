class_name FighterAnimator
extends RefCounted
## Tick-driven procedural animator — port of src/animation/Animator.ts.
##
## Layering: a locomotion base clip (idle/walk/run/...), an optional action
## overlay (a compiled move clip) and the damage reactions that arrive through
## the same action channel. Only one action can play at a time; the base keeps
## cycling underneath so a cleared action fades straight back into locomotion.
##
## The animator never reads a frame delta or a wall clock. update() advances by
## integer ticks supplied by the caller, and hitstop simply holds the pose via
## freeze(). Secondary cloth/hair offsets are presentation-only and derived from
## the context the sim hands in.

const BONE_COUNT := 28
const EULER_XYZ := 0  # EulerOrder XYZ, matches three.js Euler 'XYZ'

var _skeleton: Skeleton3D = null
var _root: Node3D = null
var _bone_map: Array = []          # pose bone index -> Skeleton3D bone index (-1 = absent)
var _clips: Dictionary = {}        # clip id -> compiled clip

var _base_id: String = "idle"
var _base_tick: int = 0
var _action: Dictionary = {}
var _action_id: String = ""
var _action_tick: float = 0.0
var _action_speed: float = 1.0
var _last_action_id: String = ""
var _locomotion_mode: String = "idle"

var _from_quats: Array = []
var _from_root_y: float = 0.0
var _target_quats: Array = []
var _target_root_y: float = 0.0
var _final_quats: Array = []
var _final_root_y: float = 0.0
var _transition_ticks: int = 0
var _transition_t: int = 0
var _frozen_ticks: int = 0
var _frozen_flag: bool = false
var _finished: bool = false


func _init() -> void:
	_reset_pose_buffers()


func _reset_pose_buffers() -> void:
	_from_quats.resize(BONE_COUNT)
	_target_quats.resize(BONE_COUNT)
	_final_quats.resize(BONE_COUNT)
	for i in BONE_COUNT:
		var identity := Quaternion()
		_from_quats[i] = identity
		_target_quats[i] = identity
		_final_quats[i] = identity


# ---------------------------------------------------------------------------
# Attachment
# ---------------------------------------------------------------------------

## Attach to a rig produced by W6's RigBuilder. Accepted keys:
##   skeleton: Skeleton3D (required)
##   bones: Dictionary name -> bone index (optional; looked up by name if absent)
##   root: Node3D whose position.y receives the clip's authored root offset
func attach(rig: Dictionary) -> void:
	_skeleton = rig.get("skeleton", null) as Skeleton3D
	_root = rig.get("root", null) as Node3D
	var bones: Dictionary = rig.get("bones", {}) if rig.get("bones") is Dictionary else {}
	_bone_map.clear()
	_bone_map.resize(PoseLibrary.BONE_NAMES.size())
	for i in PoseLibrary.BONE_NAMES.size():
		var pose_bone: String = PoseLibrary.BONE_NAMES[i]
		var rig_name := String(PoseLibrary.RIG_BONE.get(pose_bone, ""))
		var idx := -1
		if rig_name != "":
			if bones.has(rig_name):
				idx = int(bones[rig_name])
			elif bones.has(pose_bone):
				idx = int(bones[pose_bone])
			elif _skeleton != null:
				idx = _skeleton.find_bone(rig_name)
		if _skeleton != null and (idx < 0 or idx >= _skeleton.get_bone_count()):
			idx = -1
		_bone_map[i] = idx
	_reset_pose_buffers()


func bind_clips(clips: Dictionary) -> void:
	_clips = clips
	if _clips.has("idle"):
		_base_id = "idle"
	elif not _clips.is_empty():
		_base_id = String(_clips.keys()[0])
	_base_tick = 0


func set_root(node: Node3D) -> void:
	_root = node


func skeleton() -> Skeleton3D:
	return _skeleton


func bone_map() -> Array:
	return _bone_map


# ---------------------------------------------------------------------------
# State queries
# ---------------------------------------------------------------------------

func has_clip(id: String) -> bool:
	return _clips.has(id)


func current_base() -> String:
	return _base_id


func current_action() -> String:
	return _action_id


func last_action() -> String:
	return _last_action_id


func is_finished() -> bool:
	return _finished


func is_frozen() -> bool:
	return _frozen_flag or _frozen_ticks > 0


func progress() -> float:
	if _action.is_empty():
		return 0.0
	return clampf(_action_tick / float(_action["duration_ticks"]), 0.0, 1.0)


func action_ticks() -> float:
	return _action_tick


func fade_ratio() -> float:
	if _transition_ticks <= 0:
		return 1.0
	return clampf(float(_transition_t) / float(_transition_ticks), 0.0, 1.0)


func root_offset() -> float:
	return _final_root_y


func snapshot() -> Dictionary:
	return {
		"current": _base_id,
		"previous": _action_id,
		"local_tick": _action_tick if not _action.is_empty() else float(_base_tick),
		"fade": fade_ratio(),
		"frozen": _frozen_ticks > 0,
	}


# ---------------------------------------------------------------------------
# Commands
# ---------------------------------------------------------------------------

func freeze(ticks: int) -> void:
	_frozen_ticks = maxi(0, ticks)


func set_frozen(frozen: bool) -> void:
	_frozen_flag = frozen


## Base (locomotion) clip change. A transition only starts while no action is
## playing, matching the TS animator.
func set_base(id: String, fade_ticks: int = 6) -> void:
	if id == _base_id or not _clips.has(id):
		return
	if _action.is_empty():
		_from_quats = _final_quats.duplicate()
		_from_root_y = _final_root_y
		_transition_ticks = maxi(0, fade_ticks)
		_transition_t = 0
	_base_id = id
	_base_tick = 0


## Play an action clip. Accepts a compiled clip Dictionary or a bound clip id.
## `restart` replays the same clip; otherwise a repeat request is ignored.
func play_action(clip: Variant, fade_ticks: int = 2, restart: bool = false, speed: float = 1.0) -> bool:
	var next: Dictionary
	var id := ""
	if clip is String:
		id = clip
		if not _clips.has(id):
			push_warning("[FighterAnimator] missing clip %s" % id)
			return false
		next = _clips[id]
	elif clip is Dictionary:
		next = clip
		id = String(next.get("id", "action"))
	else:
		return false
	if id == _action_id and not restart and not _action.is_empty():
		return false
	_from_quats = _final_quats.duplicate()
	_from_root_y = _final_root_y
	_transition_ticks = maxi(0, fade_ticks)
	_transition_t = 0
	_action = next
	_action_id = id
	_last_action_id = id
	_action_tick = 0.0
	_action_speed = speed
	_finished = false
	return true


func clear_action(fade_ticks: int = 7) -> void:
	if _action.is_empty():
		return
	_from_quats = _final_quats.duplicate()
	_from_root_y = _final_root_y
	_transition_ticks = maxi(0, fade_ticks)
	_transition_t = 0
	_action = {}
	_action_id = ""
	_action_tick = 0.0
	_finished = false


## Locomotion mode -> clip id (port of chooseLocomotion()).
func choose_locomotion(mode: String, speed: float, vy: float) -> String:
	match mode:
		"run":
			return "run" if speed > 3.6 else "walk"
		"walk":
			return "walk"
		"air":
			return "airUp" if vy > -2.0 else "airDown"
		"crouch":
			return "crouch"
		"dash":
			return "dash"
		"block":
			return "block"
		"charge":
			return "charge"
		"win":
			return "win"
		"intro":
			return "intro"
		"ko":
			return "launched"
		"stun":
			return "hitLight"
		_:
			return "idle"


func set_locomotion(mode: String, speed: float, vy: float, fade_ticks: int = 5) -> void:
	_locomotion_mode = mode
	var desired := choose_locomotion(mode, speed, vy)
	if desired != _base_id and _clips.has(desired):
		set_base(desired, fade_ticks)


# ---------------------------------------------------------------------------
# Tick advance
# ---------------------------------------------------------------------------

## Advance by `ticks` fixed sim ticks and write the resulting pose. Context keys
## (all optional except none): vx, vy, speed, facing, energy, transformed,
## opponent_direction, time_ticks (presentation clock in ticks), time (seconds).
func update(context: Dictionary, ticks: int = 1) -> void:
	if ticks <= 0:
		return
	if _frozen_flag or _frozen_ticks > 0:
		_frozen_ticks = maxi(0, _frozen_ticks - ticks)
		return
	_finished = false
	_base_tick += ticks
	if not _action.is_empty():
		_action_tick += float(ticks) * _action_speed
		if _action_tick >= float(_action["duration_ticks"]):
			# Hold the authored final pose for this tick, then hand back to
			# locomotion with a recovery fade.
			_finished = true
			var last := ClipCompiler.last_pose(_action)
			_from_quats = last["quats"]
			_from_root_y = float(last["root_y"])
			_transition_ticks = 7
			_transition_t = 0
			_last_action_id = _action_id
			_action = {}
			_action_id = ""
			_action_tick = 0.0
		else:
			var sampled := ClipCompiler.sample(_action, _action_tick)
			_target_quats = sampled["quats"]
			_target_root_y = float(sampled["root_y"])
			_compose(context)
			return
	var base: Dictionary = _clips.get(_base_id, {})
	if base.is_empty():
		_compose(context)
		return
	var sampled_base := ClipCompiler.sample(base, float(_base_tick))
	_target_quats = sampled_base["quats"]
	_target_root_y = float(sampled_base["root_y"])
	_compose(context)


func _compose(context: Dictionary) -> void:
	if _transition_ticks > 0 and _transition_t < _transition_ticks:
		_transition_t += 1
		var w := _smoothstep(float(_transition_t) / float(_transition_ticks))
		for i in BONE_COUNT:
			var target_q: Quaternion = _target_quats[i]
			_final_quats[i] = (_from_quats[i] as Quaternion).slerp(target_q, w)
		_final_root_y = _from_root_y + (_target_root_y - _from_root_y) * w
	else:
		_final_quats = _target_quats.duplicate()
		_final_root_y = _target_root_y
	_apply(context)


func _smoothstep(t: float) -> float:
	var x := clampf(t, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


# ---------------------------------------------------------------------------
# Skeleton write (never touches rest poses)
# ---------------------------------------------------------------------------

func _apply(context: Dictionary) -> void:
	if _skeleton == null:
		return
	var speed := float(context.get("speed", 0.0))
	var vx := float(context.get("vx", 0.0))
	var facing := float(context.get("facing", 1.0))
	var time_ticks := float(context.get("time_ticks", 0.0))
	var time_seconds := float(context.get("time", time_ticks / 60.0))

	for i in BONE_COUNT:
		var idx: int = int(_bone_map[i]) if i < _bone_map.size() else -1
		if idx < 0:
			continue
		var pose_q: Quaternion = _final_quats[i]
		_skeleton.set_bone_pose_rotation(idx, pose_q)

	# Secondary motion: hair and cloth trail against movement. Presentation only.
	var drag := clampf(speed / 10.0, 0.0, 1.0)
	var lateral := clampf(vx * 0.08, -0.7, 0.7)
	var bounce := sin(time_seconds * 0.09) * 0.04
	_offset_bone("hairBack", -drag * 0.5 - lateral * 0.2 + bounce, 0.0, lateral * 0.4)
	_offset_bone("hairL", -drag * 0.35 + bounce * 0.7, 0.0, drag * 0.25 + lateral * 0.2)
	_offset_bone("hairR", -drag * 0.35 - bounce * 0.7, 0.0, -drag * 0.25 + lateral * 0.2)
	_offset_bone("coatL", drag * 0.8 + bounce, 0.0, lateral * 0.5)
	_offset_bone("coatR", drag * 0.8 - bounce, 0.0, lateral * 0.5)
	_offset_bone("sash", drag * 0.7 + bounce, 0.0, lateral * 0.4)
	_offset_bone("bandTail", drag * 0.55 + bounce, 0.0, lateral * 0.6)

	# Head cheat toward the 3/4 fight camera; keeps eyes readable without
	# touching hitbox math.
	_offset_bone("head", -0.03, clampf(-facing * 0.78, -0.85, 0.85), 0.0)

	if _root != null:
		_root.position.y = _final_root_y


func _offset_bone(pose_bone: String, x: float, y: float, z: float) -> void:
	var i := PoseLibrary.BONE_NAMES.find(pose_bone)
	if i < 0 or i >= _bone_map.size():
		return
	var idx: int = int(_bone_map[i])
	if idx < 0:
		return
	var offset := Basis.from_euler(Vector3(x, y, z), EULER_XYZ).get_rotation_quaternion()
	_skeleton.set_bone_pose_rotation(idx, (_final_quats[i] as Quaternion) * offset)
