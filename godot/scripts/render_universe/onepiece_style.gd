class_name OnePieceStyle
extends RefCounted

## One Piece character-art style parameters (W30, universe render styles).
##
## Port of `src/fighters/roster/universes/onepiece.ts` style data into the
## geometry-parameter Dictionary the rig builder (W29's universe_style.gd)
## consumes. Procedural SurfaceTool meshes only — no ripped assets.
##
## OWNERSHIP NOTE: universe_style.gd did not exist at edit time; palette/aura
## values therefore come from this module's local fallback helpers (copied from
## the frozen TS specs). When W29's module lands, these can be consumed via
## preload instead — the Dictionary keys below are the contract and stay fixed.

# Geometry-parameter keys consumed by the rig builder (W29 contract):
#   hair_type, hair_color, hair_scale, body_bulk, outfit_type, hat, coat,
#   cape, weapon, sword_sheath, cigar, tattoo, arm_wrap, scar,
#   aura_color, eye_color, accent_color, limb_scale_bias, skin, skin_shadow.
# Bone contract (CONTRACTS.md): hips/spine/chest/neck/head, shoulder_/upperarm_/
# lowerarm_/hand_l|r, thigh_/shin_/foot_l|r, hair_1..4, sash_1..2, weapon_l|r.

const _PALETTE_FALLBACK := {
	"luffy": {
		"skin": Color("#9a6444"), "skin_shadow": Color("#5c3524"),
		"hair": Color("#171318"), "primary": Color("#d9382f"),
		"secondary": Color("#2b5fae"), "accent": Color("#f6d365"),
		"trim": Color("#e8d9b8"), "boots": Color("#5a3a28"),
		"eye": Color("#ffd36b"), "aura": Color("#ffd34d"),
		"aura2": Color("#e23b32"), "energy": Color("#ffe9a8"),
		"weapon_metal": Color("#d8dee6"),
	},
	"zoro": {
		"skin": Color("#916243"), "skin_shadow": Color("#55351f"),
		"hair": Color("#2f6b3a"), "primary": Color("#222a2a"),
		"secondary": Color("#2f6b3a"), "accent": Color("#3f8f4f"),
		"trim": Color("#e8e2cf"), "boots": Color("#15171a"),
		"eye": Color("#d9f0c8"), "aura": Color("#6fcf6b"),
		"aura2": Color("#d7f07a"), "energy": Color("#8fe36b"),
		"weapon_metal": Color("#d8dee6"),
	},
	"sanji": {
		"skin": Color("#a06b45"), "skin_shadow": Color("#5e3a24"),
		"hair": Color("#e8c15c"), "primary": Color("#15161c"),
		"secondary": Color("#23252e"), "accent": Color("#c9a24a"),
		"trim": Color("#f0e6d2"), "boots": Color("#0d0e12"),
		"eye": Color("#e8c15c"), "aura": Color("#ff8a1f"),
		"aura2": Color("#ffd166"), "energy": Color("#ff6a1a"),
		"weapon_metal": Color("#d8dee6"),
	},
	"shanks": {
		"skin": Color("#9a6444"), "skin_shadow": Color("#5c3524"),
		"hair": Color("#b23a2e"), "primary": Color("#17131b"),
		"secondary": Color("#e9e2d2"), "accent": Color("#c9a24a"),
		"trim": Color("#8f1f24"), "boots": Color("#15121a"),
		"eye": Color("#d9d2c0"), "aura": Color("#d11f2e"),
		"aura2": Color("#f6d365"), "energy": Color("#ff4a4a"),
		"weapon_metal": Color("#e6e9ef"),
	},
	"law": {
		"skin": Color("#8b5b40"), "skin_shadow": Color("#4f3222"),
		"hair": Color("#1b1a22"), "primary": Color("#1d2430"),
		"secondary": Color("#f0e6d2"), "accent": Color("#f2c14e"),
		"trim": Color("#7f8fa6"), "boots": Color("#101218"),
		"eye": Color("#d9e6f2"), "aura": Color("#8fe8ff"),
		"aura2": Color("#b388ff"), "energy": Color("#7fd8ff"),
		"weapon_metal": Color("#cfd8e3"),
	},
}


## Straw Hat captain. Rubber-stretch pose bias, wide-brim disc + crown hat,
## open vest, scar under the left eye.
static func luffy() -> Dictionary:
	return _base("luffy", {
		"hair_type": "short_spiky",
		"hair_color": "#171318",
		"hair_scale": 1.0,
		"body_bulk": 0.98,
		"limb_scale_bias": 0.12, # rubber-stretch: limbs extend in anticipation
		"outfit_type": "open_vest",
		"hat": true,
		"coat": false,
		"cape": false,
		"weapon": "none",
		"sword_sheath": false,
		"cigar": false,
		"tattoo": false,
		"arm_wrap": false,
		"scar": true, # under eye
		"aura_color": "#ffd34d",
		"eye_color": "#ffd36b",
		"accent_color": "#f6d365",
	})


## Three-sword style. Sheathed katana geometry ×3 at the left hip, green hair,
## eye scar, haramaki sash, bandana for serious exchanges.
static func zoro() -> Dictionary:
	var d := _base("zoro", {
		"hair_type": "spiky",
		"hair_color": "#2f6b3a",
		"hair_scale": 1.12,
		"body_bulk": 1.08,
		"limb_scale_bias": 0.0,
		"outfit_type": "haramaki",
		"hat": false,
		"coat": false,
		"cape": false,
		"weapon": "triple_katana",
		"sword_sheath": true, # sheathed geometry at hip
		"cigar": false,
		"tattoo": false,
		"arm_wrap": true, # bandana tied on arm during battle
		"scar": true, # left eye
		"aura_color": "#6fcf6b",
		"eye_color": "#d9f0c8",
		"accent_color": "#3f8f4f",
	})
	d["scar_eye"] = true
	return d


## Kick archetype. Black double-breasted suit, swept blond hair over one eye,
## cigarette, lower-body emphasis (heavier thighs/shins, light arms).
static func sanji() -> Dictionary:
	var d := _base("sanji", {
		"hair_type": "swept",
		"hair_color": "#e8c15c",
		"hair_scale": 1.05,
		"body_bulk": 0.94,
		"limb_scale_bias": -0.18, # lower-body emphasis: arms light, legs heavy
		"outfit_type": "suit",
		"hat": false,
		"coat": false,
		"cape": false,
		"weapon": "none",
		"sword_sheath": false,
		"cigar": true,
		"tattoo": false,
		"arm_wrap": false,
		"scar": false,
		"aura_color": "#ff8a1f",
		"eye_color": "#e8c15c",
		"accent_color": "#c9a24a",
	})
	d["leg_bulk_bias"] = 0.22 # kick-heavy stance, lower-body emphasis
	return d


## Red-Hair captain. Wide-brim hat, long captain coat, cape, scar over eye,
## single arm emphasis (one-sleeve silhouette, guard-side arm forward).
static func shanks() -> Dictionary:
	return _base("shanks", {
		"hair_type": "swept",
		"hair_color": "#b23a2e",
		"hair_scale": 1.04,
		"body_bulk": 1.02,
		"limb_scale_bias": 0.0,
		"outfit_type": "captain_coat",
		"hat": true, # wide brim
		"coat": true,
		"cape": true,
		"weapon": "katana",
		"sword_sheath": true,
		"cigar": false,
		"tattoo": false,
		"arm_wrap": false,
		"scar": true, # over left eye — three scars
		"aura_color": "#d11f2e",
		"eye_color": "#d9d2c0",
		"accent_color": "#c9a24a",
	})


## Surgeon of Death. Spotted fur hat (dome + ear shapes), long coat, dark
## under-eye circles, nodachi-length katana (Kikoku), hand tattoos.
static func law() -> Dictionary:
	return _base("law", {
		"hair_type": "short",
		"hair_color": "#1b1a22",
		"hair_scale": 0.92,
		"body_bulk": 0.98,
		"limb_scale_bias": 0.0,
		"outfit_type": "long_coat",
		"hat": true, # spotted fur dome + ear geometry
		"coat": true,
		"cape": false,
		"weapon": "katana", # nodachi length — rig builder scales reach ~1.25
		"sword_sheath": true,
		"cigar": false,
		"tattoo": true, # hands (DEATH fingers) + chest
		"arm_wrap": false,
		"scar": false,
		"aura_color": "#8fe8ff",
		"eye_color": "#d9e6f2",
		"accent_color": "#f2c14e",
	})


static func get_style(id: String) -> Dictionary:
	match id:
		"luffy": return luffy()
		"zoro": return zoro()
		"sanji": return sanji()
		"shanks": return shanks()
		"law": return law()
	push_warning("OnePieceStyle: unknown fighter id '%s'" % id)
	return luffy()


## Form appearance override. `form_index` follows each fighter's forms array
## order in the TS spec (0-based). Returns delta keys the rig builder applies
## on top of the base style; empty Dictionary means "use base style".
static func form_override(id: String, form_index: int) -> Dictionary:
	match id:
		"luffy":
			match form_index:
				0: # Gear 2 — steam tint, flushed skin
					return {"aura_color": "#ff4d4d", "skin": "#c4705a",
						"skin_shadow": "#7a3a2c", "limb_scale_bias": 0.06}
				1: # Gear 3 — inflated limb proportions
					return {"aura_color": "#ff7a1a", "limb_scale_bias": 0.3,
						"body_bulk": 1.2, "hair_scale": 1.0}
				2: # Gear 4 Boundman — muscle bulk up, compressed steam
					return {"aura_color": "#e23b32", "body_bulk": 1.34,
						"limb_scale_bias": 0.22, "skin": "#8a4a34"}
				3: # Gear 5 — white hair, white cartoon aura
					return {"hair_color": "#f7f2e8", "aura_color": "#f7f2e8",
						"eye_color": "#ff4a3d", "limb_scale_bias": 0.16,
						"body_bulk": 1.04}
				_: return {}
		"zoro":
			if form_index == 0: # Asura — spectral extra blade silhouettes
				return {"aura_color": "#b8ffd9", "eye_color": "#eafff2",
					"spectral_blades": 3, "limb_scale_bias": 0.05}
			return {}
		"sanji":
			if form_index == 0: # Diable Jambe — flame leg tint
				return {"aura_color": "#ff6a1a", "leg_tint": "#ff9a3d",
					"leg_emissive": 0.85, "limb_scale_bias": -0.12}
			return {}
		"shanks":
			if form_index == 0: # Conqueror's haki — dark aura
				return {"aura_color": "#7a1020", "eye_color": "#ff5a5a",
					"cape_billow": 1.4}
			return {}
		"law":
			if form_index == 0: # Awakening — blue ROOM aura, katakana rings
				return {"aura_color": "#b388ff", "eye_color": "#a8d8ff",
					"room_aura": true}
			return {}
	return {}


# ---------------------------------------------------------------------------
# Local fallbacks (universe_style.gd absent at edit time — see header note)
# ---------------------------------------------------------------------------

static func _base(id: String, params: Dictionary) -> Dictionary:
	var pal: Dictionary = _PALETTE_FALLBACK.get(id, _PALETTE_FALLBACK["luffy"])
	var out := {
		"skin": pal["skin"], "skin_shadow": pal["skin_shadow"],
		"primary": pal["primary"], "secondary": pal["secondary"],
		"trim": pal["trim"], "boots": pal["boots"],
		"weapon_metal": pal["weapon_metal"],
	}
	out.merge(params, true)
	return out
