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
const FIGHT_SCENE := "res://scenes/fight/fight.tscn"
const UI_SERVICE := "res://scripts/ui/ui_service.gd"

var _label: Label
var _lighting: Node
var _ui: Node
var _fight: Node
var _roster: Dictionary = {}
var _boot: Array[String] = []

var _arg_fight := false
var _arg_p1 := "goku"
var _arg_p2 := "naruto"
var _arg_cpu := true
var _arg_stage := "celestial-torii"


func _ready() -> void:
	_label = get_node_or_null("DebugLabel") as Label
	_parse_args()
	_load_roster()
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
	# Booting into the menu when no fight was requested keeps the title screen
	# as the default product entry point.
	if not _arg_fight and OS.get_cmdline_user_args().has("--menu"):
		_arg_fight = false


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


func _boot_fight() -> void:
	if not ResourceLoader.exists(FIGHT_SCENE):
		_boot.append("fight: scene missing -> menu")
		_attach_lighting()
		_attach_ui()
		return
	var packed := load(FIGHT_SCENE) as PackedScene
	if packed == null:
		_boot.append("fight: load failed -> menu")
		_attach_lighting()
		_attach_ui()
		return
	_fight = packed.instantiate()
	if _fight == null:
		_boot.append("fight: instantiate failed -> menu")
		_attach_lighting()
		_attach_ui()
		return
	add_child(_fight)
	# The fight scene auto-starts from its own exports; override with CLI picks
	# when provided.
	if _fight.has_method("start_match"):
		var config := {
			"p1_id": _arg_p1,
			"p2_id": _arg_p2,
			"cpu": _arg_cpu,
			"stage": _arg_stage,
		}
		_fight.call("start_match", config)
	_boot.append("fight: %s vs %s" % [_arg_p1, _arg_p2])
	# Hide the debug label so it never obscures the fight.
	if _label != null:
		_label.visible = false


func _attach_lighting() -> void:
	if not ClassDB.class_exists("LightingRig"):
		_boot.append("lighting: fallback (scene light)")
		return
	var script := load("res://scripts/render_ext/lighting_rig.gd") as Script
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
	if _ui.has_signal("screen_changed"):
		_ui.connect("screen_changed", Callable(self, "_on_screen_changed"))
	_boot.append("ui: attached")


func _on_screen_changed(screen_name: String) -> void:
	print("[ui] screen -> ", screen_name)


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
