class_name PoseLibrary
extends RefCounted
## Procedural pose library — port of src/fighters/roster/PoseLibrary.ts.
##
## Poses are authored as partial dictionaries of bone rotations in DEGREES
## (Vector3 xyz Euler, matching the TS partial poses). Unspecified bones fall
## back to BASE_POSE in the compiler, exactly like the handcrafted fighters.
##
## Silhouette first, frame data second: every archetype gets its own stance
## width, guard height, head carriage and cloth/hair lag; every motion tag gets
## a purpose-built anticipation / contact / follow-through pose.
##
## Everything is seeded from the fighter id through AnimHash, never random, so
## two builds of the same spec produce identical clips.
##
## Bone key vocabulary (TS camelCase kept for parity with the clip data):
##   hips spine chest neck head shoulderL/R upperArmL/R lowerArmL/R handL/R
##   thighL/R shinL/R footL/R hairBack hairL hairR bandTail sash coatL/R
##   tail1 tail2
## Bones without a rig counterpart (bandTail, coatL/R, tail1/2) are ignored by
## the animator when the Skeleton3D has no matching bone.

const BONE_NAMES := [
	"hips", "spine", "chest", "neck", "head",
	"shoulderL", "upperArmL", "lowerArmL", "handL",
	"shoulderR", "upperArmR", "lowerArmR", "handR",
	"thighL", "shinL", "footL", "thighR", "shinR", "footR",
	"hairBack", "hairL", "hairR", "bandTail", "sash", "coatL", "coatR",
	"tail1", "tail2",
]

## Pose bone key -> Skeleton3D bone name from the rig contract.
const RIG_BONE := {
	"hips": "hips", "spine": "spine", "chest": "chest", "neck": "neck", "head": "head",
	"shoulderL": "shoulder_l", "upperArmL": "upperarm_l", "lowerArmL": "lowerarm_l", "handL": "hand_l",
	"shoulderR": "shoulder_r", "upperArmR": "upperarm_r", "lowerArmR": "lowerarm_r", "handR": "hand_r",
	"thighL": "thigh_l", "shinL": "shin_l", "footL": "foot_l",
	"thighR": "thigh_r", "shinR": "shin_r", "footR": "foot_r",
	"hairBack": "hair_1", "hairL": "hair_2", "hairR": "hair_3", "bandTail": "hair_4",
	"sash": "sash_1", "coatL": "sash_2",
}

const ARCHETYPES := [
	"balanced", "rushdown", "zoner", "grappler", "weapon",
	"stand", "tank", "speed", "trickster",
]

## Motion tags accepted by build_strike_poses, plus the lowercase aliases the
## exported JSON may use.
const MOTION_TAGS := [
	"jab", "cross", "palm", "uppercut", "kick", "roundhouse", "sweep",
	"axeKick", "airKick", "airSlam", "weaponSlash", "weaponThrust",
	"greatSlash", "barrage", "grab", "whip", "cast", "stomp",
]

const MOTION_ALIASES := {
	"axekick": "axeKick", "airkick": "airKick", "airslam": "airSlam",
	"weaponslash": "weaponSlash", "weaponthrust": "weaponThrust",
	"greatslash": "greatSlash", "round_house": "roundhouse",
	"uppercut": "uppercut", "barrage": "barrage",
}

const WEAPON_FLOURISH_MOTIONS := ["jab", "cross", "palm", "barrage", "grab"]

const ARCHETYPE_TUNING := {
	"balanced": {"width": 7.0, "drop": -0.03, "arm": 1.0, "guard": 1.0, "bounce": 0.036, "lean": -6.0, "head": 0.5, "aggression": 0.56},
	"rushdown": {"width": 7.7, "drop": -0.045, "arm": 1.08, "guard": 1.04, "bounce": 0.052, "lean": -9.0, "head": -1.0, "aggression": 0.8},
	"zoner": {"width": 6.4, "drop": -0.03, "arm": 0.94, "guard": 1.13, "bounce": 0.028, "lean": -4.0, "head": 1.5, "aggression": 0.36},
	"grappler": {"width": 9.4, "drop": -0.085, "arm": 0.8, "guard": 0.86, "bounce": 0.024, "lean": -10.0, "head": 2.2, "aggression": 0.64},
	"weapon": {"width": 7.4, "drop": -0.04, "arm": 1.02, "guard": 1.0, "bounce": 0.036, "lean": -6.0, "head": 0.0, "aggression": 0.68},
	"stand": {"width": 7.1, "drop": -0.03, "arm": 0.9, "guard": 0.95, "bounce": 0.042, "lean": -2.0, "head": -2.0, "aggression": 0.58},
	"tank": {"width": 9.1, "drop": -0.075, "arm": 0.86, "guard": 0.96, "bounce": 0.02, "lean": -11.0, "head": 3.0, "aggression": 0.5},
	"speed": {"width": 5.9, "drop": -0.02, "arm": 1.05, "guard": 1.16, "bounce": 0.062, "lean": -10.0, "head": -1.2, "aggression": 0.84},
	"trickster": {"width": 7.9, "drop": -0.04, "arm": 0.96, "guard": 0.9, "bounce": 0.047, "lean": -3.0, "head": -3.0, "aggression": 0.62},
}

const HAIR_FLOW := {
	"spiky": 0.45, "swept": 0.7, "upright": 0.58, "long": 1.15, "pompadour": 0.64,
	"wild": 0.95, "bald": 0.12, "short": 0.32, "ponytail": 0.82, "flame": 1.0,
}

const CLOTH_FLOW := {
	"gi": 0.78, "coat": 1.2, "armor": 0.38, "vest": 0.52, "shihakusho": 1.02,
	"captain": 1.15, "suit": 1.08, "school": 1.0, "akatsuki": 1.12, "pirate": 1.04,
}


## Precomputed FNV hashes for the per-bone jitter salts. A pose touches 28
## bones x 3 axes; hashing the salt text once at startup keeps the 775-clip
## build out of the per-frame string-formatting path.
static var _salt_x: Array[int] = []
static var _salt_y: Array[int] = []
static var _salt_z: Array[int] = []
## Memoised stances: identical (id, variant, tone) always jitters to the same
## pose, and a frame track asks for the same stance five times.
static var _stance_cache: Dictionary = {}
static var _air_cache: Dictionary = {}


static func _ensure_salts() -> void:
	if not _salt_x.is_empty():
		return
	_salt_x.resize(BONE_NAMES.size())
	_salt_y.resize(BONE_NAMES.size())
	_salt_z.resize(BONE_NAMES.size())
	for i in BONE_NAMES.size():
		var bone: String = BONE_NAMES[i]
		_salt_x[i] = AnimHash.fnv1a("%s:x" % bone)
		_salt_y[i] = AnimHash.fnv1a("%s:y" % bone)
		_salt_z[i] = AnimHash.fnv1a("%s:z" % bone)


# ---------------------------------------------------------------------------
# Profile derivation
# ---------------------------------------------------------------------------

## Port of deriveMotionProfile(). `id` seeds every jitter; passing the fighter id
## is required for parity with the TS clips ("" seeds the same stream for every
## fighter, which is only useful for tools).
static func derive_motion_profile(style: Dictionary, archetype: String, id: String = "") -> Dictionary:
	var base: Dictionary = ARCHETYPE_TUNING.get(archetype, ARCHETYPE_TUNING["balanced"])
	var bulk := clampf(float(style.get("bulk", 1.0)), 0.84, 1.3)
	var weapon_id := String(style.get("weapon", "none"))
	var has_weapon := weapon_id != "" and weapon_id != "none"
	var seed_text := id
	var weapon_hand := "R"
	if weapon_id == "threeSwords" or weapon_id == "staff" or weapon_id == "gunbai":
		weapon_hand = "both"
	var hair_type := String(style.get("hairType", "short"))
	var outfit := String(style.get("outfit", "gi"))
	var palette: Dictionary = style.get("palette", {})
	var width_scale := 0.92 + bulk * 0.08
	var profile := {
		"id": id,
		"archetype": archetype,
		"stance_width": AnimHash.rounded(float(base["width"]) * width_scale + (0.35 if has_weapon else 0.0) + _r(seed_text, "stance-width", 0.35), 2),
		"stance_drop": AnimHash.rounded(float(base["drop"]) + (bulk - 1.0) * -0.05 + _r(seed_text, "stance-drop", 0.012), 3),
		"arm_height": AnimHash.rounded(float(base["arm"]) * (1.02 - (bulk - 1.0) * 0.16), 3),
		"guard_height": AnimHash.rounded(float(base["guard"]) + (0.04 if has_weapon else 0.0) + _r(seed_text, "guard-height", 0.03), 3),
		"bounce": AnimHash.rounded(float(base["bounce"]) * (0.9 + AnimHash.seeded_unit(seed_text, "bounce") * 0.25), 4),
		"lean": AnimHash.rounded(float(base["lean"]) + _r(seed_text, "lean", 1.2), 2),
		"head_carry": AnimHash.rounded(float(base["head"]) + _r(seed_text, "head", 0.7), 2),
		"aggression": AnimHash.rounded(clampf(float(base["aggression"]) + _r(seed_text, "aggression", 0.05), 0.2, 0.95), 3),
		"bulk": bulk,
		"weapon": has_weapon,
		"weapon_hand": weapon_hand,
		"dual_weapon": weapon_id == "threeSwords",
		"hair_type": hair_type,
		"outfit": outfit,
		"traits": style.get("traits", []),
		"hair_flow": AnimHash.rounded(float(HAIR_FLOW.get(hair_type, 0.32)) * (0.86 + AnimHash.seeded_unit(seed_text, "hair") * 0.28), 3),
		"cloth_flow": AnimHash.rounded(float(CLOTH_FLOW.get(outfit, 0.78)) * (0.88 + AnimHash.seeded_unit(seed_text, "cloth") * 0.24), 3),
		"sash_flow": AnimHash.rounded((1.0 if outfit == "gi" else 0.55) * (0.9 + AnimHash.seeded_unit(seed_text, "sash") * 0.2), 3),
		"idle_ticks": 150 + int(AnimHash.seeded_unit(seed_text, "idle-ticks") * 43.0),
		"weapon_metal": String(style.get("weaponMetal", palette.get("accent", "#cccccc"))),
		"seed": AnimHash.fnv1a(seed_text),
	}
	return profile


## Convenience wrapper for a fighter JSON envelope (id/archetype/style).
static func derive_profile_from_spec(spec: Dictionary) -> Dictionary:
	return derive_motion_profile(
		spec.get("style", {}),
		String(spec.get("archetype", "balanced")),
		String(spec.get("id", ""))
	)


static func _r(seed_text: String, salt: Variant, amount: float) -> float:
	return AnimHash.jitter(seed_text, salt, amount)


# ---------------------------------------------------------------------------
# Pose helpers
# ---------------------------------------------------------------------------

## Only the bones actually authored in the pose get jitter, matching TS.
static func apply_jitter(pose: Dictionary, seed: String, amount: float = 1.1) -> Dictionary:
	_ensure_salts()
	var base := AnimHash.fnv1a(seed)
	var out := {}
	for i in BONE_NAMES.size():
		var bone: String = BONE_NAMES[i]
		if not pose.has(bone):
			continue
		var v: Vector3 = pose[bone]
		out[bone] = Vector3(
			AnimHash.rounded(v.x + AnimHash.jitter_from_base(base, _salt_x[i], amount), 2),
			AnimHash.rounded(v.y + AnimHash.jitter_from_base(base, _salt_y[i], amount * 0.75), 2),
			AnimHash.rounded(v.z + AnimHash.jitter_from_base(base, _salt_z[i], amount * 0.75), 2)
		)
	return out


static func merge_pose(base: Dictionary, patch: Dictionary) -> Dictionary:
	var out := base.duplicate()
	out.merge(patch, true)
	return out


## Blend two partial poses. A bone authored in only one side passes through
## untouched, matching the TS blend (no implicit BASE_POSE fill here).
static func blend_poses(a: Dictionary, b: Dictionary, t: float) -> Dictionary:
	var k := clampf(t, 0.0, 1.0)
	var out := {}
	for bone in BONE_NAMES:
		var has_a := a.has(bone)
		var has_b := b.has(bone)
		if not has_a and not has_b:
			continue
		if not has_a:
			out[bone] = b[bone]
			continue
		if not has_b:
			out[bone] = a[bone]
			continue
		var av: Vector3 = a[bone]
		var bv: Vector3 = b[bone]
		out[bone] = Vector3(
			AnimHash.rounded(av.x + (bv.x - av.x) * k, 2),
			AnimHash.rounded(av.y + (bv.y - av.y) * k, 2),
			AnimHash.rounded(av.z + (bv.z - av.z) * k, 2)
		)
	return out


## Mirror across the sagittal plane: swaps the L/R chains, flips yaw/roll.
static func mirror_pose(pose: Dictionary) -> Dictionary:
	var out := {}
	for bone in BONE_NAMES:
		if not pose.has(bone):
			continue
		var target: String = bone
		if bone.ends_with("L"):
			target = bone.substr(0, bone.length() - 1) + "R"
		elif bone.ends_with("R"):
			target = bone.substr(0, bone.length() - 1) + "L"
		var v: Vector3 = pose[bone]
		out[target] = Vector3(v.x, -v.y, -v.z)
	return out


## Sample a normalised phase track of {at, pose, root_y} entries.
static func sample_track(phase: float, keys: Array) -> Dictionary:
	if keys.is_empty():
		return {"pose": {}, "root_y": 0.0}
	var p := clampf(phase, 0.0, 1.0)
	var a: Dictionary = keys[0]
	var b: Dictionary = keys[keys.size() - 1]
	for i in keys.size() - 1:
		var ka: Dictionary = keys[i]
		var kb: Dictionary = keys[i + 1]
		if p >= float(ka["at"]) and p <= float(kb["at"]):
			a = ka
			b = kb
			break
	var span := float(b["at"]) - float(a["at"])
	var t := 0.0 if span <= 0.0 else (p - float(a["at"])) / span
	return {
		"pose": blend_poses(a["pose"], b["pose"], t),
		"root_y": AnimHash.rounded(float(a["root_y"]) + (float(b["root_y"]) - float(a["root_y"])) * t, 3),
	}


## Normalise a motion tag coming from JSON (camelCase or lowercase).
static func normalize_motion(tag: String) -> String:
	if MOTION_TAGS.has(tag):
		return tag
	var key := tag.to_lower()
	if MOTION_ALIASES.has(key):
		return String(MOTION_ALIASES[key])
	return "jab"


## Special kind -> motion tag, port of motionForSpecial().
static func motion_for_special(kind: String) -> String:
	match kind:
		"beam", "projectile", "bomb", "zone", "buff", "clone":
			return "cast"
		"rush", "barrage":
			return "barrage"
		"teleport":
			return "whip"
		"slam":
			return "stomp"
		"counter":
			return "weaponSlash"
		"grab":
			return "grab"
		"stand":
			return "barrage"
		"meteor":
			return "airSlam"
		_:
			return "cast"


# ---------------------------------------------------------------------------
# Base stances
# ---------------------------------------------------------------------------

## Neutral fighting stance. `variant` widens the base and shifts weight, which
## is what lets 25 fighters share one stance builder without reading alike.
static func stance_for(profile: Dictionary, variant: int = 0, tone: String = "neutral") -> Dictionary:
	var key := "%s|%d|%s" % [profile["id"], variant, tone]
	var cached: Variant = _stance_cache.get(key)
	if cached is Dictionary:
		return cached
	var pose := _stance_uncached(profile, variant, tone)
	if _stance_cache.size() > 1024:
		_stance_cache.clear()
	_stance_cache[key] = pose
	return pose


static func _stance_uncached(profile: Dictionary, variant: int, tone: String) -> Dictionary:
	var lean: float = profile["lean"]
	var head_carry: float = profile["head_carry"]
	var aggression: float = profile["aggression"]
	var bulk: float = profile["bulk"]
	var hair_flow: float = profile["hair_flow"]
	var cloth_flow: float = profile["cloth_flow"]
	var sash_flow: float = profile["sash_flow"]
	var w: float = float(profile["stance_width"]) + variant * 0.28
	var bulk_knee := 14.0 + (bulk - 1.0) * 10.0
	var weapon: bool = profile["weapon"]
	var archetype: String = profile["archetype"]
	var arms: Dictionary

	if weapon:
		if String(profile["weapon_hand"]) == "both":
			arms = {
				"upperArmR": Vector3(-38.0 - aggression * 6.0, -4.0, -24.0),
				"lowerArmR": Vector3(-76.0, 0.0, 16.0),
				"handR": Vector3(-18.0, 0.0, -4.0),
				"upperArmL": Vector3(-36.0 - aggression * 4.0, 4.0, 22.0),
				"lowerArmL": Vector3(-80.0, 0.0, -18.0),
				"handL": Vector3(-14.0, 0.0, 4.0),
			}
		else:
			arms = {
				"upperArmR": Vector3(-34.0 - aggression * 7.0, -5.0, -25.0),
				"lowerArmR": Vector3(-73.0, 0.0, 17.0),
				"handR": Vector3(-20.0, 0.0, -3.0),
				"upperArmL": Vector3(-16.0, 6.0, 25.0),
				"lowerArmL": Vector3(-64.0, 0.0, -17.0),
				"handL": Vector3(10.0, 0.0, 0.0),
			}
	else:
		match archetype:
			"rushdown":
				arms = {
					"upperArmR": Vector3(-34.0, 0.0, -20.0),
					"lowerArmR": Vector3(-62.0, 0.0, 12.0),
					"upperArmL": Vector3(-12.0, 0.0, 26.0),
					"lowerArmL": Vector3(-52.0, 0.0, -18.0),
					"handL": Vector3(10.0, 0.0, 0.0),
					"handR": Vector3(12.0, 0.0, 0.0),
				}
			"zoner":
				arms = {
					"upperArmR": Vector3(-44.0, 0.0, -15.0),
					"lowerArmR": Vector3(-48.0, 0.0, 10.0),
					"upperArmL": Vector3(-34.0, 8.0, 22.0),
					"lowerArmL": Vector3(-86.0, 0.0, -20.0),
					"handL": Vector3(8.0, 0.0, 0.0),
					"handR": Vector3(6.0, 0.0, 0.0),
				}
			"grappler":
				arms = {
					"upperArmR": Vector3(-10.0, 0.0, -35.0),
					"lowerArmR": Vector3(-56.0, 0.0, 24.0),
					"upperArmL": Vector3(-8.0, 0.0, 35.0),
					"lowerArmL": Vector3(-56.0, 0.0, -24.0),
					"handL": Vector3(15.0, 0.0, 8.0),
					"handR": Vector3(15.0, 0.0, -8.0),
				}
			"stand":
				arms = {
					"upperArmL": Vector3(-50.0, 18.0, 26.0),
					"lowerArmL": Vector3(-98.0, 0.0, -42.0),
					"handL": Vector3(8.0, 0.0, -18.0),
					"upperArmR": Vector3(-8.0, -6.0, -22.0),
					"lowerArmR": Vector3(-38.0, 0.0, 10.0),
					"handR": Vector3(12.0, 0.0, 0.0),
				}
			"tank":
				arms = {
					"upperArmR": Vector3(-20.0, 0.0, -28.0),
					"lowerArmR": Vector3(-82.0, 0.0, 18.0),
					"upperArmL": Vector3(-18.0, 0.0, 28.0),
					"lowerArmL": Vector3(-80.0, 0.0, -18.0),
					"handL": Vector3(12.0, 0.0, 0.0),
					"handR": Vector3(12.0, 0.0, 0.0),
				}
			"speed":
				arms = {
					"upperArmR": Vector3(-18.0, 0.0, -18.0),
					"lowerArmR": Vector3(-54.0, 0.0, 10.0),
					"upperArmL": Vector3(-12.0, 0.0, 18.0),
					"lowerArmL": Vector3(-48.0, 0.0, -10.0),
					"handL": Vector3(8.0, 0.0, 0.0),
					"handR": Vector3(8.0, 0.0, 0.0),
				}
			"trickster":
				arms = {
					"upperArmR": Vector3(-30.0, -8.0, -24.0),
					"lowerArmR": Vector3(-68.0, 0.0, 14.0),
					"upperArmL": Vector3(-6.0, 10.0, 30.0),
					"lowerArmL": Vector3(-42.0, 0.0, -20.0),
					"handL": Vector3(5.0, 0.0, -10.0),
					"handR": Vector3(15.0, 0.0, 0.0),
				}
			_:
				arms = {
					"upperArmR": Vector3(-26.0, 0.0, -20.0),
					"lowerArmR": Vector3(-68.0, 0.0, 12.0),
					"upperArmL": Vector3(-14.0, 0.0, 23.0),
					"lowerArmL": Vector3(-60.0, 0.0, -16.0),
					"handL": Vector3(10.0, 0.0, 0.0),
					"handR": Vector3(12.0, 0.0, 0.0),
				}

	var guard_bend: float = profile["guard_height"]
	var weapon_lift := 4.0 if weapon else 0.0
	var la: Vector3 = arms.get("lowerArmL", Vector3(-60.0, 0.0, -16.0))
	var ra: Vector3 = arms.get("lowerArmR", Vector3(-68.0, 0.0, 12.0))
	var ual: Vector3 = arms.get("upperArmL", Vector3(-14.0, 0.0, 23.0))
	var uar: Vector3 = arms.get("upperArmR", Vector3(-26.0, 0.0, -20.0))

	var pose := {
		"hips": Vector3(0.0, variant * 1.2, 0.0),
		"spine": Vector3(lean + 2.0 + head_carry * 0.4, variant * 0.8, 0.0),
		"chest": Vector3(3.0 + head_carry * 0.3, -variant * 0.5, 0.0),
		"neck": Vector3(0.0, 0.0, 0.0),
		"head": Vector3(
			1.0 + head_carry,
			head_carry * -1.6 + variant * 0.6,
			-4.0 if archetype == "trickster" else head_carry * 0.4
		),
		"lowerArmL": Vector3(-absf(la.x) * guard_bend, 0.0, la.z),
		"lowerArmR": Vector3(-absf(ra.x) * guard_bend, 0.0, ra.z),
		"upperArmL": Vector3(ual.x, ual.y, ual.z),
		"upperArmR": Vector3(uar.x, uar.y, uar.z - weapon_lift),
		"thighL": Vector3(-7.0 - (bulk - 1.0) * 4.0, variant * 1.4, w),
		"shinL": Vector3(bulk_knee, 0.0, 0.0),
		"footL": Vector3(-8.0, 0.0, 0.0),
		"thighR": Vector3(-5.0 - (bulk - 1.0) * 3.0, -variant * 1.1, -w + bulk * 0.8),
		"shinR": Vector3(bulk_knee - 2.0, 0.0, 0.0),
		"footR": Vector3(-7.0, 0.0, 0.0),
		"hairBack": Vector3(-3.0 - aggression * 4.0, 0.0, hair_flow * 1.2),
		"hairL": Vector3(hair_flow * 2.0, 0.0, hair_flow * 1.5),
		"hairR": Vector3(hair_flow * 2.0, 0.0, -hair_flow * 1.5),
	}
	# Arms carry hand rotations from the archetype table; merge them in verbatim.
	for key in ["handL", "handR", "shoulderL", "shoulderR"]:
		if arms.has(key):
			pose[key] = arms[key]

	if String(profile["outfit"]) == "gi":
		pose["bandTail"] = Vector3(4.0 + sash_flow * 2.0, 0.0, sash_flow * 1.4)
		pose["sash"] = Vector3(3.0, 0.0, sash_flow * 1.6)
	else:
		pose["coatL"] = Vector3(4.0 + cloth_flow * 2.0, 0.0, cloth_flow * 1.7)
		pose["coatR"] = Vector3(4.0 + cloth_flow * 2.0, 0.0, -cloth_flow * 1.7)
		pose["sash"] = Vector3(2.0, 0.0, sash_flow)
	var traits: Array = profile.get("traits", [])
	if traits.has("tail"):
		pose["tail1"] = Vector3(52.0 + hair_flow * 3.0, 0.0, 8.0)
		pose["tail2"] = Vector3(18.0, 0.0, 6.0)
	return apply_jitter(pose, "%s:stance:%d:%s" % [profile["id"], variant, tone], 1.15)


## Airborne silhouette: knees tucked, cloth and hair streaming up.
static func air_stance(profile: Dictionary, tone: String = "air") -> Dictionary:
	var key := "%s|%s" % [profile["id"], tone]
	var cached: Variant = _air_cache.get(key)
	if cached is Dictionary:
		return cached
	var pose := _air_stance_uncached(profile, tone)
	if _air_cache.size() > 512:
		_air_cache.clear()
	_air_cache[key] = pose
	return pose


static func _air_stance_uncached(profile: Dictionary, tone: String) -> Dictionary:
	var lean: float = profile["lean"]
	var head_carry: float = profile["head_carry"]
	var aggression: float = profile["aggression"]
	var hair_flow: float = profile["hair_flow"]
	var cloth_flow: float = profile["cloth_flow"]
	var sash_flow: float = profile["sash_flow"]
	var w: float = float(profile["stance_width"]) * 0.8
	var pose := {
		"spine": Vector3(lean * 0.6, 0.0, 0.0),
		"chest": Vector3(2.0, 0.0, 0.0),
		"head": Vector3(2.0 + head_carry, -2.0, 0.0),
		"thighL": Vector3(-44.0, 0.0, w),
		"shinL": Vector3(68.0, 0.0, 0.0),
		"footL": Vector3(-20.0, 0.0, 0.0),
		"thighR": Vector3(-22.0, 0.0, -w),
		"shinR": Vector3(48.0, 0.0, 0.0),
		"footR": Vector3(-10.0, 0.0, 0.0),
		"upperArmL": Vector3(-30.0 - aggression * 8.0, 0.0, 38.0),
		"lowerArmL": Vector3(-44.0, 0.0, -10.0),
		"upperArmR": Vector3(-28.0 - aggression * 10.0, 0.0, -38.0),
		"lowerArmR": Vector3(-42.0, 0.0, 10.0),
		"hairBack": Vector3(18.0 + hair_flow * 8.0, 0.0, hair_flow * 2.0),
		"hairL": Vector3(12.0, 0.0, 5.0),
		"hairR": Vector3(12.0, 0.0, -5.0),
		"coatL": Vector3(36.0 + cloth_flow * 10.0, 0.0, 8.0),
		"coatR": Vector3(36.0 + cloth_flow * 10.0, 0.0, -8.0),
		"sash": Vector3(28.0 + sash_flow * 8.0, 0.0, 0.0),
		"bandTail": Vector3(28.0, 0.0, sash_flow * 2.0),
	}
	return apply_jitter(pose, "%s:air:%s" % [profile["id"], tone], 1.2)


static func guard_pose(profile: Dictionary) -> Dictionary:
	var lean: float = profile["lean"]
	var head_carry: float = profile["head_carry"]
	var w: float = profile["stance_width"]
	var pose := merge_pose(stance_for(profile, 0, "guard"), {
		"spine": Vector3(lean - 2.0, 0.0, 0.0),
		"chest": Vector3(5.0, 0.0, 0.0),
		"head": Vector3(4.0 + head_carry, 0.0, 0.0),
		"thighL": Vector3(-30.0, 0.0, w + 0.6),
		"shinL": Vector3(58.0, 0.0, 0.0),
		"footL": Vector3(-16.0, 0.0, 0.0),
		"thighR": Vector3(-18.0, 0.0, -w - 0.4),
		"shinR": Vector3(44.0, 0.0, 0.0),
		"upperArmL": Vector3(-68.0, 12.0, 18.0),
		"lowerArmL": Vector3(-98.0, 0.0, -36.0),
		"handL": Vector3(0.0, 0.0, -18.0),
		"upperArmR": Vector3(-62.0, -12.0, -18.0),
		"lowerArmR": Vector3(-102.0, 0.0, 36.0),
		"handR": Vector3(0.0, 0.0, 18.0),
		"coatL": Vector3(16.0, 0.0, 10.0),
		"coatR": Vector3(16.0, 0.0, -10.0),
		"sash": Vector3(10.0, 0.0, 2.0),
	})
	return apply_jitter(pose, "%s:guard" % profile["id"], 0.9)


static func crouch_pose(profile: Dictionary, phase: float = 0.0) -> Dictionary:
	var lean: float = profile["lean"]
	var head_carry: float = profile["head_carry"]
	var hair_flow: float = profile["hair_flow"]
	var w: float = profile["stance_width"]
	var breath := sin(phase * PI * 2.0) * 0.8
	var pose := merge_pose(stance_for(profile, 0, "crouch"), {
		"spine": Vector3(lean - 8.0 + breath * 0.4, 0.0, 0.0),
		"chest": Vector3(5.0, 0.0, 0.0),
		"head": Vector3(7.0 + head_carry, 2.0 + breath, 0.0),
		"thighL": Vector3(-64.0, 0.0, w + 1.0),
		"shinL": Vector3(112.0, 0.0, 0.0),
		"footL": Vector3(-36.0, 0.0, 0.0),
		"thighR": Vector3(-58.0, 0.0, -w - 1.0),
		"shinR": Vector3(106.0, 0.0, 0.0),
		"footR": Vector3(-32.0, 0.0, 0.0),
		"upperArmL": Vector3(-36.0, 0.0, 22.0),
		"lowerArmL": Vector3(-74.0, 0.0, -12.0),
		"upperArmR": Vector3(-32.0, 0.0, -22.0),
		"lowerArmR": Vector3(-76.0, 0.0, 12.0),
		"coatL": Vector3(36.0, 0.0, 9.0),
		"coatR": Vector3(36.0, 0.0, -9.0),
		"sash": Vector3(16.0, 0.0, 0.0),
		"hairBack": Vector3(-8.0, 0.0, hair_flow * 2.0),
	})
	return apply_jitter(pose, "%s:crouch" % profile["id"], 0.8)


static func charge_pose(profile: Dictionary, phase: float = 0.5) -> Dictionary:
	var lean: float = profile["lean"]
	var hair_flow: float = profile["hair_flow"]
	var cloth_flow: float = profile["cloth_flow"]
	var w: float = profile["stance_width"]
	var power := clampf(phase, 0.0, 1.0)
	var flare := 10.0 + power * 28.0
	var pose := merge_pose(stance_for(profile, 0, "charge"), {
		"spine": Vector3(lean - 4.0 - power * 6.0, 0.0, 0.0),
		"chest": Vector3(-4.0 - power * 6.0, 0.0, 0.0),
		"head": Vector3(-8.0 - power * 14.0, 0.0, 0.0),
		"thighL": Vector3(-34.0 - power * 12.0, 0.0, w + 5.0),
		"shinL": Vector3(64.0 + power * 18.0, 0.0, 0.0),
		"thighR": Vector3(-31.0 - power * 12.0, 0.0, -w - 5.0),
		"shinR": Vector3(61.0 + power * 18.0, 0.0, 0.0),
		"upperArmL": Vector3(34.0 + power * 16.0, 0.0, 34.0 + power * 10.0),
		"lowerArmL": Vector3(-82.0 - power * 12.0, 0.0, -22.0),
		"upperArmR": Vector3(34.0 + power * 16.0, 0.0, -34.0 - power * 10.0),
		"lowerArmR": Vector3(-82.0 - power * 12.0, 0.0, 22.0),
		"hairBack": Vector3(-12.0 - flare, 0.0, hair_flow * 2.0),
		"hairL": Vector3(-flare * 0.5, 0.0, hair_flow * 3.0),
		"hairR": Vector3(-flare * 0.5, 0.0, -hair_flow * 3.0),
		"coatL": Vector3(20.0 + flare * 0.8, 0.0, cloth_flow * 6.0),
		"coatR": Vector3(20.0 + flare * 0.8, 0.0, -cloth_flow * 6.0),
		"sash": Vector3(12.0 + flare * 0.5, 0.0, 0.0),
		"bandTail": Vector3(12.0 + flare * 0.7, 0.0, 2.0),
	})
	return apply_jitter(pose, "%s:charge" % profile["id"], 1.0)


# ---------------------------------------------------------------------------
# Locomotion frames (phase 0..1; the compiler keys them as a loop)
# ---------------------------------------------------------------------------

static func idle_frame(profile: Dictionary, phase: float) -> Dictionary:
	var lean: float = profile["lean"]
	var head_carry: float = profile["head_carry"]
	var aggression: float = profile["aggression"]
	var hair_flow: float = profile["hair_flow"]
	var cloth_flow: float = profile["cloth_flow"]
	var sash_flow: float = profile["sash_flow"]
	var cycle := phase * PI * 2.0
	var breath := sin(cycle)
	var sway := sin(cycle + 0.8)
	var pose := merge_pose(stance_for(profile, 0, "idle"), {
		"spine": Vector3(lean + 2.0 + breath * 1.2, sway * 1.1, 0.0),
		"chest": Vector3(3.0 + breath * 0.8, sway * 0.6, 0.0),
		"head": Vector3(1.0 + head_carry + breath * 0.6, -head_carry * 1.6 + sway * 1.8, 0.0),
		"upperArmL": Vector3(-14.0 - breath * 1.4, 0.0, 23.0 + sway * 1.3),
		"lowerArmL": Vector3(-60.0 - breath * 2.2, 0.0, -16.0),
		"upperArmR": Vector3(-26.0 - breath * 1.8, 0.0, -20.0 - sway * 1.3),
		"lowerArmR": Vector3(-68.0 - breath * 2.4, 0.0, 12.0),
		"hairBack": Vector3(-3.0 - aggression * 4.0 + breath * 1.4, 0.0, hair_flow * (1.2 + sway * 0.8)),
		"hairL": Vector3(hair_flow * 2.0 + breath, 0.0, hair_flow * 1.5),
		"hairR": Vector3(hair_flow * 2.0 - breath, 0.0, -hair_flow * 1.5),
		"coatL": Vector3(4.0 + cloth_flow * 2.0 + sway * 1.5, 0.0, cloth_flow * 1.7),
		"coatR": Vector3(4.0 + cloth_flow * 2.0 - sway * 1.5, 0.0, -cloth_flow * 1.7),
		"sash": Vector3(3.0 + sway * 1.2, 0.0, sash_flow * 1.6),
	})
	return {
		"pose": apply_jitter(pose, "%s:idle" % profile["id"], 0.5),
		"root_y": AnimHash.rounded(float(profile["stance_drop"]) + breath * float(profile["bounce"]) * 0.4, 3),
	}


static func walk_frame(profile: Dictionary, phase: float) -> Dictionary:
	var lean: float = profile["lean"]
	var head_carry: float = profile["head_carry"]
	var aggression: float = profile["aggression"]
	var hair_flow: float = profile["hair_flow"]
	var cloth_flow: float = profile["cloth_flow"]
	var sash_flow: float = profile["sash_flow"]
	var w: float = profile["stance_width"]
	var cycle := phase * PI * 2.0
	var stride := sin(cycle)
	var lift := maxf(0.0, cos(cycle))
	var guard := 8.0 if profile["weapon"] else 0.0
	var pose := merge_pose(stance_for(profile, 0, "walk"), {
		"spine": Vector3(lean - 1.0, stride * 2.2, 0.0),
		"chest": Vector3(3.0, -stride * 2.6, 0.0),
		"head": Vector3(1.0 + head_carry, stride * 2.4, 0.0),
		"thighL": Vector3(-8.0 + stride * 16.0, 0.0, w),
		"shinL": Vector3(16.0 + lift * 24.0, 0.0, 0.0),
		"footL": Vector3(-8.0 - stride * 6.0, 0.0, 0.0),
		"thighR": Vector3(-8.0 - stride * 16.0, 0.0, -w),
		"shinR": Vector3(16.0 + (1.0 - lift) * 18.0, 0.0, 0.0),
		"footR": Vector3(-8.0 + stride * 6.0, 0.0, 0.0),
		"upperArmL": Vector3(-14.0 - stride * 7.0, 0.0, 23.0 + guard),
		"lowerArmL": Vector3(-60.0 - absf(stride) * 8.0, 0.0, -16.0),
		"upperArmR": Vector3(-26.0 + stride * 9.0, 0.0, -20.0 - guard),
		"lowerArmR": Vector3(-68.0 - absf(stride) * 9.0, 0.0, 12.0),
		"hairBack": Vector3(-3.0 - aggression * 4.0 + absf(stride) * 4.0, 0.0, hair_flow * (2.0 + stride)),
		"coatL": Vector3(4.0 + cloth_flow * 2.0 + maxf(0.0, stride) * 6.0, 0.0, cloth_flow * 2.0),
		"coatR": Vector3(4.0 + cloth_flow * 2.0 + maxf(0.0, -stride) * 6.0, 0.0, -cloth_flow * 2.0),
		"sash": Vector3(3.0 + absf(stride) * 4.0, 0.0, sash_flow * 1.6),
	})
	return {
		"pose": apply_jitter(pose, "%s:walk" % profile["id"], 0.65),
		"root_y": AnimHash.rounded(float(profile["stance_drop"]) + absf(stride) * float(profile["bounce"]) * 0.9, 3),
	}


static func run_frame(profile: Dictionary, phase: float) -> Dictionary:
	var lean: float = profile["lean"]
	var head_carry: float = profile["head_carry"]
	var hair_flow: float = profile["hair_flow"]
	var cloth_flow: float = profile["cloth_flow"]
	var sash_flow: float = profile["sash_flow"]
	var w: float = float(profile["stance_width"]) * 0.8
	var cycle := phase * PI * 2.0
	var stride := sin(cycle)
	var bounce := absf(cos(cycle))
	var pose := merge_pose(stance_for(profile, 0, "run"), {
		"spine": Vector3(lean - 5.0, stride * 3.5, 0.0),
		"chest": Vector3(5.0, -stride * 7.0, 0.0),
		"head": Vector3(-2.0 + head_carry, stride * 5.0, 0.0),
		"thighL": Vector3(-14.0 + stride * 30.0, 0.0, w),
		"shinL": Vector3(24.0 + maxf(0.0, -stride) * 48.0, 0.0, 0.0),
		"footL": Vector3(-12.0 - stride * 10.0, 0.0, 0.0),
		"thighR": Vector3(-14.0 - stride * 30.0, 0.0, -w),
		"shinR": Vector3(24.0 + maxf(0.0, stride) * 48.0, 0.0, 0.0),
		"footR": Vector3(-12.0 + stride * 10.0, 0.0, 0.0),
		"upperArmL": Vector3(10.0 - stride * 26.0, 0.0, 20.0),
		"lowerArmL": Vector3(-72.0 - absf(stride) * 14.0, 0.0, -8.0),
		"upperArmR": Vector3(-36.0 + stride * 26.0, 0.0, -20.0),
		"lowerArmR": Vector3(-70.0 - absf(stride) * 14.0, 0.0, 8.0),
		"hairBack": Vector3(10.0 + hair_flow * 8.0 + bounce * 4.0, 0.0, stride * hair_flow * 2.0),
		"coatL": Vector3(28.0 + cloth_flow * 14.0, 0.0, cloth_flow * 4.0),
		"coatR": Vector3(28.0 + cloth_flow * 14.0, 0.0, -cloth_flow * 4.0),
		"sash": Vector3(24.0 + sash_flow * 10.0, 0.0, stride * 2.0),
		"bandTail": Vector3(22.0, 0.0, stride * 2.0),
	})
	return {
		"pose": apply_jitter(pose, "%s:run" % profile["id"], 0.8),
		"root_y": AnimHash.rounded(float(profile["stance_drop"]) + 0.015 + bounce * float(profile["bounce"]) * 1.6, 3),
	}


static func dash_frame(profile: Dictionary, phase: float) -> Dictionary:
	var lean: float = profile["lean"]
	var hair_flow: float = profile["hair_flow"]
	var cloth_flow: float = profile["cloth_flow"]
	var sash_flow: float = profile["sash_flow"]
	var w: float = profile["stance_width"]
	var cycle := phase * PI * 2.0
	var surge := sin(cycle)
	var pose := merge_pose(stance_for(profile, 0, "dash"), {
		"spine": Vector3(lean - 16.0, surge * 2.0, 0.0),
		"chest": Vector3(10.0, -surge * 2.0, 0.0),
		"head": Vector3(-8.0, 0.0, 0.0),
		"thighL": Vector3(-45.0, 0.0, w * 0.7),
		"shinL": Vector3(30.0, 0.0, 0.0),
		"thighR": Vector3(35.0, 0.0, -w * 0.7),
		"shinR": Vector3(58.0, 0.0, 0.0),
		"footR": Vector3(-10.0, 0.0, 0.0),
		"upperArmL": Vector3(55.0, 0.0, 15.0),
		"lowerArmL": Vector3(-25.0, 0.0, 0.0),
		"upperArmR": Vector3(50.0, 0.0, -15.0),
		"lowerArmR": Vector3(-20.0, 0.0, 0.0),
		"hairBack": Vector3(42.0 + hair_flow * 8.0, 0.0, surge * 3.0),
		"coatL": Vector3(62.0 + cloth_flow * 14.0, 0.0, 8.0),
		"coatR": Vector3(62.0 + cloth_flow * 14.0, 0.0, -8.0),
		"sash": Vector3(46.0 + sash_flow * 10.0, 0.0, 0.0),
	})
	return {
		"pose": apply_jitter(pose, "%s:dash" % profile["id"], 0.7),
		"root_y": AnimHash.rounded(0.02 + surge * 0.01, 3),
	}


static func block_frame(profile: Dictionary, phase: float) -> Dictionary:
	var lean: float = profile["lean"]
	var w: float = profile["stance_width"]
	var brace := sin(phase * PI * 2.0) * 0.8
	var pose := merge_pose(guard_pose(profile), {
		"spine": Vector3(lean - 4.0 + brace, 0.0, 0.0),
		"chest": Vector3(6.0, 0.0, 0.0),
		"head": Vector3(4.0 + brace, 0.0, 0.0),
		"thighL": Vector3(-30.0, 0.0, w + 0.8),
		"shinL": Vector3(58.0, 0.0, 0.0),
		"thighR": Vector3(-18.0, 0.0, -w - 0.6),
		"shinR": Vector3(44.0, 0.0, 0.0),
		"upperArmL": Vector3(-70.0 - brace, 12.0, 18.0),
		"lowerArmL": Vector3(-100.0, 0.0, -36.0),
		"upperArmR": Vector3(-64.0 - brace, -12.0, -18.0),
		"lowerArmR": Vector3(-104.0, 0.0, 36.0),
		"coatL": Vector3(16.0 + brace, 0.0, 10.0),
		"coatR": Vector3(16.0 - brace, 0.0, -10.0),
	})
	return {
		"pose": apply_jitter(pose, "%s:block" % profile["id"], 0.45),
		"root_y": AnimHash.rounded(-0.1 + brace * 0.006, 3),
	}


static func air_up_frame(profile: Dictionary, phase: float) -> Dictionary:
	var hair_flow: float = profile["hair_flow"]
	var cloth_flow: float = profile["cloth_flow"]
	var w: float = profile["stance_width"]
	var cycle := phase * PI * 2.0
	var flutter := sin(cycle)
	var pose := merge_pose(air_stance(profile, "up"), {
		"spine": Vector3(-5.0 + flutter * 1.4, 0.0, 2.0),
		"chest": Vector3(0.0, 0.0, 0.0),
		"head": Vector3(-2.0, 2.0, 1.0),
		"thighL": Vector3(-52.0 + flutter * 4.0, 0.0, w * 0.8),
		"shinL": Vector3(74.0, 0.0, 0.0),
		"thighR": Vector3(-20.0, 0.0, -w * 0.7),
		"shinR": Vector3(52.0, 0.0, 0.0),
		"upperArmL": Vector3(-35.0, 0.0, 43.0),
		"lowerArmL": Vector3(-48.0, 0.0, -8.0),
		"upperArmR": Vector3(-18.0, 0.0, -43.0),
		"lowerArmR": Vector3(-28.0, 0.0, 8.0),
		"hairBack": Vector3(20.0 + hair_flow * 8.0 + flutter * 3.0, 0.0, hair_flow * 2.0),
		"coatL": Vector3(42.0 + cloth_flow * 12.0, 0.0, 8.0),
		"coatR": Vector3(42.0 + cloth_flow * 12.0, 0.0, -8.0),
	})
	return {
		"pose": apply_jitter(pose, "%s:air-up" % profile["id"], 0.8),
		"root_y": AnimHash.rounded(flutter * 0.008, 3),
	}


static func air_down_frame(profile: Dictionary, phase: float) -> Dictionary:
	var hair_flow: float = profile["hair_flow"]
	var cloth_flow: float = profile["cloth_flow"]
	var w: float = profile["stance_width"]
	var cycle := phase * PI * 2.0
	var flutter := sin(cycle)
	var pose := merge_pose(air_stance(profile, "down"), {
		"spine": Vector3(4.0 + flutter, 0.0, -2.0),
		"chest": Vector3(-3.0, 0.0, 0.0),
		"head": Vector3(4.0, -2.0, 0.0),
		"thighL": Vector3(-20.0, 0.0, w * 0.9),
		"shinL": Vector3(36.0, 0.0, 0.0),
		"thighR": Vector3(4.0, 0.0, -w * 0.9),
		"shinR": Vector3(30.0, 0.0, 0.0),
		"upperArmL": Vector3(10.0, 0.0, 58.0),
		"lowerArmL": Vector3(-24.0, 0.0, -5.0),
		"upperArmR": Vector3(14.0, 0.0, -58.0),
		"lowerArmR": Vector3(-22.0, 0.0, 5.0),
		"hairBack": Vector3(-18.0 - hair_flow * 8.0 + flutter * 2.0, 0.0, 0.0),
		"coatL": Vector3(-28.0 - cloth_flow * 10.0, 0.0, 10.0),
		"coatR": Vector3(-28.0 - cloth_flow * 10.0, 0.0, -10.0),
	})
	return {
		"pose": apply_jitter(pose, "%s:air-down" % profile["id"], 0.8),
		"root_y": AnimHash.rounded(-flutter * 0.008, 3),
	}


# ---------------------------------------------------------------------------
# Reactions and ceremony frames
# ---------------------------------------------------------------------------

static func hit_light_pose(profile: Dictionary, intensity: float, seed: String) -> Dictionary:
	var lean: float = profile["lean"]
	var head_carry: float = profile["head_carry"]
	var aggression: float = profile["aggression"]
	var hair_flow: float = profile["hair_flow"]
	var cloth_flow: float = profile["cloth_flow"]
	var w: float = profile["stance_width"]
	var k := clampf(intensity, 0.0, 1.0)
	var recoil := merge_pose(stance_for(profile, 0, "hit-light"), {
		"spine": Vector3(lean + 8.0 * k, -8.0 * k, 0.0),
		"chest": Vector3(3.0 + 10.0 * k, -12.0 * k, 0.0),
		"head": Vector3(1.0 + head_carry + 16.0 * k, -14.0 * k, -3.0 * k),
		"upperArmL": Vector3(-14.0 - 2.0 * k, 0.0, 23.0 + 8.0 * k),
		"lowerArmL": Vector3(-60.0 - 6.0 * k, 0.0, -16.0),
		"upperArmR": Vector3(-26.0 - 8.0 * k, 0.0, -20.0 - 5.0 * k),
		"lowerArmR": Vector3(-68.0, 0.0, 12.0),
		"thighL": Vector3(-7.0 - 10.0 * k, 0.0, w + 0.5),
		"shinL": Vector3(16.0 + 14.0 * k, 0.0, 0.0),
		"thighR": Vector3(-5.0 - 8.0 * k, 0.0, -w),
		"shinR": Vector3(14.0 + 12.0 * k, 0.0, 0.0),
		"hairBack": Vector3(-3.0 - aggression * 4.0 - 8.0 * k, 0.0, hair_flow * 1.2),
		"coatL": Vector3(4.0 + cloth_flow * 2.0 - 10.0 * k, 0.0, cloth_flow * 1.7),
		"coatR": Vector3(4.0 + cloth_flow * 2.0 - 10.0 * k, 0.0, -cloth_flow * 1.7),
	})
	return apply_jitter(recoil, "%s:hit-light:%s" % [profile["id"], seed], 0.6)


static func hit_heavy_pose(profile: Dictionary, intensity: float, seed: String) -> Dictionary:
	var lean: float = profile["lean"]
	var head_carry: float = profile["head_carry"]
	var aggression: float = profile["aggression"]
	var hair_flow: float = profile["hair_flow"]
	var cloth_flow: float = profile["cloth_flow"]
	var sash_flow: float = profile["sash_flow"]
	var w: float = profile["stance_width"]
	var k := clampf(intensity, 0.0, 1.0)
	var recoil := merge_pose(stance_for(profile, 0, "hit-heavy"), {
		"spine": Vector3(lean + 18.0 * k, -15.0 * k, 0.0),
		"chest": Vector3(3.0 + 20.0 * k, -20.0 * k, 0.0),
		"head": Vector3(1.0 + head_carry + 26.0 * k, -22.0 * k, -8.0 * k),
		"upperArmL": Vector3(-14.0 - 14.0 * k, 0.0, 23.0 + 30.0 * k),
		"lowerArmL": Vector3(-60.0 - 8.0 * k, 0.0, -16.0),
		"upperArmR": Vector3(-26.0 - 12.0 * k, 0.0, -20.0 - 24.0 * k),
		"lowerArmR": Vector3(-68.0 - 8.0 * k, 0.0, 12.0),
		"thighL": Vector3(-7.0 - 22.0 * k, 0.0, w + 1.0),
		"shinL": Vector3(16.0 + 36.0 * k, 0.0, 0.0),
		"thighR": Vector3(-5.0 + 16.0 * k, 0.0, -w),
		"shinR": Vector3(14.0 + 16.0 * k, 0.0, 0.0),
		"hairBack": Vector3(-3.0 - aggression * 4.0 - 24.0 * k, 0.0, hair_flow * 2.0),
		"coatL": Vector3(4.0 + cloth_flow * 2.0 - 22.0 * k, 0.0, cloth_flow * 2.0 + 8.0 * k),
		"coatR": Vector3(4.0 + cloth_flow * 2.0 - 22.0 * k, 0.0, -cloth_flow * 2.0 - 8.0 * k),
		"sash": Vector3(3.0 - 14.0 * k, 0.0, sash_flow * 1.6),
	})
	return apply_jitter(recoil, "%s:hit-heavy:%s" % [profile["id"], seed], 0.75)


static func launched_frame(profile: Dictionary, phase: float) -> Dictionary:
	var hair_flow: float = profile["hair_flow"]
	var cycle := phase * PI * 2.0
	var spin := sin(cycle)
	var pose := {
		"spine": Vector3(24.0 + spin * 6.0, 0.0, -6.0),
		"chest": Vector3(16.0, 0.0, 4.0),
		"head": Vector3(28.0, spin * 4.0, 0.0),
		"upperArmL": Vector3(-48.0, 0.0, 68.0 + spin * 8.0),
		"lowerArmL": Vector3(-16.0, 0.0, -20.0),
		"upperArmR": Vector3(-38.0, 0.0, -64.0 + spin * 8.0),
		"lowerArmR": Vector3(-22.0, 0.0, 20.0),
		"thighL": Vector3(-34.0, 0.0, 20.0),
		"shinL": Vector3(52.0, 0.0, 0.0),
		"thighR": Vector3(-14.0, 0.0, -24.0),
		"shinR": Vector3(40.0, 0.0, 0.0),
		"hairBack": Vector3(-36.0, 0.0, hair_flow * 3.0),
		"coatL": Vector3(-42.0, 0.0, 20.0),
		"coatR": Vector3(-42.0, 0.0, -20.0),
		"sash": Vector3(-30.0, 0.0, 0.0),
		"bandTail": Vector3(-30.0, 0.0, 0.0),
	}
	return {
		"pose": apply_jitter(pose, "%s:launched" % profile["id"], 0.9),
		"root_y": AnimHash.rounded(sin(cycle) * 0.02, 3),
	}


static func land_frame(profile: Dictionary, phase: float) -> Dictionary:
	var lean: float = profile["lean"]
	var head_carry: float = profile["head_carry"]
	var sash_flow: float = profile["sash_flow"]
	var w: float = profile["stance_width"]
	var k := 1.0 - clampf(phase, 0.0, 1.0)
	var crouched := merge_pose(stance_for(profile, 0, "land"), {
		"spine": Vector3(lean - 12.0 * k, 0.0, 0.0),
		"chest": Vector3(5.0 + 3.0 * k, 0.0, 0.0),
		"head": Vector3(8.0 * k + head_carry, 0.0, 0.0),
		"thighL": Vector3(-55.0 * k - 7.0, 0.0, w + 1.2 * k),
		"shinL": Vector3(16.0 + 78.0 * k, 0.0, 0.0),
		"footL": Vector3(-8.0 - 22.0 * k, 0.0, 0.0),
		"thighR": Vector3(-52.0 * k - 5.0, 0.0, -w - k),
		"shinR": Vector3(14.0 + 76.0 * k, 0.0, 0.0),
		"footR": Vector3(-7.0 - 20.0 * k, 0.0, 0.0),
		"upperArmL": Vector3(-15.0 - 5.0 * k, 0.0, 48.0 + 6.0 * k),
		"lowerArmL": Vector3(-35.0 - 8.0 * k, 0.0, -10.0),
		"upperArmR": Vector3(-18.0 - 5.0 * k, 0.0, -48.0 - 6.0 * k),
		"lowerArmR": Vector3(-35.0 - 8.0 * k, 0.0, 10.0),
		"coatL": Vector3(30.0 * k + 4.0, 0.0, 15.0 * k + 2.0),
		"coatR": Vector3(30.0 * k + 4.0, 0.0, -15.0 * k - 2.0),
		"sash": Vector3(20.0 * k + 3.0, 0.0, sash_flow),
	})
	return {
		"pose": apply_jitter(crouched, "%s:land:%d" % [profile["id"], int(round(phase * 6.0))], 0.6),
		"root_y": AnimHash.rounded(-0.2 * k + float(profile["stance_drop"]) * 0.4, 3),
	}


static func intro_frame(profile: Dictionary, phase: float) -> Dictionary:
	var lean: float = profile["lean"]
	var archetype: String = profile["archetype"]
	var hair_flow: float = profile["hair_flow"]
	var w: float = profile["stance_width"]
	var stance := stance_for(profile, 0, "intro")
	var signature: Dictionary
	match archetype:
		"weapon":
			signature = merge_pose(stance, {
				"spine": Vector3(lean - 2.0, 18.0, 0.0),
				"chest": Vector3(4.0, 24.0, 0.0),
				"head": Vector3(0.0, -18.0, 0.0),
				"upperArmR": Vector3(-78.0, -10.0, -42.0),
				"lowerArmR": Vector3(-24.0, 0.0, 0.0),
				"handR": Vector3(-35.0, 0.0, 0.0),
				"upperArmL": Vector3(-12.0, 0.0, 30.0),
				"lowerArmL": Vector3(-58.0, 0.0, -18.0),
				"coatL": Vector3(26.0, 0.0, 12.0),
				"coatR": Vector3(26.0, 0.0, -12.0),
			})
		"stand":
			signature = merge_pose(stance, {
				"spine": Vector3(lean + 2.0, -12.0, 0.0),
				"chest": Vector3(6.0, -18.0, 0.0),
				"head": Vector3(-4.0, 16.0, -6.0),
				"upperArmL": Vector3(-64.0, 24.0, 34.0),
				"lowerArmL": Vector3(-116.0, 0.0, -48.0),
				"handL": Vector3(0.0, 0.0, -20.0),
				"upperArmR": Vector3(-4.0, -10.0, -30.0),
				"lowerArmR": Vector3(-42.0, 0.0, 14.0),
				"hairBack": Vector3(-12.0, 0.0, hair_flow * 4.0),
			})
		"grappler":
			signature = merge_pose(stance, {
				"spine": Vector3(lean - 2.0, 0.0, 0.0),
				"chest": Vector3(-4.0, 0.0, 0.0),
				"head": Vector3(-5.0, 0.0, 0.0),
				"upperArmL": Vector3(12.0, 0.0, 62.0),
				"lowerArmL": Vector3(-92.0, 0.0, -28.0),
				"upperArmR": Vector3(12.0, 0.0, -62.0),
				"lowerArmR": Vector3(-92.0, 0.0, 28.0),
				"handL": Vector3(25.0, 0.0, 0.0),
				"handR": Vector3(25.0, 0.0, 0.0),
				"thighL": Vector3(-12.0, 0.0, w + 3.0),
				"thighR": Vector3(-10.0, 0.0, -w - 3.0),
			})
		"speed":
			signature = merge_pose(stance, {
				"spine": Vector3(lean - 4.0, 0.0, 0.0),
				"head": Vector3(6.0, 22.0, -4.0),
				"upperArmL": Vector3(-10.0, 0.0, 42.0),
				"lowerArmL": Vector3(-116.0, 0.0, -34.0),
				"handL": Vector3(0.0, 0.0, -22.0),
				"upperArmR": Vector3(4.0, 0.0, -30.0),
				"lowerArmR": Vector3(-48.0, 0.0, 18.0),
				"thighL": Vector3(-18.0, 0.0, w + 1.0),
				"shinL": Vector3(34.0, 0.0, 0.0),
			})
		"tank":
			signature = merge_pose(stance, {
				"spine": Vector3(lean, 0.0, 0.0),
				"chest": Vector3(8.0, 0.0, 0.0),
				"head": Vector3(2.0, 0.0, 0.0),
				"upperArmL": Vector3(-58.0, 0.0, 18.0),
				"lowerArmL": Vector3(-118.0, 0.0, -24.0),
				"upperArmR": Vector3(-58.0, 0.0, -18.0),
				"lowerArmR": Vector3(-118.0, 0.0, 24.0),
				"handL": Vector3(0.0, 0.0, -10.0),
				"handR": Vector3(0.0, 0.0, 10.0),
			})
		"rushdown":
			signature = merge_pose(stance, {
				"spine": Vector3(lean - 6.0, -8.0, 0.0),
				"chest": Vector3(7.0, -12.0, 0.0),
				"head": Vector3(2.0, 8.0, 0.0),
				"upperArmR": Vector3(-54.0, 0.0, -26.0),
				"lowerArmR": Vector3(-92.0, 0.0, 24.0),
				"handR": Vector3(30.0, 0.0, 0.0),
				"upperArmL": Vector3(-18.0, 0.0, 30.0),
				"lowerArmL": Vector3(-64.0, 0.0, -18.0),
			})
		"zoner":
			signature = merge_pose(stance, {
				"spine": Vector3(lean, 0.0, 0.0),
				"chest": Vector3(2.0, 0.0, 0.0),
				"head": Vector3(1.0, 10.0, 0.0),
				"upperArmL": Vector3(-48.0, 12.0, 26.0),
				"lowerArmL": Vector3(-105.0, 0.0, -38.0),
				"handL": Vector3(0.0, 0.0, -24.0),
				"upperArmR": Vector3(-32.0, -8.0, -34.0),
				"lowerArmR": Vector3(-96.0, 0.0, 30.0),
				"handR": Vector3(-10.0, 0.0, 20.0),
			})
		"trickster":
			signature = merge_pose(stance, {
				"spine": Vector3(lean + 2.0, 14.0, -4.0),
				"chest": Vector3(4.0, 20.0, 0.0),
				"head": Vector3(-4.0, -18.0, 8.0),
				"upperArmL": Vector3(-42.0, 0.0, 56.0),
				"lowerArmL": Vector3(-76.0, 0.0, -18.0),
				"upperArmR": Vector3(4.0, 0.0, -34.0),
				"lowerArmR": Vector3(-30.0, 0.0, 10.0),
				"thighL": Vector3(-14.0, 0.0, w + 3.0),
			})
		_:
			signature = merge_pose(stance, {
				"spine": Vector3(lean, 0.0, 0.0),
				"chest": Vector3(2.0, 0.0, 0.0),
				"head": Vector3(1.0, 0.0, 0.0),
				"upperArmL": Vector3(-70.0, 18.0, 22.0),
				"lowerArmL": Vector3(-112.0, 0.0, -32.0),
				"upperArmR": Vector3(-68.0, -18.0, -22.0),
				"lowerArmR": Vector3(-112.0, 0.0, 32.0),
				"handL": Vector3(0.0, 0.0, -20.0),
				"handR": Vector3(0.0, 0.0, 20.0),
			})

	var frame := sample_track(phase, [
		{"at": 0.0, "pose": merge_pose(stance, {
			"head": Vector3(6.0, 0.0, 0.0),
			"upperArmL": Vector3(-10.0, 0.0, 20.0),
			"lowerArmL": Vector3(-70.0, 0.0, -15.0),
			"upperArmR": Vector3(-10.0, 0.0, -20.0),
			"lowerArmR": Vector3(-72.0, 0.0, 15.0),
		}), "root_y": 0.0},
		{"at": 0.3, "pose": signature, "root_y": 0.015},
		{"at": 0.62, "pose": merge_pose(signature, {
			"spine": Vector3(lean - 4.0, 0.0, 0.0),
			"head": Vector3(-6.0, 0.0, 0.0),
			"hairBack": Vector3(22.0, 0.0, hair_flow * 3.0),
		}), "root_y": 0.005},
		{"at": 0.82, "pose": stance, "root_y": profile["stance_drop"]},
		{"at": 1.0, "pose": stance, "root_y": profile["stance_drop"]},
	])
	return {
		"pose": apply_jitter(frame["pose"], "%s:intro:%d" % [profile["id"], int(round(phase * 12.0))], 0.7),
		"root_y": frame["root_y"],
	}


static func win_frame(profile: Dictionary, phase: float) -> Dictionary:
	var lean: float = profile["lean"]
	var archetype: String = profile["archetype"]
	var hair_flow: float = profile["hair_flow"]
	var cloth_flow: float = profile["cloth_flow"]
	var w: float = profile["stance_width"]
	var cycle := phase * PI * 2.0
	var pump := sin(cycle)
	var stance := stance_for(profile, 0, "win")
	var signature: Dictionary
	match archetype:
		"weapon":
			signature = merge_pose(stance, {
				"spine": Vector3(lean - 2.0, -14.0, 0.0),
				"chest": Vector3(5.0, -20.0, 0.0),
				"head": Vector3(-4.0, 12.0, 0.0),
				"upperArmR": Vector3(-92.0, -14.0, -32.0),
				"lowerArmR": Vector3(-18.0, 0.0, 0.0),
				"handR": Vector3(-30.0, 0.0, 0.0),
				"upperArmL": Vector3(-10.0, 0.0, 34.0),
				"lowerArmL": Vector3(-52.0, 0.0, -14.0),
			})
		"stand":
			signature = merge_pose(stance, {
				"spine": Vector3(lean + 4.0, 16.0, -3.0),
				"chest": Vector3(4.0, 20.0, 0.0),
				"head": Vector3(-4.0, -18.0, -8.0),
				"upperArmL": Vector3(-76.0, 26.0, 38.0),
				"lowerArmL": Vector3(-122.0, 0.0, -50.0),
				"handL": Vector3(0.0, 0.0, -24.0),
				"upperArmR": Vector3(-4.0, -12.0, -30.0),
				"lowerArmR": Vector3(-30.0, 0.0, 10.0),
			})
		"grappler":
			signature = merge_pose(stance, {
				"spine": Vector3(lean - 2.0, 0.0, 0.0),
				"chest": Vector3(-6.0, 0.0, 0.0),
				"head": Vector3(-8.0, 0.0, 0.0),
				"upperArmL": Vector3(28.0, 0.0, 78.0),
				"lowerArmL": Vector3(-88.0, 0.0, -30.0),
				"upperArmR": Vector3(-118.0, -8.0, -20.0),
				"lowerArmR": Vector3(-38.0, 0.0, 10.0),
				"handR": Vector3(30.0, 0.0, 0.0),
				"thighL": Vector3(-12.0, 0.0, w + 3.0),
				"thighR": Vector3(-10.0, 0.0, -w - 3.0),
			})
		"zoner":
			signature = merge_pose(stance, {
				"spine": Vector3(lean - 2.0, 0.0, 0.0),
				"chest": Vector3(0.0, 0.0, 0.0),
				"head": Vector3(-2.0, 6.0, 0.0),
				"upperArmL": Vector3(-88.0, 24.0, 30.0),
				"lowerArmL": Vector3(-142.0, 0.0, -32.0),
				"upperArmR": Vector3(-84.0, -24.0, -30.0),
				"lowerArmR": Vector3(-142.0, 0.0, 32.0),
				"handL": Vector3(0.0, 0.0, -24.0),
				"handR": Vector3(0.0, 0.0, 24.0),
			})
		"tank":
			signature = merge_pose(stance, {
				"spine": Vector3(lean, 0.0, 0.0),
				"chest": Vector3(8.0, 0.0, 0.0),
				"head": Vector3(2.0, 0.0, 0.0),
				"upperArmL": Vector3(-70.0, 0.0, 22.0),
				"lowerArmL": Vector3(-128.0, 0.0, -26.0),
				"upperArmR": Vector3(-70.0, 0.0, -22.0),
				"lowerArmR": Vector3(-128.0, 0.0, 26.0),
			})
		"trickster":
			signature = merge_pose(stance, {
				"spine": Vector3(lean, -12.0, 4.0),
				"chest": Vector3(2.0, -18.0, 0.0),
				"head": Vector3(-4.0, 20.0, 6.0),
				"upperArmL": Vector3(-110.0, 10.0, 42.0),
				"lowerArmL": Vector3(-38.0, 0.0, -16.0),
				"handL": Vector3(20.0, 0.0, 0.0),
				"upperArmR": Vector3(-20.0, -6.0, -26.0),
				"lowerArmR": Vector3(-52.0, 0.0, 12.0),
			})
		"rushdown", "speed":
			signature = merge_pose(stance, {
				"spine": Vector3(lean - 4.0, 0.0, 0.0),
				"chest": Vector3(-8.0, 6.0, 0.0),
				"head": Vector3(-14.0, -6.0, 0.0),
				"upperArmL": Vector3(-14.0, 0.0, 92.0),
				"lowerArmL": Vector3(-108.0, 0.0, -12.0),
				"handL": Vector3(0.0, 0.0, -12.0),
				"upperArmR": Vector3(-112.0, -10.0, -22.0),
				"lowerArmR": Vector3(-36.0, 0.0, 10.0),
			})
		_:
			signature = merge_pose(stance, {
				"spine": Vector3(lean - 2.0, 0.0, 0.0),
				"chest": Vector3(-4.0, 0.0, 0.0),
				"head": Vector3(-10.0, 0.0, 0.0),
				"upperArmL": Vector3(-12.0, 0.0, 92.0),
				"lowerArmL": Vector3(-102.0, 0.0, -12.0),
				"upperArmR": Vector3(-108.0, -10.0, -22.0),
				"lowerArmR": Vector3(-36.0, 0.0, 10.0),
			})
	var trophy := merge_pose(signature, {
		"upperArmR": Vector3(-112.0 - pump * 10.0, -12.0, -22.0),
		"lowerArmR": Vector3(-34.0 + pump * 6.0, 0.0, 10.0),
		"head": Vector3(-10.0 - pump * 3.0, 0.0, 0.0),
		"hairBack": Vector3(-8.0 + pump * 4.0, 0.0, hair_flow * 3.0),
		"coatL": Vector3(12.0 + pump * 4.0, 0.0, cloth_flow * 5.0),
		"coatR": Vector3(12.0 - pump * 4.0, 0.0, -cloth_flow * 5.0),
	})
	return {
		"pose": apply_jitter(trophy, "%s:win" % profile["id"], 0.7),
		"root_y": AnimHash.rounded(0.01 + absf(pump) * 0.012, 3),
	}


static func awaken_frame(profile: Dictionary, phase: float) -> Dictionary:
	var lean: float = profile["lean"]
	var hair_flow: float = profile["hair_flow"]
	var w: float = profile["stance_width"]
	var stance := stance_for(profile, 0, "awaken")
	var gather := merge_pose(stance, {
		"spine": Vector3(lean - 12.0, 0.0, 0.0),
		"chest": Vector3(8.0, 0.0, 0.0),
		"head": Vector3(12.0, 0.0, 0.0),
		"thighL": Vector3(-48.0, 0.0, w + 4.0),
		"shinL": Vector3(98.0, 0.0, 0.0),
		"thighR": Vector3(-46.0, 0.0, -w - 4.0),
		"shinR": Vector3(96.0, 0.0, 0.0),
		"upperArmL": Vector3(34.0, 0.0, 40.0),
		"lowerArmL": Vector3(-96.0, 0.0, -24.0),
		"upperArmR": Vector3(34.0, 0.0, -40.0),
		"lowerArmR": Vector3(-96.0, 0.0, 24.0),
		"hairBack": Vector3(-20.0, 0.0, hair_flow * 2.0),
	})
	var burst := merge_pose(stance, {
		"spine": Vector3(8.0, 0.0, 0.0),
		"chest": Vector3(-14.0, 0.0, 0.0),
		"head": Vector3(-30.0, 0.0, 0.0),
		"thighL": Vector3(-28.0, 0.0, w + 3.0),
		"shinL": Vector3(56.0, 0.0, 0.0),
		"thighR": Vector3(-26.0, 0.0, -w - 3.0),
		"shinR": Vector3(54.0, 0.0, 0.0),
		"upperArmL": Vector3(-26.0, 0.0, 104.0),
		"lowerArmL": Vector3(-20.0, 0.0, -16.0),
		"handL": Vector3(24.0, 0.0, 0.0),
		"upperArmR": Vector3(-26.0, 0.0, -104.0),
		"lowerArmR": Vector3(-20.0, 0.0, 16.0),
		"handR": Vector3(24.0, 0.0, 0.0),
		"hairBack": Vector3(56.0, 0.0, hair_flow * 4.0),
		"hairL": Vector3(22.0, 0.0, hair_flow * 4.0),
		"hairR": Vector3(22.0, 0.0, -hair_flow * 4.0),
		"coatL": Vector3(52.0, 0.0, 20.0),
		"coatR": Vector3(52.0, 0.0, -20.0),
		"sash": Vector3(42.0, 0.0, 0.0),
		"bandTail": Vector3(40.0, 0.0, 4.0),
	})
	var settle := merge_pose(stance, {
		"spine": Vector3(lean - 1.0, 0.0, 0.0),
		"chest": Vector3(1.0, 0.0, 0.0),
		"head": Vector3(2.0, 0.0, 0.0),
		"upperArmL": Vector3(-22.0, 0.0, 42.0),
		"lowerArmL": Vector3(-72.0, 0.0, -18.0),
		"upperArmR": Vector3(-32.0, 0.0, -38.0),
		"lowerArmR": Vector3(-78.0, 0.0, 18.0),
		"hairBack": Vector3(24.0, 0.0, hair_flow * 3.0),
		"coatL": Vector3(30.0, 0.0, 12.0),
		"coatR": Vector3(30.0, 0.0, -12.0),
	})
	var frame := sample_track(phase, [
		{"at": 0.0, "pose": gather, "root_y": -0.26},
		{"at": 0.28, "pose": merge_pose(gather, {
			"spine": Vector3(lean - 18.0, 0.0, 0.0),
			"hairBack": Vector3(-30.0, 0.0, hair_flow * 2.0),
		}), "root_y": -0.34},
		{"at": 0.5, "pose": burst, "root_y": 0.04},
		{"at": 0.72, "pose": merge_pose(burst, {
			"spine": Vector3(lean - 4.0, 0.0, 0.0),
			"head": Vector3(-8.0, 0.0, 0.0),
		}), "root_y": 0.02},
		{"at": 0.9, "pose": settle, "root_y": profile["stance_drop"]},
		{"at": 1.0, "pose": stance, "root_y": profile["stance_drop"]},
	])
	return {
		"pose": apply_jitter(frame["pose"], "%s:awaken:%d" % [profile["id"], int(round(phase * 12.0))], 0.8),
		"root_y": frame["root_y"],
	}


# ---------------------------------------------------------------------------
# Attack templates
# ---------------------------------------------------------------------------

static func _jitter_roots(seed: String, roots: Array) -> Array:
	return [
		AnimHash.rounded(float(roots[0]) + AnimHash.jitter(seed, "root-wind", 0.015), 3),
		AnimHash.rounded(float(roots[1]) + AnimHash.jitter(seed, "root-contact", 0.015), 3),
		AnimHash.rounded(float(roots[2]) + AnimHash.jitter(seed, "root-follow", 0.015), 3),
		AnimHash.rounded(float(roots[3]) + AnimHash.jitter(seed, "root-end", 0.01), 3),
	]


## Build the anticipation/contact/follow-through poses for one normal or
## special. Weapon users convert short hand strikes into blade thrusts/slashes
## so their silhouette reads as armed even though the rig owns the blade mesh.
static func build_strike_poses(profile: Dictionary, motion: String, seed: String, options: Dictionary = {}) -> Dictionary:
	var heavy: bool = bool(options.get("heavy", false))
	var air: bool = bool(options.get("air", false))
	var tag := normalize_motion(motion)
	if bool(profile["weapon"]) and WEAPON_FLOURISH_MOTIONS.has(tag):
		tag = "weaponThrust" if (tag == "jab" or tag == "cross") else "weaponSlash"
	var lean: float = profile["lean"]
	var aggression: float = profile["aggression"]
	var w: float = profile["stance_width"]
	var hair: float = profile["hair_flow"]
	var cloth: float = profile["cloth_flow"]
	var stance: Dictionary = air_stance(profile, "attack-%s" % motion) if air else stance_for(profile, 0, "attack-%s" % motion)
	var power := 1.16 if heavy else 1.0
	var weapon_side := "L" if String(profile["weapon_hand"]) == "L" else "R"
	var weapon_back_arm: Dictionary
	var weapon_contact_arm: Dictionary
	if weapon_side == "R":
		weapon_back_arm = {"upperArmR": Vector3(24 * power, 0, -36), "lowerArmR": Vector3(-96, 0, 24), "handR": Vector3(-20, 0, -8)}
		weapon_contact_arm = {"upperArmR": Vector3(-98, -8, -16), "lowerArmR": Vector3(-8, 0, 0), "handR": Vector3(-20, 0, -6)}
	else:
		weapon_back_arm = {"upperArmL": Vector3(24 * power, 0, 36), "lowerArmL": Vector3(-96, 0, -24), "handL": Vector3(-20, 0, 8)}
		weapon_contact_arm = {"upperArmL": Vector3(-98, 8, 16), "lowerArmL": Vector3(-8, 0, 0), "handL": Vector3(-20, 0, 6)}

	var windup: Dictionary
	var contact: Dictionary
	var follow: Dictionary

	match tag:
		"jab":
			windup = merge_pose(stance, {
				"spine": Vector3(lean - 2, 10 * power, 0),
				"chest": Vector3(3, 16 * power, 0),
				"hips": Vector3(0, -6, 0),
				"head": Vector3(1, -4, 0),
				"upperArmR": Vector3(22, 0, -28),
				"lowerArmR": Vector3(-88, 0, 20),
				"upperArmL": Vector3(-22, 0, 28),
				"lowerArmL": Vector3(-66, 0, -18),
			})
			contact = merge_pose(stance, {
				"spine": Vector3(lean - 4, -12 * power, 0),
				"chest": Vector3(5, -22 * power, 0),
				"hips": Vector3(0, 16 * power, 0),
				"head": Vector3(0, 5, 0),
				"upperArmR": Vector3(-92 - aggression * 4, 0, -8),
				"lowerArmR": Vector3(-4, 0, 0),
				"handR": Vector3(-4, 0, 0),
				"upperArmL": Vector3(32, 0, 40),
				"lowerArmL": Vector3(-65, 0, -25),
				"thighL": Vector3(-14, 0, w),
				"shinL": Vector3(23, 0, 0),
				"thighR": Vector3(-4, 0, -w),
				"shinR": Vector3(12, 0, 0),
				"hairBack": Vector3(-10 - aggression * 3, 0, hair * 2.4),
			})
			follow = merge_pose(contact, {
				"spine": Vector3(lean - 6, -18 * power, 0),
				"chest": Vector3(7, -26 * power, 0),
				"hips": Vector3(0, 20 * power, 0),
				"upperArmR": Vector3(-98, 0, -5),
				"lowerArmR": Vector3(-2, 0, 0),
				"upperArmL": Vector3(20, 0, 35),
				"lowerArmL": Vector3(-60, 0, -20),
				"hairBack": Vector3(-14, 0, hair * 3),
			})
		"cross":
			windup = merge_pose(stance, {
				"spine": Vector3(lean, -12 * power, 0),
				"chest": Vector3(2, -20 * power, 0),
				"hips": Vector3(0, 8, 0),
				"upperArmL": Vector3(25, 0, 30),
				"lowerArmL": Vector3(-92, 0, -22),
				"upperArmR": Vector3(-40, 0, -25),
				"lowerArmR": Vector3(-80, 0, 15),
			})
			contact = merge_pose(stance, {
				"spine": Vector3(lean - 6, 16 * power, 0),
				"chest": Vector3(8, 28 * power, 0),
				"hips": Vector3(0, -18 * power, 0),
				"head": Vector3(0, -6, 0),
				"upperArmL": Vector3(-96 - aggression * 4, 0, 8),
				"lowerArmL": Vector3(-3, 0, 0),
				"handL": Vector3(-5, 0, 0),
				"upperArmR": Vector3(30, 0, -38),
				"lowerArmR": Vector3(-60, 0, 20),
				"thighR": Vector3(-16, 0, -w),
				"shinR": Vector3(26, 0, 0),
				"thighL": Vector3(-10, 0, w),
				"shinL": Vector3(22, 0, 0),
				"hairBack": Vector3(-12 - aggression * 3, 0, hair * 2.2),
			})
			follow = merge_pose(contact, {
				"spine": Vector3(lean - 8, 22 * power, 0),
				"chest": Vector3(10, 32 * power, 0),
				"hips": Vector3(0, -22 * power, 0),
				"upperArmL": Vector3(-102, 0, 10),
				"lowerArmL": Vector3(-2, 0, 0),
				"upperArmR": Vector3(18, 0, -32),
				"lowerArmR": Vector3(-55, 0, 18),
				"hairBack": Vector3(-16, 0, hair * 2.8),
			})
		"palm":
			windup = merge_pose(stance, {
				"spine": Vector3(lean - 2, -14, 0),
				"chest": Vector3(2, -20, 0),
				"upperArmR": Vector3(20, 0, -30),
				"lowerArmR": Vector3(-102, 0, 22),
				"handR": Vector3(25, 0, 0),
				"upperArmL": Vector3(-18, 0, 30),
				"lowerArmL": Vector3(-72, 0, -20),
			})
			contact = merge_pose(stance, {
				"spine": Vector3(lean - 6, 14 * power, 0),
				"chest": Vector3(6, 22 * power, 0),
				"hips": Vector3(0, -10 * power, 0),
				"head": Vector3(2, -5, 0),
				"upperArmR": Vector3(-88, 0, -18),
				"lowerArmR": Vector3(-12, 0, 0),
				"handR": Vector3(-35 * power, 0, 0),
				"upperArmL": Vector3(26, 0, 34),
				"lowerArmL": Vector3(-58, 0, -18),
				"thighR": Vector3(-18, 0, -w),
				"shinR": Vector3(30, 0, 0),
				"hairBack": Vector3(-8 - aggression * 2, 0, hair * 2),
			})
			follow = merge_pose(contact, {
				"spine": Vector3(lean - 8, 20 * power, 0),
				"chest": Vector3(8, 28 * power, 0),
				"upperArmR": Vector3(-96, 0, -14),
				"lowerArmR": Vector3(-6, 0, 0),
				"handR": Vector3(-42, 0, 0),
				"hairBack": Vector3(-12, 0, hair * 2.6),
			})
		"uppercut":
			windup = merge_pose(stance, {
				"spine": Vector3(lean + 10, 0, 0),
				"chest": Vector3(8, 10, 0),
				"head": Vector3(12, 0, 0),
				"thighL": Vector3(-26, 0, w + 1),
				"shinL": Vector3(58, 0, 0),
				"thighR": Vector3(-18, 0, -w),
				"shinR": Vector3(48, 0, 0),
				"upperArmR": Vector3(26, 0, -30),
				"lowerArmR": Vector3(-92, 0, 18),
				"upperArmL": Vector3(-14, 0, 34),
				"lowerArmL": Vector3(-78, 0, -20),
			})
			contact = merge_pose(stance, {
				"spine": Vector3(lean + 8, -12, 0),
				"chest": Vector3(-12, -20, 0),
				"hips": Vector3(0, 14, 0),
				"head": Vector3(-18, 6, 0),
				"thighR": Vector3(-118, 0, -w - 4),
				"shinR": Vector3(-4, 0, 0),
				"footR": Vector3(-25, 0, 0),
				"thighL": Vector3(-18, 0, w),
				"shinL": Vector3(42, 0, 0),
				"upperArmR": Vector3(-152 - aggression * 8, 0, -14),
				"lowerArmR": Vector3(-16, 0, 0),
				"handR": Vector3(-12, 0, 0),
				"upperArmL": Vector3(25, 0, 55),
				"lowerArmL": Vector3(-40, 0, -15),
				"hairBack": Vector3(-35, 0, hair * 3.6),
			})
			follow = merge_pose(contact, {
				"spine": Vector3(lean + 12, -16, 0),
				"chest": Vector3(-8, -26, 0),
				"thighR": Vector3(-136, 0, -w - 4),
				"shinR": Vector3(8, 0, 0),
				"upperArmR": Vector3(-164, 0, -10),
				"hairBack": Vector3(-45, 0, hair * 4),
			})
		"kick":
			windup = merge_pose(stance, {
				"spine": Vector3(lean + 6, 0, 0),
				"chest": Vector3(-8, 0, 0),
				"head": Vector3(-12, 0, 0),
				"thighL": Vector3(-40, 0, w),
				"shinL": Vector3(78, 0, 0),
				"thighR": Vector3(-28, 0, -w),
				"shinR": Vector3(58, 0, 0),
				"upperArmL": Vector3(10, 0, 45),
				"lowerArmL": Vector3(-30, 0, -15),
				"upperArmR": Vector3(12, 0, -45),
				"lowerArmR": Vector3(-28, 0, 15),
			})
			contact = merge_pose(stance, {
				"spine": Vector3(lean + 12, -8 * power, 0),
				"chest": Vector3(-12, -14 * power, 0),
				"head": Vector3(-14, 5, 0),
				"thighR": Vector3(-112, 0, -w),
				"shinR": Vector3(-4, 0, 0),
				"footR": Vector3(-25, 0, 0),
				"thighL": Vector3(-32, 0, w),
				"shinL": Vector3(64, 0, 0),
				"upperArmL": Vector3(30, 0, 62),
				"lowerArmL": Vector3(-20, 0, -10),
				"upperArmR": Vector3(30, 0, -62),
				"lowerArmR": Vector3(-20, 0, 10),
				"hairBack": Vector3(-22, 0, hair * 3),
			})
			follow = merge_pose(contact, {
				"spine": Vector3(lean + 16, -12 * power, 0),
				"chest": Vector3(-10, -20 * power, 0),
				"thighR": Vector3(-126, 0, -w),
				"shinR": Vector3(12, 0, 0),
				"hairBack": Vector3(-30, 0, hair * 3.4),
			})
		"roundhouse":
			windup = merge_pose(stance, {
				"spine": Vector3(lean - 6, -22, 0),
				"chest": Vector3(6, -30, 0),
				"hips": Vector3(0, 18, 0),
				"head": Vector3(6, 12, 0),
				"thighL": Vector3(-30, 0, w),
				"shinL": Vector3(62, 0, 0),
				"thighR": Vector3(-42, 0, -w - 4),
				"shinR": Vector3(82, 0, 0),
				"upperArmL": Vector3(25, 0, 45),
				"lowerArmL": Vector3(-55, 0, -20),
				"upperArmR": Vector3(-18, 0, -38),
				"lowerArmR": Vector3(-78, 0, 16),
			})
			contact = merge_pose(stance, {
				"spine": Vector3(lean + 4, 58 * power, 0),
				"chest": Vector3(-8, 66 * power, 0),
				"hips": Vector3(0, 42 * power, 0),
				"head": Vector3(-12, -32, 0),
				"thighR": Vector3(-98, 0, -w - 38),
				"shinR": Vector3(-2, 0, 0),
				"footR": Vector3(-24, 0, 0),
				"thighL": Vector3(-40, 0, w),
				"shinL": Vector3(84, 0, 0),
				"upperArmL": Vector3(25, 0, 58),
				"lowerArmL": Vector3(-32, 0, -14),
				"upperArmR": Vector3(-52, 0, -46),
				"lowerArmR": Vector3(-28, 0, 12),
				"hairBack": Vector3(18, 0, hair * 5),
			})
			follow = merge_pose(contact, {
				"spine": Vector3(lean + 8, 82 * power, 0),
				"chest": Vector3(-5, 92 * power, 0),
				"hips": Vector3(0, 58 * power, 0),
				"head": Vector3(-8, -48, 0),
				"thighR": Vector3(-88, 0, -w - 52),
				"shinR": Vector3(18, 0, 0),
				"upperArmL": Vector3(20, 0, 52),
				"upperArmR": Vector3(-38, 0, -40),
				"hairBack": Vector3(26, 0, hair * 5.8),
			})
		"sweep":
			windup = merge_pose(stance, {
				"spine": Vector3(lean - 14, -20, 0),
				"chest": Vector3(8, -26, 0),
				"head": Vector3(8, 14, 0),
				"thighL": Vector3(-46, 0, w),
				"shinL": Vector3(92, 0, 0),
				"thighR": Vector3(-34, 0, -w - 2),
				"shinR": Vector3(74, 0, 0),
				"upperArmL": Vector3(-42, 0, 36),
				"lowerArmL": Vector3(-94, 0, -20),
				"upperArmR": Vector3(26, 0, -30),
				"lowerArmR": Vector3(-70, 0, 15),
			})
			contact = merge_pose(stance, {
				"spine": Vector3(lean - 12, 52 * power, 0),
				"chest": Vector3(8, 48 * power, 0),
				"hips": Vector3(0, 36 * power, 0),
				"head": Vector3(8, -30, 0),
				"thighL": Vector3(-52, 0, w + 1),
				"shinL": Vector3(114, 0, 0),
				"footL": Vector3(-38, 0, 0),
				"thighR": Vector3(-82, 0, -w - 54),
				"shinR": Vector3(8, 0, 0),
				"footR": Vector3(-18, 0, 0),
				"upperArmL": Vector3(32, 0, 64),
				"lowerArmL": Vector3(-30, 0, -10),
				"upperArmR": Vector3(-38, 0, -54),
				"lowerArmR": Vector3(-26, 0, 10),
				"hairBack": Vector3(22, 0, hair * 4),
			})
			follow = merge_pose(contact, {
				"spine": Vector3(lean - 10, 78 * power, 0),
				"chest": Vector3(5, 74 * power, 0),
				"hips": Vector3(0, 52 * power, 0),
				"head": Vector3(10, -46, 0),
				"thighL": Vector3(-54, 0, w + 1),
				"shinL": Vector3(120, 0, 0),
				"thighR": Vector3(-70, 0, -w - 72),
				"shinR": Vector3(18, 0, 0),
				"upperArmL": Vector3(28, 0, 56),
				"upperArmR": Vector3(-30, 0, -46),
				"hairBack": Vector3(30, 0, hair * 4.6),
			})
		"axeKick":
			windup = merge_pose(stance, {
				"spine": Vector3(lean + 14, 0, 0),
				"chest": Vector3(-12, 0, 0),
				"head": Vector3(-16, 0, 0),
				"thighR": Vector3(-152, 0, -w - 2),
				"shinR": Vector3(16, 0, 0),
				"footR": Vector3(-30, 0, 0),
				"thighL": Vector3(-44, 0, w),
				"shinL": Vector3(82, 0, 0),
				"upperArmL": Vector3(-26, 0, 55),
				"lowerArmL": Vector3(-60, 0, -20),
				"upperArmR": Vector3(-30, 0, -55),
				"lowerArmR": Vector3(-58, 0, 20),
				"hairBack": Vector3(18, 0, hair * 3),
			})
			contact = merge_pose(stance, {
				"spine": Vector3(lean + 26, 0, 0),
				"chest": Vector3(-18, 0, 0),
				"head": Vector3(-20, 0, 0),
				"thighR": Vector3(-34, 0, -w - 3),
				"shinR": Vector3(4, 0, 0),
				"footR": Vector3(-12, 0, 0),
				"thighL": Vector3(-40, 0, w),
				"shinL": Vector3(76, 0, 0),
				"upperArmL": Vector3(32, 0, 60),
				"lowerArmL": Vector3(-18, 0, -10),
				"upperArmR": Vector3(32, 0, -60),
				"lowerArmR": Vector3(-18, 0, 10),
				"hairBack": Vector3(-30, 0, hair * 4),
			})
			follow = merge_pose(contact, {
				"spine": Vector3(lean + 34, 0, 0),
				"chest": Vector3(-14, 0, 0),
				"thighR": Vector3(-28, 0, -w),
				"shinR": Vector3(22, 0, 0),
				"thighL": Vector3(-52, 0, w),
				"shinL": Vector3(88, 0, 0),
				"upperArmL": Vector3(40, 0, 52),
				"upperArmR": Vector3(40, 0, -52),
				"hairBack": Vector3(-42, 0, hair * 4.4),
			})
		"airKick":
			windup = merge_pose(stance, {
				"spine": Vector3(4, 10, 0),
				"chest": Vector3(-5, 12, 0),
				"head": Vector3(-5, -8, 0),
				"thighL": Vector3(-50, 0, w * 0.8),
				"shinL": Vector3(80, 0, 0),
				"thighR": Vector3(-34, 0, -w * 0.8),
				"shinR": Vector3(62, 0, 0),
				"upperArmL": Vector3(10, 0, 45),
				"lowerArmL": Vector3(-25, 0, -10),
				"upperArmR": Vector3(12, 0, -45),
				"lowerArmR": Vector3(-22, 0, 10),
			})
			contact = merge_pose(stance, {
				"spine": Vector3(10, -20, 0),
				"chest": Vector3(-8, -30, 0),
				"head": Vector3(-12, 15, 0),
				"thighL": Vector3(-112, 0, w * 0.9),
				"shinL": Vector3(-6, 0, 0),
				"footL": Vector3(-20, 0, 0),
				"thighR": Vector3(-58, 0, -w * 0.9),
				"shinR": Vector3(80, 0, 0),
				"upperArmL": Vector3(30, 0, 62),
				"lowerArmL": Vector3(-18, 0, -8),
				"upperArmR": Vector3(30, 0, -62),
				"lowerArmR": Vector3(-18, 0, 8),
				"hairBack": Vector3(-26, 0, hair * 3.6),
			})
			follow = merge_pose(contact, {
				"spine": Vector3(14, -28, 0),
				"chest": Vector3(-10, -38, 0),
				"thighL": Vector3(-126, 0, w * 0.9),
				"shinL": Vector3(10, 0, 0),
				"thighR": Vector3(-50, 0, -w * 0.9),
				"shinR": Vector3(70, 0, 0),
				"hairBack": Vector3(-34, 0, hair * 4),
			})
		"airSlam":
			windup = merge_pose(stance, {
				"spine": Vector3(lean + 8, 0, 0),
				"chest": Vector3(-6, 0, 0),
				"head": Vector3(-10, 0, 0),
				"thighL": Vector3(-60, 0, w * 0.8),
				"shinL": Vector3(96, 0, 0),
				"thighR": Vector3(-52, 0, -w * 0.8),
				"shinR": Vector3(92, 0, 0),
				"upperArmL": Vector3(-162, 0, -16),
				"lowerArmL": Vector3(-24, 0, -20),
				"upperArmR": Vector3(-164, 0, 16),
				"lowerArmR": Vector3(-22, 0, 20),
				"handL": Vector3(-20, 0, 0),
				"handR": Vector3(-20, 0, 0),
				"hairBack": Vector3(22, 0, hair * 2),
			})
			contact = merge_pose(stance, {
				"spine": Vector3(lean - 30, 0, 0),
				"chest": Vector3(18, 0, 0),
				"head": Vector3(18, 0, 0),
				"thighL": Vector3(-42, 0, w * 0.9),
				"shinL": Vector3(75, 0, 0),
				"thighR": Vector3(-40, 0, -w * 0.9),
				"shinR": Vector3(72, 0, 0),
				"upperArmL": Vector3(-34, 0, 35),
				"lowerArmL": Vector3(-14, 0, -10),
				"upperArmR": Vector3(-36, 0, -35),
				"lowerArmR": Vector3(-12, 0, 10),
				"handL": Vector3(25, 0, 0),
				"handR": Vector3(25, 0, 0),
				"hairBack": Vector3(-40, 0, hair * 4),
			})
			follow = merge_pose(contact, {
				"spine": Vector3(lean - 22, 0, 0),
				"chest": Vector3(12, 0, 0),
				"thighL": Vector3(-48, 0, w * 0.9),
				"shinL": Vector3(84, 0, 0),
				"thighR": Vector3(-46, 0, -w * 0.9),
				"shinR": Vector3(82, 0, 0),
				"upperArmL": Vector3(-18, 0, 45),
				"lowerArmL": Vector3(-28, 0, -12),
				"upperArmR": Vector3(-20, 0, -45),
				"lowerArmR": Vector3(-26, 0, 12),
				"hairBack": Vector3(-50, 0, hair * 4.4),
			})
		"weaponSlash":
			windup = merge_pose(merge_pose(stance, weapon_back_arm), {
				"spine": Vector3(lean - 4, -28, 0),
				"chest": Vector3(6, -38, 0),
				"hips": Vector3(0, 22, 0),
				"head": Vector3(6, 18, 0),
				"thighL": Vector3(-20, 0, w),
				"shinL": Vector3(45, 0, 0),
				"thighR": Vector3(-16, 0, -w - 2),
				"shinR": Vector3(38, 0, 0),
				"upperArmL": Vector3(-18, 0, 30),
				"lowerArmL": Vector3(-66, 0, -18),
				"hairBack": Vector3(-8, 0, hair * 2),
			})
			contact = merge_pose(merge_pose(stance, weapon_contact_arm), {
				"spine": Vector3(lean + 2, 36 * power, 0),
				"chest": Vector3(-6, 62 * power, 0),
				"hips": Vector3(0, 48 * power, 0),
				"head": Vector3(-10, -38, 0),
				"thighL": Vector3(-34, 0, w + 2),
				"shinL": Vector3(58, 0, 0),
				"thighR": Vector3(-14, 0, -w - 2),
				"shinR": Vector3(26, 0, 0),
				"upperArmL": Vector3(28, 0, 52),
				"lowerArmL": Vector3(-42, 0, -16),
				"hairBack": Vector3(24, 0, hair * 4),
				"coatL": Vector3(24, 0, cloth * 10),
				"coatR": Vector3(24, 0, -cloth * 10),
			})
			follow = merge_pose(contact, {
				"spine": Vector3(lean + 6, 58 * power, 0),
				"chest": Vector3(-2, 86 * power, 0),
				"hips": Vector3(0, 66 * power, 0),
				"head": Vector3(-4, -52, 0),
				"upperArmR": Vector3(-68, -26, 38) if weapon_side == "R" else Vector3(-30, 0, -44),
				"upperArmL": Vector3(-68, 26, 38) if weapon_side == "L" else Vector3(20, 0, 60),
				"lowerArmR": Vector3(-8, 0, 0) if weapon_side == "R" else Vector3(-30, 0, 10),
				"lowerArmL": Vector3(-8, 0, 0) if weapon_side == "L" else Vector3(-38, 0, -12),
				"hairBack": Vector3(40, 0, hair * 5),
			})
		"weaponThrust":
			windup = merge_pose(merge_pose(stance, weapon_back_arm), {
				"spine": Vector3(lean - 2, -8, 0),
				"chest": Vector3(3, -12, 0),
				"hips": Vector3(0, -14, 0),
				"upperArmL": Vector3(-30, 0, 34),
				"lowerArmL": Vector3(-102, 0, -26),
				"thighL": Vector3(-14, 0, w),
				"thighR": Vector3(-24, 0, -w - 4),
				"shinR": Vector3(46, 0, 0),
			})
			contact = merge_pose(merge_pose(stance, weapon_contact_arm), {
				"spine": Vector3(lean - 8, 22 * power, 0),
				"chest": Vector3(5, 30 * power, 0),
				"hips": Vector3(0, 8, 0),
				"head": Vector3(0, -10, 0),
				"upperArmL": Vector3(-76, 0, 34),
				"lowerArmL": Vector3(-28, 0, -8),
				"handL": Vector3(-12, 0, 0),
				"thighL": Vector3(-42, 0, w + 2),
				"shinL": Vector3(50, 0, 0),
				"thighR": Vector3(24, 0, -w - 2),
				"shinR": Vector3(58, 0, 0),
				"hairBack": Vector3(30, 0, hair * 3),
			})
			follow = merge_pose(contact, {
				"spine": Vector3(lean - 10, 28 * power, 0),
				"chest": Vector3(7, 38 * power, 0),
				"upperArmL": Vector3(-88, 0, 30),
				"lowerArmL": Vector3(-18, 0, -6),
				"handL": Vector3(-18, 0, 0),
				"hairBack": Vector3(40, 0, hair * 3.4),
			})
		"greatSlash":
			windup = merge_pose(stance, {
				"spine": Vector3(lean + 16, 0, 0),
				"chest": Vector3(-12, 0, 0),
				"head": Vector3(-20, 0, 0),
				"thighL": Vector3(-34, 0, w + 2),
				"shinL": Vector3(70, 0, 0),
				"thighR": Vector3(-30, 0, -w - 2),
				"shinR": Vector3(62, 0, 0),
				"upperArmL": Vector3(-165, 0, -18),
				"lowerArmL": Vector3(-22, 0, -20),
				"upperArmR": Vector3(-168, 0, 18),
				"lowerArmR": Vector3(-20, 0, 20),
				"handL": Vector3(-20, 0, 0),
				"handR": Vector3(-20, 0, 0),
				"hairBack": Vector3(22, 0, hair * 2.4),
			})
			contact = merge_pose(stance, {
				"spine": Vector3(lean - 32, 0, 0),
				"chest": Vector3(20, 0, 0),
				"head": Vector3(20, 0, 0),
				"thighL": Vector3(-46, 0, w + 3),
				"shinL": Vector3(86, 0, 0),
				"thighR": Vector3(-44, 0, -w - 3),
				"shinR": Vector3(84, 0, 0),
				"upperArmL": Vector3(-32, 0, 34),
				"lowerArmL": Vector3(-12, 0, -10),
				"upperArmR": Vector3(-34, 0, -34),
				"lowerArmR": Vector3(-10, 0, 10),
				"handL": Vector3(28, 0, 0),
				"handR": Vector3(28, 0, 0),
				"hairBack": Vector3(-44, 0, hair * 4.6),
			})
			follow = merge_pose(contact, {
				"spine": Vector3(lean - 24, 0, 0),
				"chest": Vector3(14, 0, 0),
				"thighL": Vector3(-54, 0, w + 3),
				"shinL": Vector3(100, 0, 0),
				"thighR": Vector3(-52, 0, -w - 3),
				"shinR": Vector3(98, 0, 0),
				"upperArmL": Vector3(-10, 0, 48),
				"lowerArmL": Vector3(-30, 0, -12),
				"upperArmR": Vector3(-12, 0, -48),
				"lowerArmR": Vector3(-28, 0, 12),
				"hairBack": Vector3(-58, 0, hair * 5),
			})
		"barrage":
			windup = merge_pose(stance, {
				"spine": Vector3(lean + 2, -8, 0),
				"chest": Vector3(2, -12, 0),
				"upperArmR": Vector3(18, 0, -30),
				"lowerArmR": Vector3(-96, 0, 20),
				"upperArmL": Vector3(12, 0, 28),
				"lowerArmL": Vector3(-88, 0, -20),
				"thighL": Vector3(-18, 0, w + 1),
				"shinL": Vector3(40, 0, 0),
				"thighR": Vector3(-16, 0, -w - 1),
				"shinR": Vector3(36, 0, 0),
			})
			contact = merge_pose(stance, {
				"spine": Vector3(lean - 2, 12, 0),
				"chest": Vector3(4, 18, 0),
				"hips": Vector3(0, -8, 0),
				"upperArmR": Vector3(-90, 0, -8),
				"lowerArmR": Vector3(-4, 0, 0),
				"handR": Vector3(-4, 0, 0),
				"upperArmL": Vector3(28, 0, 42),
				"lowerArmL": Vector3(-74, 0, -24),
				"thighL": Vector3(-22, 0, w + 1),
				"shinL": Vector3(46, 0, 0),
				"thighR": Vector3(-14, 0, -w - 1),
				"shinR": Vector3(32, 0, 0),
				"hairBack": Vector3(16, 0, hair * 2.6),
			})
			follow = merge_pose(contact, {
				"spine": Vector3(lean - 4, 18, 0),
				"chest": Vector3(5, 26, 0),
				"hips": Vector3(0, -12, 0),
				"upperArmR": Vector3(-96, 0, -4),
				"lowerArmR": Vector3(-2, 0, 0),
				"hairBack": Vector3(24, 0, hair * 3),
			})
		"grab":
			windup = merge_pose(stance, {
				"spine": Vector3(lean + 2, 0, 0),
				"chest": Vector3(2, 0, 0),
				"head": Vector3(2, 0, 0),
				"thighL": Vector3(-26, 0, w + 1),
				"shinL": Vector3(54, 0, 0),
				"thighR": Vector3(-24, 0, -w - 1),
				"shinR": Vector3(50, 0, 0),
				"upperArmL": Vector3(-50, 10, 32),
				"lowerArmL": Vector3(-92, 0, -26),
				"handL": Vector3(20, 0, 0),
				"upperArmR": Vector3(-52, -10, -32),
				"lowerArmR": Vector3(-94, 0, 26),
				"handR": Vector3(20, 0, 0),
			})
			contact = merge_pose(stance, {
				"spine": Vector3(lean - 8, 0, 0),
				"chest": Vector3(6, 0, 0),
				"head": Vector3(6, 0, 0),
				"upperArmL": Vector3(-76, 0, 18),
				"lowerArmL": Vector3(-24, 0, -6),
				"handL": Vector3(30, 0, -10),
				"upperArmR": Vector3(-78, 0, -18),
				"lowerArmR": Vector3(-22, 0, 6),
				"handR": Vector3(30, 0, 10),
				"thighL": Vector3(-34, 0, w + 2),
				"shinL": Vector3(62, 0, 0),
				"thighR": Vector3(-32, 0, -w - 2),
				"shinR": Vector3(60, 0, 0),
			})
			follow = merge_pose(contact, {
				"spine": Vector3(lean + 6, 0, 0),
				"chest": Vector3(10, 0, 0),
				"upperArmL": Vector3(-30, 0, 30),
				"lowerArmL": Vector3(-118, 0, -24),
				"upperArmR": Vector3(-32, 0, -30),
				"lowerArmR": Vector3(-120, 0, 24),
				"handL": Vector3(40, 0, -12),
				"handR": Vector3(40, 0, 12),
			})
		"whip":
			windup = merge_pose(stance, {
				"spine": Vector3(lean - 2, -34, 0),
				"chest": Vector3(4, -44, 0),
				"hips": Vector3(0, 24, 0),
				"head": Vector3(4, 24, 0),
				"upperArmR": Vector3(18, 0, -54),
				"lowerArmR": Vector3(-54, 0, 22),
				"upperArmL": Vector3(-20, 0, 30),
				"lowerArmL": Vector3(-66, 0, -18),
			})
			contact = merge_pose(stance, {
				"spine": Vector3(lean + 4, 52 * power, 0),
				"chest": Vector3(-4, 74 * power, 0),
				"hips": Vector3(0, 50 * power, 0),
				"head": Vector3(-8, -44, 0),
				"upperArmR": Vector3(-108, -10, -36),
				"lowerArmR": Vector3(-14, 0, 0),
				"handR": Vector3(-20, 0, -12),
				"upperArmL": Vector3(34, 0, 58),
				"lowerArmL": Vector3(-46, 0, -18),
				"thighL": Vector3(-30, 0, w + 2),
				"shinL": Vector3(58, 0, 0),
				"thighR": Vector3(-18, 0, -w - 2),
				"shinR": Vector3(34, 0, 0),
				"hairBack": Vector3(30, 0, hair * 4.4),
			})
			follow = merge_pose(contact, {
				"spine": Vector3(lean + 8, 76 * power, 0),
				"chest": Vector3(0, 98 * power, 0),
				"hips": Vector3(0, 68 * power, 0),
				"head": Vector3(-2, -64, 0),
				"upperArmR": Vector3(-72, -20, 34),
				"lowerArmR": Vector3(-20, 0, 0),
				"upperArmL": Vector3(28, 0, 50),
				"hairBack": Vector3(42, 0, hair * 5),
			})
		"cast":
			windup = merge_pose(stance, {
				"spine": Vector3(lean + 6, 8, 0),
				"chest": Vector3(-4, 12, 0),
				"head": Vector3(-6, -8, 0),
				"thighL": Vector3(-30, 0, w + 2),
				"shinL": Vector3(62, 0, 0),
				"thighR": Vector3(-28, 0, -w - 2),
				"shinR": Vector3(58, 0, 0),
				"upperArmL": Vector3(30, 0, 34),
				"lowerArmL": Vector3(-106, 0, -34),
				"upperArmR": Vector3(28, 0, -34),
				"lowerArmR": Vector3(-108, 0, 34),
				"handL": Vector3(20, 0, 0),
				"handR": Vector3(20, 0, 0),
				"hairBack": Vector3(-12, 0, hair * 2.4),
			})
			contact = merge_pose(stance, {
				"spine": Vector3(lean - 10, 0, 0),
				"chest": Vector3(6, 0, 0),
				"head": Vector3(2, 0, 0),
				"thighL": Vector3(-38, 0, w + 2),
				"shinL": Vector3(72, 0, 0),
				"thighR": Vector3(-24, 0, -w - 2),
				"shinR": Vector3(48, 0, 0),
				"upperArmL": Vector3(-82, 0, 24),
				"lowerArmL": Vector3(-18, 0, -6),
				"upperArmR": Vector3(-84, 0, -24),
				"lowerArmR": Vector3(-16, 0, 6),
				"handL": Vector3(-20, 0, 0),
				"handR": Vector3(-20, 0, 0),
				"hairBack": Vector3(-28, 0, hair * 3.6),
			})
			follow = merge_pose(contact, {
				"spine": Vector3(lean - 14, 0, 0),
				"chest": Vector3(8, 0, 0),
				"upperArmL": Vector3(-90, 0, 20),
				"lowerArmL": Vector3(-10, 0, -4),
				"upperArmR": Vector3(-92, 0, -20),
				"lowerArmR": Vector3(-8, 0, 4),
				"hairBack": Vector3(-38, 0, hair * 4),
			})
		"stomp":
			windup = merge_pose(stance, {
				"spine": Vector3(lean + 8, 0, 0),
				"chest": Vector3(-6, 0, 0),
				"head": Vector3(-10, 0, 0),
				"thighR": Vector3(-118, 0, -w - 2),
				"shinR": Vector3(64, 0, 0),
				"footR": Vector3(-28, 0, 0),
				"thighL": Vector3(-24, 0, w),
				"shinL": Vector3(54, 0, 0),
				"upperArmL": Vector3(-14, 0, 62),
				"lowerArmL": Vector3(-58, 0, -16),
				"upperArmR": Vector3(-16, 0, -62),
				"lowerArmR": Vector3(-56, 0, 16),
				"hairBack": Vector3(16, 0, hair * 2),
			})
			contact = merge_pose(stance, {
				"spine": Vector3(lean + 18, 0, 0),
				"chest": Vector3(-10, 0, 0),
				"head": Vector3(-8, 0, 0),
				"thighR": Vector3(-36, 0, -w - 3),
				"shinR": Vector3(4, 0, 0),
				"footR": Vector3(-8, 0, 0),
				"thighL": Vector3(-52, 0, w + 2),
				"shinL": Vector3(98, 0, 0),
				"upperArmL": Vector3(28, 0, 58),
				"lowerArmL": Vector3(-22, 0, -10),
				"upperArmR": Vector3(30, 0, -58),
				"lowerArmR": Vector3(-20, 0, 10),
				"hairBack": Vector3(-32, 0, hair * 4.4),
			})
			follow = merge_pose(contact, {
				"spine": Vector3(lean + 24, 0, 0),
				"chest": Vector3(-6, 0, 0),
				"thighL": Vector3(-60, 0, w + 2),
				"shinL": Vector3(112, 0, 0),
				"thighR": Vector3(-28, 0, -w - 3),
				"shinR": Vector3(22, 0, 0),
				"upperArmL": Vector3(38, 0, 48),
				"upperArmR": Vector3(40, 0, -48),
				"hairBack": Vector3(-44, 0, hair * 4.8),
			})
		_:
			windup = stance.duplicate()
			contact = stance.duplicate()
			follow = stance.duplicate()

	var end: Dictionary = stance
	var roots: Array
	if air:
		roots = [0.04, 0.06, 0.04, 0.02]
	elif tag == "sweep":
		roots = [-0.22, -0.34, -0.3, -0.03]
	elif tag == "axeKick" or tag == "stomp" or tag == "greatSlash" or tag == "airSlam":
		roots = [0.05, -0.16, -0.22, -0.03]
	elif tag == "uppercut" or tag == "roundhouse" or tag == "airKick":
		roots = [-0.12, 0.05, 0.08, -0.02]
	elif tag == "weaponSlash" or tag == "whip":
		roots = [-0.03, -0.05, -0.08, 0]
	else:
		roots = [-0.02, 0.01, 0.015, 0]
	var jroots := _jitter_roots(seed, roots)
	var pose_seed := "%s:%s:%s" % [profile["id"], seed, tag]
	return {
		"stance": apply_jitter(stance, "%s:stance" % pose_seed, 0.8),
		"windup": apply_jitter(windup, "%s:wind" % pose_seed, 1.0),
		"contact": apply_jitter(contact, "%s:contact" % pose_seed, 0.9),
		"follow": apply_jitter(follow, "%s:follow" % pose_seed, 1.0),
		"end": apply_jitter(end, "%s:end" % pose_seed, 0.7),
		"windup_root": jroots[0],
		"contact_root": jroots[1],
		"follow_root": jroots[2],
		"end_root": jroots[3],
	}


## Signature finish for rush/barrage specials: a rising launcher that reads
## differently from the rapid contacts before it.
static func finisher_poses(profile: Dictionary, seed: String) -> Dictionary:
	return build_strike_poses(
		profile,
		"greatSlash" if bool(profile["weapon"]) else "uppercut",
		"%s:finisher" % seed,
		{"heavy": true}
	)


# ---------------------------------------------------------------------------
# Special-specific poses
# ---------------------------------------------------------------------------

static func leap_pose(profile: Dictionary, seed: String) -> Dictionary:
	var lean: float = profile["lean"]
	var hair_flow: float = profile["hair_flow"]
	var w: float = profile["stance_width"]
	var pose := {
		"spine": Vector3(lean - 8, 0, 0),
		"chest": Vector3(4, 0, 0),
		"head": Vector3(-6, 0, 0),
		"thighL": Vector3(-72, 0, w * 0.8),
		"shinL": Vector3(108, 0, 0),
		"footL": Vector3(-28, 0, 0),
		"thighR": Vector3(-58, 0, -w * 0.8),
		"shinR": Vector3(96, 0, 0),
		"footR": Vector3(-22, 0, 0),
		"upperArmL": Vector3(-52, 0, 62),
		"lowerArmL": Vector3(-32, 0, -14),
		"upperArmR": Vector3(-54, 0, -62),
		"lowerArmR": Vector3(-30, 0, 14),
		"hairBack": Vector3(34, 0, hair_flow * 3),
		"coatL": Vector3(56, 0, 16),
		"coatR": Vector3(56, 0, -16),
		"sash": Vector3(48, 0, 0),
	}
	return apply_jitter(pose, "%s:leap:%s" % [profile["id"], seed], 0.9)


static func dive_pose(profile: Dictionary, seed: String) -> Dictionary:
	var lean: float = profile["lean"]
	var hair_flow: float = profile["hair_flow"]
	var w: float = profile["stance_width"]
	var pose := {
		"spine": Vector3(lean + 12, 0, 0),
		"chest": Vector3(-8, 0, 0),
		"head": Vector3(-18, 0, 0),
		"thighL": Vector3(-24, 0, w * 0.9),
		"shinL": Vector3(22, 0, 0),
		"thighR": Vector3(-36, 0, -w * 0.9),
		"shinR": Vector3(30, 0, 0),
		"upperArmL": Vector3(-30, 0, 28),
		"lowerArmL": Vector3(-8, 0, -6),
		"upperArmR": Vector3(-32, 0, -28),
		"lowerArmR": Vector3(-6, 0, 6),
		"handL": Vector3(30, 0, 0),
		"handR": Vector3(30, 0, 0),
		"hairBack": Vector3(-50, 0, hair_flow * 4),
		"coatL": Vector3(-50, 0, 18),
		"coatR": Vector3(-50, 0, -18),
		"sash": Vector3(-44, 0, 0),
	}
	return apply_jitter(pose, "%s:dive:%s" % [profile["id"], seed], 0.9)


static func vanish_pose(profile: Dictionary, seed: String) -> Dictionary:
	var lean: float = profile["lean"]
	var hair_flow: float = profile["hair_flow"]
	var w: float = profile["stance_width"]
	var stance := stance_for(profile, 0, "vanish")
	var pose := merge_pose(stance, {
		"spine": Vector3(lean - 14, 0, 0),
		"chest": Vector3(10, 0, 0),
		"head": Vector3(10, 0, 0),
		"thighL": Vector3(-42, 0, w + 2),
		"shinL": Vector3(88, 0, 0),
		"thighR": Vector3(-40, 0, -w - 2),
		"shinR": Vector3(86, 0, 0),
		"upperArmL": Vector3(-58, 0, 32),
		"lowerArmL": Vector3(-110, 0, -38),
		"handL": Vector3(0, 0, -24),
		"upperArmR": Vector3(-22, 0, -30),
		"lowerArmR": Vector3(-78, 0, 22),
		"hairBack": Vector3(-30, 0, hair_flow * 2),
		"coatL": Vector3(-24, 0, 12),
		"coatR": Vector3(-24, 0, -12),
	})
	return apply_jitter(pose, "%s:vanish:%s" % [profile["id"], seed], 0.8)


static func pulse_pose(profile: Dictionary, seed: String) -> Dictionary:
	var lean: float = profile["lean"]
	var hair_flow: float = profile["hair_flow"]
	var w: float = profile["stance_width"]
	var stance := stance_for(profile, 0, "pulse")
	var pose := merge_pose(stance, {
		"spine": Vector3(lean - 6, 0, 0),
		"chest": Vector3(6, 0, 0),
		"head": Vector3(4, 0, 0),
		"thighL": Vector3(-38, 0, w + 3),
		"shinL": Vector3(78, 0, 0),
		"thighR": Vector3(-36, 0, -w - 3),
		"shinR": Vector3(76, 0, 0),
		"upperArmL": Vector3(-62, 0, 38),
		"lowerArmL": Vector3(-14, 0, -12),
		"upperArmR": Vector3(-64, 0, -38),
		"lowerArmR": Vector3(-12, 0, 12),
		"hairBack": Vector3(-34, 0, hair_flow * 3.2),
		"coatL": Vector3(-20, 0, 16),
		"coatR": Vector3(-20, 0, -16),
	})
	return apply_jitter(pose, "%s:pulse:%s" % [profile["id"], seed], 0.9)


static func resonance_pose(profile: Dictionary, phase: float, seed: String) -> Dictionary:
	var pose := charge_pose(profile, 0.55 + sin(phase * PI * 2.0) * 0.3)
	return apply_jitter(pose, "%s:resonance:%s:%d" % [profile["id"], seed, int(round(phase * 8.0))], 0.7)


## Spectral stand flourish. Presentation-only; the rig itself is not duplicated.
static func spectral_pose(profile: Dictionary, seed: String) -> Dictionary:
	var lean: float = profile["lean"]
	var hair_flow: float = profile["hair_flow"]
	var w: float = profile["stance_width"]
	var stance := stance_for(profile, 0, "spectral")
	var pose := merge_pose(stance, {
		"spine": Vector3(lean + 4, -30, 0),
		"chest": Vector3(2, -42, 0),
		"hips": Vector3(0, 20, 0),
		"head": Vector3(-4, 34, -8),
		"upperArmL": Vector3(-56, 30, 62),
		"lowerArmL": Vector3(-58, 0, -28),
		"handL": Vector3(0, 0, -30),
		"upperArmR": Vector3(-96, -22, -34),
		"lowerArmR": Vector3(-16, 0, 0),
		"handR": Vector3(20, 0, 0),
		"thighL": Vector3(-18, 0, w + 2),
		"shinL": Vector3(38, 0, 0),
		"thighR": Vector3(-8, 0, -w - 4),
		"hairBack": Vector3(18, 0, hair_flow * 5),
		"coatL": Vector3(34, 0, 18),
		"coatR": Vector3(34, 0, -18),
	})
	return apply_jitter(pose, "%s:spectral:%s" % [profile["id"], seed], 1.0)
