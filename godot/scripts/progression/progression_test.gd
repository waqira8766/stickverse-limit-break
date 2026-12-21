extends SceneTree
## Headless progression suite (W12).
##   godot --headless -s scripts/progression/progression_test.gd
## Pure logic only: no rendering, no input, no wall-clock assertions. Verifies
## the verified balance numbers (29,205 XP curve, reward table, unlock prices,
## upgrade cost formula), save/load round-trips and corrupt-profile repair.

const ProfileApi := preload("res://scripts/progression/profile.gd")
const MasteryApi := preload("res://scripts/progression/mastery.gd")
const UpgradesApi := preload("res://scripts/progression/upgrades.gd")
const RewardsApi := preload("res://scripts/progression/rewards.gd")
const SaveStoreApi := preload("res://scripts/progression/save_store.gd")

const TEST_PROFILE_PATH := "user://progression_test_profile.json"
const CORRUPT_PROFILE_PATH := "user://progression_test_corrupt.json"

var _failures: int = 0
var _count: int = 0


func _initialize() -> void:
	print("=== stickverse progression tests (W12) ===")
	_test_xp_curve()
	_test_default_profile()
	_test_normalization()
	_test_first_win_bonus()
	_test_unlock_fighter_currency()
	_test_upgrade_costs()
	_test_upgrade_purchase_and_stats()
	_test_forms_and_challenges()
	_test_can_start_match()
	_test_save_round_trip()
	_test_corrupt_save()
	_test_debug_unlock_all()
	_cleanup()
	print("RESULT: %d/%d passed" % [_count - _failures, _count])
	quit(1 if _failures > 0 else 0)


func _check(name: String, condition: bool) -> void:
	_count += 1
	if condition:
		print("  ok  ", name)
	else:
		_failures += 1
		print("FAIL  ", name)


func _check_eq(name: String, actual: Variant, expected: Variant) -> void:
	_count += 1
	if actual == expected:
		print("  ok  ", name)
	else:
		_failures += 1
		print("FAIL  ", name, " (got ", actual, ", want ", expected, ")")


func _test_xp_curve() -> void:
	print("- mastery xp curve")
	_check_eq("xp_to_next(1)", MasteryApi.xp_to_next(1), 50)
	_check_eq("xp_to_next(2)", MasteryApi.xp_to_next(2), 55)
	_check_eq("xp_to_next(99)", MasteryApi.xp_to_next(99), 540)
	_check_eq("xp_to_next(100)", MasteryApi.xp_to_next(100), 0)
	_check_eq("total_xp_for_mastery(1)", MasteryApi.total_xp_for_mastery(1), 0)
	_check_eq("total_xp_for_mastery(2)", MasteryApi.total_xp_for_mastery(2), 50)
	_check_eq("total_xp_for_mastery(50)", MasteryApi.total_xp_for_mastery(50), 8330)
	_check_eq("total_xp_for_mastery(100)", MasteryApi.total_xp_for_mastery(100), 29205)
	_check_eq("TOTAL_XP_TO_MASTERY_MAX", MasteryApi.TOTAL_XP_TO_MASTERY_MAX, 29205)
	_check_eq("mastery_from_total_xp(0)", MasteryApi.mastery_from_total_xp(0), 1)
	_check_eq("mastery_from_total_xp(49)", MasteryApi.mastery_from_total_xp(49), 1)
	_check_eq("mastery_from_total_xp(50)", MasteryApi.mastery_from_total_xp(50), 2)
	_check_eq("mastery_from_total_xp(29204)", MasteryApi.mastery_from_total_xp(29204), 99)
	_check_eq("mastery_from_total_xp(29205)", MasteryApi.mastery_from_total_xp(29205), 100)
	_check_eq("mastery_from_total_xp(999999)", MasteryApi.mastery_from_total_xp(999999), 100)
	_check_eq("xp_into_mastery(50)", MasteryApi.xp_into_mastery(50), 0)
	_check_eq("xp_into_mastery(60)", MasteryApi.xp_into_mastery(60), 10)

	var fresh := ProfileApi.create_fighter_progress("goku")
	var applied := MasteryApi.apply_xp(fresh, 50)
	_check_eq("apply_xp level 1->2", int(applied["mastery_after"]), 2)
	_check_eq("apply_xp applied", int(applied["xp_applied"]), 50)
	_check_eq("apply_xp levels gained", int(applied["levels_gained"]), 1)
	_check("apply_xp leveled flag", bool(applied["leveled_up"]))
	_check_eq("apply_xp bar", int(applied["xp_into_mastery"]), 0)
	_check_eq("apply_xp next cost", int(applied["xp_to_next"]), 55)
	_check_eq("apply_xp alias applied", int(applied["applied"]), 50)
	_check_eq("apply_xp alias level", int(applied["level"]), 2)
	_check("apply_xp alias bar", is_equal_approx(float(applied["bar"]), 0.0))

	var capped := ProfileApi.create_fighter_progress("goku")
	MasteryApi.set_mastery(capped, 99)
	var over := MasteryApi.apply_xp(capped, 99999)
	_check_eq("apply_xp caps at 100", int(over["mastery_after"]), 100)
	_check_eq("apply_xp capped total", int(capped.xp), 29205)
	_check("apply_xp mastered flag", bool(over["mastered"]))

	_check_eq("rank initiate", String(MasteryApi.get_mastery_rank(1)["id"]), "initiate")
	_check_eq("rank adept", String(MasteryApi.get_mastery_rank(10)["id"]), "adept")
	_check_eq("rank elite", String(MasteryApi.get_mastery_rank(25)["id"]), "elite")
	_check_eq("rank master", String(MasteryApi.get_mastery_rank(50)["id"]), "master")
	_check_eq("rank limit", String(MasteryApi.get_mastery_rank(75)["id"]), "limit")
	_check_eq("rank limit break", String(MasteryApi.get_mastery_rank(100)["id"]), "limit-break")

	var top := MasteryApi.mastery_stat_bonuses(100)
	_check("mastery 100 health +4%", is_equal_approx(float(top["max_health_multiplier"]), 1.04))
	_check("mastery 100 damage +2%", is_equal_approx(float(top["damage_multiplier"]), 1.02))
	_check("mastery 100 meter +2%", is_equal_approx(float(top["meter_gain_multiplier"]), 1.02))
	var baseline := MasteryApi.mastery_stat_bonuses(1)
	_check("mastery 1 is neutral", is_equal_approx(float(baseline["max_health_multiplier"]), 1.0))


func _test_default_profile() -> void:
	print("- default profile")
	var profile := ProfileApi.create_default(1234)
	_check_eq("schema version", profile.schema_version, 1)
	_check_eq("starting currency", profile.currency, 500)
	_check_eq("player id", profile.player_id, "local-player")
	_check_eq("all 25 fighter records", profile.fighters.size(), 25)
	_check_eq("starting roster size", profile.get_unlocked_fighter_ids().size(), 5)
	_check("starter goku", profile.get_unlocked_fighter_ids().has("goku"))
	_check("starter ichigo", profile.get_unlocked_fighter_ids().has("ichigo"))
	_check("yamamoto locked", not profile.get_unlocked_fighter_ids().has("yamamoto"))
	_check_eq("goku starts at mastery 1", int(profile.fighters["goku"].mastery), 1)
	_check_eq("goku starts at 0 xp", int(profile.fighters["goku"].xp), 0)
	_check_eq("totals zeroed", int(profile.totals["matches"]), 0)
	_check("debug flag off", not bool(profile.flags["debug_unlock_all"]))


func _test_normalization() -> void:
	print("- corrupt profile normalization")
	var repaired := ProfileApi.from_dict({
		"currency": -50,
		"unlockedFighters": ["bogus", "zoro", "zoro"],
		"fighters": {
			"goku": {
				"xp": -10,
				"mastery": 50,
				"upgradeRanks": {"energyEfficiency": 99, "zzz": -3},
				"bestCombo": -4,
			},
		},
		"achievements": {"first_blood": {"progress": -5, "unlocked": true}},
		"totals": "not-a-dict",
		"flags": {"debug_unlock_all": true},
	}, 0)
	_check_eq("negative currency clamped", repaired.currency, 0)
	_check_eq("fighter xp backfilled from mastery hint", int(repaired.fighters["goku"].xp), 8330)
	_check_eq("mastery recomputed from xp", int(repaired.fighters["goku"].mastery), 50)
	_check_eq("upgrade rank clamped to max", int(repaired.fighters["goku"].upgrade_ranks["energyEfficiency"]), 5)
	_check_eq("unknown node clamped to 0", int(repaired.fighters["goku"].upgrade_ranks["zzz"]), 0)
	_check_eq("negative combo clamped", int(repaired.fighters["goku"].best_combo), 0)
	_check_eq("all 25 fighter records allocated", repaired.fighters.size(), 25)
	_check("unknown fighter id rejected", not repaired.unlocked_fighters.has("bogus"))
	_check("zoro preserved", repaired.unlocked_fighters.has("zoro"))
	_check("starters restored", repaired.unlocked_fighters.has("luffy"))
	_check_eq("flag restored", bool(repaired.flags["debug_unlock_all"]), true)
	_check_eq("achievement progress clamped", int(repaired.achievements["first_blood"]["progress"]), 0)
	_check_eq("achievement unlock kept", bool(repaired.achievements["first_blood"]["unlocked"]), true)
	_check_eq("totals rebuilt", int(repaired.totals["matches"]), 0)

	var junk := ProfileApi.from_dict("not a profile", 7)
	_check_eq("non-dict input -> default currency", junk.currency, 500)
	_check_eq("non-dict input -> 25 records", junk.fighters.size(), 25)

	var parsed := ProfileApi.parse_json("{\"currency\": 777, \"fighters\": {}}", 11)
	_check("valid json parses", bool(parsed["ok"]))
	_check_eq("json currency", int(parsed["profile"].currency), 777)
	var broken := ProfileApi.parse_json("{oops", 12)
	_check("invalid json reports failure", not bool(broken["ok"]))
	_check_eq("invalid json falls back to default", int(broken["profile"].currency), 500)
	var newer := ProfileApi.parse_json("{\"schemaVersion\": 99}", 13)
	_check("newer schema rejected", not bool(newer["ok"]))

	var original := ProfileApi.create_default(42)
	MasteryApi.set_mastery(original.fighters["zoro"], 12)
	var round_trip := ProfileApi.import_json(original.export_json(), 42)
	_check_eq("json round-trip currency", round_trip.currency, 500)
	_check_eq("json round-trip mastery", int(round_trip.fighters["zoro"].mastery), 12)
	_check_eq("json round-trip xp", int(round_trip.fighters["zoro"].xp), int(original.fighters["zoro"].xp))


func _test_first_win_bonus() -> void:
	print("- match rewards / first win")
	var profile := ProfileApi.create_default(1000)
	var first := RewardsApi.grant_match_rewards(profile, {
		"winner": 0,
		"fighter_id": "goku",
		"damage_dealt": 600,
		"max_combo": 12,
		"parries": 2,
		"ultimate_landed": true,
		"forms_used": ["SSJ", "SSJ"],
		"duration_ticks": 3600,
	}, null, 1000)

	_check_eq("outcome xp", int(first["xp"]["outcome"]), 120)
	_check_eq("combo xp", int(first["xp"]["combo"]), 60)
	_check_eq("performance xp", int(first["xp"]["performance"]), 87)
	_check_eq("first win xp", int(first["xp"]["first_win"]), 150)
	_check_eq("first win currency", int(first["currency"]["first_win"]), 100)
	_check_eq("outcome currency", int(first["currency"]["outcome"]), 100)
	_check_eq("performance currency", int(first["currency"]["performance"]), 44)
	_check("first win flag", bool(first["first_win_with_fighter"]))
	_check_eq("outcome label", String(first["outcome"]), "win")
	_check_eq("fighter matches", int(profile.fighters["goku"].matches), 1)
	_check_eq("fighter wins", int(profile.fighters["goku"].wins), 1)
	_check_eq("forms bookkeeping dedup", profile.fighters["goku"].forms_used.size(), 1)
	_check_eq("playtime ticks", int(profile.totals["playtime_ticks"]), 3600)
	_check("first blood achievement", first["achievements_unlocked"].has("first_blood"))
	_check("combo 10 achievement", first["achievements_unlocked"].has("combo_10"))
	_check_eq("achievement xp", int(first["xp"]["achievement"]), 125)
	_check_eq("achievement currency", int(first["currency"]["achievement"]), 250)
	_check_eq("xp total", int(first["xp_total"]), 542)
	_check_eq("currency total", int(first["currency_total"]), 494)

	var second := RewardsApi.grant_match_rewards(profile, {"winner": 0, "fighter_id": "goku"}, null, 2000)
	_check_eq("second win first-win xp", int(second["xp"]["first_win"]), 0)
	_check_eq("second win first-win currency", int(second["currency"]["first_win"]), 0)
	_check("second win flag false", not bool(second["first_win_with_fighter"]))
	_check_eq("achievements do not re-award", int(second["xp"]["achievement"]), 0)

	var loss := RewardsApi.grant_match_rewards(profile, {"winner": 1, "fighter_id": "luffy"}, null, 3000)
	_check_eq("loss xp", int(loss["xp"]["outcome"]), 55)
	_check_eq("loss currency", int(loss["currency"]["outcome"]), 30)
	var draw := RewardsApi.grant_match_rewards(profile, {"winner": -1, "fighter_id": "luffy"}, null, 4000)
	_check_eq("draw xp", int(draw["xp"]["outcome"]), 70)
	_check_eq("draw currency", int(draw["currency"]["outcome"]), 45)
	_check_eq("unknown fighter returns empty", RewardsApi.grant_match_rewards(profile, {"winner": 0, "fighter_id": "ryujin"}).size(), 0)
	_check_eq("achievement catalog", RewardsApi.ACHIEVEMENTS.size(), 12)
	_check_eq("achievement states", RewardsApi.get_achievement_states(profile).size(), 12)


func _test_unlock_fighter_currency() -> void:
	print("- fighter unlocks")
	var profile := ProfileApi.create_default(0)
	var check := RewardsApi.can_unlock_fighter(profile, "yamamoto")
	_check_eq("locked reason", String(check["reason"]), "currency")
	_check_eq("locked cost", int(check["cost"]), 1000)
	_check("unlock fails without currency", not RewardsApi.unlock_fighter(profile, "yamamoto"))
	_check_eq("currency untouched", profile.currency, 500)

	var cheap := RewardsApi.can_unlock_fighter(profile, "zoro")
	_check("mid-tier affordable", bool(cheap["ok"]))
	_check_eq("zoro cost", int(cheap["cost"]), 500)
	_check("zoro unlocks", RewardsApi.unlock_fighter(profile, "zoro"))
	_check_eq("currency spent", profile.currency, 0)
	_check_eq("currency_spent total", int(profile.totals["currency_spent"]), 500)
	_check("zoro owned", RewardsApi.is_fighter_unlocked(profile, "zoro"))
	_check_eq("double unlock reason", String(RewardsApi.can_unlock_fighter(profile, "zoro")["reason"]), "already-unlocked")
	_check_eq("starter already unlocked", String(RewardsApi.can_unlock_fighter(profile, "goku")["reason"]), "already-unlocked")
	_check_eq("unknown fighter", String(RewardsApi.can_unlock_fighter(profile, "ryujin")["reason"]), "unknown-fighter")
	_check_eq("legacy id not unlocked", RewardsApi.is_fighter_unlocked(profile, "ryujin"), false)
	_check_eq("unlocked list order", RewardsApi.get_unlocked_fighters(profile).size(), 6)
	_check_eq("cost table max", RewardsApi.fighter_unlock_cost("aizen"), 1000)
	_check_eq("cost table min", RewardsApi.fighter_unlock_cost("vegeta"), 450)


func _test_upgrade_costs() -> void:
	print("- upgrade tree costs")
	var energy := UpgradesApi.get_upgrade_node("goku", "energyEfficiency")
	_check_eq("energy base cost", int(energy["base_cost"]), 70)
	_check_eq("energy mastery gate", int(energy["mastery_required"]), 1)
	_check_eq("energy cost rank 0", UpgradesApi.upgrade_cost(energy, 0), 71)
	_check_eq("energy cost rank 1", UpgradesApi.upgrade_cost(energy, 1), 102)
	_check_eq("energy cost rank 2", UpgradesApi.upgrade_cost(energy, 2), 147)
	_check_eq("energy cost max rank", UpgradesApi.upgrade_cost(energy, 5), 0)
	_check_eq("energy required mastery rank 2", UpgradesApi.required_mastery_for(energy, 2), 7)
	_check_eq("required mastery caps at 80", UpgradesApi.required_mastery_for(energy, 99), 80)

	var mobility := UpgradesApi.get_upgrade_node("goku", "mobility")
	_check_eq("mobility cost rank 0", UpgradesApi.upgrade_cost(mobility, 0), 82)
	var defense := UpgradesApi.get_upgrade_node("goku", "defense")
	_check_eq("defense cost rank 0", UpgradesApi.upgrade_cost(defense, 0), 105)
	_check_eq("defense prerequisite node", String(defense["prerequisites"][0]["node_id"]), "energyEfficiency")
	_check_eq("defense prerequisite rank", int(defense["prerequisites"][0]["rank"]), 1)
	var combo := UpgradesApi.get_upgrade_node("goku", "comboCapacity")
	_check_eq("combo per rank", float(combo["per_rank"]), 1.0)
	_check_eq("combo mastery gate", int(combo["mastery_required"]), 12)
	var special := UpgradesApi.get_upgrade_node("goku", "specialPower")
	_check_eq("special mastery gate", int(special["mastery_required"]), 18)
	_check_eq("special per rank", float(special["per_rank"]), 0.04)

	var rush_mobility := UpgradesApi.get_upgrade_node("luffy", "mobility")
	_check_eq("rushdown mobility base cost", int(rush_mobility["base_cost"]), 64)
	_check_eq("rushdown mobility mastery", int(rush_mobility["mastery_required"]), 1)
	_check_eq("rushdown mobility per rank", float(rush_mobility["per_rank"]), 0.023)
	_check_eq("rushdown mobility cost", UpgradesApi.upgrade_cost(rush_mobility, 0), 65)
	var tank_defense := UpgradesApi.get_upgrade_node("kenpachi", "defense")
	_check_eq("tank defense base cost", int(tank_defense["base_cost"]), 75)
	_check_eq("tank defense mastery", int(tank_defense["mastery_required"]), 1)
	_check_eq("tank defense per rank", float(tank_defense["per_rank"]), 0.039)
	_check_eq("tree size", UpgradesApi.get_upgrade_tree_for_fighter("goku").size(), 6)
	_check("unknown node is empty", UpgradesApi.get_upgrade_node("goku", "nope").is_empty())
	_check_eq("fighter archetype lookup", UpgradesApi.fighter_archetype("giorno"), "stand")
	_check_eq("unknown archetype defaults", UpgradesApi.fighter_archetype("ryujin"), "balanced")


func _test_upgrade_purchase_and_stats() -> void:
	print("- upgrade purchase gates and stat folding")
	var profile := ProfileApi.create_default(0)
	var blocked := UpgradesApi.can_purchase(profile, "goku", "defense")
	_check_eq("defense blocked by mastery", String(blocked["reason"]), "mastery")
	_check_eq("defense required mastery", int(blocked["required_mastery"]), 5)
	MasteryApi.set_mastery(profile.fighters["goku"], 100)
	var pre := UpgradesApi.can_purchase(profile, "goku", "defense")
	_check_eq("defense blocked by prerequisite", String(pre["reason"]), "prerequisite")
	_check("energy rank 1 purchased", UpgradesApi.purchase_upgrade(profile, "goku", "energyEfficiency"))
	_check("defense purchased", UpgradesApi.purchase_upgrade(profile, "goku", "defense"))
	_check_eq("currency after upgrades", profile.currency, 500 - 71 - 105)
	_check_eq("ranks persisted", int(profile.fighters["goku"].upgrade_ranks["defense"]), 1)

	var effects := UpgradesApi.get_upgrade_effects(profile, "goku")
	_check("energy multiplier", is_equal_approx(float(effects["energy_cost_multiplier"]), 0.97))
	_check("damage taken multiplier", is_equal_approx(float(effects["damage_taken_multiplier"]), 0.97))
	_check("max health multiplier inverse", is_equal_approx(float(effects["max_health_multiplier"]), 1.0 / 0.97))
	_check_eq("total ranks", int(effects["total_ranks"]), 2)

	var stats := RewardsApi.get_battle_stats({
		"maxHealth": 1000, "walkSpeed": 3.2, "runSpeed": 6.4,
		"jumpSpeed": 11.5, "airSpeed": 4.2, "weight": 1.0, "damageMultiplier": 1.0,
	}, profile, "goku")
	_check("battle health folds mastery + defense", int(stats["maxHealth"]) >= 1071 and int(stats["maxHealth"]) <= 1073)
	_check("battle damage fold", is_equal_approx(float(stats["damageMultiplier"]), 1.02))

	var locked := ProfileApi.create_default(0)
	MasteryApi.set_mastery(locked.fighters["yamamoto"], 100)
	locked.currency = 5000
	var locked_check := UpgradesApi.can_purchase(locked, "yamamoto", "energyEfficiency")
	_check_eq("upgrade blocked for locked fighter", String(locked_check["reason"]), "fighter-locked")
	var debug := ProfileApi.create_default(0)
	debug.flags["debug_unlock_all"] = true
	debug.currency = 5000
	MasteryApi.set_mastery(debug.fighters["goku"], 100)
	_check("debug unlock bypasses ownership", bool(UpgradesApi.can_purchase(debug, "yamamoto", "energyEfficiency")["ok"]))
	_check_eq("states report six nodes", UpgradesApi.get_upgrade_states(profile, "goku").size(), 6)


func _test_forms_and_challenges() -> void:
	print("- forms and fighter challenges")
	RewardsApi.clear_fighter_spec_registry()
	var spec := {
		"id": "goku",
		"archetype": "balanced",
		"forms": [
			{"name": "Super Saiyan", "shortName": "SSJ", "unlockMastery": 8, "cost": 350},
			{"name": "Ultra Instinct", "shortName": "UI", "unlockMastery": 60, "cost": 900},
		],
		"challenge": {"description": "Win 1 match", "metric": "wins", "target": 1, "rewardXp": 150, "rewardCurrency": 100},
	}
	RewardsApi.register_fighter_spec(spec)
	var registered := RewardsApi.get_fighter_spec("goku")
	var registered_challenge: Dictionary = registered.get("challenge", {})
	_check_eq("registry normalizes challenge threshold", int(registered_challenge.get("threshold", 0)), 1)
	_check_eq("registry normalizes challenge currency", int(registered_challenge.get("rewardCurrency", 0)), 100)
	var profile := ProfileApi.create_default(0)
	var gated := RewardsApi.can_unlock_form(profile, spec, 0)
	_check_eq("form gated by mastery", String(gated["reason"]), "mastery")
	_check_eq("form slot 0 cost", RewardsApi.form_unlock_cost(0), 200)
	_check_eq("form slot 5 cost", RewardsApi.form_unlock_cost(5), 1200)
	_check_eq("form slot 6 cost", RewardsApi.form_unlock_cost(6), 1450)
	MasteryApi.set_mastery(profile.fighters["goku"], 8)
	var ready_keys := RewardsApi.ready_form_keys(profile, "goku")
	_check("ready keys at mastery 8", ready_keys.size() == 1 and String(ready_keys[0]) == "SSJ")
	profile.currency = 100
	_check_eq("form gated by currency", String(RewardsApi.can_unlock_form(profile, "goku", 0)["reason"]), "currency")
	profile.currency = 500
	_check("form unlocks", RewardsApi.unlock_form(profile, spec, 0))
	var stored_keys: Array = profile.unlocked_forms["goku"]
	_check("form key stored", stored_keys.size() == 1 and String(stored_keys[0]) == "SSJ")
	_check("form unlocked", RewardsApi.is_form_unlocked(profile, "goku", 0))
	_check("unlocked form count", RewardsApi.unlocked_form_count(profile, spec) == 1)
	_check_eq("currency after form", profile.currency, 300)
	_check("ready keys cleared", RewardsApi.ready_form_keys(profile, "goku").is_empty())
	_check_eq("invalid form index", String(RewardsApi.can_unlock_form(profile, spec, 9)["reason"]), "invalid-form")

	var challenger := ProfileApi.create_default(0)
	var reward := RewardsApi.grant_match_rewards(challenger, {"winner": 0, "fighter_id": "goku"}, null, 500)
	_check("challenge completed", bool(reward["challenge_completed"]))
	_check_eq("challenge currency", int(reward["currency"]["challenge"]), 100)
	_check_eq("challenge xp", int(reward["xp"]["challenge"]), 150)
	# 120 outcome + 150 first win + 150 challenge + 50 achievement = 470 XP,
	# which crosses the mastery-8 form gate (455 XP) in one match.
	var win_forms: Array = reward["forms_ready"]
	_check("forms ready after win", win_forms.size() == 1 and String(win_forms[0]) == "SSJ")
	_check_eq("mastery after first win", int(challenger.fighters["goku"].mastery), 8)
	MasteryApi.set_mastery(challenger.fighters["goku"], 8)
	var ready_reward := RewardsApi.grant_match_rewards(challenger, {"winner": -1, "fighter_id": "goku"}, null, 600)
	var ready_forms: Array = ready_reward["forms_ready"]
	_check("forms ready surfaced", ready_forms.size() == 1 and String(ready_forms[0]) == "SSJ")
	_check_eq("challenge pays once", int(ready_reward["currency"]["challenge"]), 0)
	RewardsApi.clear_fighter_spec_registry()


func _test_can_start_match() -> void:
	print("- match start gate")
	var profile := ProfileApi.create_default(0)
	var locked := RewardsApi.can_start_match(profile, "yamamoto", "goku", [0])
	_check("locked p1 blocks match", not bool(locked["ok"]))
	_check_eq("block reason count", locked["reasons"].size(), 1)
	_check_eq("block reason text", String(locked["reasons"][0]), "yamamoto is locked")
	var cpu_mirror := RewardsApi.can_start_match(profile, "goku", "yamamoto", [0])
	_check("cpu may mirror locked fighter", bool(cpu_mirror["ok"]))
	var local := RewardsApi.can_start_match(profile, "goku", "yamamoto", [0, 1])
	_check("local vs local needs both owned", not bool(local["ok"]))
	var starters := RewardsApi.can_start_match(profile, "goku", "luffy", [0, 1])
	_check("starters always allowed", bool(starters["ok"]))
	_check_eq("two fighter checks", starters["fighters"].size(), 2)


func _test_save_round_trip() -> void:
	print("- save store round-trip")
	if FileAccess.file_exists(TEST_PROFILE_PATH):
		DirAccess.remove_absolute(TEST_PROFILE_PATH)
	var store := SaveStoreApi.open(TEST_PROFILE_PATH, 5000)
	_check_eq("new save starts at 500", store.get_profile().currency, 500)
	_check("store storage mode file", store.get_storage_mode() == SaveStoreApi.STORAGE_FILE)

	var profile = store.get_profile()
	var reward := RewardsApi.grant_match_rewards(profile, {
		"winner": 0, "fighter_id": "luffy", "damage_dealt": 750, "max_combo": 6,
	}, store, 5000)
	_check("reward applied through store", int(reward["xp_total"]) > 0)
	profile.currency = 1234
	_check("zoro unlocked before save", RewardsApi.unlock_fighter(profile, "zoro"))
	store.commit()
	_check("save pending after commit", store.is_save_pending())
	_check("tick flushes debounce", store.tick(Time.get_ticks_msec() + 1000))
	_check("save no longer pending", not store.is_save_pending())

	var expected_currency: int = profile.currency
	var expected_xp: int = int(profile.total_xp)
	var expected_luffy_xp: int = int(profile.fighters["luffy"].xp)
	var exported := store.export_json()
	_check("export json non-empty", exported.length() > 100)
	store.close()

	var reloaded := SaveStoreApi.open(TEST_PROFILE_PATH, 6000)
	var loaded = reloaded.get_profile()
	_check_eq("currency round-trip", loaded.currency, expected_currency)
	_check_eq("total xp round-trip", int(loaded.total_xp), expected_xp)
	_check_eq("fighter xp round-trip", int(loaded.fighters["luffy"].xp), expected_luffy_xp)
	_check("zoro persisted", RewardsApi.is_fighter_unlocked(loaded, "zoro"))
	_check_eq("matches persisted", int(loaded.totals["matches"]), 1)
	_check_eq("unlocked records", loaded.fighters.size(), 25)

	var listener_hits := [0]
	var handle := reloaded.subscribe(func(_next: Variant) -> void: listener_hits[0] += 1)
	reloaded.commit()
	_check_eq("listener notified", int(listener_hits[0]), 1)
	reloaded.unsubscribe(handle)
	reloaded.commit()
	_check_eq("unsubscribe stops notifications", int(listener_hits[0]), 1)

	var imported := reloaded.import_json(exported, 7000)
	_check("import json ok", bool(imported["ok"]))
	_check_eq("import restores currency", int(imported["profile"].currency), expected_currency)
	reloaded.close()


func _test_corrupt_save() -> void:
	print("- corrupt save recovery")
	var file := FileAccess.open(CORRUPT_PROFILE_PATH, FileAccess.WRITE)
	file.store_string("{ this is not json")
	file.close()
	var store := SaveStoreApi.open(CORRUPT_PROFILE_PATH, 9000)
	_check_eq("corrupt save falls back to default", store.get_profile().currency, 500)
	_check_eq("corrupt save allocates 25 records", store.get_profile().fighters.size(), 25)
	_check("corrupt save records error", store.last_error.length() > 0)
	_check("corrupt save import rejected", not bool(store.import_json("{{{", 9000)["ok"]))
	store.close()

	var memory := SaveStoreApi.create_memory(1000)
	_check("memory store mode", memory.get_storage_mode() == SaveStoreApi.STORAGE_MEMORY)
	memory.get_profile().currency = 42
	memory.commit()
	_check("memory store saves without file", memory.save_now())
	_check_eq("memory store keeps state", memory.get_profile().currency, 42)
	memory.close()

	var version := SaveStoreApi.migrate_document({"schemaVersion": 0})
	_check("legacy schema migrates", bool(version["ok"]) and int(version["data"]["schemaVersion"]) == 1)
	var future := SaveStoreApi.migrate_document({"schemaVersion": 99})
	_check("future schema rejected", not bool(future["ok"]))


func _test_debug_unlock_all() -> void:
	print("- debug unlock all")
	var profile := ProfileApi.create_default(0)
	RewardsApi.unlock_all_for_debug(profile, 1234)
	_check("debug flag set", bool(profile.flags["debug_unlock_all"]))
	_check_eq("all fighters unlocked", RewardsApi.get_unlocked_fighters(profile).size(), 25)
	_check_eq("goku mastery maxed", int(profile.fighters["goku"].mastery), 100)
	var effects := UpgradesApi.get_upgrade_effects(profile, "goku")
	_check_eq("all upgrade ranks maxed", int(effects["total_ranks"]), 30)
	_check("debug currency buffer", profile.currency >= 1000000)
	var states := RewardsApi.get_achievement_states(profile)
	var all_unlocked := true
	for state: Dictionary in states:
		if not bool(state["unlocked"]):
			all_unlocked = false
	_check("debug unlocks achievements", all_unlocked)
	var form_spec := {
		"id": "goku",
		"forms": [{"name": "Super Saiyan", "shortName": "SSJ", "unlockMastery": 8, "cost": 350}],
	}
	_check("debug forms treated as unlocked", RewardsApi.is_form_unlocked(profile, form_spec, 0))


func _cleanup() -> void:
	for path: String in [TEST_PROFILE_PATH, CORRUPT_PROFILE_PATH]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
		if FileAccess.file_exists(path + ".tmp"):
			DirAccess.remove_absolute(path + ".tmp")
