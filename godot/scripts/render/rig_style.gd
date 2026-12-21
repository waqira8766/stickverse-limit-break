class_name RigStyleData
extends RefCounted
## Normalised presentation style for the procedural fighter rig.
##
## Accepts both shapes that exist in the project:
##   * fighter JSON (`godot/data/fighters/*.json`): palette nested under
##     `palette`, style fields `bulk / hairType / outfit / weapon` (CONTRACTS.md);
##   * the legacy TS `RigStyle` (flat `skin / hair / trim / boots / ...` plus
##     `traits`, `scale`, `weaponMetal`), so roster data can drive the rig
##     before/after the export pass lands.
##
## Missing roles are derived instead of defaulted flat, so a JSON style with a
## six-colour palette still produces readable shadow, trim and boot tones.
## Nothing here touches simulation state: colours are presentation only.

const FAMILY_BY_OUTFIT := {
	"gi": "gi",
	"armor": "armor",
	"coat": "coat",
	"suit": "coat",
	"school": "coat",
	"akatsuki": "coat",
	"pirate": "coat",
	"robe": "robe",
	"shihakusho": "robe",
	"captain": "robe",
	"cloak": "cloak",
	"tactical": "tactical",
	"vest": "tactical",
}

const HAIR_TYPES := [
	"spiky", "swept", "wavy", "long", "hood", "helm",
	"upright", "wild", "pompadour", "bald", "short", "ponytail", "flame",
]

const WEAPON_KINDS := [
	"none", "katana", "nodachi", "dual", "threeSwords", "staff", "trident",
	"scythe", "gunbai",
]

var id := "fighter"
var palette: Dictionary = {}
var hair_type := "short"
var outfit := "gi"
var outfit_family := "gi"
var weapon := "none"
var traits: Array = []
var bulk := 1.0
var scale := 1.0


static func from_style(style: Dictionary) -> RigStyleData:
	var s := RigStyleData.new()
	s.id = str(style.get("id", "fighter"))
	s.bulk = clampf(float(style.get("bulk", 1.0)), 0.75, 1.35)
	s.scale = clampf(float(style.get("scale", 1.0)), 0.85, 1.15)
	s.hair_type = _canon_hair(str(style.get("hairType", "short")))
	s.outfit = str(style.get("outfit", "gi"))
	s.outfit_family = str(FAMILY_BY_OUTFIT.get(s.outfit, "gi"))
	s.weapon = _canon_weapon(str(style.get("weapon", "none")))
	var raw_traits: Variant = style.get("traits", [])
	if raw_traits is Array:
		for t in raw_traits:
			s.traits.append(str(t))
	elif raw_traits is String and str(raw_traits) != "":
		s.traits.append(str(raw_traits))

	var nested: Dictionary = {}
	var nested_raw: Variant = style.get("palette", {})
	if nested_raw is Dictionary:
		nested = nested_raw

	var primary := _col(style, nested, "primary", "#33405f")
	var secondary := _col(style, nested, "secondary", primary.lightened(0.16).to_html(false))
	var accent := _col(style, nested, "accent", "#f2b84b")
	var skin := _col(style, nested, "skin", "#efc6a2")
	var hair := _col(style, nested, "hair", "#1c1a24")
	var energy := _col(style, nested, "energy", accent.to_html(false))
	var trim := _col(style, nested, "trim", accent.to_html(false))
	var boots := _col(style, nested, "boots", primary.darkened(0.42).to_html(false))
	var eye := _col(style, nested, "eye", accent.to_html(false))
	var aura := _col(style, nested, "aura", energy.to_html(false))
	var skin_shadow := _col(style, nested, "skinShadow", _shade(skin, 0.80).to_html(false))
	var hair_shadow := _col(style, nested, "hairShadow", shadow_of(hair).to_html(false))
	var metal := _col(style, nested, "weaponMetal", "#d6dde8")
	s.palette = {
		&"primary": primary,
		&"secondary": secondary,
		&"accent": accent,
		&"skin": skin,
		&"skin_shadow": skin_shadow,
		&"hair": hair,
		&"hair_shadow": hair_shadow,
		&"trim": trim,
		&"boots": boots,
		&"eye": eye,
		&"aura": aura,
		&"energy": energy,
		&"metal": metal,
	}
	return s


static func _col(flat: Dictionary, nested: Dictionary, key: String, fallback: String) -> Color:
	var raw: Variant = nested.get(key, flat.get(key, null))
	if raw == null:
		return Color.from_string(fallback, Color.WHITE)
	if raw is Color:
		return raw
	return Color.from_string(str(raw), Color.from_string(fallback, Color.WHITE))


## Shadow tone for materials that must stay readable when the base is near-black.
static func shadow_of(base: Color) -> Color:
	if base.get_luminance() < 0.055:
		return base.lightened(0.16)
	return base.darkened(0.38)


static func _shade(base: Color, factor: float) -> Color:
	if base.get_luminance() < 0.055:
		return base.lightened(1.0 - factor)
	return base.darkened(1.0 - factor)


static func _canon_hair(name: String) -> String:
	var key := name.strip_edges().to_lower()
	if key == "bald" or key == "":
		return "bald"
	return key if HAIR_TYPES.has(key) else "short"


static func _canon_weapon(name: String) -> String:
	var key := name.strip_edges()
	# Accept both roster spellings for the two-sword stance.
	if key == "dualBlades" or key == "dual_blades" or key == "blades":
		return "dual"
	return key if WEAPON_KINDS.has(key) else "none"


func color_of(role: StringName) -> Color:
	var value: Variant = palette.get(role, null)
	if value == null:
		return Color.MAGENTA
	return value


func has_trait(trait_name: String) -> bool:
	return traits.has(trait_name)


## Torso width multiplier (chest/shoulder spread) derived from bulk.
func body_width() -> float:
	return 1.0 + (bulk - 1.0) * 0.35


## Limb radius multiplier derived from bulk.
func limb_width() -> float:
	return 1.0 + (bulk - 1.0) * 0.5


## Arm cloth/bare split, ported from Rig.ts armPalette().
func arm_colors() -> Dictionary:
	match outfit:
		"coat", "suit", "school", "captain", "pirate", "akatsuki":
			var c := color_of(&"primary")
			return {&"shoulder": c, &"upper": c, &"lower": c}
		"armor":
			return {&"shoulder": color_of(&"secondary"), &"upper": color_of(&"secondary"), &"lower": color_of(&"skin")}
		"shihakusho", "robe", "cloak":
			return {&"shoulder": color_of(&"primary"), &"upper": color_of(&"primary"), &"lower": color_of(&"skin")}
		"tactical", "vest":
			return {&"shoulder": color_of(&"primary"), &"upper": color_of(&"primary"), &"lower": color_of(&"skin")}
		_:
			return {&"shoulder": color_of(&"primary"), &"upper": color_of(&"skin"), &"lower": color_of(&"skin")}


## Shin/trouser split, ported from Rig.ts shinColor().
func shin_color() -> Color:
	match outfit:
		"coat", "suit", "school", "captain", "pirate", "akatsuki", "shihakusho", "armor", "robe", "cloak", "tactical":
			return color_of(&"primary")
		"vest":
			return color_of(&"primary") if bulk > 1.05 else color_of(&"skin")
		_:
			return color_of(&"skin")


func torso_color() -> Color:
	return color_of(&"secondary") if outfit_family == "armor" else color_of(&"primary")


func belt_color() -> Color:
	if outfit == "shihakusho" or outfit == "captain" or outfit_family == "robe":
		return color_of(&"trim")
	return color_of(&"accent")


## Presentation copy with form palette substituted. Keeps geometry identical;
## only colour roles change, so a form swap costs one mesh rebuild.
func with_colors(hair_color: Color, accent_color: Color) -> RigStyleData:
	var out := RigStyleData.new()
	out.id = id
	out.bulk = bulk
	out.scale = scale
	out.hair_type = hair_type
	out.outfit = outfit
	out.outfit_family = outfit_family
	out.weapon = weapon
	out.traits = traits.duplicate()
	out.palette = palette.duplicate()
	out.palette[&"hair"] = hair_color
	out.palette[&"hair_shadow"] = shadow_of(hair_color)
	if accent_color.a > 0.0:
		out.palette[&"accent"] = accent_color
		if palette.get(&"trim", Color.BLACK) == palette.get(&"accent", Color.WHITE):
			out.palette[&"trim"] = accent_color
	return out
