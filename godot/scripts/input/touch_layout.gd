class_name TouchLayout
extends Resource
## Persistent touch-control layout — data counterpart of the TouchControls
## options in src/ui/TouchControls.ts, extended with per-orientation button
## positions so both target devices (portrait 390x844, landscape 844x390) get
## a usable cluster.
##
## All positions are normalized (0..1) against the full viewport and are
## mirrored horizontally for `left_handed` by the overlay at apply time.
## Safe-area insets are pixels applied inside the overlay before positioning.

const SCALE_RANGE := Vector2(0.8, 1.3)
const OPACITY_RANGE := Vector2(0.35, 1.0)
const DEADZONE_RANGE := Vector2(0.05, 0.35)

const DEFAULT_DEADZONE := 0.14

@export_range(0.8, 1.3, 0.01) var scale: float = 1.0
@export_range(0.35, 1.0, 0.01) var opacity: float = 1.0
@export_range(0.05, 0.35, 0.01) var deadzone: float = DEFAULT_DEADZONE
@export var left_handed: bool = false
## Compact cluster for small landscape phones.
@export var compact: bool = false
## When true the overlay applies `safe_insets` (notch/home-indicator margins).
@export var safe_area: bool = true
## Explicit pixel insets: {"top": f, "right": f, "bottom": f, "left": f}.
@export var safe_insets: Dictionary = {}

## Per-orientation button centers, action name -> Vector2 normalized.
@export var landscape_buttons: Dictionary = {}
@export var portrait_buttons: Dictionary = {}
## Stick home position per orientation (center of the resting ring).
@export var stick_home_landscape: Vector2 = Vector2(0.16, 0.62)
@export var stick_home_portrait: Vector2 = Vector2(0.22, 0.74)

## Button radius as a fraction of the viewport min dimension, per variant.
@export var core_radius: float = 0.085
@export var special_radius: float = 0.055
@export var system_radius: float = 0.062
@export var stick_radius: float = 0.11

## Buttons that stay held while the finger is down (guard, charge ki).
const HOLD_ACTIONS := ["Block", "Charge"]


static func create_default() -> TouchLayout:
	var layout := TouchLayout.new()
	# Landscape (844x390): stick floats in the left half; cluster on the right.
	layout.landscape_buttons = {
		"Special1": Vector2(0.695, 0.22),
		"Special2": Vector2(0.775, 0.14),
		"Special3": Vector2(0.855, 0.14),
		"Special4": Vector2(0.93, 0.22),
		"Dash": Vector2(0.705, 0.46),
		"Charge": Vector2(0.705, 0.68),
		"Transform": Vector2(0.705, 0.88),
		"Block": Vector2(0.795, 0.55),
		"Light": Vector2(0.875, 0.47),
		"Heavy": Vector2(0.94, 0.62),
		"Ultimate": Vector2(0.855, 0.78),
	}
	# Portrait (390x844): stick bottom-left, cluster stacked bottom-right.
	layout.portrait_buttons = {
		"Special1": Vector2(0.60, 0.70),
		"Special2": Vector2(0.72, 0.655),
		"Special3": Vector2(0.84, 0.655),
		"Special4": Vector2(0.94, 0.70),
		"Dash": Vector2(0.585, 0.80),
		"Charge": Vector2(0.585, 0.90),
		"Transform": Vector2(0.955, 0.80),
		"Block": Vector2(0.70, 0.80),
		"Light": Vector2(0.81, 0.755),
		"Heavy": Vector2(0.90, 0.86),
		"Ultimate": Vector2(0.79, 0.90),
	}
	return layout


static func clamp_option(value: float, range_vec: Vector2) -> float:
	if not is_finite(value):
		return range_vec.x
	return clampf(value, range_vec.x, range_vec.y)


func buttons_for(portrait: bool) -> Dictionary:
	var src: Dictionary = portrait_buttons if portrait else landscape_buttons
	var out := {}
	for action: String in src:
		var pos: Vector2 = src[action]
		if left_handed:
			pos.x = 1.0 - pos.x
		out[action] = pos
	return out


func stick_home(portrait: bool) -> Vector2:
	var home := stick_home_portrait if portrait else stick_home_landscape
	if left_handed:
		home.x = 1.0 - home.x
	return home


func radius_for(action: String, viewport_min: float) -> float:
	var base: float
	if action.begins_with("Special"):
		base = special_radius
	elif action == "Light" or action == "Heavy" or action == "Block" or action == "Ultimate":
		base = core_radius
	else:
		base = system_radius
	if compact:
		base *= 0.8
	return base * scale * viewport_min


func effective_insets() -> Dictionary:
	if not safe_area:
		return {"top": 0.0, "right": 0.0, "bottom": 0.0, "left": 0.0}
	var out := {}
	for side: String in ["top", "right", "bottom", "left"]:
		out[side] = maxf(0.0, float(safe_insets.get(side, 0.0)))
	return out


func to_dict() -> Dictionary:
	return {
		"scale": scale,
		"opacity": opacity,
		"deadzone": deadzone,
		"left_handed": left_handed,
		"compact": compact,
		"safe_area": safe_area,
		"safe_insets": safe_insets.duplicate(true),
		"landscape_buttons": _buttons_to_dict(landscape_buttons),
		"portrait_buttons": _buttons_to_dict(portrait_buttons),
		"stick_home_landscape": [stick_home_landscape.x, stick_home_landscape.y],
		"stick_home_portrait": [stick_home_portrait.x, stick_home_portrait.y],
		"core_radius": core_radius,
		"special_radius": special_radius,
		"system_radius": system_radius,
		"stick_radius": stick_radius,
	}


static func _buttons_to_dict(buttons: Dictionary) -> Dictionary:
	var out := {}
	for action: String in buttons:
		var pos: Vector2 = buttons[action]
		out[action] = [pos.x, pos.y]
	return out


static func _buttons_from_dict(value: Variant) -> Dictionary:
	var out := {}
	if not (value is Dictionary):
		return out
	for action: Variant in value:
		var pos: Variant = value[action]
		if pos is Array and (pos as Array).size() == 2:
			out[String(action)] = Vector2(float(pos[0]), float(pos[1]))
		elif pos is Vector2:
			out[String(action)] = pos
	return out


## Order-independent restore; unknown/junk keys keep their current value.
func from_dict(value: Variant) -> void:
	if not (value is Dictionary):
		return
	var d: Dictionary = value
	scale = clamp_option(_num_or(d.get("scale"), scale), SCALE_RANGE)
	opacity = clamp_option(_num_or(d.get("opacity"), opacity), OPACITY_RANGE)
	deadzone = clamp_option(_num_or(d.get("deadzone"), deadzone), DEADZONE_RANGE)
	left_handed = bool(d.get("left_handed", left_handed))
	compact = bool(d.get("compact", compact))
	safe_area = bool(d.get("safe_area", safe_area))
	if d.get("safe_insets") is Dictionary:
		safe_insets = (d["safe_insets"] as Dictionary).duplicate(true)
	landscape_buttons = _buttons_from_dict(d.get("landscape_buttons", landscape_buttons))
	portrait_buttons = _buttons_from_dict(d.get("portrait_buttons", portrait_buttons))
	var home_l: Variant = d.get("stick_home_landscape")
	if home_l is Array and (home_l as Array).size() == 2:
		stick_home_landscape = Vector2(float(home_l[0]), float(home_l[1]))
	var home_p: Variant = d.get("stick_home_portrait")
	if home_p is Array and (home_p as Array).size() == 2:
		stick_home_portrait = Vector2(float(home_p[0]), float(home_p[1]))
	core_radius = maxf(0.03, _num_or(d.get("core_radius"), core_radius))
	special_radius = maxf(0.02, _num_or(d.get("special_radius"), special_radius))
	system_radius = maxf(0.02, _num_or(d.get("system_radius"), system_radius))
	stick_radius = maxf(0.04, _num_or(d.get("stick_radius"), stick_radius))


## Numeric guard: a corrupted save must not poison an option (junk -> fallback).
static func _num_or(value: Variant, fallback: float) -> float:
	if value is int or value is float:
		return float(value)
	return fallback
