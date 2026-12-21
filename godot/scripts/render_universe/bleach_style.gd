class_name BleachStyle
extends RefCounted
## Bleach universe stickman style — geometry-parameter spec + procedural
## SurfaceTool meshes for ichigo, aizen, kenpachi, byakuya, yamamoto.
##
## Port of the universe style layer for the Bleach roster (fan prototype:
## names only, all geometry original/procedural). Returns a flat typed
## parameter Dictionary that the rig builder consumes; meshes are built
## with SurfaceTool only, seeded from Rng (xorshift) — never random.
##
## Silhouette-first: every fighter reads as an anime-stickman silhouette
## (spikes, haori, oversized cleaver, long ribbon scarf) before any detail.

const UNIVERSE_STYLE_PATH := "res://scripts/render_universe/universe_style.gd"

## Head-local unit scale (stickman head radius). Weapon meshes are grip-local.
const HEAD_R := 0.16

## Required parameter keys every consumer may rely on.
const PARAM_KEYS := [
	"hair_type", "hair_color", "hair_scale", "body_bulk", "outfit_type",
	"coat", "coat_color", "shihakusho", "scarf", "scarf_color",
	"weapon", "weapon_wrap", "bandages", "mask_fragment", "captain_haori",
	"cape", "aura_color", "eye_color", "accent_color",
]


## ------------------------------------------------------------------
## Parameter tables (base look + form deltas). Values mirror
## godot/data/fighters/<id>.json `style` and `forms[].appearance`.
## ------------------------------------------------------------------

const BASE := {
	"ichigo": {
		"hair_type": "spiky", "hair_color": "f28c28", "hair_scale": 1.15,
		"body_bulk": 1.0, "outfit_type": "shihakusho",
		"coat": false, "coat_color": "16121c", "shihakusho": true,
		"scarf": false, "scarf_color": "ece7db",
		"weapon": "zangetsu", "weapon_variant": "cleaver", "weapon_wrap": true,
		"bandages": false, "mask_fragment": false, "captain_haori": false, "cape": false,
		"aura_color": "7fb4ff", "eye_color": "e8a34a", "accent_color": "e8772e",
	},
	"aizen": {
		"hair_type": "swept", "hair_color": "4a3022", "hair_scale": 1.0,
		"body_bulk": 1.0, "outfit_type": "captain",
		"coat": false, "coat_color": "ece7db", "shihakusho": true,
		"scarf": false, "scarf_color": "ece7db",
		"weapon": "katana", "weapon_variant": "standard", "weapon_wrap": false,
		"bandages": false, "mask_fragment": false, "captain_haori": true, "cape": false,
		"aura_color": "9fb4dd", "eye_color": "6b4a2f", "accent_color": "7a5cff",
		"glasses": true, "hogyoku_glint": true,
	},
	"kenpachi": {
		"hair_type": "wild", "hair_color": "0e0c12", "hair_scale": 1.6,
		"body_bulk": 1.18, "outfit_type": "captain",
		"coat": false, "coat_color": "e6e0d2", "shihakusho": true,
		"scarf": false, "scarf_color": "e6e0d2",
		"weapon": "nodachi", "weapon_variant": "jagged", "weapon_wrap": true,
		"bandages": true, "mask_fragment": false, "captain_haori": true, "cape": false,
		"aura_color": "e8b84a", "eye_color": "f2c14e", "accent_color": "b03a3a",
		"eyepatch": true, "scar": true, "hair_bells": 3,
	},
	"byakuya": {
		"hair_type": "long", "hair_color": "0e0c14", "hair_scale": 1.3,
		"body_bulk": 0.95, "outfit_type": "captain",
		"coat": false, "coat_color": "ece7db", "shihakusho": true,
		"scarf": true, "scarf_color": "ece7db",
		"weapon": "katana", "weapon_variant": "standard", "weapon_wrap": true,
		"bandages": false, "mask_fragment": false, "captain_haori": true, "cape": false,
		"aura_color": "ffb7d0", "eye_color": "9fb2d8", "accent_color": "d98aa6",
		"kenseikan": 5, "scarf_length": 1.6, "scarf_segments": 7,
	},
	"yamamoto": {
		"hair_type": "bald_beard", "hair_color": "e3ddd0", "hair_scale": 1.0,
		"body_bulk": 1.04, "outfit_type": "captain",
		"coat": false, "coat_color": "e6e0d2", "shihakusho": true,
		"scarf": false, "scarf_color": "e6e0d2",
		"weapon": "staff", "weapon_variant": "standard", "weapon_wrap": true,
		"bandages": false, "mask_fragment": false, "captain_haori": true, "cape": false,
		"aura_color": "ffb347", "eye_color": "ffb347", "accent_color": "c0392b",
		"beard_color": "e3ddd0", "beard_length": 1.4,
	},
}

## Form deltas. Only overrides are listed; everything else inherits BASE.
const FORMS := {
	"ichigo": {
		"Shikai": {"aura_color": "5b9dff", "eye_color": "e8a34a", "accent_color": "cfe8ff"},
		"Bankai": {"coat": true, "coat_color": "16121c", "weapon_variant": "thin",
			"aura_color": "c62f3a", "eye_color": "f0c060", "accent_color": "16121c",
			"hair_scale": 1.25, "bandages": true},
		"Hollow Mask": {"mask_fragment": true, "aura_color": "e03a2f",
			"eye_color": "ffe24a", "accent_color": "241a24"},
		"Full Hollow": {"mask_fragment": true, "horns": 2, "hair_color": "ece5d4",
			"aura_color": "c22525", "eye_color": "ffd23f", "accent_color": "08070c"},
		"True Bankai": {"coat": true, "coat_color": "16121c", "weapon_variant": "thin",
			"aura_color": "ff3b30", "eye_color": "ffd76a", "accent_color": "63b6ff"},
		"Horn of Salvation": {"mask_fragment": true, "horns": 2,
			"coat": true, "coat_color": "16121c", "weapon_variant": "thin",
			"aura_color": "ff6a2a", "eye_color": "ffe24a", "accent_color": "2f4dff"},
	},
	"aizen": {
		"Captain": {"aura_color": "9fb4dd", "eye_color": "6b4a2f", "accent_color": "f0e9db"},
		"Hogyoku Fusion": {"cape": true, "coat_color": "f4eaff", "hogyoku_glint": true,
			"wings": 2, "aura_color": "b07cff", "eye_color": "b07cff", "accent_color": "f4eaff"},
		"Butterfly": {"cape": true, "coat_color": "fbf4ff", "hogyoku_glint": true,
			"wings": 4, "hair_scale": 1.4, "aura_color": "d0a6ff",
			"eye_color": "c9a2ff", "accent_color": "fbf4ff"},
	},
	"kenpachi": {
		"Eyepatch Removed": {"eyepatch": false, "aura_color": "f2c14e",
			"eye_color": "f2c14e", "accent_color": "b03a3a"},
		"Shikai": {"aura_color": "e04a3a", "eye_color": "f2c14e", "accent_color": "f2c14e"},
		"Bankai": {"aura_color": "c21f2a", "eye_color": "ff4a3a", "accent_color": "120c0c"},
	},
	"byakuya": {
		"Shikai": {"aura_color": "ff9ec4", "eye_color": "9fb2d8", "accent_color": "ffe8f1",
			"petals": 6},
		"Bankai": {"aura_color": "ff6f9e", "eye_color": "b9a7d8", "accent_color": "e8ddf2",
			"petals": 10, "petal_rows": 2},
		"Senkei": {"cape": true, "coat_color": "f8ecff", "petals": 0, "blade_rows": 4,
			"aura_color": "ff4f86", "eye_color": "ff9ec4", "accent_color": "f8ecff"},
	},
	"yamamoto": {
		"Shikai": {"aura_color": "ff7a1a", "eye_color": "ffb347", "accent_color": "ffd166"},
		"Bankai": {"flame_skeleton": true, "flame_tint": "b3201f", "aura_color": "b3201f",
			"eye_color": "ff5a2a", "accent_color": "ff9d3d"},
	},
}


## ------------------------------------------------------------------
## Public parameter API
## ------------------------------------------------------------------

## Geometry-parameter dictionary for a fighter (optionally in a named form).
## All keys in PARAM_KEYS are always present; form-only extras (anchors, horns,
## glasses, petals...) default to inert values. Merges W29's universe_style.gd
## defensively when it exists (W29 owns that file — Bleach values win here).
static func params(fighter_id: String, form: String = "") -> Dictionary:
	var p := _base_params(fighter_id)
	if FORMS.has(fighter_id):
		var deltas: Dictionary = FORMS[fighter_id].get(form, {})
		for key: String in deltas:
			p[key] = deltas[key]
	return p


static func _base_params(fighter_id: String) -> Dictionary:
	var p := {}
	if BASE.has(fighter_id):
		p = BASE[fighter_id].duplicate(true)
	else:
		# Unknown Bleach id: neutral shihakusho silhouette, still valid keys.
		p = BASE["ichigo"].duplicate(true)
		p["hair_type"] = "spiky"
		p["weapon"] = "katana"
		p["captain_haori"] = false
	# Defensive merge with the shared universe style module (W29). It may not
	# exist yet; if it does, only keys we lack are adopted — our table wins.
	var universe_script: Variant = load(UNIVERSE_STYLE_PATH)
	if universe_script is GDScript and (universe_script as GDScript).has_method("fighter_style"):
		var shared: Variant = (universe_script as GDScript).call("fighter_style", fighter_id)
		if shared is Dictionary:
			for key: String in shared:
				if not p.has(key):
					p[key] = shared[key]
	# Guarantee every required key exists with a typed default.
	var defaults := {
		"hair_type": "spiky", "hair_color": "1a1620", "hair_scale": 1.0,
		"body_bulk": 1.0, "outfit_type": "shihakusho", "coat": false,
		"coat_color": "16121c", "shihakusho": true, "scarf": false,
		"scarf_color": "ece7db", "weapon": "katana", "weapon_variant": "standard",
		"weapon_wrap": false, "bandages": false, "mask_fragment": false,
		"captain_haori": false, "cape": false, "aura_color": "7fb4ff",
		"eye_color": "e8a34a", "accent_color": "e8772e",
	}
	for key: String in defaults:
		if not p.has(key):
			p[key] = defaults[key]
	# Inert defaults for form-only anchor keys.
	var inert := {
		"glasses": false, "eyepatch": false, "scar": false, "hogyoku_glint": false,
		"hairs": 0, "hair_bells": 0, "kenseikan": 0, "beard_color": "e3ddd0",
		"beard_length": 0.0, "scarf_length": 0.0, "scarf_segments": 0,
		"petals": 0, "petal_rows": 1, "blade_rows": 0, "wings": 0,
		"horns": 0, "flame_skeleton": false, "flame_tint": "",
	}
	for key: String in inert:
		if not p.has(key):
			p[key] = inert[key]
	return p


## Deterministic RNG for this fighter + form's geometry jitter.
static func style_rng(fighter_id: String, form: String = "") -> Rng:
	return Rng.new(Rng.hash_text("bleach:%s:%s" % [fighter_id, form]))


## ------------------------------------------------------------------
## Procedural geometry (SurfaceTool only)
## ------------------------------------------------------------------

## Build all style meshes for a parameter dict.
## Returns {"hair": ArrayMesh, "weapon": ArrayMesh, "accessories": ArrayMesh,
## "scarf": ArrayMesh}. Empty meshes are omitted when a param is off.
static func build_style_meshes(p: Dictionary, form: String = "") -> Dictionary:
	var out := {}
	var hair := build_hair(p, form)
	if hair.get_surface_count() > 0:
		out["hair"] = hair
	var weapon := build_weapon(p, form)
	if weapon.get_surface_count() > 0:
		out["weapon"] = weapon
	var acc := build_accessories(p, form)
	if acc.get_surface_count() > 0:
		out["accessories"] = acc
	var scarf := build_scarf(p, form)
	if scarf.get_surface_count() > 0:
		out["scarf"] = scarf
	return out


## Hair: spiky / wild spikes, swept plates, long strands with kenseikan clips,
## bald scalp + long chain beard. Head-local (origin = head center).
static func build_hair(p: Dictionary, form: String = "") -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var col := Color(String(p["hair_color"]))
	var rng := style_rng(_uid(p), form)
	var scale_f: float = float(p["hair_scale"])
	match String(p["hair_type"]):
		"spiky":
			for i in 9:
				var a := TAU * float(i) / 9.0 + rng.range(-0.15, 0.15)
				var dir := Vector3(cos(a) * 0.7, 1.0 + rng.range(0.0, 0.5), sin(a) * 0.7).normalized()
				_spike(st, Vector3(cos(a), 0.55, sin(a)) * HEAD_R * 0.8, dir,
					0.28 * scale_f * rng.range(0.8, 1.2), HEAD_R * 0.22, col)
		"wild":
			for i in 13:
				var a := TAU * float(i) / 13.0 + rng.range(-0.3, 0.3)
				var dir := Vector3(cos(a) * rng.range(0.5, 1.3),
					rng.range(0.6, 1.8), sin(a) * rng.range(0.5, 1.3)).normalized()
				_spike(st, Vector3(cos(a), 0.5, sin(a)) * HEAD_R * 0.85, dir,
					0.55 * scale_f * rng.range(0.7, 1.3), HEAD_R * 0.26, col)
		"swept":
			for i in 4:
				var a := TAU * float(i) / 4.0 + 0.4
				var base := Vector3(cos(a), 0.45, sin(a)) * HEAD_R * 0.9
				_spike(st, base, (base + Vector3(0.0, 0.9, -0.55)).normalized(),
					0.34 * scale_f, HEAD_R * 0.3, col)
		"long":
			for i in 7:
				var a := TAU * float(i) / 7.0
				var root := Vector3(cos(a) * 0.9, 0.35, sin(a) * 0.9) * HEAD_R
				var drop := Vector3(rng.range(-0.15, 0.15), -1.5 * scale_f, rng.range(-0.3, -0.1))
				_tube(st, root, root + drop, HEAD_R * 0.16, col, 5)
			# Kenseikan: white ring clips on the left side strands.
			var clip_col := Color("ece7db")
			for i in int(p.get("kenseikan", 0)):
				var a2 := -0.6 - float(i) * 0.35
				var pos := Vector3(cos(a2) * 1.05, 0.3 - float(i) * 0.18, sin(a2) * 1.05) * HEAD_R
				_ring(st, pos, HEAD_R * 0.3, HEAD_R * 0.1, clip_col, 8)
		"bald_beard":
			# No scalp mesh (bald); long beard = descending tapered chain.
			var bcol := Color(String(p["beard_color"]))
			var segs := 6
			var cur := Vector3(0.0, -0.35, HEAD_R * 0.85)
			var len_total: float = 0.9 * maxf(float(p.get("beard_length", 1.0)), 0.4)
			for i in segs:
				var t := float(i) / float(segs)
				var nxt := cur + Vector3(rng.range(-0.02, 0.02), -len_total / segs, 0.03 + t * 0.05)
				_tube(st, cur, nxt, HEAD_R * (0.28 - 0.2 * t), bcol, 6)
				cur = nxt
	var mesh := ArrayMesh.new()
	st.commit(mesh)
	return mesh


## Weapon: grip-local, +X along the blade. zangetsu cleaver/thin blade,
## katana, jagged nodachi, wrapped staff. Flame skeleton tint recolors the staff.
static func build_weapon(p: Dictionary, form: String = "") -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var accent := Color(String(p["accent_color"]))
	var steel := Color("c9ccd6")
	var dark := Color("16121c")
	var wrap_col := Color("d8d2c4")
	var rng := style_rng(_uid(p) + "_w", form)
	match String(p["weapon"]):
		"zangetsu":
			if String(p.get("weapon_variant", "cleaver")) == "thin":
				# Bankai Zangetsu: long slender black blade, small crossguard.
				_tube(st, Vector3.ZERO, Vector3(0.22, 0, 0), 0.028, dark, 6)
				_box(st, Vector3(0.24, 0, 0), Vector3(0.04, 0.16, 0.05), dark)
				_blade(st, Vector3(0.26, 0, 0), 1.25, 0.035, 0.012, Color("101018"))
			else:
				# Shikai cleaver: wide slab blade with angled tip and notched spine.
				_tube(st, Vector3(-0.12, 0, 0), Vector3(0.18, 0, 0), 0.035, wrap_col, 6)
				var blade := Color("20242e")
				var tip := Vector3(1.45, 0.0, 0.0)
				var back := Vector3(0.16, 0.0, 0.0)
				var top_w := 0.17
				var bot_w := -0.24
				_prism(st, back, tip + Vector3(-0.14, top_w, 0), tip, back + Vector3(0, bot_w, 0), 0.05, blade)
				for i in 3: # ragged spine notches
					var x := 0.35 + float(i) * 0.32 + rng.range(-0.03, 0.03)
					_spike(st, Vector3(x, top_w * 0.9, 0), Vector3(0.35, 0.75, 0), 0.09, 0.035, blade)
		"katana":
			_tube(st, Vector3(-0.14, 0, 0), Vector3(0.06, 0, 0), 0.022, wrap_col if bool(p["weapon_wrap"]) else dark, 6)
			_ring(st, Vector3(0.07, 0, 0), 0.05, 0.012, dark, 8)
			_blade(st, Vector3(0.08, 0, 0), 0.95, 0.03, 0.008, steel)
			if int(p.get("blade_rows", 0)) > 0:
				# Senkei blade rows: floating steel plates behind each shoulder.
				for r in int(p["blade_rows"]):
					for s_i in 2:
						var side := 1.0 if s_i == 0 else -1.0
						var origin := Vector3(-0.1 - float(r) * 0.12, 0.1 + float(r) * 0.16, side * (0.18 + float(r) * 0.07))
						_blade(st, origin, 0.7 - float(r) * 0.08, 0.025, 0.008, steel)
		"nodachi":
			# Nozarashi: long jagged cleaver-nodachi with warped edge.
			_tube(st, Vector3(-0.16, 0, 0), Vector3(0.14, 0, 0), 0.032, wrap_col, 6)
			var blade := Color("b9bec9")
			var segs := 5
			var x := 0.14
			for i in segs:
				var nx := x + 0.28 + rng.range(-0.02, 0.02)
				var y_top := 0.06 + 0.05 * float(i % 2)
				_prism(st, Vector3(x, -0.05, 0), Vector3(nx, y_top, 0), Vector3(nx, -0.07, 0),
					Vector3(x, -0.08, 0), 0.045, blade)
				x = nx
			_spike(st, Vector3(x, 0.0, 0), Vector3(0.9, 0.35, 0), 0.22, 0.05, blade)
		"staff":
			var staff_col := Color(String(p["flame_tint"])) if bool(p.get("flame_skeleton", false)) and String(p.get("flame_tint", "")) != "" else Color("3a2a1c")
			_tube(st, Vector3(-0.85, 0, 0), Vector3(0.85, 0, 0), 0.024, staff_col, 6)
			# Wrapped grip + charred end rings.
			_tube(st, Vector3(-0.08, 0, 0), Vector3(0.12, 0, 0), 0.03, wrap_col, 6)
			if bool(p.get("flame_skeleton", false)):
				# Flame skeleton: Ember spikes along the top of the shaft.
				for i in 6:
					var fx := -0.7 + float(i) * 0.28
					_spike(st, Vector3(fx, 0.03, 0), Vector3(0.2, 1.0, 0).normalized(),
						0.16 + rng.range(0.0, 0.1), 0.02, accent)
	var mesh := ArrayMesh.new()
	st.commit(mesh)
	return mesh


## Accessories: glasses, eyepatch, scar, hair bells, hogyoku glint, mask
## fragment + horns, wing/petal particle anchors. Head/chest-local.
static func build_accessories(p: Dictionary, form: String = "") -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var accent := Color(String(p["accent_color"]))
	var bone := Color("ece5d4")
	if bool(p.get("glasses", false)):
		var frame := Color("2a2622")
		_ring(st, Vector3(0.055, 0.08, HEAD_R * 0.92), 0.05, 0.006, frame, 10)
		_ring(st, Vector3(-0.055, 0.08, HEAD_R * 0.92), 0.05, 0.006, frame, 10)
		_tube(st, Vector3(-0.05, 0.08, HEAD_R * 0.95), Vector3(0.05, 0.08, HEAD_R * 0.95), 0.004, frame, 4)
	if bool(p.get("eyepatch", false)):
		_quad(st, Vector3(0.02, 0.1, HEAD_R * 0.95), Vector3(0.12, 0.02, HEAD_R * 0.95),
			Vector3(0.12, -0.06, HEAD_R * 0.95), Vector3(0.02, -0.02, HEAD_R * 0.95), Color("141018"))
	if bool(p.get("scar", false)):
		var scar := Color("b03a3a")
		_quad(st, Vector3(-0.02, -0.12, HEAD_R * 0.98), Vector3(0.01, -0.04, HEAD_R * 0.98),
			Vector3(0.02, -0.13, HEAD_R * 0.98), Vector3(0.0, -0.02, HEAD_R * 0.98), scar)
	for i in int(p.get("hair_bells", 0)):
		var a := -0.9 + float(i) * 0.5
		_gem(st, Vector3(cos(a), -0.1 - float(i) * 0.12, sin(a)) * HEAD_R * 1.05, 0.018, accent)
	if bool(p.get("hogyoku_glint", false)):
		_gem(st, Vector3(0.0, 0.12, 0.09), 0.035, Color("b07cff"))
	if bool(p.get("mask_fragment", false)):
		# White jaw/cheek plate fragment over the left half of the face.
		var mask_col := Color("ece5d4")
		_quad(st, Vector3(-HEAD_R * 0.95, 0.12, HEAD_R * 0.5), Vector3(-HEAD_R * 0.2, 0.16, HEAD_R * 0.95),
			Vector3(-HEAD_R * 0.25, -0.25, HEAD_R * 0.95), Vector3(-HEAD_R * 0.95, -0.2, HEAD_R * 0.45), mask_col)
		# Red stripe detail.
		_quad(st, Vector3(-HEAD_R * 0.9, -0.05, HEAD_R * 0.86), Vector3(-HEAD_R * 0.3, -0.03, HEAD_R * 0.97),
			Vector3(-HEAD_R * 0.3, -0.08, HEAD_R * 0.97), Vector3(-HEAD_R * 0.9, -0.1, HEAD_R * 0.85), Color("c22525"))
	for i in int(p.get("horns", 0)):
		var side := 1.0 if i % 2 == 0 else -1.0
		var root := Vector3(side * HEAD_R * 0.6, 0.75, 0.1)
		_spike(st, root, (root + Vector3(side * 0.5, 1.2, 0.15)).normalized(), 0.3, HEAD_R * 0.22, bone)
	for i in int(p.get("wings", 0)):
		# Wing anchors: thin membrane planes the VFX layer tracks; two per pair.
		var pair := float(i) * 0.5
		for s_i in 2:
			var side2 := 1.0 if s_i == 0 else -1.0
			var wroot := Vector3(side2 * 0.12, 0.25 + pair * 0.3, -0.1)
			var wtip := Vector3(side2 * (0.55 + pair * 0.2), 0.45 + pair * 0.35, -0.3 - pair * 0.2)
			_wing_plane(st, wroot, wtip, Color(Color(String(p["aura_color"])), 0.55))
	var petal_rng := style_rng(_uid(p) + "_petal", form)
	for i in int(p.get("petals", 0)):
		# Senbonzakura petal particle anchors: small pink diamonds at seeded
		# orbit positions; the VFX layer samples these per tick.
		var a := TAU * float(i) / 8.0 + petal_rng.range(-0.2, 0.2)
		var r := 0.5 + petal_rng.range(0.0, 0.5)
		var row := float(i % int(p.get("petal_rows", 1)))
		_gem(st, Vector3(cos(a) * r, 0.6 + float(row) * 0.35 + petal_rng.range(-0.05, 0.05), sin(a) * r * 0.6),
			0.02, Color("ff9ec4"))
	var mesh := ArrayMesh.new()
	st.commit(mesh)
	return mesh


## Scarf ribbon (Byakuya): neck-local, hanging down -Y with a slight -Z drift.
## Segments are separate quads so the animator can lag each one from the
## `scarf_1..scarf_N` secondary-motion anchors (rig contract hair/sash bones).
static func build_scarf(p: Dictionary, form: String = "") -> ArrayMesh:
	if not bool(p.get("scarf", false)):
		return ArrayMesh.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var col := Color(String(p["scarf_color"]))
	var rng := style_rng(_uid(p) + "_scarf", form)
	var segs: int = maxi(1, int(p.get("scarf_segments", 7)))
	var length: float = maxf(0.4, float(p.get("scarf_length", 1.2)))
	var width := 0.09
	var cur := Vector3(0.0, HEAD_R * 0.4, 0.05)
	for i in segs:
		var t := float(i) / float(segs)
		var nxt := cur + Vector3(rng.range(-0.02, 0.02), -length / float(segs), -0.02 - t * 0.04)
		var half := width * (1.0 - t * 0.35) * 0.5
		_quad(st, cur + Vector3(-half, 0, 0), cur + Vector3(half, 0, 0),
			nxt + Vector3(half, 0, 0), nxt + Vector3(-half, 0, 0), col)
		cur = nxt
	var mesh := ArrayMesh.new()
	st.commit(mesh)
	return mesh


## Secondary-motion anchor path for the scarf (world-local offsets from the
## neck bone) — the animator maps these onto `sash_1..sash_2`/hair bones.
static func scarf_anchor_points(p: Dictionary) -> PackedVector3Array:
	var segs: int = maxi(1, int(p.get("scarf_segments", 7)))
	var length: float = maxf(0.4, float(p.get("scarf_length", 1.2)))
	var pts := PackedVector3Array()
	for i in segs:
		var t := float(i) / float(segs)
		pts.append(Vector3(0.0, -length * t, 0.05 - t * 0.1))
	return pts


## ------------------------------------------------------------------
## SurfaceTool primitive helpers (all deterministic, flat vertex colors)
## ------------------------------------------------------------------

static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() > 0.0000001:
		n = n.normalized()
	st.set_normal(n)
	st.add_vertex(a)
	st.set_normal(n)
	st.add_vertex(b)
	st.set_normal(n)
	st.add_vertex(c)


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	_tri(st, a, b, c, col)
	_tri(st, a, c, d, col)


## Extruded prism between two coplanar edge loops (flat blade slab).
static func _prism(st: SurfaceTool, a0: Vector3, b0: Vector3, b1: Vector3, a1: Vector3, depth: float, col: Color) -> void:
	var off := Vector3(0, 0, depth)
	_quad(st, a0, b0, b1, a1, col)
	_quad(st, a1, b1, b1 + off, a1 + off, col)
	_quad(st, a0, a1, a1 + off, a0 + off, col)
	_quad(st, a0 + off, a1 + off, b1 + off, b0 + off, col)
	_quad(st, a0, a0 + off, b1 + off, b1, col)


static func _box(st: SurfaceTool, center: Vector3, half: Vector3, col: Color) -> void:
	var x := half.x
	var y := half.y
	var z := half.z
	var v := [
		center + Vector3(-x, -y, -z), center + Vector3(x, -y, -z),
		center + Vector3(x, y, -z), center + Vector3(-x, y, -z),
		center + Vector3(-x, -y, z), center + Vector3(x, -y, z),
		center + Vector3(x, y, z), center + Vector3(-x, y, z),
	]
	_quad(st, v[0], v[1], v[2], v[3], col)
	_quad(st, v[5], v[4], v[7], v[6], col)
	_quad(st, v[4], v[0], v[3], v[7], col)
	_quad(st, v[1], v[5], v[6], v[2], col)
	_quad(st, v[4], v[5], v[1], v[0], col)
	_quad(st, v[3], v[2], v[6], v[7], col)


## Tapered 4-sided spike (hair strand, horn, jagged tooth).
static func _spike(st: SurfaceTool, base: Vector3, dir: Vector3, length: float, width: float, col: Color) -> void:
	var d := dir.normalized()
	var tip := base + d * length
	var up := Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT
	var side := d.cross(up).normalized() * width
	var fwd := d.cross(side).normalized() * width
	_spike_loop(st, base, tip, side, fwd, col)


static func _spike_loop(st: SurfaceTool, base: Vector3, tip: Vector3, side: Vector3, fwd: Vector3, col: Color) -> void:
	_tri(st, base + side, base + fwd, tip, col)
	_tri(st, base + fwd, base - side, tip, col)
	_tri(st, base - side, base - fwd, tip, col)
	_tri(st, base - fwd, base + side, tip, col)


## N-gon tube segment between two points (grips, strands, staff, rings).
static func _tube(st: SurfaceTool, from: Vector3, to: Vector3, radius: float, col: Color, sides: int) -> void:
	var axis := (to - from)
	if axis.length_squared() < 0.0000001:
		return
	var delta := to - from
	axis = delta.normalized()
	var up := Vector3.UP if absf(axis.y) < 0.9 else Vector3.RIGHT
	var side := axis.cross(up).normalized()
	var fwd := axis.cross(side).normalized()
	for i in sides:
		var a0 := TAU * float(i) / float(sides)
		var a1 := TAU * (float(i) + 1.0) / float(sides)
		var base0 := from + (side * cos(a0) + fwd * sin(a0)) * radius
		var base1 := from + (side * cos(a1) + fwd * sin(a1)) * radius
		_quad(st, base0, base1, base1 + delta, base0 + delta, col)


## Thin flat ring (glasses rims, kenseikan clips, katana guard).
static func _ring(st: SurfaceTool, center: Vector3, radius: float, thickness: float, col: Color, sides: int) -> void:
	var prev_o := Vector3(radius, 0, 0)
	for i in sides:
		var a := TAU * (float(i) + 1.0) / float(sides)
		var nxt := Vector3(cos(a) * radius, 0, sin(a) * radius)
		_quad(st, center + prev_o, center + nxt, center + nxt + Vector3(0, thickness, 0),
			center + prev_o + Vector3(0, thickness, 0), col)
		_quad(st, center + prev_o + Vector3(0, thickness, 0), center + nxt + Vector3(0, thickness, 0),
			center + nxt * (radius - thickness * 2.0) / radius, center + prev_o * (radius - thickness * 2.0) / radius, col)
		prev_o = nxt


## Blade: flat tapered quad prism — thin katana/senkei plate/wing-plane base.
static func _blade(st: SurfaceTool, root: Vector3, length: float, width: float, depth: float, col: Color) -> void:
	if length <= 0.0:
		return
	var tip := root + Vector3(length, 0, 0)
	_prism(st, root + Vector3(0, width, 0), tip, tip + Vector3(0, -width * 2.0, 0),
		root + Vector3(0, -width, 0), depth, col)


## Wing membrane plane (hogyoku form wing anchors) — thin translucent quad.
static func _wing_plane(st: SurfaceTool, root: Vector3, tip: Vector3, col: Color) -> void:
	var perp := Vector3(0, 0, 1) * 0.012
	_quad(st, root, tip, tip + perp, root + perp, col)


## Octahedral gem (hair bells, hogyoku glint, petal anchor points).
static func _gem(st: SurfaceTool, center: Vector3, radius: float, col: Color) -> void:
	var top := center + Vector3(0, radius, 0)
	var bot := center - Vector3(0, radius, 0)
	var p := [center + Vector3(radius, 0, 0), center + Vector3(0, 0, radius),
		center + Vector3(-radius, 0, 0), center + Vector3(0, 0, -radius)]
	for i in 4:
		_tri(st, top, p[i], p[(i + 1) % 4], col)
		_tri(st, bot, p[(i + 1) % 4], p[i], col)


static func _uid(p: Dictionary) -> String:
	return "bleach_" + String(p.get("hair_type", "?")) + "_" + String(p.get("weapon", "?"))
