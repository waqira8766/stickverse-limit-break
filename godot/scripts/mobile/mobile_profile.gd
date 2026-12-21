class_name MobileProfile
extends RefCounted
## Device detection + recommended mobile config (W62 integration layer).
##
## Pure detection/math lives here as static functions so tests can exercise it
## headless. Instances carry the detected snapshot plus user overrides that
## persist in `user://mobile.cfg` ([guess] section). Sim timing is never
## touched by anything in this file: config keys are PRESENTATION ONLY.

const CFG_SECTION := "mobile"
const CFG_PATH := "user://mobile.cfg"

## Render-scale clamp: below 0.5 text/hit feedback becomes unreadable on
## small screens; above 1.0 is supersampling no phone should pay for.
const MIN_RENDER_SCALE := 0.5
const MAX_RENDER_SCALE := 1.0

var device_class := "desktop"  # "android" | "ios" | "web" | "desktop"
var screen_size := Vector2i.ZERO
var dpi := 0.0
var safe_area := Rect2i()
var orientation := "landscape"  # "portrait" | "landscape"
var overrides := {}  # user-persisted config keys, win over recommendations


static func detect_device_class() -> String:
	var os_name := OS.get_name()
	match os_name:
		"Android":
			return "android"
		"iOS":
			return "ios"
		"Web":
			return "web"
		_:
			return "desktop"


static func is_mobile_class(device_class: String) -> bool:
	return device_class == "android" or device_class == "ios" or device_class == "web"


## DisplayServer safe-area query with a desktop/mobile fallback: when the
## platform cannot answer, insets are zero (no cutout assumptions).
static func detect_safe_area() -> Rect2i:
	if DisplayServer.get_name() == "headless":
		return Rect2i()
	var area := DisplayServer.get_display_safe_area()
	if area.size.x <= 0 or area.size.y <= 0:
		return Rect2i()
	return area


static func orientation_from_size(size: Vector2i) -> String:
	return "portrait" if size.y >= size.x else "landscape"


## Detect a full snapshot from the running platform.
static func detect() -> MobileProfile:
	var p := MobileProfile.new()
	p.device_class = detect_device_class()
	var window := DisplayServer.window_get_size()
	p.screen_size = Vector2i(window.x, window.y) if window != Vector2i() else Vector2i(1280, 720)
	p.dpi = DisplayServer.screen_get_dpi()
	p.safe_area = detect_safe_area()
	p.orientation = orientation_from_size(p.screen_size)
	return p


## Recommended presentation config. Mobile gets low-quality, capped fps and a
## 0.75 render scale; desktop defaults to uncapped full quality.
static func recommend_config(device_class: String) -> Dictionary:
	var mobile := is_mobile_class(device_class)
	return {
		"overlay_enabled": mobile,
		"quality_preset": 0 if mobile else 2,
		"render_scale": 0.75 if mobile else 1.0,
		"target_fps": 60,
		"left_handed": false,
		"ui_scale": 1.0,
	}


static func load_overrides() -> Dictionary:
	var cfg := ConfigFile.new()
	if cfg.load(CFG_PATH) != OK:
		return {}
	var out := {}
	for key in cfg.get_section_keys(CFG_SECTION) if cfg.has_section(CFG_SECTION) else []:
		out[key] = cfg.get_value(CFG_SECTION, key)
	return out


static func save_overrides(overrides: Dictionary) -> void:
	var cfg := ConfigFile.new()
	for key: String in overrides:
		cfg.set_value(CFG_SECTION, key, overrides[key])
	cfg.save(CFG_PATH)


func effective_config() -> Dictionary:
	var config := recommend_config(device_class)
	config.merge(overrides, true)
	return config
