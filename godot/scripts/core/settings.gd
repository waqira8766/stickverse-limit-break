class_name QualitySettings
extends RefCounted
## Presentation quality presets — port of src/core/Settings.ts (QUALITY_PRESETS,
## defaultSettings, resolveQuality).
##
## PRESENTATION ONLY: pixel ratio, shadow map size, bloom, outlines, particle
## and post budgets never feed simulation state (AGENTS.md determinism rule).
##
## Preset dictionaries keep the TS camelCase keys so an exported JSON preset
## (or a dict lifted straight from the browser build) round-trips unchanged.

const TIERS := ["low", "medium", "high", "ultra"]
const DEFAULT_TIER := "high"
const AUTO := "auto"

const PRESETS := {
	"low": {
		"label": "Swift",
		"pixelRatio": 1.0,
		"shadowMap": 0,
		"bloom": false,
		"outlines": true,
		"particleScale": 0.38,
		"postScale": 0.75,
		"terrainDetail": 0.45,
		"anisotropy": 2,
		"grain": false,
		"rimLight": false,
	},
	"medium": {
		"label": "Balanced",
		"pixelRatio": 1.25,
		"shadowMap": 1024,
		"bloom": true,
		"outlines": true,
		"particleScale": 0.75,
		"postScale": 1.0,
		"terrainDetail": 0.72,
		"anisotropy": 4,
		"grain": true,
		"rimLight": true,
	},
	"high": {
		"label": "Cinematic",
		"pixelRatio": 1.5,
		"shadowMap": 2048,
		"bloom": true,
		"outlines": true,
		"particleScale": 1.0,
		"postScale": 1.0,
		"terrainDetail": 1.0,
		"anisotropy": 8,
		"grain": true,
		"rimLight": true,
	},
	"ultra": {
		"label": "Limit Break",
		"pixelRatio": 2.0,
		"shadowMap": 2048,
		"bloom": true,
		"outlines": true,
		"particleScale": 1.4,
		"postScale": 1.25,
		"terrainDetail": 1.0,
		"anisotropy": 16,
		"grain": true,
		"rimLight": true,
	},
}

## Sanity rails applied to any dictionary/JSON override. A corrupt save or a
## hand-edited remote config must not set a 200x pixel ratio on a phone.
## Plain scalar const dicts (no constructor calls) so they stay constant-foldable.
const _FLOAT_MIN := {
	"pixelRatio": 0.25,
	"particleScale": 0.05,
	"postScale": 0.25,
	"terrainDetail": 0.0,
}
const _FLOAT_MAX := {
	"pixelRatio": 3.0,
	"particleScale": 2.0,
	"postScale": 2.0,
	"terrainDetail": 1.0,
}
const _INT_MIN := {
	"shadowMap": 0,
	"anisotropy": 1,
}
const _INT_MAX := {
	"shadowMap": 2048,
	"anisotropy": 16,
}
const _BOOL_KEYS := ["bloom", "outlines", "grain", "rimLight"]

## Active tier name ("low".."ultra"). Never "auto" once resolved.
var tier: String = DEFAULT_TIER

var _preset: Dictionary = {}


func _init(initial_tier: String = DEFAULT_TIER) -> void:
	set_tier(initial_tier)


func _base_preset(tier_name: String) -> Dictionary:
	var base: Dictionary = PRESETS[tier_name]
	return base.duplicate(true)


static func has_tier(tier_name: String) -> bool:
	return PRESETS.has(tier_name)


## Copy of a tier preset; unknown tiers degrade to DEFAULT_TIER so a typo in a
## save file cannot crash a menu.
static func preset_for(tier_name: String) -> Dictionary:
	var key := tier_name if PRESETS.has(tier_name) else DEFAULT_TIER
	var base: Dictionary = PRESETS[key]
	return base.duplicate(true)


## TS resolveQuality heuristics without the browser globals: the caller passes
## what the platform layer measured.
static func resolve_tier(
	setting: String,
	mobile: bool = false,
	device_pixel_ratio: float = 1.0,
	device_memory: float = 8.0
) -> String:
	if PRESETS.has(setting):
		return setting
	if mobile:
		return "low" if device_pixel_ratio >= 2.5 else "medium"
	if device_memory <= 4.0:
		return "medium"
	return DEFAULT_TIER


## Port of defaultSettings(); persisted by the settings store (W12/W10).
static func defaults() -> Dictionary:
	return {
		"quality": AUTO,
		"screenShake": 1.0,
		"flashIntensity": 1.0,
		"reduceMotion": false,
		"masterVolume": 0.8,
		"sfxVolume": 0.85,
		"musicVolume": 0.55,
		"showFps": false,
		"touchControls": "auto",
		"touchScale": 1.0,
		"touchOpacity": 0.9,
		"touchDeadzone": 0.14,
		"leftHanded": false,
		"showHitboxes": false,
		"language": "en",
	}


## Shallow overlay with defaults winning for missing keys (TS `{...defaults,
## ...parsed}`). Deep copy keeps the caller's dictionary untouched.
static func merge_settings(base: Dictionary, patch: Dictionary) -> Dictionary:
	var merged := base.duplicate(true)
	for key in patch.keys():
		merged[key] = patch[key]
	return merged


## Apply a tier name directly. Returns false when the name was corrected.
func set_tier(tier_name: String) -> bool:
	var key := tier_name
	if not PRESETS.has(key):
		key = DEFAULT_TIER
	tier = key
	_preset = _base_preset(key)
	return tier_name == key


## "auto" resolution entry point for the UI/settings store.
func apply_setting(
	setting: String,
	mobile: bool = false,
	device_pixel_ratio: float = 1.0,
	device_memory: float = 8.0
) -> void:
	set_tier(resolve_tier(setting, mobile, device_pixel_ratio, device_memory))


## Parse a preset-shaped Dictionary: optional tier/quality key plus per-field
## overrides from JSON, a save file or a remote-config payload. Always rebases
## from the tier so repeated calls cannot accumulate stale overrides.
func apply_dict(data: Dictionary) -> void:
	if data.is_empty():
		return
	var requested := str(data.get("tier", data.get("quality", tier)))
	if requested == AUTO:
		var mobile := _to_bool(data.get("mobile", false))
		var dpr := float(data.get("dpr", data.get("devicePixelRatio", 1.0)))
		var memory := float(data.get("memory", data.get("deviceMemory", 8.0)))
		set_tier(resolve_tier(AUTO, mobile, dpr, memory))
	else:
		set_tier(requested)

	for key in _FLOAT_MIN.keys():
		if data.has(key):
			_preset[key] = clampf(float(data[key]), float(_FLOAT_MIN[key]), float(_FLOAT_MAX[key]))
	for key in _INT_MIN.keys():
		if data.has(key):
			_preset[key] = clampi(int(data[key]), int(_INT_MIN[key]), int(_INT_MAX[key]))
	for key in _BOOL_KEYS:
		if data.has(key):
			_preset[key] = _to_bool(data[key])
	if data.has("label"):
		_preset["label"] = str(data["label"])


func label() -> String:
	return str(_preset.get("label", "Custom"))


func pixel_ratio() -> float:
	return float(_preset.get("pixelRatio", 1.0))


func shadow_map_size() -> int:
	return int(_preset.get("shadowMap", 0))


func bloom() -> bool:
	return bool(_preset.get("bloom", false))


func outlines() -> bool:
	return bool(_preset.get("outlines", true))


func particle_scale() -> float:
	return float(_preset.get("particleScale", 1.0))


func post_scale() -> float:
	return float(_preset.get("postScale", 1.0))


func terrain_detail() -> float:
	return float(_preset.get("terrainDetail", 1.0))


func anisotropy() -> int:
	return int(_preset.get("anisotropy", 8))


func grain() -> bool:
	return bool(_preset.get("grain", true))


func rim_light() -> bool:
	return bool(_preset.get("rimLight", true))


## Scale a particle budget (VFX pool sizing). Presentation only; the sim never
## branches on this.
func particle_budget(base_count: int) -> int:
	return maxi(1, int(round(float(base_count) * particle_scale())))


## Live read-only preset dictionary (used by renderer setup in hot paths).
func preset() -> Dictionary:
	return _preset


func to_dict() -> Dictionary:
	var out := _preset.duplicate(true)
	out["tier"] = tier
	return out


func describe() -> String:
	return "%s (%s) dpr=%.2f shadows=%d bloom=%s particles=%.2f" % [
		label(), tier, pixel_ratio(), shadow_map_size(), str(bloom()), particle_scale(),
	]


## JSON-friendly booleans: ["false"] and [0] must not read as true.
static func _to_bool(value: Variant) -> bool:
	if value is bool:
		return value
	if value is String:
		var text := str(value).strip_edges().to_lower()
		return text == "true" or text == "1" or text == "on" or text == "yes"
	if value is int or value is float:
		return float(value) != 0.0
	return value != null
