extends SceneTree
## Progression wiring test (W-F10): proves the REAL loop end to end —
## SaveStore.open() on user://, default profile (500 currency, 5 starters),
## all 25 specs registered from godot/data/fighters/, match-start gate, unlocks,
## WIN rewards (first-win bonus exactly once), form gates, upgrade prereqs +
## rank cap, ProgressionModel views, and a save -> reload -> disk round-trip.
##   godot --headless -s tests/progression_wire_test.gd

const SaveStoreApi := preload("res://scripts/progression/save_store.gd")
const ProfileApi := preload("res://scripts/progression/profile.gd")
const MasteryApi := preload("res://scripts/progression/mastery.gd")
const UpgradesApi := preload("res://scripts/progression/upgrades.gd")
const RewardsApi := preload("res://scripts/progression/rewards.gd")
const ModelApi := preload("res://scripts/ui_ext/progression_model.gd")

const SAVE_PATH := "user://progression_wire_test.json"

var _failures: int = 0
var _count: int = 0
var _store: SaveStoreApi


func _initialize() -> void:
	print("=== progression wiring test (W-F10) ===")
	DirAccess.remove_absolute(SAVE_PATH)
	_store = SaveStoreApi.open(SAVE_PATH)
	var profile: ProfileApi = _store.get_profile()

	_register_specs()
	_test_default_profile(profile)
	_test_match_gate(profile)
	_test_form_mastery_gate(profile)
	var win_currency: int = _test_win_rewards(profile)
	_test_form_unlock(profile, win_currency)
	_test_fighter_unlocks(profile)
	_test_upgrade_purchases(profile)
	_test_model_views(_store)
	_test_tick_pump_and_round_trip(_store)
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


func _register_specs() -> void:
	var specs: Array = []
	for id: String in ProfileApi.ALL_FIGHTER_IDS:
		var path := "res://data/fighters/%s.json" % id
		var parsed: Variant = JSON.parse_string(FileAccess.open(path, FileAccess.READ).get_as_text())
		_check("spec %s parses" % id, parsed is Dictionary)
		if parsed is Dictionary:
			specs.append(parsed)
	RewardsApi.register_fighter_specs(specs)
	_check_eq("25 specs registered", RewardsApi._spec_registry.size(), 25)


func _test_default_profile(profile: ProfileApi) -> void:
	print("- store open / default profile")
	_check_eq("default currency 500", profile.currency, 500)
	_check_eq("5 starters", profile.get_unlocked_fighter_ids().size(), 5)
	_check_eq("25 fighter records", profile.fighters.size(), 25)


func _test_match_gate(profile: ProfileApi) -> void:
	print("- can_start_match gate")
	var locked := RewardsApi.can_start_match(profile, "dio", "goku", [0])
	_check("locked fighter blocked", not bool(locked["ok"]))
	_check("locked reason listed", (locked["reasons"] as Array).has("dio is locked"))
	var cpu_mirror := RewardsApi.can_start_match(profile, "goku", "dio", [0])
	_check("cpu may mirror locked fighter", bool(cpu_mirror["ok"]))
	var starters := RewardsApi.can_start_match(profile, "goku", "luffy", [0, 1])
	_check("starters allowed", bool(starters["ok"]))


func _test_form_mastery_gate(profile: ProfileApi) -> void:
	print("- form mastery gate (fresh goku, mastery 1)")
	var check := RewardsApi.can_unlock_form(profile, "goku", 0)
	_check_eq("form blocked by mastery", String(check["reason"]), "mastery")


func _test_win_rewards(profile: ProfileApi) -> int:
	print("- grant_match_rewards WIN")
	var currency_before := int(profile.currency)
	var summary := {
		"winner": 0, "fighter_id": "goku", "opponent_id": "dio",
		"damage_dealt": 900, "max_combo": 6, "parries": 2,
		"ultimate_landed": true, "duration_ticks": 3600,
	}
	var reward := RewardsApi.grant_match_rewards(profile, summary, _store, 1000)
	var goku: Variant = profile.get_fighter("goku")
	_check("win grants xp", int(reward["xp_total"]) > 0)
	_check("win grants currency", int(reward["currency_total"]) > 0)
	_check_eq("mastery before", int(reward["mastery_before"]), 1)
	_check("mastery leveled up", int(reward["mastery_after"]) > 1)
	_check("levels_gained matches", int(reward["levels_gained"]) == int(reward["mastery_after"]) - 1)
	_check("first_win bonus once", bool(reward["first_win_with_fighter"]))
	_check_eq("first_win xp = 150", int(reward["xp"]["first_win"]), 150)
	_check_eq("first_win currency = 100", int(reward["currency"]["first_win"]), 100)
	_check_eq("challenge completed (ultimate win)", bool(reward["challenge_completed"]), true)
	_check("mastery field agrees", int(goku.mastery) == int(reward["mastery_after"]))
	print("    after WIN: currency %d -> %d, goku mastery %d -> %d (+%d xp)" % [
		currency_before, int(profile.currency), int(reward["mastery_before"]),
		int(reward["mastery_after"]), int(reward["xp_total"])])
	# Same match again: no first-win, no challenge/achievement repeat income.
	var again := RewardsApi.grant_match_rewards(profile, summary, null, 2000)
	_check("first_win not repeated", not bool(again["first_win_with_fighter"]))
	_check_eq("first_win xp 0 on repeat", int(again["xp"]["first_win"]), 0)
	_check_eq("challenge not repeated", bool(again["challenge_completed"]), false)
	_check("repeat win still pays outcome", int(again["xp"]["outcome"]) == 120)
	return int(reward["currency_total"])


func _test_form_unlock(profile: ProfileApi, win_currency: int) -> void:
	print("- unlock_form gated by mastery then currency")
	_check("win pushed mastery past form gate", win_currency > 0 and int(profile.get_fighter("goku").mastery) >= 2)
	var before := int(profile.currency)
	var check := RewardsApi.can_unlock_form(profile, "goku", 0)
	_check_eq("mastery gate now met", String(check["reason"]), "")
	_check_eq("form slot 0 cost 200", int(check["cost"]), 200)
	_check("unlock_form succeeds", RewardsApi.unlock_form(profile, "goku", 0))
	_check_eq("currency spent on form", int(profile.currency), before - 200)
	_check("form now unlocked", RewardsApi.is_form_unlocked(profile, "goku", 0))
	_check_eq("currency unchanged on repeat", int(profile.currency), before - 200)
	_check("repeat unlock refused", not RewardsApi.unlock_form(profile, "goku", 0))


func _test_fighter_unlocks(profile: ProfileApi) -> void:
	print("- unlock_fighter with/without currency")
	var before := int(profile.currency)
	var check := RewardsApi.can_unlock_fighter(profile, "vegeta")
	_check("vegeta affordable", bool(check["ok"]))
	_check("unlock succeeds", RewardsApi.unlock_fighter(profile, "vegeta"))
	_check_eq("vegeta cost deducted", int(profile.currency), before - RewardsApi.fighter_unlock_cost("vegeta"))
	_check("vegeta playable", RewardsApi.is_fighter_unlocked(profile, "vegeta"))
	# Find any fighter costing more than what is left; must fail cleanly.
	var broke_id := ""
	for id: String in RewardsApi.FIGHTER_UNLOCK_COSTS.keys():
		if not RewardsApi.is_fighter_unlocked(profile, id) \
				and int(RewardsApi.FIGHTER_UNLOCK_COSTS[id]) > int(profile.currency):
			broke_id = id
			break
	_check("found unaffordable fighter", broke_id.length() > 0)
	var broke := RewardsApi.can_unlock_fighter(profile, broke_id)
	_check_eq("blocked on currency", String(broke["reason"]), "currency")
	var still := int(profile.currency)
	_check("clean fail (no spend, no unlock)", not RewardsApi.unlock_fighter(profile, broke_id) \
			and int(profile.currency) == still \
			and not RewardsApi.is_fighter_unlocked(profile, broke_id))


func _test_upgrade_purchases(profile: ProfileApi) -> void:
	print("- upgrade tree: prereqs + rank cap 5")
	# Ensure the currency path of the tree is exercised deterministically.
	profile.currency = maxi(int(profile.currency), 100000)
	var gated := UpgradesApi.can_purchase(profile, "goku", "defense")
	_check_eq("defense blocked by prerequisite", String(gated["reason"]), "prerequisite")
	_check("energyEfficiency buys", UpgradesApi.purchase_upgrade(profile, "goku", "energyEfficiency"))
	var after_prereq := UpgradesApi.can_purchase(profile, "goku", "defense")
	_check("defense allowed after prereq", bool(after_prereq["ok"]))
	_check("defense purchase lands", UpgradesApi.purchase_upgrade(profile, "goku", "defense"))
	# Drain the whole energyEfficiency node to its rank cap.
	var purchases := 1
	while UpgradesApi.purchase_upgrade(profile, "goku", "energyEfficiency"):
		purchases += 1
	_check_eq("rank cap 5 enforced", purchases, 5)
	var capped := UpgradesApi.can_purchase(profile, "goku", "energyEfficiency")
	_check_eq("max-rank reason", String(capped["reason"]), "max-rank")
	var special := UpgradesApi.can_purchase(profile, "goku", "specialPower")
	_check_eq("specialPower still mastery-gated", String(special["reason"]), "mastery")


func _test_model_views(store: SaveStoreApi) -> void:
	print("- ProgressionModel reads the live store")
	var model := ModelApi.new()
	model.attach_store(store)
	var ids := model.roster_ids()
	_check_eq("roster_ids() = 25 from manifest", ids.size(), 25)
	_check_eq("roster_ids() first id", String(ids[0]), "goku")
	var rows := model.roster_mastery()
	_check_eq("roster_mastery 25 rows", rows.size(), 25)
	_check("row shape", rows[0].has("level") and rows[0].has("bar_ratio") and rows[0].has("rank_title"))
	var goku_row: Dictionary = {}
	for row: Dictionary in rows:
		if String(row["id"]) == "goku":
			goku_row = row
	_check("goku row shows unlocked forms", int(goku_row.get("unlocked_forms", 0)) == 1)
	_check_eq("goku row level matches profile", int(goku_row["level"]), int(store.get_profile().get_fighter("goku").mastery))
	var currency := model.currency_view()
	_check_eq("currency_view amount", int(currency["amount"]), int(store.get_profile().currency))
	_check("currency spendable", bool(currency["spendable"]))
	var forms := model.form_gallery("goku")
	_check("form_gallery rows match spec", forms.size() == RewardsApi.get_fighter_spec("goku")["forms"].size())
	_check("form_gallery first unlocked+ready", bool(forms[0]["unlocked"]) and bool(forms[0]["ready"]))
	var tree := model.upgrade_tree("goku")
	_check_eq("upgrade_tree 6 nodes", tree.size(), 6)
	_check("tree ranks readable", int(tree[0]["rank"]) == 5)
	var challenges := model.challenges("goku")
	_check("challenges non-empty", challenges.size() >= 1)
	_check("spec challenge complete", bool(challenges[0]["complete"]))


func _test_tick_pump_and_round_trip(store: SaveStoreApi) -> void:
	print("- tick() pump + save -> reload -> disk round-trip")
	var profile: ProfileApi = store.get_profile()
	# Mutate through the store so the debounce is armed, then pump tick().
	var bump := func(p: Variant) -> void:
		p.updated_at = int(p.updated_at)
	store.update(bump)
	_check("save pending after commit", store.is_save_pending())
	_check("tick too early does not write", not store.tick(0))
	_check("tick writes when due", store.tick(Time.get_ticks_msec() + 400))
	_check("save flushed", not store.is_save_pending())
	var doc_before := profile.export_json()
	store.save_now()
	store.close()
	_check("file exists on disk", FileAccess.file_exists(SAVE_PATH))
	var reloaded: SaveStoreApi = SaveStoreApi.open(SAVE_PATH)
	var doc_after := reloaded.get_profile().export_json()
	_check("round-trip identical", doc_before == doc_after)
	_check_eq("reloaded currency", int(reloaded.get_profile().currency), int(profile.currency))
	_check_eq("reloaded goku mastery", int(reloaded.get_profile().get_fighter("goku").mastery), int(profile.get_fighter("goku").mastery))
	_check_eq("reloaded goku energyEfficiency rank", UpgradesApi.get_upgrade_rank(reloaded.get_profile(), "goku", "energyEfficiency"), 5)
	_check("reloaded vegeta unlocked", reloaded.get_profile().unlocked_fighters.has("vegeta"))
	reloaded.close()


func _cleanup() -> void:
	RewardsApi.clear_fighter_spec_registry()
	DirAccess.remove_absolute(SAVE_PATH)
