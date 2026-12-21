class_name A11y
extends RefCounted
## Accessibility settings + helpers for the Godot rebuild.
##
## Autoload-style singleton accessed via A11y.instance(); deliberately not
## registered in project.godot (worker W37 does not own it) — screens that need
## it call the static accessor. All settings persist to
## user://accessibility.cfg and are plain data so tests can drive them.

signal settings_changed()

const CONFIG_PATH := "user://accessibility.cfg"

const UI_SCALE_OPTIONS: Array[float] = [0.85, 1.0, 1.15, 1.3]
const DEFAULT_UI_SCALE := 1.0

## Full-screen flashes harder than this opacity are clamped by flash_allowed.
const MAX_FLASH_ALPHA := 0.35
## Hard safety ceiling: <= 3 full-screen flashes per second (Photosensitive
## Epilepsy guidance, ITU-R BT.1702). Rate limiter is time-based, not
## frame-based, so it holds under any frame rate.
const MAX_FLASHES_PER_SECOND := 3.0

static var _instance: A11y

var ui_scale: float = DEFAULT_UI_SCALE
var high_contrast: bool = false
var reduce_motion: bool = false

## Sliding window of recent flash timestamps (ms), pruned on each check.
var _flash_times: Array[int] = []
## Original per-control font_size overrides, so apply_ui_scale can be re-run
## at a new scale without compounding. Keyed by instance id.
var _raw_overrides: Dictionary = {}
## Original per-root custom_minimum_size, same compounding guard.
var _raw_min_sizes: Dictionary = {}


## Autoload-style singleton. Safe to call from any screen or system.
static func instance() -> A11y:
	if _instance == null:
		_instance = A11y.new()
		_instance.load_settings()
	return _instance


## Load persisted settings. Missing keys fall back to defaults.
func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(CONFIG_PATH) != OK:
		return
	ui_scale = _clamp_scale(float(cfg.get_value("a11y", "ui_scale", DEFAULT_UI_SCALE)))
	high_contrast = bool(cfg.get_value("a11y", "high_contrast", false))
	reduce_motion = bool(cfg.get_value("a11y", "reduce_motion", false))


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("a11y", "ui_scale", ui_scale)
	cfg.set_value("a11y", "high_contrast", high_contrast)
	cfg.set_value("a11y", "reduce_motion", reduce_motion)
	cfg.save(CONFIG_PATH)
	settings_changed.emit()


## Cycle to the next UI scale step (0.85 -> 1.0 -> 1.15 -> 1.3 -> 0.85).
func cycle_ui_scale() -> void:
	var idx := UI_SCALE_OPTIONS.find(ui_scale)
	var next_idx := (idx + 1) % UI_SCALE_OPTIONS.size() if idx >= 0 else 1
	ui_scale = UI_SCALE_OPTIONS[next_idx]
	save_settings()


## Multiplier (0..1) other systems multiply their motion intensity by.
## reduce_motion returns 0.0 — camera shake (W17), speedlines and rapid
## flashes must scale by this instead of reading the flag directly.
func motion_scale() -> float:
	return 0.0 if reduce_motion else 1.0


## Rate limiter for full-screen flashes. Returns true when a flash at
## `now_ms` is permitted; caller applies and caps opacity via clamp_flash_alpha.
## Prunes entries older than 1000 ms, so the window stays <= 3 entries.
func flash_allowed(now_ms: int) -> bool:
	var window_ms := int(1000.0 / MAX_FLASHES_PER_SECOND)
	while not _flash_times.is_empty() and now_ms - _flash_times[0] >= 1000:
		_flash_times.pop_front()
	if float(_flash_times.size()) >= MAX_FLASHES_PER_SECOND:
		return false
	_flash_times.append(now_ms)
	return true


## Cap a flash colour's alpha to the safety ceiling.
func clamp_flash_alpha(alpha: float) -> float:
	return minf(alpha, MAX_FLASH_ALPHA)


## Apply ui_scale to a root Control: multiplies every theme font size by the
## scale and adds the scale as a scaling factor on minimum size so layouts
## grow uniformly. Screens re-run this whenever ui_scale changes.
func apply_ui_scale(root: Control) -> void:
	if root == null:
		return
	var theme := root.theme
	if theme == null:
		theme = Theme.new()
		root.theme = theme
	for size_name in ["font_size", "default_font_size"]:
		var base := theme.get_font_size(size_name, "") if theme.has_font_size(size_name, "") else 16
		theme.set_font_size(size_name, "", int(round(float(base) * ui_scale)))
	# Minimum size scales so hit targets keep proportion at 0.85x too. The
	# raw base is cached so re-running at a new scale does not compound.
	var root_id := root.get_instance_id()
	if not _raw_min_sizes.has(root_id):
		_raw_min_sizes[root_id] = root.custom_minimum_size
	root.custom_minimum_size = (_raw_min_sizes[root_id] as Vector2) * ui_scale
	# Also scale explicit per-control font_size overrides (theme defaults above
	# cover the rest; root.scale handles geometry). Raw values are cached so
	# re-running at a new scale does not compound.
	for child in root.find_children("*", "Control", true, false):
		var control := child as Control
		if control.has_theme_font_size_override("font_size"):
			var id := control.get_instance_id()
			if not _raw_overrides.has(id):
				_raw_overrides[id] = control.get_theme_font_size_override("font_size")
			var raw := float(_raw_overrides[id])
			control.add_theme_font_size_override("font_size", int(round(raw * ui_scale)))
	# Geometry scales with the root, keeping layout proportions uniform.
	root.scale = Vector2.ONE * ui_scale


## High-contrast palette override: raise foreground/background delta on a
## root Control's theme colours. Applied over whatever palette the screen uses.
func apply_high_contrast(root: Control) -> void:
	if root == null or not high_contrast:
		return
	var theme := root.theme
	if theme == null:
		theme = Theme.new()
		root.theme = theme
	theme.set_color("font_color", "", Color(1.0, 1.0, 1.0))
	theme.set_color("font_outline_color", "", Color(0.0, 0.0, 0.0))
	theme.set_constant("outline_size", "", 4)
	theme.set_color("background_color", "", Color(0.05, 0.05, 0.08))
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.05, 0.05, 0.08)
	panel_style.border_color = Color(1.0, 1.0, 1.0)
	panel_style.set_border_width_all(2)
	theme.set_stylebox("panel", "", panel_style)


## Build a plain-language description for screen-reader-ish announcement.
## Prefers `meta/a11y_label` metadata, then explicit text content, then a
## humanised control name. Returns "" for null.
func describe(node: Node) -> String:
	if node == null:
		return ""
	if node.has_meta("a11y_label"):
		return str(node.get_meta("a11y_label"))
	if node is Control:
		var control := node as Control
		if control.tooltip_text != "":
			return control.tooltip_text
		if control is Button:
			var btn := control as Button
			if btn.text != "":
				return btn.text
		if control is Label:
			var label := control as Label
			if label.text != "":
				return label.text
	if node.name != "":
		return String(node.name).capitalize().replace("_", " ")
	return node.get_class()
