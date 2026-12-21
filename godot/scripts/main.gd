extends Node3D
## Orchestrator-owned integration root for the Godot 4.8 rebuild.
##
## Boots whatever subsystems have landed behind availability checks so the
## project is always runnable. Each optional module is attached only when its
## class exists; a missing module logs once and never blocks the rest.
##
## Verified wiring:
##   - LightingRig (presentation lights + theme palette)
##   - UiService  (menu stack, boots into the title screen)
##   - roster data (godot/data/roster_manifest.json)

const ROSTER_MANIFEST := "res://data/roster_manifest.json"

var _label: Label
var _lighting: Node
var _ui: Node
var _roster: Dictionary = {}
var _boot_report: Array[String] = []


func _ready() -> void:
	_label = get_node_or_null("DebugLabel") as Label
	_load_roster()
	_attach_lighting()
	_attach_ui()
	_report()


func _load_roster() -> void:
	if not FileAccess.file_exists(ROSTER_MANIFEST):
		_boot_report.append("roster: MISSING manifest")
		return
	var raw := FileAccess.get_file_as_string(ROSTER_MANIFEST)
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		_boot_report.append("roster: PARSE ERROR")
		return
	_roster = parsed as Dictionary
	var fighters: Array = _roster.get("fighters", [])
	_boot_report.append("roster: %d fighters, %d starters" % [fighters.size(), (_roster.get("starters", []) as Array).size()])


func _attach_lighting() -> void:
	if not ClassDB.class_exists("LightingRig"):
		_boot_report.append("lighting: unavailable (using scene light)")
		return
	var script: Script = load("res://scripts/render_ext/lighting_rig.gd") as Script
	if script == null:
		_boot_report.append("lighting: script load failed")
		return
	_lighting = script.new()
	if _lighting is Node:
		(_lighting as Node).name = "LightingRig"
		add_child(_lighting)
		if _lighting.has_method("set_theme_palette_name"):
			_lighting.call("set_theme_palette_name", "celestial")
		if _lighting.has_method("apply_quality"):
			_lighting.call("apply_quality", 1)
		_boot_report.append("lighting: attached")


func _attach_ui() -> void:
	var script_path := "res://scripts/ui/ui_service.gd"
	if not ResourceLoader.exists(script_path):
		_boot_report.append("ui: unavailable")
		return
	var script: Script = load(script_path) as Script
	if script == null:
		_boot_report.append("ui: script load failed")
		return
	_ui = script.new()
	if _ui == null:
		_boot_report.append("ui: instantiate failed")
		return
	(_ui as Node).name = "UiService"
	if _ui is CanvasLayer:
		(_ui as CanvasLayer).layer = 20
	add_child(_ui)
	if _ui.has_signal("screen_changed"):
		_ui.connect("screen_changed", Callable(self, "_on_screen_changed"))
	_boot_report.append("ui: attached (title)")


func _on_screen_changed(screen_name: String) -> void:
	if _ui != null and ClassDB.class_exists("UiService") and _ui.has_method("set_screens_visible"):
		# Menu screens own the frame; the debug readout stays readable.
		pass
	if _label != null:
		_label.text = "SCREEN: %s" % screen_name.to_upper()
	print("[ui] screen -> ", screen_name)


func _report() -> void:
	for line in _boot_report:
		print("[boot] ", line)
	if _label != null:
		var first: String = _boot_report[0] if _boot_report.size() > 0 else ""
		_label.text = "STICKVERSE — GODOT %s\n%s" % [Engine.get_version_info().get("string", "?"), first]
		# The title screen owns the foreground once it boots; connect the
		# debug readout to a muted corner instead of competing with it.
		_label.modulate = Color(1, 1, 1, 0.55)


func _process(delta: float) -> void:
	if _lighting != null and _lighting.has_method("update"):
		_lighting.call("update", delta, Time.get_ticks_msec() * 0.001)
	if _label != null:
		_label.modulate.a = 0.35 + 0.15 * sin(float(Time.get_ticks_msec()) * 0.0015)
