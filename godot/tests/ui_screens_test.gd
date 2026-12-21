extends SceneTree
## UI screen smoke test (W10) — run headless:
##   godot --headless -s tests/ui_screens_test.gd
##
## Instantiates UiService, pushes every menu screen in turn, verifies each is
## a real UiScreen (not the placeholder fallback), then drives the real flow
## wiring: mode press → character select, P1+P2 picks → match_requested with
## the right config, stage card press → set_stage + stage_changed, results
## reward flattening, the pause overlay, and the title boot. The suite runs on
## the first process frame: `_ready` notifications only flush after
## `_initialize` returns, so driving screens from frame 1 guarantees the
## service (and every pushed screen) is fully built first.

const UiServiceLib := preload("res://scripts/ui/ui_service.gd")

const STACK_SCREENS: Array[String] = ["mode", "select", "stage", "settings", "progression"]
const IDLE_FRAMES := 4

var _failures := 0
var _count := 0
var _ui: CanvasLayer = null
var _suite_ran := false
var _idle := 0
var _match_config: Dictionary = {}
var _stage_changed := ""


func _initialize() -> void:
	print("=== ui screens smoke test (W10) ===")
	var service_value: Variant = UiServiceLib.new()
	if not (service_value is CanvasLayer):
		_check("ui service instantiates", false)
		_suite_ran = true
		return
	_ui = service_value
	_ui.set("boot_into_title", false)
	root.add_child(_ui)
	_ui.connect("match_requested", Callable(self, "_on_match_requested"))
	_ui.connect("stage_changed", Callable(self, "_on_stage_changed"))
	_check("ui service instantiates", _ui != null)


func _process(_delta: float) -> bool:
	if _suite_ran:
		_idle += 1
		if _idle >= IDLE_FRAMES:
			_finish()
			return true
		return false
	# Frame 1: the tree is ready, the service's _ready has run.
	_run_suite()
	_suite_ran = true
	return false


func _run_suite() -> void:
	var roster: Variant = _ui.get("roster")
	_check("roster repository loaded", roster != null and int(roster.call("count")) > 0)
	var settings: Variant = _ui.get("settings")
	_check("settings store ready", settings != null)

	for screen_name in STACK_SCREENS:
		_push_and_check(screen_name)

	_flow_mode_to_match()
	_flow_stage_pick()
	_flow_results()
	_flow_pause()

	# Title boot still works after the whole ride.
	_ui.call("go_title")
	_check("title boots", str(_ui.call("current_screen_name")) == "title")
	_check("title is a UiScreen", _current_is_ui_screen())
	_check("title shows visible children", _visible_child_count(_ui.call("current_screen")) > 0)


# --- flow -------------------------------------------------------------------

func _flow_mode_to_match() -> void:
	_ui.call("push", "mode", {})
	var mode_screen: Variant = _ui.call("current_screen")
	var pressed := false
	for button in mode_screen.find_children("*", "Button", true, false):
		var candidate: Button = button
		if candidate.text == "VS CPU":
			candidate.pressed.emit()
			pressed = true
			break
	_check("mode select has a VS CPU button", pressed)
	_check("pressing VS CPU pushes character select", str(_ui.call("current_screen_name")) == "select")
	if not pressed or str(_ui.call("current_screen_name")) != "select":
		_ui.call("clear_screens")
		return
	var select_screen: Variant = _ui.call("current_screen")
	var browser: Variant = select_screen.get("_browser")
	var goku_entry: Dictionary = _entry_by_id(browser, "goku")
	var naruto_entry: Dictionary = _entry_by_id(browser, "naruto")
	_check("roster browser exposes goku + naruto", not goku_entry.is_empty() and not naruto_entry.is_empty())
	select_screen.call("_on_card_pressed", goku_entry)
	select_screen.call("_on_card_pressed", naruto_entry)
	_check("P1 then P2 confirm emits match_requested", not _match_config.is_empty())
	_check("match config carries the picks", str(_match_config.get("p1", "")) == "goku" and str(_match_config.get("p2", "")) == "naruto")
	_check("match config carries mode + difficulty", str(_match_config.get("mode", "")) == "cpu" and str(_match_config.get("difficulty", "")) != "")
	_check("start_match cleared the stack", int(_ui.call("stack_depth")) == 0)


func _flow_stage_pick() -> void:
	_ui.call("push", "stage", {})
	var stage_screen: Variant = _ui.call("current_screen")
	var stages: Array = stage_screen.get("_stages")
	_check("stage select shows six cards", stages.size() == 6)
	var bleach: Dictionary = {}
	for entry in stages:
		var row: Dictionary = entry
		if str(row.get("id", "")) == "bleach":
			bleach = row
	_check("bleach stage present", not bleach.is_empty())
	stage_screen.call("_on_stage_pressed", bleach)
	_check("stage press emits stage_changed", _stage_changed == "bleach")
	var config: Dictionary = _ui.get("match_config")
	_check("stage press updates match_config", str(config.get("stage", "")) == "bleach")


func _flow_results() -> void:
	_ui.call("show_results", {"id": "goku", "name": "Goku", "player_index": 1}, _sample_reward())
	_check("results pushed", str(_ui.call("current_screen_name")) == "results")
	_check("results is a UiScreen", _current_is_ui_screen())
	var results_screen: Variant = _ui.call("current_screen")
	_check("results shows visible children", _visible_child_count(results_screen) > 0)
	var winner_label: Variant = results_screen.get("_winner_label")
	var summary: Dictionary = results_screen.get("_reward_summary")
	_check("results shows the winner", str(winner_label.text) == "GOKU")
	_check("results flattens the reward payload", int(summary.get("xp_total", -1)) == 240 and int(summary.get("currency_total", -1)) == 130 and int(summary.get("mastery_after", -1)) == 4 and bool(summary.get("first_win", false)))
	_focus_current()
	_ui.call("pop")


func _flow_pause() -> void:
	_ui.call("show_pause", {"p1_rounds": 2, "p2_rounds": 1})
	_check("pause overlay open", bool(_ui.call("pause_open")))
	_check("pause overlay is a UiScreen", _pause_is_ui_screen())
	var overlay: Variant = _ui.get_node_or_null("PauseOverlay")
	_check("pause shows visible children", _visible_child_count(overlay) > 0)
	var score_label: Variant = overlay.get("_score_label")
	_check("pause shows the round score", str(score_label.text) == "2 — 1")
	_ui.call("hide_pause")
	_check("pause overlay closed", not bool(_ui.call("pause_open")))


# --- helpers ----------------------------------------------------------------

func _push_and_check(screen_name: String) -> void:
	var screen_value: Variant = _ui.call("push", screen_name)
	_check("push '%s' returns a Control" % screen_name, screen_value is Control)
	_check("'%s' is the current screen" % screen_name, str(_ui.call("current_screen_name")) == screen_name)
	_check("'%s' is a real UiScreen" % screen_name, _is_ui_screen(screen_value))
	_check("'%s' shows visible children" % screen_name, _visible_child_count(screen_value) > 0)
	if screen_value != null and screen_value.has_method("focus_default"):
		# Also run the deferred focus target synchronously.
		screen_value.call("focus_default")
	_ui.call("pop")
	_check("pop after '%s' clears the top" % screen_name, str(_ui.call("current_screen_name")) != screen_name)


func _entry_by_id(browser: Variant, fighter_id: String) -> Dictionary:
	var roster: Array = browser.call("filter", "all")
	for entry in roster:
		var row: Dictionary = entry
		if str(row.get("id", "")) == fighter_id:
			return row
	return {}


func _is_ui_screen(candidate: Variant) -> bool:
	if not (candidate is Control):
		return false
	var control: Control = candidate
	if control.get_script() == null:
		return false
	return control.has_method("on_enter") and control.has_method("focus_default")


## Count Controls visible in the tree under `root`: zero means the screen
## rendered nothing (empty frame or a failed build), which a plain non-null
## check would miss.
func _visible_child_count(root: Variant) -> int:
	if not (root is Node):
		return 0
	var count := 0
	for child in (root as Node).find_children("*", "Control", true, false):
		var control := child as Control
		if control.is_visible_in_tree():
			count += 1
	return count


func _current_is_ui_screen() -> bool:
	return _is_ui_screen(_ui.call("current_screen"))


func _pause_is_ui_screen() -> bool:
	var node: Variant = _ui.get_node_or_null("PauseOverlay")
	if not (node is Control):
		return false
	var control: Control = node
	return control.get_script() != null and control.has_method("open") and control.has_method("close")


func _focus_current() -> void:
	var current: Variant = _ui.call("current_screen")
	if current != null and current.has_method("focus_default"):
		current.call("focus_default")


func _sample_reward() -> Dictionary:
	return {
		"xp_total": 240,
		"currency_total": 130,
		"mastery_before": 3,
		"mastery_after": 4,
		"levels_gained": 1,
		"first_win_with_fighter": true,
		"achievements_unlocked": ["first_ko"],
		"forms_ready": ["super_saiyan"],
	}


func _on_match_requested(config: Dictionary) -> void:
	_match_config = config


func _on_stage_changed(stage_id: String) -> void:
	_stage_changed = stage_id


func _check(name: String, condition: bool) -> void:
	_count += 1
	if condition:
		print("  ok  ", name)
	else:
		_failures += 1
		print("FAIL  ", name)


func _finish() -> void:
	print("RESULT: %d/%d passed" % [_count - _failures, _count])
	quit(1 if _failures > 0 else 0)
