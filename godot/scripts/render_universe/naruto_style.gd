## NarutoStyle — geometry-parameter provider for the 5 Naruto-universe fighters.
##
## Pure data + static helpers. Returns Dictionary geometry parameters consumed
## by the rig/mesh builders (W6 SurfaceTool meshes). Owns NO nodes, NO meshes,
## NO sim state. All palettes here are original procedural picks, not ripped.
class_name NarutoStyle
extends RefCounted

## Universe-level style module (W29-owned). Loaded defensively at runtime so
## this file parses/builds even before universe_style.gd lands. If the module
## exists and exposes a naruto default hook, its values are layered UNDER our
## explicit params (ours always win).
const UNIVERSE_STYLE_PATH := "res://scripts/render_universe/universe_style.gd"

# --- palette (original hex picks, tuned for saturated anime rim lighting) ---
const COLOR_NARUTO_HAIR := Color("#f2c94c")
const COLOR_NARUTO_JACKET := Color("#ff7a1a")
const COLOR_NARUTO_AURA := Color("#ff9d2e")
const COLOR_SASUKE_HAIR := Color("#221d33")
const COLOR_SASUKE_COLLAR := Color("#2a2f4a")
const COLOR_SASUKE_AURA := Color("#8a5cf0")
const COLOR_MADARA_HAIR := Color("#332722")
const COLOR_MADARA_ARMOR := Color("#7d2020")
const COLOR_MADARA_AURA := Color("#a86bff")
const COLOR_KAKASHI_HAIR := Color("#cdd1d8")
const COLOR_KAKASHI_VEST := Color("#3c5a33")
const COLOR_KAKASHI_AURA := Color("#6fd8e8")
const COLOR_OBITO_MASK := Color("#d97a2b")
const COLOR_OBITO_CLOAK := Color("#2e2e36")
const COLOR_OBITO_CLOAK_ACCENT := Color("#a32b2b")
const COLOR_HEADBAND_METAL := Color("#9aa7b5")
const COLOR_HEADBAND_CLOTH := Color("#2b3a52")
const COLOR_SKIN := Color("#f3c9a5")

const EYE_SHARINGAN := Color("#d63b3b")
const EYE_RINNEGAN := Color("#b9a7e6")
const EYE_NORMAL := Color("#2e7bd6")
const EYE_KAKASHI := Color("#3a3a3a")


static func get_style(fighter_id: String) -> Dictionary:
	var style := _universe_defaults(fighter_id)
	style.merge(_style(fighter_id), true)
	# Backfill so consumers never see missing keys.
	for key: String in _template().keys():
		if not style.has(key):
			style[key] = _template()[key]
	return style


## Per-form deltas. `form` matches the fighter JSON `forms[].name` short names.
## Returns only changed keys (small overlay dictionary) plus `form_name`.
## Unknown form -> empty overlay (base style stands).
static func get_form_params(fighter_id: String, form: String) -> Dictionary:
	var overlay := {}
	match fighter_id:
		"naruto":
			match form:
				"Sage", "Sage Mode":
					overlay = {
						"eye_type": "normal",
						"eye_color": Color("#e0b23c"),
						"eye_bars": true, ## horizontal toad-bar marking on the eye
						"skin_tint": Color("#f0c890"),
						"aura_color": Color("#ffb84a"),
					}
				"Kurama", "Kurama Link":
					overlay = {
						"cloak": true,
						"cloak_color": COLOR_NARUTO_AURA,
						"cloak_anchors": _cloak_anchors(),
						"eye_type": "normal",
						"eye_color": Color("#ffcf5c"),
						"eye_bars": true,
						"aura_color": COLOR_NARUTO_AURA,
						"hair_color": COLOR_NARUTO_HAIR,
						"form_glow": 1.0,
					}
		"sasuke":
			match form:
				"Curse Mark", "Curse Mark 2":
					overlay = {
						"skin_tint": Color("#8f6f8a"),
						"hair_spike_scale": 1.35,
						"hair_color": COLOR_SASUKE_HAIR,
						"eye_type": "sharingan",
						"aura_color": Color("#6a3fb8"),
						"mark_wings": true, ## star-mark geometry params for shoulder anchors
					}
				"Rinnegan", "Susanoo":
					overlay = {
						"eye_type": "rinnegan",
						"eye_color": EYE_RINNEGAN,
						"susanoo": true,
						"susanoo_tint": COLOR_SASUKE_AURA,
					}
		"madara":
			if form.find("Susanoo") != -1 or form == "Perfect":
				overlay = {
					"eye_type": "rinnegan",
					"susanoo": true,
					"susanoo_tint": COLOR_MADARA_AURA,
					"aura_color": COLOR_MADARA_AURA,
				}
		"kakashi":
			match form:
				"Kamui", "Kamui Runtime":
					overlay = {
						"eye_type": "sharingan",
						"eye_color": EYE_SHARINGAN,
						"rift_tint": Color("#9adbe8"),
						"aura_color": COLOR_KAKASHI_AURA,
					}
		"obito":
			match form:
				"Ten-Tails", "Jinchuriki":
					overlay = {
						"skin_tint": Color("#e8eae6"), ## white body tint
						"eye_type": "sharingan",
						"horn_scale": 1.0, ## horn geometry params for head mesh
						"horn_length": 0.45,
						"horn_color": Color("#dcd8cc"),
						"mask": false,
						"aura_color": Color("#bfe8c8"),
					}
	overlay["form_name"] = form
	return overlay


## Susanoo spectral-avatar anchor contract (consumed by W32).
## Keys:
##   tint: Color         — translucent body/rib material tint.
##   opacity: float      — 0..1 base material alpha (worker may animate).
##   rib_count: int      — chest rib segments around `chest`/`spine`.
##   rib_bone: String    — anchor bone for the rib cage.
##   rib_scale: Vector3  — rib segment mesh scale.
##   rib_offset: Vector3 — rib cage center offset from rib_bone (local).
##   head_bone/head_offset/head_scale — spectral head (usually `head`).
##   arm_bone/arm_span/arm_scale — spectral arms alongside real arms.
##   body_bone/body_scale — full-body shell, rooted at `hips`.
##   blade_bone/blade_scale — optional spectral weapon (Madara only).
##   anchors: Array[Dictionary] — flat list for generic consumers:
##     { "bone": String, "offset": Vector3, "scale": Vector3, "kind": String }
##     kind in {"rib","head","arm","body","blade"}.
## All offsets are bone-local, +Z forward, meters, rig rest pose.
static func susanoo_anchor_params(fighter_id: String, tier: int = 1) -> Dictionary:
	var params := _susanoo_base()
	match fighter_id:
		"sasuke":
			params["tint"] = COLOR_SASUKE_AURA
			params["rib_count"] = 4
			params["body_scale"] = Vector3(1.6, 1.7, 1.6)
			params["blade_scale"] = Vector3(0.25, 2.6, 0.25)
			params["tier"] = tier
		"madara":
			params["tint"] = COLOR_MADARA_AURA
			params["rib_count"] = 6
			params["body_scale"] = Vector3(2.6, 2.9, 2.4)
			params["head_scale"] = Vector3(1.8, 1.8, 1.8)
			params["arm_span"] = 3.2
			params["blade_bone"] = "hand_r"
			params["blade_scale"] = Vector3(0.4, 3.4, 0.4)
			params["opacity"] = 0.55
			params["tier"] = tier
		_:
			return {}
	# Rebuild the flat anchor list from the resolved fields.
	params["anchors"] = [
		{"bone": params["rib_bone"], "offset": params["rib_offset"], "scale": params["rib_scale"], "kind": "rib"},
		{"bone": params["head_bone"], "offset": params["head_offset"], "scale": params["head_scale"], "kind": "head"},
		{"bone": params["arm_bone"], "offset": Vector3.ZERO, "scale": Vector3(params["arm_span"], 1.0, 1.0), "kind": "arm"},
		{"bone": params["body_bone"], "offset": Vector3.ZERO, "scale": params["body_scale"], "kind": "body"},
	]
	if params.has("blade_bone"):
		params["anchors"].append({"bone": params["blade_bone"], "offset": Vector3(0.0, 0.4, 0.0), "scale": params["blade_scale"], "kind": "blade"})
	return params


static func _susanoo_base() -> Dictionary:
	return {
		"tint": COLOR_SASUKE_AURA,
		"opacity": 0.45,
		"rib_count": 4,
		"rib_bone": "chest",
		"rib_scale": Vector3(1.4, 0.9, 1.1),
		"rib_offset": Vector3(0.0, 0.15, 0.05),
		"head_bone": "head",
		"head_offset": Vector3(0.0, 0.35, 0.0),
		"head_scale": Vector3(1.2, 1.2, 1.2),
		"arm_bone": "upperarm_l",
		"arm_span": 2.2,
		"arm_scale": Vector3.ONE,
		"body_bone": "hips",
		"body_scale": Vector3(1.6, 1.7, 1.6),
		"tier": 1,
		"anchors": [],
	}


static func _cloak_anchors() -> Array:
	## Flame-cloak surface anchors (Kurama chakra cloak): shoulder + spine flame
	## tongues and tail stubs. Bone-local, +Z forward.
	return [
		{"bone": "shoulder_l", "offset": Vector3(0.0, 0.1, -0.05), "scale": Vector3(0.5, 0.9, 0.5), "kind": "flame"},
		{"bone": "shoulder_r", "offset": Vector3(0.0, 0.1, -0.05), "scale": Vector3(0.5, 0.9, 0.5), "kind": "flame"},
		{"bone": "spine", "offset": Vector3(0.0, 0.0, -0.25), "scale": Vector3(0.7, 1.1, 0.4), "kind": "flame"},
		{"bone": "hips", "offset": Vector3(0.0, -0.1, -0.45), "scale": Vector3(0.4, 0.4, 1.1), "kind": "tail"},
		{"bone": "chest", "offset": Vector3(0.0, 0.3, -0.1), "scale": Vector3(0.9, 0.5, 0.5), "kind": "collar"},
	]


static func _style(fighter_id: String) -> Dictionary:
	match fighter_id:
		"naruto":
			return {
				"hair_type": "spiky", ## round-burst spikes: 12-16 radial cones on head
				"hair_color": COLOR_NARUTO_HAIR,
				"hair_scale": 1.15,
				"body_bulk": 1.0,
				"headband": true,
				"headband_color": COLOR_HEADBAND_CLOTH,
				"mask": false,
				"cloak": false,
				"cloak_color": COLOR_NARUTO_AURA,
				"vest": false,
				"weapon": "none",
				"eye_type": "normal",
				"eye_color": EYE_NORMAL,
				"aura_color": COLOR_NARUTO_AURA,
				"accent_color": COLOR_NARUTO_JACKET,
				"scarf": false,
				# extras (not in the fixed contract; consumers may ignore)
				"outfit": "jacket_orange", ## orange body, black shoulder/chest panels
				"whisker_marks": true, ## 3 cheek lines per side, skin-darker overlay
				"skin_tint": COLOR_SKIN,
			}
		"sasuke":
			return {
				"hair_type": "spiky", ## back-swept duck-butt spikes, dense rear mass
				"hair_color": COLOR_SASUKE_HAIR,
				"hair_scale": 1.05,
				"body_bulk": 0.95,
				"headband": false,
				"headband_color": COLOR_HEADBAND_CLOTH,
				"mask": false,
				"cloak": false,
				"cloak_color": COLOR_SASUKE_COLLAR,
				"vest": false,
				"weapon": "sword", ## straight chokuto, low-back sling
				"eye_type": "sharingan",
				"eye_color": EYE_SHARINGAN,
				"aura_color": COLOR_SASUKE_AURA,
				"accent_color": COLOR_SASUKE_COLLAR,
				"scarf": false,
				"outfit": "high_collar", ## high collar hides jaw line, navy top, white shorts
				"skin_tint": COLOR_SKIN,
			}
		"madara":
			return {
				"hair_type": "wild", ## long wild mane: hair_scale large + back mass down to mid-back
				"hair_color": COLOR_MADARA_HAIR,
				"hair_scale": 2.2,
				"body_bulk": 1.25,
				"headband": false,
				"headband_color": COLOR_HEADBAND_CLOTH,
				"mask": false,
				"cloak": false,
				"cloak_color": COLOR_MADARA_ARMOR,
				"vest": false,
				"weapon": "gunbai", ## war fan: stem + curved paddle, dark rim
				"eye_type": "rinnegan",
				"eye_color": EYE_RINNEGAN,
				"aura_color": COLOR_MADARA_AURA,
				"accent_color": COLOR_MADARA_ARMOR,
				"scarf": false,
				"outfit": "armor", ## red plate pauldrons + cuirass over dark underlayer
				"skin_tint": COLOR_SKIN,
			}
		"kakashi":
			return {
				"hair_type": "swept", ## silver swept-back spikes, gravity-defying lean left
				"hair_color": COLOR_KAKASHI_HAIR,
				"hair_scale": 1.0,
				"body_bulk": 0.95,
				"headband": true,
				"headband_color": COLOR_HEADBAND_CLOTH, ## slanted tilt ~20deg, covers left eye
				"mask": true, ## cloth mask over lower face + one visible right eye
				"cloak": false,
				"cloak_color": COLOR_KAKASHI_VEST,
				"vest": true,
				"weapon": "kunai",
				"eye_type": "normal",
				"eye_color": EYE_KAKASHI,
				"aura_color": COLOR_KAKASHI_AURA,
				"accent_color": COLOR_KAKASHI_VEST,
				"scarf": false,
				"outfit": "flak_vest", ## green vest, dark base suit, fingerless gloves
				"skin_tint": COLOR_SKIN,
				"headband_slant_deg": 20.0,
				"eye_hole": "right",
			}
		"obito":
			return {
				"hair_type": "spiky", ## messy medium spikes
				"hair_color": Color("#35291f"),
				"hair_scale": 1.1,
				"body_bulk": 1.05,
				"headband": false,
				"headband_color": COLOR_HEADBAND_CLOTH,
				"mask": true, ## orange swirl mask, single right eye hole
				"cloak": true, ## Akatsuki cloak with cloud marks on shoulders
				"cloak_color": COLOR_OBITO_CLOAK,
				"vest": false,
				"weapon": "none",
				"eye_type": "sharingan",
				"eye_color": EYE_SHARINGAN,
				"aura_color": Color("#8a5cf0"),
				"accent_color": COLOR_OBITO_CLOAK_ACCENT,
				"scarf": false,
				"outfit": "akatsuki_cloak",
				"skin_tint": COLOR_SKIN,
				"mask_variant": "swirl", ## "swirl" (Tobi) or "single_eye" (war arc)
				"mask_color": COLOR_OBITO_MASK,
				"mask_eye_hole": "right",
			}
	return {}


static func _template() -> Dictionary:
	return {
		"hair_type": "spiky",
		"hair_color": Color.BLACK,
		"hair_scale": 1.0,
		"body_bulk": 1.0,
		"headband": false,
		"headband_color": COLOR_HEADBAND_CLOTH,
		"mask": false,
		"cloak": false,
		"cloak_color": Color.BLACK,
		"vest": false,
		"weapon": "none",
		"eye_type": "normal",
		"eye_color": EYE_NORMAL,
		"aura_color": Color.WHITE,
		"accent_color": Color.WHITE,
		"scarf": false,
	}


## Ask W29's universe_style for shared defaults, tolerating absence and any
## hook name it may eventually expose. Never throws; never merges over us.
static func _universe_defaults(_fighter_id: String) -> Dictionary:
	var script: Script = load(UNIVERSE_STYLE_PATH)
	if script == null or not script.can_instantiate():
		return {}
	var inst: Object = script.new()
	for hook in ["naruto_defaults", "get_defaults", "defaults_for"]:
		if inst.has_method(hook):
			var out: Variant = inst.call(hook, _fighter_id)
			if out is Dictionary:
				return out
	return {}
