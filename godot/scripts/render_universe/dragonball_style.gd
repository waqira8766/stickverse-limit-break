class_name DragonBallStyle
extends UniverseStyle
## Dragon Ball universe character art (5 fighters, 22 forms).
##
## Ports/refines src/fighters/roster/universes/dragonball{.goku,}.ts and the
## hair/armor geometry of src/fighters/Rig.ts. Every fighter keeps the premium
## anime-stickman identity: tapered limbs, expressive head, strong silhouette.
##
## Fighters:
##   goku    - 11-spike star-cluster hair + gi + wrist bands + headband
##   vegeta  - widow's-peak flame hair + armor shell + shoulder plates
##   broly   - huge frame (bulk 1.20, forms to 1.32) + wild green mane + tail
##   gohan   - short spikes + purple gi
##   frieza  - smooth horned skull + tail + armor plates (shift per form)
##
## Forms resolve through the shared UniverseStyle contract: the rig builder
## (W6) either reads rig["geometry_params"] (data-only mode) or lets apply()
## emit the parts. Form colors come from the fighter JSON form entry
## (appearance.hairColor/eyeColor/accent + aura); geometry deltas per form
## (hair_scale, hair_length, extra_spikes, mane, body_bulk, armor_shift,
## body_tint) live in FORM_GEOMETRY below so the data stays reviewable.
##
## Determinism: pure data + geometry, no RNG, no time.

## Full TS RigStyle ports (authoritative palettes). The exported fighter JSON
## only carries a reduced palette; merged_style() overlays JSON values on top
## of these so data stays the winner for shared keys.
const FIGHTER_STYLES := {
	"goku": {
		"id": "goku", "skin": "#1a1620", "skinShadow": "#0b0910",
		"hair": "#14121a", "hairShadow": "#05050a",
		"primary": "#e8541e", "secondary": "#173f8c", "accent": "#ffb21f",
		"trim": "#f6e7ce", "boots": "#16131d", "eye": "#ffe36a",
		"aura": "#ff8a1f", "aura2": "#53b8ff", "energy": "#ffd34d",
		"hairType": "spiky", "outfit": "gi", "scale": 1.02, "bulk": 1.02,
		"weapon": "none", "traits": [],
	},
	"vegeta": {
		"id": "vegeta", "skin": "#241a22", "skinShadow": "#0d0a10",
		"hair": "#17121c", "hairShadow": "#05040a",
		"primary": "#e9e5da", "secondary": "#1d3f9b", "accent": "#e8b64a",
		"trim": "#adc4ec", "boots": "#f2eee2", "eye": "#6fa8ff",
		"aura": "#3f7dff", "aura2": "#ffd84d", "energy": "#8fc2ff",
		"hairType": "flame", "outfit": "armor", "scale": 1.0, "bulk": 1.05,
		"weapon": "none", "traits": ["shoulderArmor"],
	},
	"broly": {
		"id": "broly", "skin": "#241a20", "skinShadow": "#100b10",
		"hair": "#86c96a", "hairShadow": "#3e6b38",
		"primary": "#5b2c8c", "secondary": "#26143f", "accent": "#d8a542",
		"trim": "#c9b3e8", "boots": "#1c1424", "eye": "#d8ff7a",
		"aura": "#8cff5a", "aura2": "#d7ff8a", "energy": "#b3ff66",
		"hairType": "wild", "outfit": "vest", "scale": 1.12, "bulk": 1.2,
		"weapon": "none", "traits": ["tail"],
		"tailLength": 0.33, "tailThick": 1.35,
	},
	"gohan": {
		"id": "gohan", "skin": "#231a20", "skinShadow": "#0f0b10",
		"hair": "#17121b", "hairShadow": "#050409",
		"primary": "#5a2a8d", "secondary": "#96243a", "accent": "#efc25a",
		"trim": "#f1e5cc", "boots": "#21182a", "eye": "#7fdcff",
		"aura": "#ffd75c", "aura2": "#8fe8ff", "energy": "#ffe27a",
		"hairType": "short", "outfit": "gi", "scale": 1.0, "bulk": 1.02,
		"weapon": "none", "traits": [],
	},
	"frieza": {
		"id": "frieza", "skin": "#dcd6e8", "skinShadow": "#9a8bb5",
		"hair": "#e7e1f2", "hairShadow": "#b6a9cc",
		"primary": "#efeaf4", "secondary": "#5a2a86", "accent": "#d3a63f",
		"trim": "#c9b7e4", "boots": "#efe9f6", "eye": "#ff3f6f",
		"aura": "#ad6bff", "aura2": "#5edcff", "energy": "#d17bff",
		"hairType": "bald", "outfit": "armor", "scale": 0.98, "bulk": 0.9,
		"weapon": "none", "traits": ["tail"],
		"tailLength": 0.38, "tailThick": 1.0,
	},
}

## Form geometry deltas, keyed fighter -> form shortName. Colors are NOT here:
## they resolve from the fighter JSON form entry (appearance/aura). Keys map
## onto the canonical geometry params (see universe_style.gd header).
##   hair_scale/hair_length - spike size/length multiplier
##   extra_spikes           - SSJ lift refinement cones to add
##   mane                   - waist-length back mane sheet (Goku SSJ3)
##   body_bulk              - replaces body_bulk (Broly forms grow the frame)
##   armor_shift            - 0..1 plate slimming/lift (Frieza forms)
##   body_tint              - hex string tint (Frieza GOLD gold, BLACK void)
const FORM_GEOMETRY := {
	"goku": {
		"SSJ": {"hair_scale": 1.15, "hair_length": 1.25, "extra_spikes": 5},
		"SSJ2": {"hair_scale": 1.2, "hair_length": 1.35, "extra_spikes": 5},
		"SSJ3": {"hair_scale": 1.22, "hair_length": 1.7, "extra_spikes": 7, "mane": true},
		"GOD": {"hair_scale": 1.0, "hair_length": 1.05, "extra_spikes": 3},
		"BLUE": {"hair_scale": 1.1, "hair_length": 1.15, "extra_spikes": 4},
		"UI": {"hair_scale": 1.05, "hair_length": 1.1, "extra_spikes": 4},
	},
	"vegeta": {
		"SSJ": {"hair_scale": 1.2, "hair_length": 1.3, "extra_spikes": 3},
		"SSJ2": {"hair_scale": 1.3, "hair_length": 1.4, "extra_spikes": 3},
		"BLUE": {"hair_scale": 1.2, "hair_length": 1.3, "extra_spikes": 3},
		"SSBE": {"hair_scale": 1.26, "hair_length": 1.36, "extra_spikes": 3},
		"UE": {"hair_scale": 0.98, "hair_length": 0.95, "extra_spikes": 2},
	},
	"broly": {
		"WRATH": {"hair_scale": 1.15, "hair_length": 1.1, "body_bulk": 1.24},
		"SSJ": {"hair_scale": 1.3, "hair_length": 1.25, "body_bulk": 1.28},
		"FP": {"hair_scale": 1.45, "hair_length": 1.4, "body_bulk": 1.32},
	},
	"gohan": {
		"SSJ": {"hair_scale": 1.12, "hair_length": 1.1, "extra_spikes": 2},
		"SSJ2": {"hair_scale": 1.2, "hair_length": 1.2, "extra_spikes": 3},
		"ULT": {"hair_scale": 1.02, "hair_length": 1.0},
		"BEAST": {"hair_scale": 1.3, "hair_length": 1.25, "extra_spikes": 3},
	},
	"frieza": {
		"FINAL": {"armor_shift": 0.4},
		"GOLD": {"armor_shift": 0.8, "body_tint": "#ffd24d"},
		"BLACK": {"armor_shift": 1.0, "body_tint": "#3a2450"},
	},
}

## Hair spike tables - exact ports of the TS makeHair cases (bone positions,
## rotations, radii, heights). "shadow": true emits the inner shadow cone at
## 0.52 ratio (the premium double-tone hair read); "tint_shadow" emits the
## whole spike in the shadow color.

# Goku "spiky": 11 primary spikes - a star cluster rising off the crown.
const GOKU_SPIKES := [
	{"bone": "hair_1", "pos": Vector3(0.0, 0.18, -0.03), "rx": -0.1, "rz": 0.0, "radius": 0.085, "height": 0.46, "shadow": true},
	{"bone": "hair_1", "pos": Vector3(0.0, 0.22, -0.09), "rx": -0.55, "rz": 0.0, "radius": 0.075, "height": 0.36, "shadow": true},
	{"bone": "hair_1", "pos": Vector3(0.06, 0.19, -0.1), "rx": -0.62, "rz": 0.16, "radius": 0.06, "height": 0.32, "shadow": true},
	{"bone": "hair_1", "pos": Vector3(-0.06, 0.19, -0.1), "rx": -0.62, "rz": -0.16, "radius": 0.06, "height": 0.32, "shadow": true},
	{"bone": "hair_2", "pos": Vector3(0.1, 0.17, 0.01), "rx": 0.1, "rz": -0.62, "radius": 0.065, "height": 0.34, "shadow": true},
	{"bone": "hair_2", "pos": Vector3(0.13, 0.13, -0.03), "rx": -0.3, "rz": -0.9, "radius": 0.05, "height": 0.27, "shadow": true},
	{"bone": "hair_3", "pos": Vector3(-0.1, 0.17, 0.01), "rx": 0.1, "rz": 0.62, "radius": 0.065, "height": 0.34, "shadow": true},
	{"bone": "hair_3", "pos": Vector3(-0.13, 0.13, -0.03), "rx": -0.3, "rz": 0.9, "radius": 0.05, "height": 0.27, "shadow": true},
	{"bone": "head", "pos": Vector3(0.04, 0.18, 0.07), "rx": 0.3, "rz": -0.28, "radius": 0.07, "height": 0.33, "shadow": true},
	{"bone": "head", "pos": Vector3(-0.04, 0.18, 0.07), "rx": 0.3, "rz": 0.28, "radius": 0.07, "height": 0.33, "shadow": true},
	{"bone": "head", "pos": Vector3(0.0, 0.15, 0.11), "rx": 0.55, "rz": 0.0, "radius": 0.055, "height": 0.22, "shadow": true},
]

# Vegeta "flame": a tall burning-crest cluster; the widow's peak between the
# brows is emitted separately (inverted cone).
const VEGETA_FLAME := [
	{"bone": "head", "pos": Vector3(0.0, 0.145, 0.005), "rx": -0.16, "rz": 0.03, "radius": 0.105, "height": 0.58, "segments": 7},
	{"bone": "head", "pos": Vector3(0.065, 0.15, 0.025), "rx": -0.3, "rz": 0.28, "radius": 0.082, "height": 0.46, "segments": 6},
	{"bone": "head", "pos": Vector3(-0.065, 0.15, 0.025), "rx": -0.3, "rz": -0.28, "radius": 0.082, "height": 0.46, "segments": 6},
	{"bone": "hair_1", "pos": Vector3(0.0, 0.04, 0.0), "rx": -0.45, "rz": 0.05, "radius": 0.1, "height": 0.52, "segments": 7},
	{"bone": "hair_2", "pos": Vector3(0.01, 0.02, 0.0), "rx": -0.4, "rz": -0.78, "radius": 0.07, "height": 0.37, "segments": 6},
	{"bone": "hair_3", "pos": Vector3(-0.01, 0.02, 0.0), "rx": -0.4, "rz": 0.78, "radius": 0.07, "height": 0.37, "segments": 6},
	{"bone": "head", "pos": Vector3(0.06, 0.16, 0.035), "rx": -0.32, "rz": 0.18, "radius": 0.055, "height": 0.38, "segments": 5, "tint_shadow": true},
	{"bone": "head", "pos": Vector3(-0.06, 0.16, 0.035), "rx": -0.32, "rz": -0.18, "radius": 0.055, "height": 0.38, "segments": 5, "tint_shadow": true},
]

# Broly "wild": 9 heavy spikes; the four biggest get inner shadow cones. The
# cluster stretches with body_bulk (see _hair_broly), so his forms grow.
const BROLY_WILD := [
	{"bone": "hair_1", "pos": Vector3(0.0, 0.08, 0.0), "rx": -0.9, "rz": 0.0, "radius": 0.12, "height": 0.55, "shadow": true},
	{"bone": "hair_1", "pos": Vector3(0.075, 0.06, -0.02), "rx": -0.7, "rz": 0.35, "radius": 0.1, "height": 0.5, "shadow": true},
	{"bone": "hair_1", "pos": Vector3(-0.07, 0.06, -0.02), "rx": -0.72, "rz": -0.35, "radius": 0.1, "height": 0.5, "shadow": true},
	{"bone": "hair_1", "pos": Vector3(0.0, 0.0, 0.02), "rx": -1.35, "rz": 0.0, "radius": 0.11, "height": 0.42, "shadow": true},
	{"bone": "hair_2", "pos": Vector3(0.01, 0.03, 0.0), "rx": -0.2, "rz": -1.0, "radius": 0.095, "height": 0.46},
	{"bone": "hair_3", "pos": Vector3(-0.01, 0.03, 0.0), "rx": -0.2, "rz": 1.0, "radius": 0.095, "height": 0.46},
	{"bone": "head", "pos": Vector3(0.06, 0.16, 0.03), "rx": -0.15, "rz": 0.45, "radius": 0.09, "height": 0.45},
	{"bone": "head", "pos": Vector3(-0.06, 0.16, 0.03), "rx": -0.15, "rz": -0.45, "radius": 0.09, "height": 0.45},
	{"bone": "head", "pos": Vector3(0.0, 0.17, 0.06), "rx": 0.05, "rz": 0.05, "radius": 0.085, "height": 0.42},
]

# Gohan "short": two short crown spikes plus a shadow-tone mid tuft; the nape
# shell and side boxes are emitted in _hair_gohan.
const GOHAN_SHORT := [
	{"bone": "head", "pos": Vector3(0.055, 0.15, 0.085), "rx": -0.45, "rz": 0.25, "radius": 0.045, "height": 0.13, "segments": 5, "shadow": true},
	{"bone": "head", "pos": Vector3(-0.06, 0.155, 0.075), "rx": -0.5, "rz": -0.2, "radius": 0.04, "height": 0.11, "segments": 5, "shadow": true},
	{"bone": "head", "pos": Vector3(0.0, 0.158, 0.1), "rx": -0.5, "rz": 0.0, "radius": 0.032, "height": 0.08, "segments": 5, "tint_shadow": true},
]


# --------------------------------------------------------------------- api

## Full ported style for a Dragon Ball fighter id. Returns a deep copy.
static func style_for(fighter_id: String) -> Dictionary:
	var s: Dictionary = FIGHTER_STYLES.get(fighter_id, {})
	return s.duplicate(true)


## Shared-base hook override: DB ids resolve to the ported style table; any
## other universe's id returns {} so that universe's own module stays
## authoritative. (Statics do not dispatch virtually, so defaults_for is
## overridden too.)
static func fighter_style(fighter_id: String) -> Dictionary:
	return style_for(fighter_id)


func defaults_for(fighter_id: String) -> Dictionary:
	return style_for(fighter_id)


## Merge a fighter-JSON style block (reduced palette from
## godot/data/fighters/<id>.json) onto the full ported style. JSON values win
## for shared keys; the ported spec fills hairShadow/trim/boots/eye/aura/...
static func merged_style(json_style: Dictionary) -> Dictionary:
	var fid := String(json_style.get("id", ""))
	var s := style_for(fid)
	s["id"] = fid
	var pal: Dictionary = json_style.get("palette", {})
	for k in ["primary", "secondary", "accent", "skin", "hair", "energy"]:
		if pal.has(k):
			s[k] = String(pal[k])
	for k in ["bulk", "hairType", "outfit", "weapon", "scale", "traits"]:
		if json_style.has(k):
			s[k] = json_style[k]
	return s


## Dragon Ball form geometry: FORM_GEOMETRY delta for (fighter, form) plus the
## reported silhouette budget (spike_count) and Frieza's horn_count.
func _form_geometry(style: Dictionary, form: Dictionary) -> Dictionary:
	var fid := String(style.get("id", ""))
	var short_name := String(form.get("shortName", ""))
	var delta: Dictionary = FORM_GEOMETRY.get(fid, {}).get(short_name, {}).duplicate(true)
	var base_spikes := 0
	match fid:
		"goku":
			base_spikes = GOKU_SPIKES.size()
		"vegeta":
			base_spikes = VEGETA_FLAME.size()
		"broly":
			base_spikes = BROLY_WILD.size()
		"gohan":
			base_spikes = GOHAN_SHORT.size()
	delta["spike_count"] = base_spikes + int(delta.get("extra_spikes", 0))
	if fid == "frieza":
		delta["horn_count"] = 2
	return delta


## Data-only entry: canonical geometry params for (fighter, style, form).
func resolve_fighter(fighter_id: String, json_style: Dictionary = {}, form: Dictionary = {}) -> Dictionary:
	var js := json_style.duplicate(true)
	js["id"] = fighter_id
	return resolve(merged_style(js), form)


## Reference-build entry: emits the complete fighter into `rig` and returns
## the geometry params it was built from (also stored in rig["geometry_params"]).
func apply_fighter(fighter_id: String, rig: Dictionary, json_style: Dictionary = {}, form: Dictionary = {}) -> Dictionary:
	var js := json_style.duplicate(true)
	js["id"] = fighter_id
	apply(rig, merged_style(js), form)
	return rig.get("geometry_params", {})


# ------------------------------------------------------------------- hair

func _build_hair(rig: Dictionary, style: Dictionary, params: Dictionary) -> void:
	match String(style.get("id", "")):
		"goku":
			_hair_goku(rig, params)
		"vegeta":
			_hair_vegeta(rig, params)
		"broly":
			_hair_broly(rig, params)
		"gohan":
			_hair_gohan(rig, params)
		"frieza":
			_hair_frieza(rig, params)
		_:
			pass


## Goku: star-cluster spikes + fringe tufts; SSJ adds the long back flame and
## raised side locks, SSJ3 adds crown mass and the waist-length mane.
func _hair_goku(rig: Dictionary, params: Dictionary) -> void:
	var hair: Color = params.get("hair_color", Color(0.08, 0.07, 0.1))
	var shadow: Color = params.get("hair_shadow", Color(0.02, 0.02, 0.04))
	var hs: float = params.get("hair_scale", 1.0)
	var hl: float = params.get("hair_length", 1.0)
	UniverseStyle.add_hair_cap(rig, hair, 0.18, 0.09, 0.0)
	UniverseStyle.add_spike_cluster(rig, GOKU_SPIKES, hair, shadow, hs, hl)
	# Short fringe tufts break the hairline without covering the eyes.
	UniverseStyle.add_cone(rig, "head", 0.032, 0.085, Vector3(0.09, 0.17, 0.095), hair, -0.4, 0.0, 2.2, 5)
	UniverseStyle.add_cone(rig, "head", 0.026, 0.07, Vector3(0.02, 0.175, 0.1), hair, -0.4, 0.0, 2.5, 5)
	UniverseStyle.add_cone(rig, "head", 0.032, 0.085, Vector3(-0.09, 0.17, 0.095), hair, -0.4, 0.0, -2.2, 5)
	var extra: int = int(params.get("extra_spikes", 0))
	if extra >= 3:
		# Super Saiyan lift (TS hair refinement): back flame + raised side locks.
		UniverseStyle.add_cone(rig, "hair_1", 0.075 * hs, 0.74 * hs * hl, Vector3(0.0, 0.06, -0.06), hair, -1.02, 0.0, 0.06)
		UniverseStyle.add_cone(rig, "hair_2", 0.05 * hs, 0.5 * hs * hl, Vector3(0.01, -0.02, 0.0), hair, -0.75, 0.0, -0.3)
		UniverseStyle.add_cone(rig, "hair_3", 0.05 * hs, 0.5 * hs * hl, Vector3(-0.01, -0.02, 0.0), hair, -0.75, 0.0, 0.3)
	if extra >= 5:
		UniverseStyle.add_cone(rig, "hair_1", 0.06 * hs, 0.64 * hs * hl, Vector3(0.07, 0.04, -0.07), shadow, -1.12, 0.0, 0.22, 5)
		UniverseStyle.add_cone(rig, "hair_1", 0.06 * hs, 0.64 * hs * hl, Vector3(-0.07, 0.04, -0.07), shadow, -1.12, 0.0, -0.22, 5)
	if extra >= 7:
		# SSJ3 crown mass.
		UniverseStyle.add_cone(rig, "head", 0.06 * hs, 0.55 * hs * hl, Vector3(0.05, 0.2, 0.05), hair, 0.15, 0.0, -0.2)
		UniverseStyle.add_cone(rig, "head", 0.06 * hs, 0.55 * hs * hl, Vector3(-0.05, 0.2, 0.05), hair, 0.15, 0.0, 0.2)
	if bool(params.get("mane", false)):
		# SSJ3 waist-length back mane with its shadow sheet.
		UniverseStyle.add_mane_sheet(rig, "hair_1", hair, 0.82 * hl, 0.16, 0.105, 0.52, -0.36, -0.15)
		UniverseStyle.add_mane_sheet(rig, "hair_1", shadow, 0.76 * hl, 0.13, 0.08, 0.5, -0.36, -0.135)


## Vegeta: burning-crest flame cluster + widow's peak between the brows;
## SSJ/SSJ2 add the swept back flame cones (SSJ2 taller via hair_scale).
func _hair_vegeta(rig: Dictionary, params: Dictionary) -> void:
	var hair: Color = params.get("hair_color", Color(0.09, 0.07, 0.11))
	var shadow: Color = params.get("hair_shadow", Color(0.02, 0.02, 0.04))
	var hs: float = params.get("hair_scale", 1.0)
	var hl: float = params.get("hair_length", 1.0)
	UniverseStyle.add_hair_cap(rig, hair, 0.185, 0.1, -0.01)
	UniverseStyle.add_spike_cluster(rig, VEGETA_FLAME, hair, shadow, hs, hl)
	# Widow's peak: inverted cone hanging into the brow line (base on the hairline).
	UniverseStyle.add_cone(rig, "head", 0.042, 0.1, Vector3(0.0, 0.185, 0.105), shadow, 0.0, 0.0, PI, 5)
	var extra: int = int(params.get("extra_spikes", 0))
	if extra >= 2:
		# Super Saiyan swept flame (TS flame refinement).
		UniverseStyle.add_cone(rig, "hair_1", 0.095 * hs, 0.8 * hs * hl, Vector3(0.0, -0.04, -0.03), hair, -1.05, 0.0, 0.03, 7)
	if extra >= 3:
		UniverseStyle.add_cone(rig, "hair_1", 0.07 * hs, 0.62 * hs * hl, Vector3(0.06, -0.06, -0.05), shadow, -1.18, 0.0, 0.2, 5)
		UniverseStyle.add_cone(rig, "hair_1", 0.07 * hs, 0.62 * hs * hl, Vector3(-0.06, -0.06, -0.05), shadow, -1.18, 0.0, -0.2, 5)


## Broly: heavy wild cluster stretched by body_bulk (forms grow the frame),
## plus the hanging mane sheet and heavy brow ridges.
func _hair_broly(rig: Dictionary, params: Dictionary) -> void:
	var hair: Color = params.get("hair_color", Color(0.53, 0.79, 0.42))
	var shadow: Color = params.get("hair_shadow", Color(0.24, 0.42, 0.22))
	var hs: float = params.get("hair_scale", 1.0)
	var hl: float = params.get("hair_length", 1.0)
	var bulk: float = params.get("body_bulk", 1.2)
	var stretch := 1.0 + maxf(0.0, bulk - 1.0) * 0.8
	UniverseStyle.add_hair_cap(rig, hair, 0.185, 0.1, -0.01)
	UniverseStyle.add_spike_cluster(rig, BROLY_WILD, hair, shadow, hs, hl * stretch)
	UniverseStyle.add_mane_sheet(rig, "hair_1", hair, 0.5 * hl, 0.13, 0.075, 0.6, -0.42, -0.12)
	UniverseStyle.add_slab(rig, "head", Vector3(0.05, 0.16, 0.035), Vector3(0.16, 0.01, 0.02), shadow, 0.0, 0.0, -0.12)
	UniverseStyle.add_slab(rig, "head", Vector3(0.05, 0.16, 0.035), Vector3(-0.16, 0.01, 0.02), shadow, 0.0, 0.0, 0.12)


## Gohan: short spikes + nape shell + side boxes; SSJ adds lifted crown spikes
## (SSJ2 sharper/taller via hair_scale and extra spikes, Beast adds volume).
func _hair_gohan(rig: Dictionary, params: Dictionary) -> void:
	var hair: Color = params.get("hair_color", Color(0.09, 0.07, 0.11))
	var shadow: Color = params.get("hair_shadow", Color(0.02, 0.02, 0.04))
	var hs: float = params.get("hair_scale", 1.0)
	var hl: float = params.get("hair_length", 1.0)
	UniverseStyle.add_hair_cap(rig, hair, 0.172, 0.098, -0.012)
	UniverseStyle.add_spike_cluster(rig, GOHAN_SHORT, hair, shadow, hs, hl)
	UniverseStyle.add_bulb(rig, "head", 0.125, Vector3(0.0, 0.035, -0.085), hair, 1.0, 0.62, 0.72)
	UniverseStyle.add_slab(rig, "head", Vector3(0.04, 0.12, 0.03), Vector3(0.15, 0.0, 0.045), hair, 0.0, 0.0, -0.08)
	UniverseStyle.add_slab(rig, "head", Vector3(0.04, 0.12, 0.03), Vector3(-0.15, 0.0, 0.045), hair, 0.0, 0.0, 0.08)
	var extra: int = int(params.get("extra_spikes", 0))
	if extra >= 2:
		# Super Saiyan lift on a short cut: three raised crown spikes.
		UniverseStyle.add_cone(rig, "head", 0.05 * hs, 0.3 * hs * hl, Vector3(0.06, 0.17, 0.06), hair, -0.35, 0.0, -0.25, 5)
		UniverseStyle.add_cone(rig, "head", 0.05 * hs, 0.3 * hs * hl, Vector3(-0.06, 0.17, 0.06), hair, -0.35, 0.0, 0.25, 5)
		UniverseStyle.add_cone(rig, "head", 0.045 * hs, 0.26 * hs * hl, Vector3(0.0, 0.2, 0.03), hair, -0.15, 0.0, 0.0, 5)


## Frieza: no hair shell - a smooth glossy skull dome over the head sphere
## with two swept horns (horn_count = 2 in params). The GOLD/BLACK body tint
## is applied by the shared apply() before this runs, so the skull follows it.
func _hair_frieza(rig: Dictionary, params: Dictionary) -> void:
	var skin: Color = params.get("hair_color", Color(0.91, 0.88, 0.95))
	var shadow: Color = params.get("hair_shadow", Color(0.71, 0.66, 0.8))
	# Smooth horned skull: a deep dome extends the head silhouette.
	UniverseStyle.add_dome(rig, "head", 0.172, Vector3(0.0, 0.03, -0.005), skin, 1.0, 1.9, 5, 12)
	# Two horns swept back and out, base at the skull sides.
	UniverseStyle.add_cone(rig, "head", 0.034, 0.21, Vector3(0.115, 0.1, -0.03), skin, -1.25, 0.0, -0.12, 6)
	UniverseStyle.add_cone(rig, "head", 0.034, 0.21, Vector3(-0.115, 0.1, -0.03), skin, -1.25, 0.0, 0.12, 6)
	# Crown ridge pokes through the dome top so the skull reads as sculpted,
	# not as a bare ball.
	UniverseStyle.add_slab(rig, "head", Vector3(0.05, 0.012, 0.17), Vector3(0.0, 0.185, 0.0), shadow, -0.15, 0.0, 0.0)

