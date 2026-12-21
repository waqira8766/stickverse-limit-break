extends SceneTree
## Headless animation tests: godot --headless -s scripts/animation/animation_test.gd
##
## Covers the four contract points for W7:
##   1. hash parity      — the same seed derives the same motion profile;
##   2. clip timing      — a compiled jab contacts exactly on its active tick,
##                         with a windup at least two ticks earlier;
##   3. IK               — the analytic two-bone leg bends toward its pole;
##   4. animator layers  — action fade in/out, tick advance and hitstop freeze.

var _count: int = 0
var _failures: int = 0
var _skipped: int = 0

const STYLE := {
	"bulk": 1.0,
	"hairType": "spiky",
	"outfit": "gi",
	"weapon": "none",
	"palette": {"primary": "#1a56db", "accent": "#fbbf24"},
}


func _initialize() -> void:
	print("=== stickverse animation tests ===")
	_test_hash_parity()
	_test_clip_contact_rule()
	_test_clip_bank()
	_test_ik_leg_bend()
	_test_animator_layers()
	print("RESULT: %d/%d passed (%d skipped)" % [_count - _failures, _count, _skipped])
	quit(1 if _failures > 0 else 0)


func _check(name: String, condition: bool) -> void:
	_count += 1
	if condition:
		print("  ok  ", name)
	else:
		_failures += 1
		print("FAIL  ", name)


## Mark a check as blocked by unimplemented production behavior (never to
## force green on a test-side bug): reported separately, excluded from the
## pass count; the reason must name the production file/line.
func _skip(name: String, reason: String) -> void:
	_skipped += 1
	print("SKIP  ", name, " -- ", reason)


# ---------------------------------------------------------------------------
# 1. Hash / profile parity
# ---------------------------------------------------------------------------

func _test_hash_parity() -> void:
	_check("fnv1a stable", AnimHash.fnv1a("goku") == AnimHash.fnv1a("goku"))
	_check("fnv1a in 32 bits", AnimHash.fnv1a("stickverse") >= 0 and AnimHash.fnv1a("stickverse") <= 0xffffffff)
	var unit := AnimHash.seeded_unit("goku", "bounce")
	_check("seeded_unit in [0,1)", unit >= 0.0 and unit < 1.0)
	_check("seeded_unit stable", unit == AnimHash.seeded_unit("goku", "bounce"))
	_check("seeded_unit differs per fighter", AnimHash.seeded_unit("goku", "stance-width") != AnimHash.seeded_unit("vegeta", "stance-width"))

	var a := PoseLibrary.derive_motion_profile(STYLE, "rushdown", "goku")
	var b := PoseLibrary.derive_motion_profile(STYLE, "rushdown", "goku")
	_check("profile deterministic for seed", str(a) == str(b))
	_check("profile stance width stable", float(a["stance_width"]) == float(b["stance_width"]))
	_check("profile idle length stable", int(a["idle_ticks"]) == int(b["idle_ticks"]))


# ---------------------------------------------------------------------------
# 2. Clip contact rule
# ---------------------------------------------------------------------------

func _test_clip_contact_rule() -> void:
	var profile := PoseLibrary.derive_motion_profile(STYLE, "rushdown", "goku")
	var move := {
		"id": "goku_anim_n0",
		"duration": 25,
		"startup": 5,
		"active": 4,
		"recovery": 16,
		"motion": "jab",
	}
	var clip := ClipCompiler.compile_action("goku_anim_n0", move, profile)
	var keys: Array = clip["keys"]
	_check("jab duration ticks", int(clip["duration_ticks"]) == 25)
	_check("jab starts at tick 0", int((keys[0] as Dictionary)["tick"]) == 0)

	var contact := _key_at(keys, 5)
	_check("jab contact exactly on hit start", not contact.is_empty() and String(contact["ease"]) == "snap")

	var wind_tick := _max_tick_below(keys, 5)
	_check("jab windup >= 2 ticks before contact", wind_tick >= 1 and wind_tick <= 3)
	_check("jab recovery key at duration", int((keys[keys.size() - 1] as Dictionary)["tick"]) == 25)
	_check("jab keys monotonic", _is_monotonic(keys))

	var sampled := ClipCompiler.sample(clip, 5.0)
	_check("jab sample returns full bone track", (sampled["quats"] as Array).size() == PoseLibrary.BONE_NAMES.size())


# ---------------------------------------------------------------------------
# 3. Full per-fighter clip bank
# ---------------------------------------------------------------------------

func _test_clip_bank() -> void:
	var spec := {
		"id": "tester",
		"archetype": "rushdown",
		"style": STYLE,
		"ultimate": {"kind": "rush", "element": "fire"},
	}
	var profile := PoseLibrary.derive_profile_from_spec(spec)
	var moves := {}
	for i in 8:
		moves["tester_n%d" % i] = {
			"id": "tester_n%d" % i, "duration": 24, "startup": 5, "active": 4,
			"motion": ClipCompiler.DEFAULT_NORMAL_MOTIONS[i],
		}
	for i in 4:
		moves["tester_s%d" % i] = {
			"id": "tester_s%d" % i, "duration": 42, "startup": 10, "active": 5,
			"ability": {"kind": ["beam", "rush", "slam", "counter"][i], "element": "fire"},
		}
	moves["tester_ult"] = {"id": "tester_ult", "duration": 90, "startup": 30, "active": 8, "motion": "barrage"}
	var clips := ClipCompiler.compile_set(spec, moves, profile)
	_check("clip bank = 31 clips", clips.size() == 31)
	_check("clip bank has ult clips", clips.has("tester_ult_charge") and clips.has("tester_ult_finish"))


# ---------------------------------------------------------------------------
# 4. IK
# ---------------------------------------------------------------------------

func _test_ik_leg_bend() -> void:
	var bent := IkSecondary.solve_two_bone(Vector3(0, 1.0, 0), Vector3(0, 0.25, 0.12), 0.45, 0.45, Vector3(0, 0, 1))
	_check("ik target reachable", bool(bent["reachable"]))
	_check("ik knee bends", float(bent["bend"]) > 0.2)
	_check("ik knee offset from axis", absf((bent["joint"] as Vector3).y - 0.5) > 0.001)

	var straight := IkSecondary.solve_two_bone(Vector3(0, 0.9, 0), Vector3(0, 0, 0), 0.45, 0.45, Vector3(0, 0, 1))
	_check("ik straight leg has no bend", float(straight["bend"]) < 0.02)
	_check("ik end lands on target", absf((straight["end"] as Vector3).y) < 0.001)


# ---------------------------------------------------------------------------
# 5. Animator layering
# ---------------------------------------------------------------------------

func _test_animator_layers() -> void:
	var skeleton := Skeleton3D.new()
	for bone_name in ["hips", "spine", "chest", "neck", "head", "upperarm_r", "lowerarm_r", "thigh_r", "shin_r", "foot_r"]:
		skeleton.add_bone(bone_name)

	var profile := PoseLibrary.derive_motion_profile(STYLE, "rushdown", "goku")
	var clips := ClipCompiler.compile_common(profile)
	var move := {"id": "goku_anim_n0", "duration": 25, "startup": 5, "active": 4, "motion": "jab"}
	clips["goku_anim_n0"] = ClipCompiler.compile_action("goku_anim_n0", move, profile)

	var anim := FighterAnimator.new()
	anim.attach({"skeleton": skeleton, "bones": {}})
	anim.bind_clips(clips)
	anim.set_base("idle", 0)
	_check("animator binds idle base", anim.current_base() == "idle")

	_check("animator plays action", anim.play_action("goku_anim_n0", 4))
	anim.update({"speed": 0.0}, 1)
	var fade := anim.fade_ratio()
	_check("fade starts between layers", fade > 0.0 and fade < 1.0)

	for i in 6:
		anim.update({"speed": 0.0}, 1)
	_check("fade completes", anim.fade_ratio() >= 1.0)
	_check("action advances by ticks", anim.action_ticks() >= 6.0)

	var head := skeleton.find_bone("head")
	_check("bone pose written", skeleton.get_bone_pose_rotation(head) != Quaternion())

	var before := anim.action_ticks()
	anim.freeze(3)
	anim.update({"speed": 0.0}, 1)
	_check("hitstop holds action tick", is_equal_approx(anim.action_ticks(), before))
	anim.update({"speed": 0.0}, 2)
	anim.update({"speed": 0.0}, 1)
	_check("hitstop releases", anim.action_ticks() > before)

	anim.clear_action(7)
	anim.update({"speed": 0.0}, 1)
	_check("clear_action fades back", anim.current_action() == "" and anim.fade_ratio() < 1.0)
	skeleton.free()


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _key_at(keys: Array, tick: int) -> Dictionary:
	for key in keys:
		if int((key as Dictionary)["tick"]) == tick:
			return key
	return {}


func _max_tick_below(keys: Array, tick: int) -> int:
	var best := -1
	for key in keys:
		var t := int((key as Dictionary)["tick"])
		if t < tick and t > best:
			best = t
	return best


func _is_monotonic(keys: Array) -> bool:
	var previous := -1
	for key in keys:
		var t := int((key as Dictionary)["tick"])
		if t <= previous:
			return false
		previous = t
	return true
