class_name JoJoStyle
extends RefCounted
## JoJo universe character-art geometry params (W32).
##
## Single source of silhouette truth for jotaro, dio, giorno, josuke and
## diavolo in the Godot rebuild. Pure static spec module: no scene tree, no
## renderer, no sim state. The rig builder (W6) reads these params and draws
## procedural SurfaceTool meshes from them; W29's universe_style.gd may route
## per-universe lookups here but owns its own registry.
##
## Port note: the TS build carried JoJo identity through style traits
## (`cap`, `chain`, `schoolJacket`) plus hairType/outfit in
## `src/fighters/roster/universes/jojo.ts`. This module widens those hints
## into a full geometry contract (hat merge, motifs, multi-tone hair, tint
## bands) so the Godot rig can render the signature silhouettes without
## porting TS rig code. Colors below come from the TS roster specs.
##
## Returned dictionary keys (all always present):
##   id                String   fighter id echoed back
##   hair_type         "cap" | "swept" | "braid" | "pompadour" | "spotted"
##   hair_color        String hex - base hair fill
##   hair_shadow_color String hex - underside/shadow tone
##   hair_scale        float    silhouette height multiplier of the hair mass
##   body_bulk         float    limb/torso radius multiplier
##   outfit_type       "long_coat" | "bare" | "suit" | "school"
##   hat               bool     headwear present
##   hat_merge_hair    bool     headwear merges into the hairline (jotaro cap)
##   coat              bool     long coat skirt (drives sash/coat lag bones)
##   coat_color        String hex
##   chain             bool     gold chain detail, colored by accent_color
##   heart_motif       bool     hearts drawn (see heart_style)
##   heart_style       "solid" | "cutout" (cutout = skin-filled heart)
##   star_mark         bool     star plate motif
##   headband           bool     band across the hairline (dio band, giorno braid)
##   aura_color        String hex - aura / stand tint
##   aura2_color       String hex - secondary aura (gold shift, form blend)
##   eye_color         String hex
##   accent_color      String hex - motifs, chains, trims
## Additive keys (only the owning fighter sets them true):
##   cap_brim          bool   jotaro - short cap brim over the eyes
##   fangs             bool   dio - vampire fangs, small cones (see motifs)
##   braid_crown       bool   giorno - braided rolls crown the head
##   ladybug           bool   giorno - ladybug accents (see motifs)
##   front_mass        bool   josuke - pompadour front mass (hair_scale large)
##   school_jacket     bool   josuke - gakuran jacket (short, not a coat)
##   hair_spots        bool   diavolo - multi-tone spotted hair overlay
##   hair_spot_color   String hex
##   leopard           bool   diavolo - leopard pattern accents (see motifs)
##   fishnet           bool   diavolo - fishnet visual via tint bands
##   secondary_color   String hex - palette secondary (tint bands, shadows)
##   trim_color        String hex - inner trims / ivory
##   skin_color        String hex

const HAIR_CAP := "cap"
const HAIR_SWEPT := "swept"
const HAIR_BRAID := "braid"
const HAIR_POMPADOUR := "pompadour"
const HAIR_SPOTTED := "spotted"

const OUTFIT_LONG_COAT := "long_coat"
const OUTFIT_BARE := "bare"
const OUTFIT_SUIT := "suit"
const OUTFIT_SCHOOL := "school"

const HEART_SOLID := "solid"
const HEART_CUTOUT := "cutout"

const FIGHTERS: PackedStringArray = ["jotaro", "dio", "giorno", "josuke", "diavolo"]

## Canon base geometry per fighter. Palette/appearance only re-tint these;
## silhouette booleans are canon-fixed (a palette swap never removes the cap).
const BASE := {
	"jotaro": {
		"id": "jotaro",
		"hair_type": "cap", "hair_color": "#111119", "hair_shadow_color": "#04040a",
		"hair_scale": 1.0, "body_bulk": 1.06, "outfit_type": "long_coat",
		"hat": true, "hat_merge_hair": true, "cap_brim": true,
		"coat": true, "coat_color": "#101018",
		"chain": true, "heart_motif": false, "heart_style": "solid",
		"star_mark": true, "headband": false,
		"aura_color": "#9b6bff", "aura2_color": "#f6d365",
		"eye_color": "#a9e4ff", "accent_color": "#e3bd5a",
		"secondary_color": "#1c1b2a", "trim_color": "#d8c08a",
		"skin_color": "#2a1d22",
	},
	"dio": {
		"id": "dio",
		"hair_type": "swept", "hair_color": "#f5d76e", "hair_shadow_color": "#a8792a",
		"hair_scale": 1.16, "body_bulk": 1.02, "outfit_type": "bare",
		"hat": false, "hat_merge_hair": false,
		"coat": false, "coat_color": "#e6c24a",
		"chain": true, "heart_motif": true, "heart_style": "solid",
		"star_mark": false, "headband": true, "fangs": true,
		"aura_color": "#ffd34d", "aura2_color": "#ff4d6d",
		"eye_color": "#ff5a5a", "accent_color": "#ff4d6d",
		"secondary_color": "#2a1a2e", "trim_color": "#f4e6b8",
		"skin_color": "#2b1f28",
	},
	"giorno": {
		"id": "giorno",
		"hair_type": "braid", "hair_color": "#e8bf55", "hair_shadow_color": "#9b7424",
		"hair_scale": 1.08, "body_bulk": 1.0, "outfit_type": "suit",
		"hat": false, "hat_merge_hair": false,
		"coat": false, "coat_color": "#e87aa6",
		"chain": false, "heart_motif": true, "heart_style": "cutout",
		"star_mark": false, "headband": true, "braid_crown": true, "ladybug": true,
		"aura_color": "#f6d365", "aura2_color": "#ff8fc7",
		"eye_color": "#9ff0c4", "accent_color": "#e63946",
		"secondary_color": "#7a2f55", "trim_color": "#f6d365",
		"skin_color": "#2a1f1a",
	},
	"josuke": {
		"id": "josuke",
		"hair_type": "pompadour", "hair_color": "#1c1a26", "hair_shadow_color": "#08070d",
		"hair_scale": 1.42, "front_mass": true, "body_bulk": 1.02,
		"outfit_type": "school",
		"hat": false, "hat_merge_hair": false,
		"coat": false, "coat_color": "#6b4fa0", "school_jacket": true,
		"chain": false, "heart_motif": false, "heart_style": "solid",
		"star_mark": false, "headband": false,
		"aura_color": "#a874e8", "aura2_color": "#f6d365",
		"eye_color": "#c9a6ff", "accent_color": "#f0c75e",
		"secondary_color": "#3a2a5e", "trim_color": "#e9e4f2",
		"skin_color": "#2b1d22",
	},
	"diavolo": {
		"id": "diavolo",
		"hair_type": "spotted", "hair_color": "#f06292", "hair_shadow_color": "#8e3156",
		"hair_spots": true, "hair_spot_color": "#2c1622",
		"hair_scale": 1.22, "body_bulk": 1.0, "outfit_type": "bare",
		"hat": false, "hat_merge_hair": false,
		"coat": false, "coat_color": "#2c1622",
		"chain": false, "heart_motif": false, "heart_style": "solid",
		"star_mark": false, "headband": false,
		"leopard": true, "fishnet": true,
		"aura_color": "#ff4d6d", "aura2_color": "#b48cff",
		"eye_color": "#8ef0c0", "accent_color": "#f06292",
		"secondary_color": "#140b12", "trim_color": "#d9b8c6",
		"skin_color": "#2a1b22",
	},
}


## True for the five JoJo fighters this module styles.
static func is_jojo(fighter_id: String) -> bool:
	return fighter_id in FIGHTERS


## Full geometry param dictionary for one JoJo fighter.
##
## `palette`: the fighter JSON `style.palette` (primary/secondary/accent/
## skin/hair/energy) — re-tints the palette-backed roles, canon fills the rest.
## `appearance`: optional form override dictionary with the exported form
## fields ({ "hairColor", "eyeColor", "accent", "aura" }); wins over both.
## Unknown ids return {} — callers fall back to their default style path.
static func geometry(fighter_id: String, palette: Dictionary = {}, appearance: Dictionary = {}) -> Dictionary:
	if not BASE.has(fighter_id):
		return {}
	var p: Dictionary = (BASE[fighter_id] as Dictionary).duplicate()
	# Fighter JSON palette re-tints the palette-backed roles only; silhouette
	# booleans and outfit types stay canon so a palette swap never un-hats Jotaro.
	if palette.has("hair"):
		p["hair_color"] = str(palette["hair"])
	if palette.has("primary"):
		p["coat_color"] = str(palette["primary"])
	if palette.has("secondary"):
		p["secondary_color"] = str(palette["secondary"])
	if palette.has("accent"):
		p["accent_color"] = str(palette["accent"])
	if palette.has("skin"):
		p["skin_color"] = str(palette["skin"])
	if palette.has("energy"):
		p["aura_color"] = str(palette["energy"])
	# Form appearance (exported camelCase keys from the forms array).
	if appearance.has("hairColor"):
		p["hair_color"] = str(appearance["hairColor"])
	if appearance.has("eyeColor"):
		p["eye_color"] = str(appearance["eyeColor"])
	if appearance.has("accent"):
		p["accent_color"] = str(appearance["accent"])
	if appearance.has("aura"):
		p["aura_color"] = str(appearance["aura"])
	return p


## Multi-tone hair fill order: base, shadow, then the spot overlay for
## diavolo's spotted hair. The rig builder draws them in this order.
static func hair_tones(params: Dictionary) -> PackedStringArray:
	var tones := PackedStringArray()
	tones.append(str(params.get("hair_color", "#111119")))
	tones.append(str(params.get("hair_shadow_color", "#04040a")))
	if bool(params.get("hair_spots", false)):
		tones.append(str(params.get("hair_spot_color", "#2c1622")))
	return tones


## Fishnet visual via tint bands (diavolo). Bands are expressed in torso
## parameter space: t0/t1 in [0, 1] from hips (0) to neck (1) along the spine,
## so the rig builder can map them onto any spine/chest proportions. Others
## get an empty array. Draw bands dark over the bare torso; the gaps read as
## the fishnet mesh over skin.
static func tint_bands(params: Dictionary) -> Array:
	if not bool(params.get("fishnet", false)):
		return []
	var bands: Array = []
	var color := str(params.get("secondary_color", "#140b12"))
	var band_w := 0.085
	var gap := 0.115
	var i := 0
	while true:
		var t0 := 0.06 + float(i) * (band_w + gap)
		if t0 + band_w > 0.98:
			break
		bands.append({ "t0": t0, "t1": t0 + band_w, "color": color, "alpha": 0.95 })
		i += 1
	return bands


## Motif placement contract for the rig builder: an Array of dictionaries
## { "kind", "anchor", "side", "offset": Vector3, "size": float,
##   "color": String, "roll_deg": float }.
##   kind    "star" | "heart" | "ladybug" | "anchor_pin" | "spot" | "fang"
##   anchor  contract bone name (head, chest, shin_l, shin_r, ...)
##   side    "" | "l" | "r" — symmetry hint for mirroring
##   offset  anchor-local meters; NEGATIVE z faces the opponent
##           (front = -z, matching the rig contract forward axis)
##   size    motif radius/width in meters
##   roll_deg rotation around the facing axis (motif tilt)
## Offsets are hand-placed and deterministic — no random placement.
static func motifs(params: Dictionary) -> Array:
	var out: Array = []
	var id := str(params.get("id", ""))
	var accent := str(params.get("accent_color", "#e3bd5a"))
	var skin := str(params.get("skin_color", "#2a1d22"))
	var spot := str(params.get("hair_spot_color", "#2c1622"))
	var ivory := str(params.get("trim_color", "#f4e6b8"))
	match id:
		"jotaro":
			# Star on the cap back + star plate on the chest shoulder.
			out.append(_motif("star", "head", "", Vector3(0.0, 0.055, 0.105), 0.05, accent, 0.0))
			out.append(_motif("star", "chest", "l", Vector3(-0.2, 0.05, -0.13), 0.045, accent, 0.0))
		"dio":
			# Heart headband, twin chest hearts, knee hearts, vampire fangs.
			out.append(_motif("heart", "head", "", Vector3(0.0, 0.135, -0.1), 0.048, accent, 0.0))
			out.append(_motif("heart", "chest", "l", Vector3(-0.075, 0.06, -0.16), 0.055, accent, 0.0))
			out.append(_motif("heart", "chest", "r", Vector3(0.075, 0.06, -0.16), 0.055, accent, 0.0))
			out.append(_motif("heart", "shin_l", "", Vector3(0.0, 0.17, -0.055), 0.042, accent, 0.0))
			out.append(_motif("heart", "shin_r", "", Vector3(0.0, 0.17, -0.055), 0.042, accent, 0.0))
			# Fangs: small cones hanging at the mouth line.
			out.append(_motif("fang", "head", "l", Vector3(-0.018, -0.028, -0.132), 0.016, ivory, 0.0))
			out.append(_motif("fang", "head", "r", Vector3(0.018, -0.028, -0.132), 0.016, ivory, 0.0))
		"giorno":
			# Heart cutouts: skin-filled hearts read as holes in the suit.
			out.append(_motif("heart", "chest", "l", Vector3(-0.072, 0.05, -0.165), 0.05, skin, 0.0))
			out.append(_motif("heart", "chest", "r", Vector3(0.072, 0.05, -0.165), 0.05, skin, 0.0))
			# Ladybug accents on the chest and forehead.
			out.append(_motif("ladybug", "chest", "l", Vector3(-0.038, 0.115, -0.175), 0.026, accent, 0.0))
			out.append(_motif("ladybug", "chest", "r", Vector3(0.038, 0.115, -0.175), 0.026, accent, 0.0))
			out.append(_motif("ladybug", "head", "", Vector3(0.0, 0.115, -0.132), 0.026, accent, 0.0))
		"josuke":
			# Anchor pin on the gakuran chest.
			out.append(_motif("anchor_pin", "chest", "", Vector3(0.055, 0.055, -0.155), 0.038, accent, 0.0))
		"diavolo":
			# Leopard spots: fixed hand-placed pattern, torso + upper arms.
			for s in [
				[-0.1, 0.02, -0.15, 0.04], [0.08, 0.06, -0.15, 0.034],
				[-0.04, 0.11, -0.145, 0.03], [0.12, 0.13, -0.14, 0.028],
				[0.0, 0.02, -0.155, 0.036],
			]:
				out.append(_motif("spot", "chest", "", Vector3(float(s[0]), float(s[1]), float(s[2])), float(s[3]), spot, 0.0))
			out.append(_motif("spot", "upperarm_l", "", Vector3(0.0, -0.12, -0.05), 0.03, spot, 0.0))
			out.append(_motif("spot", "upperarm_r", "", Vector3(0.0, -0.12, -0.05), 0.03, spot, 0.0))
	return out


static func _motif(kind: String, anchor: String, side: String, offset: Vector3, size: float, color: String, roll_deg: float) -> Dictionary:
	return {
		"kind": kind,
		"anchor": anchor,
		"side": side,
		"offset": offset,
		"size": size,
		"color": color,
		"roll_deg": roll_deg,
	}
