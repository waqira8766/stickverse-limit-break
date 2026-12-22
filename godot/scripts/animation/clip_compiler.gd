class_name ClipCompiler
extends RefCounted
## Compiles procedural clips from pose templates — port of
## src/fighters/roster/ClipFactory.ts plus the CompiledClip sampler in
## src/animation/Pose.ts.
##
## Timing policy (identical to the TS build):
## - contact keys sit exactly on the first active tick of each hit window;
## - the windup key is at least two ticks before contact
##   (anticipationTicks() returns a minimum of 2);
## - multi-hit moves mirror every odd contact so rushes read as alternating
##   limbs;
## - follow-through lands after the final active frame and the recovery key
##   sits exactly on duration_ticks.
##
## A clip is a plain Dictionary so it can cross module boundaries without a
## wrapper object:
##   {id: String, duration_ticks: int, loop: bool, keys: Array}
##   key = {tick: int, pose: Dictionary, ease: String, root_y: float,
##          quats: Array[Quaternion] indexed like PoseLibrary.BONE_NAMES}

## Euler order 0 = XYZ, matching three.js Euler 'XYZ' (Rx*Ry*Rz).
const EULER_XYZ := 0

const BASE_POSE := {
	"hips": Vector3(0, 0, 0), "spine": Vector3(-2, 0, 0), "chest": Vector3(2, 0, 0),
	"neck": Vector3(0, 0, 0), "head": Vector3(0, 0, 0),
	"shoulderL": Vector3(0, 0, -2), "upperArmL": Vector3(0, 0, 7), "lowerArmL": Vector3(-7, 0, 0), "handL": Vector3(0, 0, 0),
	"shoulderR": Vector3(0, 0, 2), "upperArmR": Vector3(0, 0, -7), "lowerArmR": Vector3(-7, 0, 0), "handR": Vector3(0, 0, 0),
	"thighL": Vector3(-3, 0, 4), "shinL": Vector3(7, 0, 0), "footL": Vector3(-4, 0, 0),
	"thighR": Vector3(-3, 0, -4), "shinR": Vector3(7, 0, 0), "footR": Vector3(-4, 0, 0),
	"hairBack": Vector3(0, 0, 0), "hairL": Vector3(0, 0, 0), "hairR": Vector3(0, 0, 0),
	"bandTail": Vector3(0, 0, 0), "sash": Vector3(0, 0, 0),
	"coatL": Vector3(0, 0, 0), "coatR": Vector3(0, 0, 0),
	"tail1": Vector3(52, 0, 0), "tail2": Vector3(18, 0, 0),
}

## Fallback motions for the eight normal slots when the exported move data is
## silent (the JSON schema carries `motion`, so this is only a safety net).
const DEFAULT_NORMAL_MOTIONS := [
	"jab", "cross", "kick", "uppercut", "roundhouse", "sweep", "airKick", "airSlam",
]
const DEFAULT_SPECIAL_KINDS := ["beam", "rush", "slam", "counter"]
const FINISHER_KINDS := ["rush", "barrage", "stand", "grab"]

static var _base_quats: Array = []


# ---------------------------------------------------------------------------
# Compilation and sampling
# ---------------------------------------------------------------------------

## Euler degrees -> quaternion. three.js composes Euler 'XYZ' as Rx*Ry*Rz, which
## is Basis.EULER_ORDER_XYZ in Godot.
static func euler_quat(degrees: Vector3) -> Quaternion:
	var e := Vector3(deg_to_rad(degrees.x), deg_to_rad(degrees.y), deg_to_rad(degrees.z))
	return Basis.from_euler(e, EULER_XYZ).get_rotation_quaternion()


static func base_quats() -> Array:
	if _base_quats.is_empty():
		for bone in PoseLibrary.BONE_NAMES:
			_base_quats.append(euler_quat(BASE_POSE[bone]))
	return _base_quats


## Fill a full 28-bone quaternion track: authored bones override BASE_POSE.
static func pose_quats(pose: Dictionary) -> Array:
	var out := []
	out.resize(PoseLibrary.BONE_NAMES.size())
	for i in PoseLibrary.BONE_NAMES.size():
		var bone: String = PoseLibrary.BONE_NAMES[i]
		if pose.has(bone):
			out[i] = euler_quat(pose[bone])
		else:
			out[i] = base_quats()[i]
	return out


## Easing curves from src/core/math.ts (used between key i and key i+1).
static func ease_value(name: String, t: float) -> float:
	match name:
		"linear":
			return t
		"out":
			return 1.0 - pow(1.0 - clampf(t, 0.0, 1.0), 3.0)
		"in":
			return pow(clampf(t, 0.0, 1.0), 3.0)
		"snap":
			return 0.0 if t < 0.82 else 1.0
		"overshoot":
			var x := clampf(t, 0.0, 1.0)
			var c1 := 1.70158
			var c3 := c1 + 1.0
			return 1.0 + c3 * pow(x - 1.0, 3.0) + c1 * pow(x - 1.0, 2.0)
		_:
			var s := clampf(t, 0.0, 1.0)
			return s * s * (3.0 - 2.0 * s)


## Build a clip from authored beats, deduplicating same-tick keys (last wins)
## and guaranteeing keys at tick 0 and at duration.
static func compile(id: String, duration: int, beats: Array, loop: bool = false) -> Dictionary:
	var length := maxi(1, int(round(float(duration))))
	var map := {}
	for beat in beats:
		if not (beat is Dictionary):
			continue
		var tick := clampi(int(round(float(beat.get("tick", 0)))), 0, length)
		map[tick] = {
			"tick": tick,
			"pose": beat.get("pose", {}),
			"ease": String(beat.get("ease", "smooth")),
			"root_y": float(beat.get("root_y", 0.0)),
		}
	if map.is_empty():
		map[0] = {"tick": 0, "pose": {}, "ease": "smooth", "root_y": 0.0}
	if not map.has(0):
		var first: Dictionary = map[_min_tick(map)]
		map[0] = {"tick": 0, "pose": first["pose"], "ease": "smooth", "root_y": first["root_y"]}
	if not map.has(length):
		var last: Dictionary = map[_max_tick(map)]
		map[length] = {"tick": length, "pose": last["pose"], "ease": "smooth", "root_y": last["root_y"]}

	var ticks := map.keys()
	ticks.sort()
	var keys := []
	for tick in ticks:
		var beat: Dictionary = map[tick]
		keys.append({
			"tick": tick,
			"pose": beat["pose"],
			"ease": beat["ease"],
			"root_y": beat["root_y"],
			"quats": pose_quats(beat["pose"]),
		})
	return {"id": id, "duration_ticks": length, "loop": loop, "keys": keys}


static func _min_tick(map: Dictionary) -> int:
	var best := 0
	var first := true
	for tick in map.keys():
		if first or tick < best:
			best = tick
			first = false
	return best


static func _max_tick(map: Dictionary) -> int:
	var best := 0
	var first := true
	for tick in map.keys():
		if first or tick > best:
			best = tick
			first = false
	return best


## Sample a clip at a (possibly fractional) tick. Returns
## {quats: Array[Quaternion], root_y: float}. Pure: never mutates the clip, so
## the animator can call it as often as it likes.
static func sample(clip: Dictionary, tick: float) -> Dictionary:
	var length := float(clip["duration_ticks"])
	var t := fposmod(tick, length) if bool(clip["loop"]) else clampf(tick, 0.0, length)
	var keys: Array = clip["keys"]
	if keys.size() == 1:
		var only: Dictionary = keys[0]
		return {"quats": (only["quats"] as Array).duplicate(), "root_y": float(only["root_y"])}

	var a: Dictionary = keys[0]
	var b: Dictionary = keys[keys.size() - 1]
	for i in keys.size() - 1:
		var ka: Dictionary = keys[i]
		var kb: Dictionary = keys[i + 1]
		if t >= float(ka["tick"]) and t <= float(kb["tick"]):
			a = ka
			b = kb
			break
	if t <= float(keys[0]["tick"]):
		a = keys[0]
		b = keys[0]
	elif t >= float(keys[keys.size() - 1]["tick"]):
		a = keys[keys.size() - 1]
		b = a

	var span := float(b["tick"]) - float(a["tick"])
	var raw := 1.0 if span <= 0.0 else (t - float(a["tick"])) / span
	var ease_name := "snap" if b["ease"] == "snap" else String(a["ease"])
	var k := ease_value(ease_name, raw)
	var qa: Array = a["quats"]
	var qb: Array = b["quats"]
	var out := []
	out.resize(qa.size())
	for i in qa.size():
		if k <= 0.0:
			out[i] = qa[i]
		elif k >= 1.0:
			out[i] = qb[i]
		else:
			out[i] = (qa[i] as Quaternion).slerp(qb[i], k)
	return {
		"quats": out,
		"root_y": float(a["root_y"]) + (float(b["root_y"]) - float(a["root_y"])) * k,
	}


## The authored final pose, used when an action hands back to locomotion.
static func last_pose(clip: Dictionary) -> Dictionary:
	var keys: Array = clip["keys"]
	var last: Dictionary = keys[keys.size() - 1]
	return {"quats": (last["quats"] as Array).duplicate(), "root_y": float(last["root_y"])}


# ---------------------------------------------------------------------------
# Hit windows and timing helpers
# ---------------------------------------------------------------------------

## Every hit start is at least two ticks after tick 0 and at most first_start-1
## before contact, so the windup always reads.
static func anticipation_ticks(first_start: int) -> int:
	return maxi(2, mini(first_start - 1, int(round(2.0 + float(first_start) * 0.42))))


## Hit windows for one move. Prefers exported `hits` (dicts with start/end);
## otherwise synthesises the single window implied by startup/active. Multi-hit
## abilities get evenly spaced contacts across that window.
static func hits_for(move: Dictionary) -> Array:
	if move.has("hits") and move["hits"] is Array and not (move["hits"] as Array).is_empty():
		var out := []
		for hit in move["hits"]:
			if hit is Dictionary:
				out.append({"start": int(hit.get("start", 1)), "end": int(hit.get("end", 1))})
		if not out.is_empty():
			return out
	var duration := maxi(1, int(move.get("duration", 24)))
	var startup := int(move.get("startup", 5))
	var active := int(move.get("active", 4))
	var start := clampi(startup, 1, maxi(1, duration - 1))
	var end := clampi(startup + active - 1, start, maxi(start, duration - 1))
	var ability: Dictionary = move.get("ability", {}) if move.get("ability") is Dictionary else {}
	var count := maxi(1, int(ability.get("hits", 1)))
	if count >= 2 and duration >= 20:
		var out2 := []
		var span := end - start
		for i in count:
			var s := start + int(round(float(span) * float(i) / float(count - 1)))
			out2.append({"start": clampi(s, 1, duration - 1), "end": clampi(s, 1, duration - 1)})
		return out2
	return [{"start": start, "end": end}]


static func empty_hit(duration: int) -> Dictionary:
	return {
		"start": maxi(1, mini(2, duration - 1)),
		"end": maxi(1, mini(3, duration - 1)),
	}


## Deterministic contact-root jitter, hashString-based like the TS build.
static func jitter_root(seed: String, salt: String, amount: float) -> float:
	var h := AnimHash.fnv1a("%s:%s" % [seed, salt])
	return (float(h % 2001) / 1000.0 - 1.0) * amount


static func common_length(profile: Dictionary, state: String, base: int, spread: int) -> int:
	return base + AnimHash.hash_index("%s:%s:length" % [profile["id"], state], spread + 1)


static func _beat(tick: float, pose: Dictionary, ease: String = "smooth", root_y: float = 0.0) -> Dictionary:
	return {"tick": tick, "pose": pose, "ease": ease, "root_y": root_y}


static func _frame_beat(tick: float, frame: Dictionary, ease: String = "smooth") -> Dictionary:
	return {"tick": tick, "pose": frame["pose"], "ease": ease, "root_y": frame["root_y"]}


# ---------------------------------------------------------------------------
# Common states
# ---------------------------------------------------------------------------

## The 16 locomotion / reaction / ceremony clips every fighter owns.
static func compile_common(profile: Dictionary) -> Dictionary:
	var clips := {}
	var idle_length: int = int(profile["idle_ticks"])
	var idle_beats := []
	for i in 5:
		var phase := float(i) / 4.0
		idle_beats.append(_frame_beat(float(idle_length) * phase, PoseLibrary.idle_frame(profile, phase)))
	clips["idle"] = compile("idle", idle_length, idle_beats, true)

	var walk_length := common_length(profile, "walk", 36, 6)
	var walk_beats := []
	for i in 5:
		var phase := float(i) / 4.0
		walk_beats.append(_frame_beat(float(walk_length) * phase, PoseLibrary.walk_frame(profile, phase)))
	clips["walk"] = compile("walk", walk_length, walk_beats, true)

	var run_length := common_length(profile, "run", 22, 4)
	var run_beats := []
	for i in 5:
		var phase := float(i) / 4.0
		run_beats.append(_frame_beat(float(run_length) * phase, PoseLibrary.run_frame(profile, phase)))
	clips["run"] = compile("run", run_length, run_beats, true)

	var crouch_base := -0.28 + float(profile["stance_drop"]) * 0.6 - (float(profile["bulk"]) - 1.0) * 0.03
	clips["crouch"] = compile("crouch", 60, [
		_beat(0, PoseLibrary.crouch_pose(profile, 0.0), "smooth", crouch_base),
		_beat(20, PoseLibrary.crouch_pose(profile, 0.33), "smooth", crouch_base + 0.015),
		_beat(40, PoseLibrary.crouch_pose(profile, 0.66), "smooth", crouch_base + 0.006),
		_beat(60, PoseLibrary.crouch_pose(profile, 1.0), "smooth", crouch_base),
	], true)

	var block_beats := []
	for i in 4:
		var frame := PoseLibrary.block_frame(profile, float(i) / 3.0)
		block_beats.append(_frame_beat(36.0 * float(i) / 3.0, {
			"pose": frame["pose"],
			"root_y": float(frame["root_y"]) + float(profile["stance_drop"]) * 0.4,
		}, "smooth"))
	clips["block"] = compile("block", 36, block_beats, true)

	clips["dash"] = compile("dash", 12, [
		_frame_beat(0, PoseLibrary.dash_frame(profile, 0.0), "out"),
		_frame_beat(4, PoseLibrary.dash_frame(profile, 0.33), "smooth"),
		_frame_beat(8, PoseLibrary.dash_frame(profile, 0.66), "smooth"),
		_frame_beat(12, PoseLibrary.dash_frame(profile, 1.0), "smooth"),
	], true)

	var charge_base := -0.14 + float(profile["stance_drop"]) * 0.8
	clips["charge"] = compile("charge", 60, [
		_beat(0, PoseLibrary.charge_pose(profile, 0.0), "smooth", charge_base),
		_beat(15, PoseLibrary.charge_pose(profile, 0.28), "smooth", charge_base - 0.08),
		_beat(30, PoseLibrary.charge_pose(profile, 0.55), "smooth", charge_base - 0.05),
		_beat(45, PoseLibrary.charge_pose(profile, 0.8), "smooth", charge_base - 0.09),
		_beat(60, PoseLibrary.charge_pose(profile, 0.0), "smooth", charge_base),
	], true)

	clips["airUp"] = compile("airUp", 30, [
		_frame_beat(0, PoseLibrary.air_up_frame(profile, 0.0)),
		_frame_beat(10, PoseLibrary.air_up_frame(profile, 0.33), "smooth"),
		_frame_beat(20, PoseLibrary.air_up_frame(profile, 0.66), "smooth"),
		_frame_beat(30, PoseLibrary.air_up_frame(profile, 1.0), "smooth"),
	], true)

	clips["airDown"] = compile("airDown", 30, [
		_frame_beat(0, PoseLibrary.air_down_frame(profile, 0.0)),
		_frame_beat(10, PoseLibrary.air_down_frame(profile, 0.33), "smooth"),
		_frame_beat(20, PoseLibrary.air_down_frame(profile, 0.66), "smooth"),
		_frame_beat(30, PoseLibrary.air_down_frame(profile, 1.0), "smooth"),
	], true)

	var hit_light_length := common_length(profile, "hitLight", 17, 3)
	clips["hitLight"] = compile("hitLight", hit_light_length, [
		_beat(0, PoseLibrary.hit_light_pose(profile, 1.0, "impact"), "out", -0.015),
		_beat(round(float(hit_light_length) * 0.35), PoseLibrary.hit_light_pose(profile, 0.4, "settle"), "smooth", -0.005),
		_beat(hit_light_length, PoseLibrary.hit_light_pose(profile, 0.0, "end"), "smooth", 0.0),
	])

	var hit_heavy_length := common_length(profile, "hitHeavy", 27, 5)
	clips["hitHeavy"] = compile("hitHeavy", hit_heavy_length, [
		_beat(0, PoseLibrary.hit_heavy_pose(profile, 1.0, "impact"), "out", -0.04),
		_beat(round(float(hit_heavy_length) * 0.33), PoseLibrary.hit_heavy_pose(profile, 0.55, "settle"), "smooth", -0.015),
		_beat(hit_heavy_length, PoseLibrary.hit_heavy_pose(profile, 0.0, "end"), "smooth", 0.0),
	])

	clips["launched"] = compile("launched", 40, [
		_frame_beat(0, PoseLibrary.launched_frame(profile, 0.0), "out"),
		_frame_beat(14, PoseLibrary.launched_frame(profile, 0.35), "smooth"),
		_frame_beat(27, PoseLibrary.launched_frame(profile, 0.68), "smooth"),
		_frame_beat(40, PoseLibrary.launched_frame(profile, 1.0), "smooth"),
	], true)

	clips["land"] = compile("land", 12, [
		_frame_beat(0, PoseLibrary.land_frame(profile, 0.0), "out"),
		_frame_beat(5, PoseLibrary.land_frame(profile, 0.5), "smooth"),
		_frame_beat(12, PoseLibrary.land_frame(profile, 1.0), "smooth"),
	])

	var intro_length := common_length(profile, "intro", 100, 12)
	clips["intro"] = compile("intro", intro_length, [
		_frame_beat(0, PoseLibrary.intro_frame(profile, 0.0)),
		_frame_beat(float(intro_length) * 0.3, PoseLibrary.intro_frame(profile, 0.3), "out"),
		_frame_beat(float(intro_length) * 0.62, PoseLibrary.intro_frame(profile, 0.62), "smooth"),
		_frame_beat(float(intro_length) * 0.82, PoseLibrary.intro_frame(profile, 0.82), "smooth"),
		_frame_beat(intro_length, PoseLibrary.intro_frame(profile, 1.0), "smooth"),
	])

	clips["win"] = compile("win", 120, [
		_frame_beat(0, PoseLibrary.win_frame(profile, 0.0)),
		_frame_beat(30, PoseLibrary.win_frame(profile, 0.25), "out"),
		_frame_beat(60, PoseLibrary.win_frame(profile, 0.5), "smooth"),
		_frame_beat(90, PoseLibrary.win_frame(profile, 0.75), "smooth"),
		_frame_beat(120, PoseLibrary.win_frame(profile, 1.0), "smooth"),
	], true)

	clips["awaken"] = compile("awaken", 64, [
		_frame_beat(0, PoseLibrary.awaken_frame(profile, 0.0), "out"),
		_frame_beat(18, PoseLibrary.awaken_frame(profile, 0.28), "smooth"),
		_frame_beat(32, PoseLibrary.awaken_frame(profile, 0.5), "out"),
		_frame_beat(46, PoseLibrary.awaken_frame(profile, 0.72), "smooth"),
		_frame_beat(58, PoseLibrary.awaken_frame(profile, 0.9), "smooth"),
		_frame_beat(64, PoseLibrary.awaken_frame(profile, 1.0), "smooth"),
	])
	return clips


# ---------------------------------------------------------------------------
# Move clips
# ---------------------------------------------------------------------------

## One normal move: stance -> windup -> contact per hit -> follow -> recovery.
static func build_move_clip(id: String, move: Dictionary, poses: Dictionary, seed: String, air: bool = false) -> Dictionary:
	var duration := maxi(1, int(move.get("duration", 24)))
	var hits := hits_for(move)
	if hits.is_empty():
		hits = [empty_hit(duration)]
	var first: Dictionary = hits[0]
	var last: Dictionary = hits[hits.size() - 1]
	var beats := [_beat(0, poses["stance"], "smooth", 0.0)]
	var wind_tick := maxi(1, int(first["start"]) - anticipation_ticks(int(first["start"])))
	beats.append(_beat(wind_tick, poses["windup"], "out", float(poses["windup_root"])))

	for index in hits.size():
		var hit: Dictionary = hits[index]
		var contact: Dictionary = PoseLibrary.mirror_pose(poses["contact"]) if index % 2 == 1 else poses["contact"]
		var root := float(poses["contact_root"]) + jitter_root(seed, "contact:%d" % index, 0.012)
		beats.append(_beat(int(hit["start"]), contact, "snap", root))
		var hold := mini(duration - 1, maxi(int(hit["start"]), int(hit["end"])))
		if hold > int(hit["start"]):
			beats.append(_beat(hold, contact, "smooth", root))

	var last_end := int(last["end"])
	var follow_tick := mini(duration - 1, maxi(last_end + 3, int(round(float(last_end) + float(duration - last_end) * 0.38))))
	if follow_tick > last_end:
		beats.append(_beat(follow_tick, poses["follow"], "out", float(poses["follow_root"]) + (0.01 if air else 0.0)))
	beats.append(_beat(duration, poses["end"], "smooth", float(poses["end_root"])))
	return compile(id, duration, beats, false)


## One special move, including the kind-specific anticipation beats (leap, dive,
## vanish, guard, charge) that make specials read differently from normals.
static func build_special_clip(id: String, move: Dictionary, kind: String, profile: Dictionary, seed: String) -> Dictionary:
	var motion := PoseLibrary.motion_for_special(kind)
	var heavy := kind == "slam" or kind == "meteor" or kind == "bomb" or kind == "rush" or kind == "stand"
	var poses := PoseLibrary.build_strike_poses(profile, motion, seed, {"heavy": heavy})
	var finisher := PoseLibrary.finisher_poses(profile, seed)
	var duration := maxi(1, int(move.get("duration", 40)))
	var hits := hits_for(move)
	if hits.is_empty():
		hits = [empty_hit(duration)]
	var first: Dictionary = hits[0]
	var last: Dictionary = hits[hits.size() - 1]
	var beats := [_beat(0, poses["stance"], "smooth", 0.0)]

	var extras := special_extra_beats(kind, move, profile, poses, seed)
	var first_extra := INF
	for beat in extras:
		first_extra = minf(first_extra, float(beat["tick"]))
	var wind_tick := int(maxf(1.0, minf(first_extra - 1.0, float(int(first["start"]) - anticipation_ticks(int(first["start"]))))))
	beats.append(_beat(wind_tick, poses["windup"], "out", float(poses["windup_root"])))
	beats.append_array(extras)

	var finisher_kind := FINISHER_KINDS.has(kind)
	for index in hits.size():
		var hit: Dictionary = hits[index]
		var is_finisher: bool = finisher_kind and hits.size() > 1 and index == hits.size() - 1
		var base_pose: Dictionary
		if is_finisher:
			base_pose = finisher["contact"]
		elif index % 2 == 1:
			base_pose = PoseLibrary.mirror_pose(poses["contact"])
		else:
			base_pose = poses["contact"]
		var root := float(finisher["contact_root"]) if is_finisher else float(poses["contact_root"]) + jitter_root(seed, "special-contact:%d" % index, 0.015)
		beats.append(_beat(int(hit["start"]), base_pose, "snap", root))
		var hold := mini(duration - 1, maxi(int(hit["start"]) + 1, int(hit["end"])))
		if hold > int(hit["start"]) and hold < duration:
			beats.append(_beat(hold, base_pose, "smooth", root))

	var last_end := int(last["end"])
	var follow_pose: Dictionary = finisher["follow"] if (finisher_kind and hits.size() > 1) else poses["follow"]
	var follow_root: float = float(finisher["follow_root"]) if (finisher_kind and hits.size() > 1) else float(poses["follow_root"])
	var follow_tick := mini(duration - 1, maxi(last_end + 3, int(round(float(last_end) + float(duration - last_end) * 0.4))))
	if follow_tick > last_end:
		beats.append(_beat(follow_tick, follow_pose, "out", follow_root))
	beats.append(_beat(duration, poses["end"], "smooth", float(poses["end_root"])))
	return compile(id, duration, beats, false)


## Kind-specific staging beats. Cleared entirely when the move is too short for
## them (duration <= impact + 2), same as the TS build.
static func special_extra_beats(kind: String, move: Dictionary, profile: Dictionary, poses: Dictionary, seed: String) -> Array:
	var hits := hits_for(move)
	var beats := []
	if hits.is_empty():
		return beats
	var impact := int((hits[0] as Dictionary)["start"])
	var duration := maxi(1, int(move.get("duration", 40)))
	match kind:
		"slam":
			if impact > 14:
				beats.append(_beat(5, PoseLibrary.crouch_pose(profile, 0.2), "out", -0.16))
				beats.append(_beat(round(float(impact) * 0.42), PoseLibrary.leap_pose(profile, seed), "out", 0.38))
				beats.append(_beat(round(float(impact) * 0.72), PoseLibrary.dive_pose(profile, seed), "in", 0.5))
		"meteor":
			if impact > 14:
				beats.append(_beat(4, PoseLibrary.leap_pose(profile, seed), "out", 0.32))
				beats.append(_beat(round(float(impact) * 0.5), PoseLibrary.leap_pose(profile, "%s:hang" % seed), "smooth", 0.55))
				beats.append(_beat(maxi(6, impact - 6), PoseLibrary.dive_pose(profile, seed), "in", 0.22))
		"teleport":
			beats.append(_beat(3, PoseLibrary.vanish_pose(profile, seed), "snap", -0.06))
			beats.append(_beat(maxi(5, impact - 5), PoseLibrary.vanish_pose(profile, "%s:hold" % seed), "smooth", -0.03))
		"counter":
			beats.append(_beat(2, PoseLibrary.guard_pose(profile), "snap", -0.12))
			beats.append(_beat(maxi(4, impact - 4), PoseLibrary.guard_pose(profile), "smooth", -0.1))
		"buff":
			beats.append(_beat(maxi(4, int(round(float(impact) * 0.4))), PoseLibrary.charge_pose(profile, 0.75), "out", -0.2))
			beats.append(_beat(maxi(6, impact - 4), PoseLibrary.resonance_pose(profile, 0.5, seed), "smooth", -0.08))
		"stand":
			beats.append(_beat(maxi(4, int(round(float(impact) * 0.35))), PoseLibrary.spectral_pose(profile, seed), "out", -0.04))
		"beam", "bomb":
			beats.append(_beat(maxi(8, int(round(float(impact) * 0.55))), PoseLibrary.charge_pose(profile, 0.8), "out", -0.14))
		"clone":
			beats.append(_beat(maxi(7, int(round(float(impact) * 0.45))), PoseLibrary.vanish_pose(profile, seed), "out", -0.05))
		_:
			pass
	if kind == "rush" or kind == "barrage" or kind == "stand":
		beats.append(_beat(maxi(6, impact - 6), PoseLibrary.crouch_pose(profile, 0.25), "out", -0.08))
	if duration <= impact + 2:
		beats.clear()
	return beats


# ---------------------------------------------------------------------------
# Ultimate clips
# ---------------------------------------------------------------------------

static func ultimate_kind(spec: Dictionary) -> String:
	var ult: Dictionary = spec.get("ultimate", {}) if spec.get("ultimate") is Dictionary else {}
	return String(ult.get("kind", spec.get("ultimate_kind", "rush")))


static func ultimate_element(spec: Dictionary) -> String:
	var ult: Dictionary = spec.get("ultimate", {}) if spec.get("ultimate") is Dictionary else {}
	return String(ult.get("element", ""))


static func ultimate_seed(spec: Dictionary) -> String:
	return "%s:ultimate:%s:%s" % [spec.get("id", ""), ultimate_kind(spec), ultimate_element(spec)]


static func build_ult_charge(spec: Dictionary, profile: Dictionary) -> Dictionary:
	var id := String(spec.get("id", profile["id"]))
	var length := 92 + AnimHash.hash_index("%s:ult-charge" % id, 21)
	var seed := ultimate_seed(spec)
	var kind := ultimate_kind(spec)
	var stand_flourish := String(profile["archetype"]) == "stand" or kind == "stand"
	var beats := [
		_beat(0, PoseLibrary.stance_for(profile, 0, "ult-charge"), "smooth", 0.0),
		_beat(round(float(length) * 0.16), PoseLibrary.charge_pose(profile, 0.2), "out", -0.1),
		_beat(round(float(length) * 0.38), PoseLibrary.charge_pose(profile, 0.55), "smooth", -0.22),
		_beat(round(float(length) * 0.58), PoseLibrary.charge_pose(profile, 0.9), "smooth", -0.18),
	]
	if stand_flourish:
		beats.append(_beat(round(float(length) * 0.78), PoseLibrary.spectral_pose(profile, seed), "out", 0.02))
	else:
		beats.append(_beat(round(float(length) * 0.78), PoseLibrary.resonance_pose(profile, 0.5, seed), "out", 0.03))
	beats.append(_beat(length, PoseLibrary.charge_pose(profile, 1.0), "smooth", -0.02))
	return compile("%s_ult_charge" % id, length, beats)


static func build_ult_barrage(spec: Dictionary, profile: Dictionary) -> Dictionary:
	var id := String(spec.get("id", profile["id"]))
	var length := 128 + AnimHash.hash_index("%s:ult-barrage" % id, 31)
	var seed := ultimate_seed(spec)
	var poses := PoseLibrary.build_strike_poses(
		profile,
		"greatSlash" if bool(profile["weapon"]) else "barrage",
		"%s:barrage" % seed,
		{"heavy": true}
	)
	var finisher := PoseLibrary.finisher_poses(profile, "%s:barrage-finisher" % seed)
	var beats := [_beat(0, PoseLibrary.guard_pose(profile), "snap", -0.05)]
	var contacts := 7 + AnimHash.hash_index("%s:ult-hits" % id, 3)
	var spacing := maxi(9, int(floor(float(length - 32) / float(contacts))))
	for i in contacts:
		var tick := 6 + i * spacing
		var pose: Dictionary = PoseLibrary.mirror_pose(poses["contact"]) if i % 2 == 1 else poses["contact"]
		beats.append(_beat(tick, pose, "snap", float(poses["contact_root"]) + (0.01 if i % 2 == 0 else -0.01)))
	var finisher_tick := mini(length - 8, 6 + contacts * spacing + 4)
	beats.append(_beat(finisher_tick, finisher["contact"], "snap", float(finisher["contact_root"])))
	var follow_tick := mini(length - 2, maxi(finisher_tick + 4, length - 24))
	beats.append(_beat(follow_tick, finisher["follow"], "out", float(finisher["follow_root"])))
	beats.append(_beat(length, poses["end"], "smooth", 0.0))
	return compile("%s_ult_barrage" % id, length, beats)


static func ultimate_contact_pose(spec: Dictionary, profile: Dictionary, seed: String) -> Dictionary:
	var kind := ultimate_kind(spec)
	if kind == "meteor":
		return {"pose": PoseLibrary.dive_pose(profile, "%s:dive" % seed), "root": -0.12, "follow": PoseLibrary.pulse_pose(profile, "%s:pulse" % seed)}
	if kind == "rush" or kind == "barrage" or kind == "stand":
		var finisher := PoseLibrary.finisher_poses(profile, "%s:finish" % seed)
		return {"pose": finisher["contact"], "root": finisher["contact_root"], "follow": finisher["follow"]}
	var cast := PoseLibrary.build_strike_poses(profile, "cast", "%s:cast" % seed, {"heavy": true})
	return {"pose": cast["contact"], "root": cast["contact_root"], "follow": cast["follow"]}


static func build_ult_finish(spec: Dictionary, profile: Dictionary, ultimate_move: Dictionary) -> Dictionary:
	var id := String(spec.get("id", profile["id"]))
	var duration := maxi(1, int(ultimate_move.get("duration", 60)))
	var windows := hits_for(ultimate_move)
	var hit: Dictionary = windows[0] if not windows.is_empty() else empty_hit(duration)
	var contact_tick := clampi(int(hit["start"]), 1, maxi(1, duration - 1))
	var seed := ultimate_seed(spec)
	var contact := ultimate_contact_pose(spec, profile, seed)
	var charge_a := PoseLibrary.charge_pose(profile, 0.35)
	var charge_b := PoseLibrary.charge_pose(profile, 0.92)
	var stance := PoseLibrary.stance_for(profile, 0, "ult-finish")
	var beats := [
		_beat(0, stance, "smooth", 0.0),
		_beat(round(float(duration) * 0.08), charge_a, "out", -0.08),
		_beat(round(float(duration) * 0.2), charge_b, "smooth", -0.24),
		_beat(round(float(duration) * 0.32), PoseLibrary.merge_pose(charge_b, {
			"head": Vector3(-18, 0, 0),
			"hairBack": Vector3(48, 0, float(profile["hair_flow"]) * 4.0),
		}), "smooth", -0.14),
		_beat(contact_tick, contact["pose"], "snap", float(contact["root"])),
		_beat(mini(duration - 1, contact_tick + 5), contact["pose"], "smooth", float(contact["root"])),
		_beat(mini(duration - 1, contact_tick + int(round(float(duration) * 0.08))), contact["follow"], "out", float(contact["root"]) - 0.02),
		_beat(mini(duration - 1, contact_tick + int(round(float(duration) * 0.22))), PoseLibrary.guard_pose(profile), "smooth", -0.05),
		_beat(duration, stance, "smooth", 0.0),
	]
	return compile("%s_ult_finish" % id, duration, beats)


static func build_ult_clips(spec: Dictionary, profile: Dictionary, ultimate_move: Dictionary) -> Dictionary:
	var id := String(spec.get("id", profile["id"]))
	return {
		"%s_ult_charge" % id: build_ult_charge(spec, profile),
		"%s_ult_barrage" % id: build_ult_barrage(spec, profile),
		"%s_ult_finish" % id: build_ult_finish(spec, profile, ultimate_move),
	}


# ---------------------------------------------------------------------------
# Public entry points
# ---------------------------------------------------------------------------

## Compile one action clip from a move dictionary (the JSON schema envelope).
## Specials route through build_special_clip so kind staging beats survive.
static func compile_action(spec_id: String, move: Dictionary, profile: Dictionary) -> Dictionary:
	var id := String(move.get("clip_id", move.get("id", spec_id)))
	var ability: Dictionary = move.get("ability", {}) if move.get("ability") is Dictionary else {}
	var kind := String(ability.get("kind", ""))
	var motion := String(move.get("motion", "jab"))
	if kind != "" and kind != "ultimate":
		var element := String(ability.get("element", ""))
		return build_special_clip(id, move, kind, profile, "%s:%s:%s" % [id, kind, element])
	var heavy := bool(move.get("heavy", false))
	var air := bool(move.get("air", false)) or motion == "airKick" or motion == "airSlam"
	var seed := "%s:%s" % [id, motion]
	var poses := PoseLibrary.build_strike_poses(profile, motion, seed, {"heavy": heavy, "air": air})
	return build_move_clip(id, move, poses, seed, air)


## Compile the full 31-clip bank for one fighter: 16 common states, 8 normals,
## 4 specials and 3 ultimate clips (25 fighters -> 775 clips).
static func compile_set(spec: Dictionary, moves: Dictionary, profile: Dictionary) -> Dictionary:
	var clips := compile_common(profile)
	var id := String(spec.get("id", profile["id"]))

	for i in 8:
		var mid := "%s_n%d" % [id, i]
		if not moves.has(mid):
			continue
		var move: Dictionary = moves[mid]
		var motion := String(move.get("motion", DEFAULT_NORMAL_MOTIONS[i]))
		var heavy: bool = i == 3 or i == 4 or i == 5 or i == 7
		var air: bool = i == 6 or i == 7
		var seed := "n%d:%s" % [i, motion]
		var poses := PoseLibrary.build_strike_poses(profile, motion, seed, {"heavy": heavy, "air": air})
		var clip_id := "%s_anim_n%d" % [id, i]
		clips[clip_id] = build_move_clip(clip_id, move, poses, seed, air)

	for i in 4:
		var mid := "%s_s%d" % [id, i]
		if not moves.has(mid):
			continue
		var move: Dictionary = moves[mid]
		var ability: Dictionary = move.get("ability", {}) if move.get("ability") is Dictionary else {}
		var kind := String(ability.get("kind", ""))
		if kind == "" or kind == "ultimate":
			kind = String(DEFAULT_SPECIAL_KINDS[i])
		var element := String(ability.get("element", ""))
		var clip_id := "%s_anim_s%d" % [id, i]
		clips[clip_id] = build_special_clip(clip_id, move, kind, profile, "s%d:%s:%s" % [i, kind, element])

	var ult_id := "%s_ult" % id
	if moves.has(ult_id):
		var ult_clips := build_ult_clips(spec, profile, moves[ult_id])
		for key in ult_clips.keys():
			clips[key] = ult_clips[key]
	return clips
