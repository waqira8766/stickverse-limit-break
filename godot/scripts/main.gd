extends Node3D
## Orchestrator-owned boot root for the Godot 4.8 rebuild.
##
## Boots the playable game when the fight scene is available, otherwise falls
## back to the menu stack, otherwise to a labelled scaffold. Every optional
## module is attached behind an availability check so the project always runs.
##
## CLI (pass after `--`):
##   --fight                  boot straight into a battle
##   --p1=<id> --p2=<id>      pick fighters (default goku vs naruto)
##   --cpu=0                  local two-player instead of CPU
##   --stage=<id>             arena id (celestial-torii, dragonball, ...)

const ROSTER_MANIFEST := "res://data/roster_manifest.json"
const FIGHTERS_DIR := "res://data/fighters"
const FIGHT_SCENE := "res://scenes/fight/fight.tscn"
const TRAINING_SCENE := "res://scenes/training/training.tscn"
const UI_SERVICE := "res://scripts/ui/ui_service.gd"
const LIGHTING_RIG := "res://scripts/render_ext/lighting_rig.gd"
const SAVE_STORE := "res://scripts/progression/save_store.gd"
const REWARDS_SCRIPT := "res://scripts/progression/rewards.gd"
const UPGRADES_SCRIPT := "res://scripts/progression/upgrades.gd"

var _label: Label
var _lighting: Node
var _scaffold_env: Node = null
var _scaffold_light: Node = null
var _ui: Node
var _fight: Node
var _training: Node
var _roster: Dictionary = {}
var _boot: Array[String] = []
var _store: RefCounted = null
var _rewards_api: Script = null
var _upgrades_api: Script = null
var _last_match_config: Dictionary = {}

var _arg_fight := false
var _arg_p1 := "goku"
var _arg_p2 := "naruto"
var _arg_cpu := true
var _arg_stage := "celestial-torii"


func _ready() -> void:
	_label = get_node_or_null("DebugLabel") as Label
	_scaffold_env = get_node_or_null("WorldEnvironment")
	_scaffold_light = get_node_or_null("DirectionalLight3D")
	_parse_args()
	_load_roster()
	_init_progression()
	if _arg_fight:
		_boot_fight()
	else:
		_attach_lighting()
		_attach_ui()
	_report()


func _parse_args() -> void:
	for raw in OS.get_cmdline_user_args():
		var arg := String(raw)
		if arg == "--fight":
			_arg_fight = true
		elif arg.begins_with("--p1="):
			_arg_p1 = arg.substr(5)
		elif arg.begins_with("--p2="):
			_arg_p2 = arg.substr(5)
		elif arg.begins_with("--cpu="):
			_arg_cpu = arg.substr(6) != "0"
		elif arg.begins_with("--stage="):
			_arg_stage = arg.substr(8)


func _load_roster() -> void:
	if not FileAccess.file_exists(ROSTER_MANIFEST):
		_boot.append("roster: missing manifest")
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(ROSTER_MANIFEST))
	if not (parsed is Dictionary):
		_boot.append("roster: parse error")
		return
	_roster = parsed as Dictionary
	var fighters: Array = _roster.get("fighters", [])
	_boot.append("roster: %d fighters" % fighters.size())


func _init_progression() -> void:
	if ResourceLoader.exists(REWARDS_SCRIPT):
		_rewards_api = load(REWARDS_SCRIPT) as Script
		if _rewards_api != null:
			var fighters: Array = _roster.get("fighters", [])
			for row: Variant in fighters:
				if not (row is Dictionary):
					continue
				var id := String((row as Dictionary).get("id", ""))
				var path := "%s/%s.json" % [FIGHTERS_DIR, id]
				if id.is_empty() or not FileAccess.file_exists(path):
					continue
				var spec: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
				if spec is Dictionary:
					_rewards_api.call("register_fighter_spec", spec)
	if ResourceLoader.exists(UPGRADES_SCRIPT):
		_upgrades_api = load(UPGRADES_SCRIPT) as Script
	if ResourceLoader.exists(SAVE_STORE):
		var store_script := load(SAVE_STORE) as Script
		if store_script != null and store_script.can_instantiate():
			var inst: Variant = store_script.call("open")
			if inst is RefCounted:
				_store = inst as RefCounted
				_boot.append("progression: loaded")


func _boot_fight() -> void:
	var config := {
		"p1_id": _arg_p1,
		"p2_id": _arg_p2,
		"cpu": _arg_cpu,
		"stage": _arg_stage,
	}
	if not _spawn_fight(config):
		_attach_lighting()
		_attach_ui()
		return
	_boot.append("fight: %s vs %s" % [_arg_p1, _arg_p2])
	# Hide the debug label so it never obscures the fight.
	if _label != null:
		_label.visible = false


func _spawn_fight(config: Dictionary) -> bool:
	if not ResourceLoader.exists(FIGHT_SCENE):
		_boot.append("fight: scene missing -> menu")
		return false
	var packed := load(FIGHT_SCENE) as PackedScene
	if packed == null:
		_boot.append("fight: load failed -> menu")
		return false
	var instance := packed.instantiate()
	if instance == null:
		_boot.append("fight: instantiate failed -> menu")
		return false
	_teardown_active_scene()
	_fight = instance
	_fight.set("auto_start", false)
	add_child(_fight)
	var ctrl: Variant = _fight.get("controller")
	if ctrl is Object:
		var ctrl_obj := ctrl as Object
		if ctrl_obj.has_signal("quit_requested") and not ctrl_obj.is_connected("quit_requested", Callable(self, "_on_fight_quit_requested")):
			ctrl_obj.connect("quit_requested", Callable(self, "_on_fight_quit_requested"))
		if ctrl_obj.has_signal("match_finished") and not ctrl_obj.is_connected("match_finished", Callable(self, "_on_fight_finished")):
			ctrl_obj.connect("match_finished", Callable(self, "_on_fight_finished"))
	if _fight.has_method("start_match"):
		_fight.call("start_match", config)
	_last_match_config = config.duplicate(true)
	_detach_menu_lighting()
	if _label != null:
		_label.visible = false
	return true


func _spawn_training() -> bool:
	if not ResourceLoader.exists(TRAINING_SCENE):
		_boot.append("training: scene missing")
		return false
	var packed := load(TRAINING_SCENE) as PackedScene
	if packed == null:
		_boot.append("training: load failed")
		return false
	var instance := packed.instantiate()
	if instance == null:
		_boot.append("training: instantiate failed")
		return false
	_teardown_active_scene()
	_training = instance
	add_child(_training)
	_detach_menu_lighting()
	if _label != null:
		_label.visible = false
	return true


func _exit_tree() -> void:
	for node in [_lighting, _scaffold_env, _scaffold_light]:
		if node != null and is_instance_valid(node) and not (node as Node).is_inside_tree():
			(node as Node).queue_free()


func _detach_menu_lighting() -> void:
	for node in [_lighting, _scaffold_env, _scaffold_light]:
		if node != null and is_instance_valid(node) and (node as Node).get_parent() == self:
			remove_child(node as Node)


func _restore_menu_lighting() -> void:
	for node in [_scaffold_env, _scaffold_light, _lighting]:
		if node != null and is_instance_valid(node) and (node as Node).get_parent() == null:
			add_child(node as Node)


func _teardown_active_scene() -> void:
	if _fight != null and is_instance_valid(_fight):
		if _fight.get_parent() == self:
			remove_child(_fight)
		_fight.queue_free()
	_fight = null
	if _training != null and is_instance_valid(_training):
		if _training.get_parent() == self:
			remove_child(_training)
		_training.queue_free()
	_training = null


func _attach_lighting() -> void:
	if not ResourceLoader.exists(LIGHTING_RIG):
		_boot.append("lighting: fallback (scene light)")
		return
	var script := load(LIGHTING_RIG) as Script
	if script == null:
		_boot.append("lighting: script load failed")
		return
	_lighting = script.new()
	if _lighting is Node:
		(_lighting as Node).name = "LightingRig"
		add_child(_lighting)
		if _lighting.has_method("set_theme_palette_name"):
			_lighting.call("set_theme_palette_name", "celestial")
		if _lighting.has_method("apply_quality"):
			_lighting.call("apply_quality", 1)
		_boot.append("lighting: attached")


func _attach_ui() -> void:
	# Exports with script_export_mode=2 pack GDScript as .gdc and expose it only
	# through a remap, so a FileAccess probe on the .gd path fails in a release
	# build even though the script is present. Ask the ResourceLoader instead.
	if not ResourceLoader.exists(UI_SERVICE):
		_boot.append("ui: unavailable")
		return
	var script := load(UI_SERVICE) as Script
	if script == null:
		_boot.append("ui: script load failed")
		return
	_ui = script.new()
	if _ui == null:
		_boot.append("ui: instantiate failed")
		return
	(_ui as Node).name = "UiService"
	if _ui is CanvasLayer:
		(_ui as CanvasLayer).layer = 20
	add_child(_ui)
	_wire_ui_signals()
	if _store != null:
		_ui.set("unlock_fighter", Callable(self, "_on_unlock_fighter_cb"))
		_sync_ui_profile()
	_boot.append("ui: attached")


func _wire_ui_signals() -> void:
	var signal_map := {
		"screen_changed": "_on_screen_changed",
		"match_requested": "_on_match_requested",
		"rematch_requested": "_on_rematch_requested",
		"pause_requested": "_on_pause_requested",
		"quit_to_title_requested": "_on_quit_to_title_requested",
		"settings_changed": "_on_settings_changed",
		"stage_changed": "_on_stage_changed",
		"unlock_requested": "_on_unlock_requested",
		"upgrade_requested": "_on_upgrade_requested",
		"form_unlock_requested": "_on_form_unlock_requested",
	}
	for sig_name: String in signal_map:
		var handler := String(signal_map[sig_name])
		if _ui.has_signal(sig_name) and not _ui.is_connected(sig_name, Callable(self, handler)):
			_ui.connect(sig_name, Callable(self, handler))


func _sync_ui_profile() -> void:
	if _ui == null or _store == null:
		return
	var prof: Variant = _store.call("get_profile")
	if prof == null:
		return
	if _ui.has_method("set_progression_provider"):
		_ui.call("set_progression_provider", {"store": _store, "profile": prof})
	if _ui.has_method("set_profile"):
		var unlocked: Array = []
		if prof is Object and (prof as Object).has_method("get_unlocked_fighter_ids"):
			unlocked = (prof as Object).call("get_unlocked_fighter_ids")
		var flags: Dictionary = (prof as Object).get("flags") if "flags" in (prof as Object) else {}
		_ui.call("set_profile", {
			"currency": int((prof as Object).get("currency")),
			"unlocked_fighters": unlocked,
			"debug_unlock_all": bool(flags.get("debug_unlock_all", false)),
		})


func _translate_match_config(config: Dictionary) -> Dictionary:
	var p1_id := str(config.get("p1", config.get("p1_id", _arg_p1)))
	var p2_id := str(config.get("p2", config.get("p2_id", _arg_p2)))
	var mode := str(config.get("mode", "cpu"))
	var use_cpu := mode == "cpu" if config.has("mode") else bool(config.get("cpu", _arg_cpu))
	var difficulty := str(config.get("difficulty", config.get("ai_difficulty", "standard")))
	var stage := str(config.get("stage", _arg_stage))
	var quality := "high"
	if _ui != null and _ui.has_method("get_setting"):
		quality = str(_ui.call("get_setting", "quality", "high"))
	return {
		"p1_id": p1_id,
		"p2_id": p2_id,
		"cpu": use_cpu,
		"ai_difficulty": difficulty,
		"stage": stage,
		"quality": quality,
	}


func _on_screen_changed(screen_name: String) -> void:
	print("[ui] screen -> ", screen_name)


func _on_match_requested(config: Dictionary) -> void:
	var mode := str(config.get("mode", "cpu"))
	if mode == "training":
		_spawn_training()
		return
	var fight_config := _translate_match_config(config)
	_spawn_fight(fight_config)


func _on_rematch_requested() -> void:
	if _fight != null and is_instance_valid(_fight) and _fight.has_method("rematch"):
		_fight.call("rematch")
	elif not _last_match_config.is_empty():
		_spawn_fight(_last_match_config)


func _on_pause_requested(paused: bool) -> void:
	if _fight != null and is_instance_valid(_fight) and _fight.has_method("set_paused"):
		_fight.call("set_paused", paused)


func _on_quit_to_title_requested() -> void:
	_teardown_active_scene()
	_restore_menu_lighting()


func _on_fight_quit_requested() -> void:
	_teardown_active_scene()
	_restore_menu_lighting()
	if _ui != null and _ui.has_method("go_title"):
		_ui.call("go_title")


func _on_fight_finished(winner: int, reward: Dictionary) -> void:
	if _store == null or _rewards_api == null:
		return
	var prof: Variant = _store.call("get_profile")
	if prof == null:
		return
	var summary := {
		"winner": winner,
		"fighter_id": str(reward.get("p1", _last_match_config.get("p1_id", _arg_p1))),
		"opponent_id": str(reward.get("p2", _last_match_config.get("p2_id", _arg_p2))),
	}
	_rewards_api.call("grant_match_rewards", prof, summary, _store, int(Time.get_unix_time_from_system() * 1000.0))
	_store.call("save_now")
	_sync_ui_profile()


func _on_settings_changed(values: Dictionary) -> void:
	var tier := str(values.get("quality", "medium"))
	var tier_idx := ["low", "medium", "high", "ultra"].find(tier)
	if tier_idx >= 0 and _lighting != null and _lighting.has_method("apply_quality"):
		_lighting.call("apply_quality", tier_idx)


func _on_stage_changed(stage_id: String) -> void:
	_arg_stage = stage_id


func _on_unlock_fighter_cb(fighter_id: String) -> bool:
	if _store == null or _rewards_api == null:
		return false
	var prof: Variant = _store.call("get_profile")
	var ok := bool(_rewards_api.call("unlock_fighter", prof, fighter_id))
	if ok:
		_store.call("commit")
		_store.call("save_now")
		_sync_ui_profile()
	return ok


func _on_unlock_requested(fighter_id: String) -> void:
	_on_unlock_fighter_cb(fighter_id)


func _on_upgrade_requested(fighter_id: String, node_id: String) -> void:
	if _store == null or _upgrades_api == null:
		return
	var prof: Variant = _store.call("get_profile")
	if bool(_upgrades_api.call("purchase_upgrade", prof, fighter_id, node_id)):
		_store.call("commit")
		_store.call("save_now")
		_sync_ui_profile()


func _on_form_unlock_requested(fighter_id: String, form_index: int) -> void:
	if _store == null or _rewards_api == null:
		return
	var prof: Variant = _store.call("get_profile")
	if bool(_rewards_api.call("unlock_form", prof, fighter_id, form_index)):
		_store.call("commit")
		_store.call("save_now")
		_sync_ui_profile()


func _report() -> void:
	for line in _boot:
		print("[boot] ", line)
	if _label != null and _label.visible:
		_label.text = "STICKVERSE — GODOT %s\n%s" % [
			Engine.get_version_info().get("string", "?"),
			_boot[0] if _boot.size() > 0 else "",
		]


func _process(delta: float) -> void:
	if _lighting != null and _lighting.has_method("update"):
		_lighting.call("update", delta, Time.get_ticks_msec() * 0.001)
	if _store != null and _store.has_method("tick"):
		_store.call("tick")


## Exposed for headless tests / Astra tooling.
func status() -> Dictionary:
	return {
		"fight": _arg_fight,
		"p1": _arg_p1,
		"p2": _arg_p2,
		"stage": _arg_stage,
		"roster_fighters": (_roster.get("fighters", []) as Array).size(),
		"boot": _boot,
	}
