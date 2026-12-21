class_name ReplayMenuButton
extends Button
## Drop-in "REPLAYS" button — W60 replay UI.
##
## Embed anywhere (progression screen, mode select):
##
##     var button := ReplayMenuButton.new()
##     button.step_provider = func() -> Callable: return battle.step_fn()
##     button.replay_play_requested.connect(_on_replay_play)
##     menu_column.add_child(button)
##
## Pressing it opens the ReplayBrowser as a full-rect overlay on the button's
## top-level root. `replay_play_requested(replay_path)` bubbles the browser's
## play intent so the embedder can start its replay player. When the browser
## closes the button re-enables (the browser consumes input while open).
## `step_provider` is forwarded to the browser: a Callable returning
## `step_fn(p1: Dictionary, p2: Dictionary) -> Dictionary`, or left unset to
## run the browser read-only (verify then reports "no sim wired").

signal replay_play_requested(replay_path: String)

const BROWSER_SCENE_PATH := "res://scenes/replay_ui/replay_browser.tscn"
const BROWSER_SCRIPT_PATH := "res://scripts/replay_ui/replay_browser.gd"

## Callable() -> Callable (sim step factory), forwarded to the browser.
var step_provider: Callable = Callable()

var _browser: ReplayBrowser = null


func _ready() -> void:
	text = "REPLAYS"
	focus_mode = Control.FOCUS_ALL
	add_theme_color_override("font_color", Color(1.0, 0.811765, 0.360784, 1.0))
	add_theme_color_override("font_hover_color", Color(0.968627, 0.941176, 0.874510, 1.0))
	custom_minimum_size = Vector2(150, 40)
	pressed.connect(open_browser)


func open_browser() -> void:
	if _browser != null:
		return  # already open
	_browser = _make_browser()
	if _browser == null:
		return
	# Overlay on the window root so it covers menus and gameplay alike.
	var overlay_parent := get_tree().root
	_browser.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay_parent.add_child(_browser)
	_browser.play_requested.connect(func(path: String) -> void:
		replay_play_requested.emit(path))
	_browser.exit_requested.connect(close_browser)


func close_browser() -> void:
	if _browser != null:
		_browser.queue_free()
		_browser = null


## Scene when available, code-built fallback otherwise.
func _make_browser() -> ReplayBrowser:
	if ResourceLoader.exists(BROWSER_SCENE_PATH):
		var packed: PackedScene = load(BROWSER_SCENE_PATH)
		if packed != null:
			var node := packed.instantiate()
			if node is ReplayBrowser:
				return node
	if ResourceLoader.exists(BROWSER_SCRIPT_PATH):
		var script: GDScript = load(BROWSER_SCRIPT_PATH)
		if script != null:
			var node: Control = script.new()
			return node as ReplayBrowser
	push_error("ReplayMenuButton: browser scene/script unavailable")
	return null
