class_name UiService
extends CanvasLayer
## Menu coordinator for the Godot rebuild.
##
## Owns a screen stack (push/pop/replace), the shared roster repository and
## settings store, and the optional seams the host integrates with:
##
##   match_requested(config)      → host starts a deterministic battle
##   pause_requested(paused)      → host pauses/resumes the sim
##   rematch_requested            → host restarts the same match
##   quit_to_title_requested      → host tears the battle down
##   settings_changed(values)     → host applies presentation/audio settings
##   stage_changed(id)            → host preloads an arena theme
##   unlock_requested(id)         → progression (W12) spends currency
##   upgrade_requested(id, node)  → progression purchases a rank
##   form_unlock_requested(id,i)  → progression purchases a form
##   bindings_changed(bindings)   → input layer rebuilds action maps
##
## The service never touches combat state. Screens hold a reference to it and
## emit intents; the orchestrator (main.gd) connects the signals to the sim.
##
## Instance `res://scenes/ui/ui_service.tscn` under the battle scene (or make
## it an autoload) — every screen is a full-rect Control that works at
## 1280×720 and 390×844.

signal screen_changed(screen_name: String)
signal match_requested(config: Dictionary)
signal pause_requested(paused: bool)
signal rematch_requested
signal quit_to_title_requested
signal settings_changed(values: Dictionary)
signal stage_changed(stage_id: String)
signal unlock_requested(fighter_id: String)
signal upgrade_requested(fighter_id: String, node_id: String)
signal form_unlock_requested(fighter_id: String, form_index: int)
signal bindings_changed(bindings: Dictionary)

const SCREENS := {
	"title": "res://scenes/ui/title_screen.tscn",
	"mode": "res://scenes/ui/mode_select.tscn",
	"select": "res://scenes/ui/character_select.tscn",
	"stage": "res://scenes/ui/stage_select.tscn",
	"settings": "res://scenes/ui/settings_screen.tscn",
	"results": "res://scenes/ui/results.tscn",
	"progression": "res://scenes/ui/progression_screen.tscn",
	"pause": "res://scenes/ui/pause.tscn",
}

const BUILD_LABEL := "BUILD 0.1 · GODOT 4.8 · FAN FOUNDATION"

## Shown on the title footer; host may override (e.g. with git describe).
var version_text := BUILD_LABEL
## Start on the title screen as soon as the node is ready.
@export var boot_into_title := true

var roster: UiRosterRepository
var settings: UiSettingsStore
var progression_provider: Dictionary = {}
var profile: Dictionary = {
	"currency": 500,
	"unlocked_fighters": [],
	"debug_unlock_all": false,
}
var match_config: Dictionary = {
	"p1": "goku",
	"p2": "naruto",
	"mode": "cpu",
	"difficulty": "standard",
	"stage": "celestial-torii",
}

## Optional host seams. Leave invalid to keep the menu read-only.
var unlock_fighter: Callable = Callable()
var apply_quality: Callable = Callable()

var _stack: Array[Control] = []
var _pause: Control = null
var _toast_box: PanelContainer = null
var _toast_label: Label = null
var _toast_time := 0.0


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	roster = UiRosterRepository.new()
	roster.load_roster()
	settings = UiSettingsStore.new()
	settings.changed.connect(_on_settings_store_changed)
	_build_toast()
	set_process(true)
	if boot_into_title:
		call_deferred("_boot_title")

# --- stack -----------------------------------------------------------------

func push(screen_name: String, params: Dictionary = {}) -> Control:
	if not _stack.is_empty():
		_stack.back().visible = false
	var screen := _instantiate(screen_name)
	if screen == null:
		if not _stack.is_empty():
			_stack.back().visible = true
		return null
	screen.set_meta("screen_name", screen_name)
	_stack.append(screen)
	if screen.has_signal("back_requested"):
		screen.connect("back_requested", Callable(self, "_on_screen_back"))
	if screen.has_signal("navigate_requested"):
		screen.connect("navigate_requested", Callable(self, "_on_screen_navigate"))
	if screen.has_method("enter"):
		screen.call("enter", params)
	screen_changed.emit(screen_name)
	return screen


func pop() -> void:
	if _stack.is_empty():
		return
	var screen: Control = _stack.pop_back()
	if screen.has_method("exit"):
		screen.call("exit")
	screen.queue_free()
	if _stack.is_empty():
		screen_changed.emit("")
		# Settings can be opened from the pause overlay; focus returns there.
		if _pause != null and _pause.visible and _pause.has_method("focus_default"):
			_pause.call("focus_default")
		return
	var top: Control = _stack.back()
	top.visible = true
	if top.has_method("on_revealed"):
		top.call("on_revealed")
	screen_changed.emit(current_screen_name())


func replace(screen_name: String, params: Dictionary = {}) -> Control:
	clear_screens()
	return push(screen_name, params)


func clear_screens() -> void:
	for screen in _stack:
		if screen.has_method("exit"):
			screen.call("exit")
		screen.queue_free()
	_stack.clear()


func current_screen() -> Control:
	return null if _stack.is_empty() else _stack.back()


func current_screen_name() -> String:
	if _stack.is_empty():
		return ""
	return str(_stack.back().get_meta("screen_name", ""))


func stack_depth() -> int:
	return _stack.size()


func go_title() -> void:
	hide_pause()
	clear_screens()
	push("title")


func set_screens_visible(is_visible: bool) -> void:
	for screen in _stack:
		screen.visible = false
	if is_visible and not _stack.is_empty():
		_stack.back().visible = true

# --- boot / flow -----------------------------------------------------------

func _boot_title() -> void:
	if _stack.is_empty():
		go_title()

## Character select calls this once both picks are locked.
func start_match(config: Dictionary = {}) -> void:
	for key in config.keys():
		match_config[key] = config[key]
	# Mode aliases: the menu screens say "versus", the TS port and the sim
	# contract say "local". Normalise here so consumers only see one name.
	var mode := str(match_config.get("mode", "cpu"))
	if mode == "versus" or mode == "2p" or mode == "2-player":
		match_config["mode"] = "local"
	if str(match_config.get("difficulty", "")) == "":
		match_config["difficulty"] = "standard"
	hide_pause()
	clear_screens()
	_toast_time = 0.0
	if _toast_box != null:
		_toast_box.modulate.a = 0.0
	match_requested.emit(match_config.duplicate(true))


func rematch_now() -> void:
	hide_pause()
	clear_screens()
	rematch_requested.emit()


func leave_match() -> void:
	hide_pause()
	clear_screens()
	quit_to_title_requested.emit()
	push("title")

# --- pause -----------------------------------------------------------------

func show_pause(score: Dictionary = {}) -> void:
	if _pause == null:
		var scene := load(str(SCREENS["pause"])) as PackedScene
		if scene == null:
			return
		_pause = scene.instantiate() as Control
		if _pause == null:
			return
		_pause.name = "PauseOverlay"
		_pause.set("ui", self)
		add_child(_pause)
		if _pause.has_signal("resume_requested"):
			_pause.connect("resume_requested", Callable(self, "_on_pause_resume"))
		if _pause.has_signal("rematch_requested"):
			_pause.connect("rematch_requested", Callable(self, "_on_pause_rematch"))
		if _pause.has_signal("settings_requested"):
			_pause.connect("settings_requested", Callable(self, "_on_pause_settings"))
		if _pause.has_signal("quit_requested"):
			_pause.connect("quit_requested", Callable(self, "_on_pause_quit"))
	_pause.call("open", score)
	if not _pause.visible:
		_pause.visible = true
	pause_requested.emit(true)


func hide_pause() -> void:
	if _pause == null:
		return
	if _pause.has_method("close"):
		_pause.call("close")
	_pause.visible = false
	pause_requested.emit(false)


func pause_open() -> bool:
	return _pause != null and _pause.visible


func _on_pause_resume() -> void:
	hide_pause()


func _on_pause_rematch() -> void:
	rematch_now()


func _on_pause_settings() -> void:
	push("settings")


func _on_pause_quit() -> void:
	leave_match()

# --- results ---------------------------------------------------------------

func show_results(winner: Dictionary, reward: Dictionary = {}) -> void:
	hide_pause()
	push("results", { "winner": winner, "reward": reward })

# --- settings / profile seams ---------------------------------------------

func set_setting(key: String, value: Variant) -> void:
	settings.set_value(key, value)


func get_setting(key: String, fallback: Variant = null) -> Variant:
	return settings.get_value(key, fallback)


func set_stage(stage_id: String) -> void:
	var entry := UiKit.stage(stage_id)
	match_config["stage"] = str(entry.get("id", "celestial-torii"))
	stage_changed.emit(str(match_config["stage"]))


func set_progression_provider(provider: Dictionary) -> void:
	progression_provider = provider
	_refresh_top()


func set_profile(profile_data: Dictionary) -> void:
	for key in profile_data.keys():
		profile[key] = profile_data[key]
	_refresh_top()


func currency() -> int:
	return int(profile.get("currency", 0))


func is_fighter_unlocked(fighter_id: String) -> bool:
	if bool(profile.get("debug_unlock_all", false)):
		return true
	var unlocked: Array = profile.get("unlocked_fighters", [])
	if not unlocked.is_empty():
		return unlocked.has(fighter_id)
	var entry := roster.by_id(fighter_id)
	return entry == null or entry.starting


func unlock_cost(fighter_id: String) -> int:
	var entry := roster.by_id(fighter_id)
	return 0 if entry == null else entry.unlock_cost


## Try the host seam, then fall back to a signal other workers can answer.
func try_unlock(fighter_id: String) -> bool:
	if is_fighter_unlocked(fighter_id):
		return true
	if unlock_fighter.is_valid():
		var result: Variant = unlock_fighter.call(fighter_id)
		if result is bool and bool(result):
			var unlocked: Array = profile.get("unlocked_fighters", [])
			if not unlocked.has(fighter_id):
				unlocked.append(fighter_id)
			profile["unlocked_fighters"] = unlocked
			_refresh_top()
			return true
	unlock_requested.emit(fighter_id)
	return is_fighter_unlocked(fighter_id)


func request_upgrade(fighter_id: String, node_id: String) -> void:
	upgrade_requested.emit(fighter_id, node_id)


func request_form_unlock(fighter_id: String, form_index: int) -> void:
	form_unlock_requested.emit(fighter_id, form_index)


func notify_bindings_changed() -> void:
	bindings_changed.emit(settings.bindings.duplicate(true))

# --- toast -----------------------------------------------------------------

func toast(message: String) -> void:
	if _toast_label == null:
		print("[ui] ", message)
		return
	_toast_label.text = message.to_upper()
	_toast_box.modulate.a = 1.0
	_toast_time = 2.6


func _build_toast() -> void:
	var root := Control.new()
	root.name = "ToastLayer"
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Screens and the pause overlay are added later, so the toast layer relies
	# on z_index rather than child order to stay on top.
	root.z_index = 200
	UiKit.full_rect(root)
	add_child(root)
	_toast_box = UiKit.panel(12, UiKit.GOLD, Color(UiKit.INK, 0.94))
	_toast_box.anchor_left = 0.5
	_toast_box.anchor_right = 0.5
	_toast_box.anchor_top = 1.0
	_toast_box.anchor_bottom = 1.0
	_toast_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_toast_box.offset_left = 0.0
	_toast_box.offset_right = 0.0
	_toast_box.offset_top = -56.0
	_toast_box.offset_bottom = -24.0
	_toast_box.modulate.a = 0.0
	_toast_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_label = UiKit.label("", 12, UiKit.CREAM)
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_box.add_child(_toast_label)
	root.add_child(_toast_box)


func _process(delta: float) -> void:
	if _toast_time <= 0.0:
		return
	_toast_time -= delta
	if _toast_time < 0.6 and _toast_box != null:
		_toast_box.modulate.a = maxf(0.0, _toast_time / 0.6)

# --- internals -------------------------------------------------------------

func _instantiate(screen_name: String) -> Control:
	var path := str(SCREENS.get(screen_name, ""))
	if path == "" or not ResourceLoader.exists(path):
		# Scene not shipped yet: fall back to the screen script if one exists,
		# then to a labelled placeholder. A missing screen must never take the
		# boot down (the menus are still being authored in parallel).
		var script_path := "res://scripts/ui/%s.gd" % screen_name
		if ResourceLoader.exists(script_path) or FileAccess.file_exists(script_path):
			var script := load(script_path) as Script
			if script != null:
				var instance: Variant = script.new()
				if instance is Control:
					var from_script := instance as Control
					from_script.name = screen_name.capitalize().replace(" ", "")
					from_script.set("ui", self)
					add_child(from_script)
					push_warning("[ui] screen '%s' built from script (scene missing)" % screen_name)
					return from_script
		push_warning("[ui] unknown screen: %s (placeholder shown)" % screen_name)
		return _make_placeholder(screen_name)
	var packed := load(path) as PackedScene
	if packed == null:
		push_error("[ui] cannot load screen scene: %s" % path)
		return _make_placeholder(screen_name)
	var screen := packed.instantiate() as Control
	if screen == null:
		push_error("[ui] screen root is not a Control: %s" % path)
		return _make_placeholder(screen_name)
	screen.name = screen_name.capitalize().replace(" ", "")
	screen.set("ui", self)
	add_child(screen)
	return screen


## Minimal labelled panel so navigation stays usable while screens land.
func _make_placeholder(screen_name: String) -> Control:
	var root := Control.new()
	root.name = screen_name.capitalize().replace(" ", "")
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(520, 180)
	var label := Label.new()
	label.text = "%s\n\nSCREEN PENDING" % screen_name.to_upper()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	panel.add_child(label)
	root.add_child(panel)
	add_child(root)
	return root


func _on_screen_back() -> void:
	pop()


func _on_screen_navigate(screen_name: String, params: Dictionary) -> void:
	match screen_name:
		"back":
			pop()
		"title":
			leave_match()
		"start_match":
			start_match(params)
		_:
			push(screen_name, params)


func _refresh_top() -> void:
	var top := current_screen()
	if top != null and top.has_method("on_revealed"):
		top.call("on_revealed")


func _on_settings_store_changed(values: Dictionary) -> void:
	settings_changed.emit(values.duplicate(true))
	if apply_quality.is_valid():
		apply_quality.call(str(values.get("quality", "medium")))
