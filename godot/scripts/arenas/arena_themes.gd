class_name ArenaThemes
extends RefCounted
## Universe theme dressing builders — port of src/arenas/themes/builders/*.ts
## (dragonball, onepiece, naruto, jojo, bleach) for the Godot 4.8 rebuild.
##
## build_theme() returns ONE "arena-theme-layer" node holding 5-9
## merged-by-material background props plus the animated MultiMesh fields
## (debris, leaves, pennants, panels, motes...). Everything is procedural
## (ArenaMeshUtil primitives + painted ImageTextures): no external assets,
## no network, no editor-import pass.
##
## PRESENTATION ONLY: the layer's update(dt, elapsed) runs on the render
## clock (never sim ticks) and never writes combat state. All placement
## randomness comes from the caller's seeded Rng stream — same seed, same
## dressing. StageManager owns capture/restore of the platform sky + fog;
## the ATMOSPHERES table below is that data (themes/types.ts).

const U := preload("res://scripts/arenas/arena_mesh_util.gd")

const THEME_IDS: Array[String] = ["dragonball", "onepiece", "naruto", "jojo", "bleach"]

## Port of themes/types.ts THEME_ATMOSPHERES. "sky" retints the platform's
## ProceduralSkyMaterial (top/mid/horizon), "fog" drives Environment depth
## fog, "lights" are the extra theme lights (energy for omnis is pre-scaled
## from three.js candela units). Point light energies here = TS intensity/60.
const ATMOSPHERES := {
	"dragonball": {
		"fog": {"color": "#4b2731", "near": 42.0, "far": 140.0},
		"sky": {"top": "#241433", "mid": "#6b2f42", "horizon": "#ffb35c", "sun": "#ffe6b0", "sun_dir": [-0.2, 0.16, -1.0]},
		"lights": [
			{"kind": "directional", "color": "#ff8a3c", "energy": 1.15, "position": [10.0, 14.0, -12.0]},
			{"kind": "point", "color": "#ffb45e", "energy": 1.8, "position": [0.0, 8.0, -22.0], "distance": 55.0},
		],
		"accent": "#ff9a2e",
	},
	"onepiece": {
		"fog": {"color": "#b9d9df", "near": 55.0, "far": 175.0},
		"sky": {"top": "#1f5c94", "mid": "#74bdd8", "horizon": "#ffdf9f", "sun": "#fff2c4", "sun_dir": [-0.3, 0.22, -1.0]},
		"lights": [
			{"kind": "directional", "color": "#ffd17a", "energy": 1.25, "position": [-12.0, 10.0, -8.0]},
			{"kind": "point", "color": "#ffe0a0", "energy": 1.5, "position": [20.0, 6.0, -30.0], "distance": 60.0},
		],
		"accent": "#e23b32",
	},
	"naruto": {
		"fog": {"color": "#33525f", "near": 38.0, "far": 125.0},
		"sky": {"top": "#152e3c", "mid": "#467d8b", "horizon": "#e7905d", "sun": "#ffc27a", "sun_dir": [0.3, 0.1, -1.0]},
		"lights": [
			{"kind": "directional", "color": "#7cc9e6", "energy": 0.95, "position": [-8.0, 10.0, -14.0]},
			{"kind": "point", "color": "#ffb066", "energy": 1.35, "position": [0.0, 4.0, -18.0], "distance": 55.0},
		],
		"accent": "#6f8cff",
	},
	"jojo": {
		"fog": {"color": "#34203f", "near": 38.0, "far": 118.0},
		"sky": {"top": "#120b2b", "mid": "#5f2168", "horizon": "#ff7e9e", "sun": "#ffe0ea", "sun_dir": [-0.35, 0.28, -1.0]},
		"lights": [
			{"kind": "point", "color": "#ff3f9e", "energy": 2.0, "position": [-14.0, 6.0, -10.0], "distance": 45.0},
			{"kind": "point", "color": "#ffca6b", "energy": 1.4, "position": [14.0, 4.0, 6.0], "distance": 40.0},
			{"kind": "directional", "color": "#7a5cff", "energy": 0.7, "position": [-8.0, 10.0, -12.0]},
		],
		"accent": "#a874e8",
	},
	"bleach": {
		"fog": {"color": "#1c2b3e", "near": 40.0, "far": 135.0},
		"sky": {"top": "#070e1b", "mid": "#203a58", "horizon": "#9ab7ce", "sun": "#e8f2ff", "sun_dir": [-0.45, 0.32, -1.0]},
		"lights": [
			{"kind": "directional", "color": "#a8c8ff", "energy": 1.35, "position": [-14.0, 18.0, -10.0]},
			{"kind": "point", "color": "#cfe4ff", "energy": 1.2, "position": [0.0, 9.0, -24.0], "distance": 50.0},
		],
		"accent": "#f2ede2",
	},
	"default": {
		"fog": {"color": "#3a304f", "near": 38.0, "far": 128.0},
		"sky": {"top": "#1a1938", "mid": "#5a466f", "horizon": "#f3a466", "sun": "#ffe6b0", "sun_dir": [-0.12, 0.12, -1.0]},
		"lights": [],
		"accent": "#f2b134",
	},
}


## Layer node returned by build_theme. update(dt, elapsed) drives the
## animated instance fields from the presentation clock via the `tick`
## Callable installed by the builder.
class ThemeLayer extends Node3D:
	var tick := Callable()

	func update(delta: float, elapsed: float) -> void:
		if tick.is_valid():
			tick.call(delta, elapsed)


## Atmosphere table entry for a theme id (falls back to "default").
static func atmosphere(theme_id: String) -> Dictionary:
	return ATMOSPHERES.get(theme_id, ATMOSPHERES["default"])


static func is_theme_id(value: String) -> bool:
	return THEME_IDS.has(value)


## Build the theme dressing for `theme_id` under `parent` (null parent: the
## caller owns add_child). `rng` is the seeded placement stream; `quality`
## is the 0..3 presentation tier (particle/terrain budgets only).
static func build_theme(parent: Node3D, theme_id: String, rng: Rng, quality: int) -> Node3D:
	var layer := ThemeLayer.new()
	layer.name = "arena-theme-layer"
	var tier := U.quality_info(quality)
	match theme_id:
		"dragonball":
			_dragonball(layer, rng, tier)
		"onepiece":
			_onepiece(layer, rng, tier)
		"naruto":
			_naruto(layer, rng, tier)
		"jojo":
			_jojo(layer, rng, tier)
		"bleach":
			_bleach(layer, rng, tier)
		_:
			push_warning("[ArenaThemes] unknown theme '%s', building neutral dressing" % theme_id)
			_neutral(layer, rng)
	if parent != null:
		parent.add_child(layer)
	return layer


# ----------------------------------------------------------------- dragonball

## Shattered planet mood: crater spires + shattered lip, a molten energy
## ring and broken halos, energy clouds, tumbling rubble, rising sparks.
static func _dragonball(layer: ThemeLayer, rng: Rng, tier: Dictionary) -> void:
	var spire_mat := U.shaded("#462936", 1.0)
	var shard_mat := U.shaded("#ffffff", 1.0)
	shard_mat.vertex_color_use_as_albedo = true
	var energy_mat := U.additive("#ffd15c", 0.64)
	var cloud_mat := U.additive("#ff9f45", 0.3, U.soft_dot_texture())
	var spark_mat := U.additive("#ffc06a", 0.85, U.glow_texture(U.rgb("#ffc06a")))

	# 1. Crater spires, boulders, plates and low edge shards.
	var crater: Array = []
	var spire_count := maxi(11, int(round(19.0 * (0.72 + float(tier["terrain_detail"]) * 0.28))))
	for i in spire_count:
		var t := 0.5 if spire_count <= 1 else float(i) / float(spire_count - 1)
		var angle := PI * (1.02 + t * 0.96)
		var x := cos(angle) * rng.range(20.0, 27.0)
		var z := sin(angle) * rng.range(12.0, 17.0) - 25.0
		var height := rng.range(7.0, 16.0) * (0.8 + sin(t * PI) * 0.38)
		crater.append(_part(U.jitter(U.cone(rng.range(1.8, 3.6), height, 4), 0.4, 0xdb01 + i), spire_mat, U.xf(
			Vector3(x, -9.0 + height * 0.5, z),
			Vector3(0.0, rng.range(0.0, PI), cos(angle) * 0.2),
			Vector3(rng.range(0.85, 1.3), 1.0, rng.range(0.7, 1.2)))))
		crater.append(_part(U.rock(rng.range(2.2, 4.4), 0, 0.34, 0xdb40 + i), spire_mat, U.xf(
			Vector3(x + rng.range(-1.4, 1.4), -8.7, z + rng.range(-1.0, 1.0)),
			Vector3.ZERO, Vector3(1.0, 0.78, 1.0))))
	for i in 8:
		var t := (float(i) + 0.5) / 8.0
		var angle := PI * (1.06 + t * 0.88)
		crater.append(_part(U.rock(rng.range(2.4, 4.2), 0, 0.5, 0xdb70 + i), spire_mat, U.xf(
			Vector3(cos(angle) * rng.range(15.0, 23.0), rng.range(1.0, 7.5), sin(angle) * rng.range(10.0, 16.0) - 23.0),
			Vector3(rng.range(-0.4, 0.4), rng.range(0.0, PI), rng.range(-0.5, 0.5)),
			Vector3(rng.range(1.0, 1.5), rng.range(0.75, 1.05), rng.range(0.9, 1.4)))))
	for sx: float in [-1.0, 1.0]:
		for i in 3:
			var height := rng.range(5.0, 10.0)
			crater.append(_part(U.jitter(U.cone(rng.range(1.4, 2.6), height, 5), 0.26, 0xdb90 + i + int(sx) * 10), spire_mat, U.xf(
				Vector3(sx * rng.range(15.0, 19.0), -9.0 + height * 0.5, rng.range(-20.0, -12.0)),
				Vector3(rng.range(-0.2, 0.2), rng.range(0.0, PI), sx * 0.18))))
	_add_merged(layer, crater)

	# 2. Molten ring under the broken stage + distant halo arcs.
	var energy: Array = [
		_part(U.annulus_xy(22.0, 29.0, 64), energy_mat, U.xf(Vector3(0.0, -8.2, -16.0), Vector3(-PI / 2.0, 0.0, 0.0))),
		_part(U.annulus_xy(14.6, 15.5, 64), energy_mat, U.xf(Vector3(0.0, -7.9, -16.0), Vector3(-PI / 2.0, 0.0, 0.0))),
	]
	energy.append(_part(U.tube_along(_arc_xy(19.0, PI * 0.94, 20), 0.42, 5), energy_mat,
		U.xf(Vector3(0.0, -1.6, -23.0), Vector3(PI / 2.0, 0.0, 0.0))))
	energy.append(_part(U.tube_along(_arc_xy(17.4, PI * 0.86, 18), 0.16, 4), energy_mat,
		U.xf(Vector3(0.0, -1.1, -23.0), Vector3(PI / 2.0, 0.0, PI * 0.06))))
	energy.append(_part(U.tube_along(_arc_xy(12.0, PI * 0.55, 14), 0.24, 4), energy_mat,
		U.xf(Vector3(3.0, 6.5, -33.0), Vector3(0.22, 0.35, 0.15))))
	_add_merged(layer, energy)

	# 3. Orange-gold energy clouds on the horizon.
	_add_merged(layer, [
		_part(U.quad(30.0, 17.0), cloud_mat, U.xf(Vector3(-25.0, 11.0, -58.0))),
		_part(U.quad(38.0, 19.0), cloud_mat, U.xf(Vector3(2.0, 15.0, -64.0))),
		_part(U.quad(24.0, 13.0), cloud_mat, U.xf(Vector3(25.0, 9.0, -55.0))),
	])

	# 4. Floating rubble, tumbling (one instanced draw call).
	var debris_count := maxi(9, int(round(23.0 * (0.55 + float(tier["particle_scale"]) * 0.45))))
	var debris := U.make_multimesh(U.rock(0.8, 1, 0.26, 0xdb10), shard_mat, debris_count, true)
	layer.add_child(debris)
	var dmm := debris.multimesh
	var debris_seeds: Array = []
	var debris_colors: Array = ["#6b3d43", "#81504f", "#55313d", "#7c4746"]
	for i in debris_count:
		var flank := 0
		if i % 3 == 0:
			flank = -1 if rng.chance(0.5) else 1
		var dx := rng.range(-21.0, 21.0)
		var dz := rng.range(-30.0, -8.0)
		var ds := rng.range(0.55, 1.7)
		if flank != 0:
			dx = flank * rng.range(12.0, 20.0)
			dz = rng.range(-20.0, -5.0)
			ds = rng.range(1.1, 2.3)
		debris_seeds.append({
			"x": dx, "y": rng.range(1.0, 13.0), "z": dz,
			"phase": rng.range(0.0, TAU), "spin": rng.range(0.12, 0.4), "scale": ds,
			"tilt": [rng.range(0.0, PI), rng.range(0.0, PI), rng.range(0.0, PI)],
		})
		dmm.set_instance_color(i, U.rgb(debris_colors[i % debris_colors.size()]))
		dmm.set_instance_transform(i, Transform3D())

	# 5. Rising energy sparks.
	var spark_count := maxi(26, int(round(72.0 * float(tier["particle_scale"]))))
	var sparks := U.make_multimesh(U.quad(0.42, 0.42), spark_mat, spark_count)
	layer.add_child(sparks)
	var smm := sparks.multimesh
	var spark_seeds: Array = []
	for i in spark_count:
		spark_seeds.append({
			"x": rng.range(-20.0, 20.0), "y": rng.range(0.0, 8.0), "z": rng.range(-28.0, -6.0),
			"phase": rng.next(), "speed": rng.range(0.045, 0.13), "sway": rng.range(0.3, 1.2),
		})
		smm.set_instance_transform(i, Transform3D())

	layer.tick = func(_delta: float, elapsed: float) -> void:
		for i in debris_seeds.size():
			var s: Dictionary = debris_seeds[i]
			var t: float = elapsed * float(s["spin"]) + float(s["phase"])
			var basis := Basis.from_euler(Vector3(
				float(s["tilt"][0]) + t,
				float(s["tilt"][1]) + t * 0.7,
				float(s["tilt"][2]) + t * 0.4)) * Basis.from_scale(Vector3.ONE * float(s["scale"]))
			dmm.set_instance_transform(i, Transform3D(basis, Vector3(
				float(s["x"]) + sin(t * 0.9) * 0.7,
				float(s["y"]) + sin(t * 0.6 + 1.3) * 0.85,
				float(s["z"]) + cos(t * 0.7) * 0.5)))
		for i in spark_seeds.size():
			var s: Dictionary = spark_seeds[i]
			var phase: float = float(s["phase"])
			var cycle := fposmod(phase + elapsed * float(s["speed"]), 1.0)
			smm.set_instance_transform(i, Transform3D(Basis(), Vector3(
				float(s["x"]) + sin(elapsed * 0.7 + phase * 6.2) * float(s["sway"]),
				float(s["y"]) + cycle * 7.5,
				float(s["z"]) + cos(elapsed * 0.5 + phase * 4.1) * float(s["sway"]) * 0.6)))
		energy_mat.albedo_color.a = 0.4 + (sin(elapsed * 1.6) * 0.5 + 0.5) * 0.24
		cloud_mat.albedo_color.a = 0.24 + (sin(elapsed * 0.45 + 1.2) * 0.5 + 0.5) * 0.1


# ------------------------------------------------------------------- onepiece

## Sunlit Grand Line harbour: faceted ocean, glitter, ship silhouettes,
## festival pennant strings, deck barrels, horizon clouds.
static func _onepiece(layer: ThemeLayer, rng: Rng, _tier: Dictionary) -> void:
	# 1. Low-poly faceted ocean swell.
	var ocean := MeshInstance3D.new()
	ocean.name = "Ocean"
	ocean.mesh = _heightfield(190.0, 120.0, 28, 14, 1.0)
	ocean.material_override = U.shaded("#2a7f9c", 0.55, 0.12)
	ocean.position = Vector3(0.0, -11.2, -58.0)
	layer.add_child(ocean)

	# 2. Sun glitter streaks on the swell.
	var glitter_mat := U.additive("#ffe9b0", 0.5, U.glitter_texture())
	_add_merged(layer, [
		_part(U.quad(110.0, 2.6), glitter_mat, U.xf(Vector3(0.0, -10.85, -78.0), Vector3(-PI / 2.0, 0.0, 0.0))),
		_part(U.quad(90.0, 2.1), glitter_mat, U.xf(Vector3(-8.0, -10.85, -66.0), Vector3(-PI / 2.0, 0.0, 0.0))),
		_part(U.quad(80.0, 1.8), glitter_mat, U.xf(Vector3(12.0, -10.85, -56.0), Vector3(-PI / 2.0, 0.0, 0.0))),
	])

	# 3. Ship silhouettes with masts and pennant flags (hull batch bobs).
	var ship_mat := U.shaded("#302726", 0.95)
	ship_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var flag_mat := U.unshaded("#c33a30", 1.0, null, true)
	var ship_parts: Array = []
	var flag_parts: Array = []
	_add_ship(ship_parts, flag_parts, 11.5, -33.0, 0.8, ship_mat, flag_mat)
	_add_ship(ship_parts, flag_parts, -13.0, -44.0, 0.6, ship_mat, flag_mat)
	var ships := U.merge_multi_surface(ship_parts, false)
	ships.name = "Ships"
	layer.add_child(ships)
	_add_merged(layer, flag_parts)

	# 4. Festival pennant strings framing the torii (wires + instanced flags).
	var wire_mat := U.shaded("#3a2624", 0.9)
	var wire_parts: Array = []
	var flag_seeds: Array = []
	_pennant_string(wire_parts, flag_seeds, rng, wire_mat, -14.8, 7.1, -4.2, 6.4, -13.2, 0.8)
	_pennant_string(wire_parts, flag_seeds, rng, wire_mat, 4.2, 6.4, 14.8, 7.1, -13.2, 0.8)
	_add_merged(layer, wire_parts)

	var pennant_mat := U.unshaded("#ffffff", 1.0, null, true)
	pennant_mat.vertex_color_use_as_albedo = true
	var pennants := U.make_multimesh(U.pennant_xy(1.05, 0.8), pennant_mat, flag_seeds.size(), true)
	layer.add_child(pennants)
	var fmm := pennants.multimesh
	var pennant_colors: Array = [U.rgb("#c8392f"), U.rgb("#f0b84a")]
	for i in flag_seeds.size():
		fmm.set_instance_color(i, pennant_colors[i % pennant_colors.size()])
		fmm.set_instance_transform(i, Transform3D())

	# 5. Barrels lashed on the shrine deck.
	var barrel_wood := U.shaded("#6b4526", 0.9)
	var barrel_band := U.shaded("#d3a34b", 0.4, 0.55)
	var barrels: Array = []
	for pos: Array in [[-8.0, -4.5], [8.4, -4.6], [6.2, -5.0]]:
		var bx: float = pos[0]
		var bz: float = pos[1]
		var profile: Array = [
			Vector2(0.4, -0.6), Vector2(0.56, -0.26), Vector2(0.58, 0.04),
			Vector2(0.52, 0.34), Vector2(0.4, 0.6),
		]
		barrels.append(_part(U.lathe(profile, 12), barrel_wood, U.xf(Vector3(bx, 0.62, bz))))
		barrels.append(_part(U.cylinder(0.39, 0.39, 0.06, 12), barrel_wood, U.xf(Vector3(bx, 1.24, bz))))
		for offset: float in [-0.28, 0.28]:
			barrels.append(_part(U.torus(0.555, 0.035, 12), barrel_band, U.xf(Vector3(bx, 0.62 + offset, bz))))
	_add_merged(layer, barrels)

	# 6. Flat-shaded horizon clouds.
	var cloud_mat := U.shaded("#eef4ec", 0.95)
	var clouds: Array = []
	var puffs: Array = [
		[-2.2, 0.0, 0.4, 2.8, 2.1, 2.4],
		[0.3, 0.9, -0.3, 3.4, 2.6, 2.9],
		[2.5, -0.2, 0.2, 2.3, 1.8, 2.1],
	]
	var cluster_i := 0
	for cluster: Array in [[-30.0, 2.8, -55.0], [-15.0, 5.2, -61.0], [0.0, 2.2, -57.0], [15.0, 5.8, -60.0], [30.0, 3.2, -54.0], [8.0, 1.2, -48.0]]:
		for puff: Array in puffs:
			cluster_i += 1
			clouds.append(_part(U.rock(1.0, 1, 0.16, 0x0f00 + cluster_i), cloud_mat, U.xf(
				Vector3(
					float(cluster[0]) + float(puff[0]),
					float(cluster[1]) + float(puff[1]),
					float(cluster[2]) + float(puff[2])),
				Vector3.ZERO,
				Vector3(float(puff[3]), float(puff[4]), float(puff[5])))))
	_add_merged(layer, clouds)

	layer.tick = func(_delta: float, elapsed: float) -> void:
		for i in flag_seeds.size():
			var s: Dictionary = flag_seeds[i]
			var phase: float = float(s["phase"])
			fmm.set_instance_transform(i, Transform3D(
				Basis.from_euler(Vector3(0.0, 0.0, float(s["angle"]) + sin(elapsed * 1.8 + phase) * 0.12)),
				Vector3(float(s["x"]), float(s["y"]) + sin(elapsed * 1.3 + phase) * 0.05, float(s["z"]))))
		ships.position.y = sin(elapsed * 0.5) * 0.12
		glitter_mat.albedo_color.a = 0.36 + (sin(elapsed * 0.8) * 0.5 + 0.5) * 0.2


# --------------------------------------------------------------------- naruto

## Valley of Guardians: twin colossal statues, waterfall sheets, painted
## storm backdrop, river, spray, autumn leaves, storm clouds.
static func _naruto(layer: ThemeLayer, rng: Rng, tier: Dictionary) -> void:
	var stone_mat := U.shaded("#33444a", 1.0)
	var accent_mat := U.unshaded("#9fe0f2", 1.0, null, true)

	# 1. Twin colossal guardian statues + war-paint accents.
	var statue_parts: Array = []
	var accent_parts: Array = []
	for side: float in [-1.0, 1.0]:
		_add_statue(statue_parts, accent_parts, side, stone_mat, accent_mat)
	_add_merged(layer, statue_parts)
	_add_merged(layer, accent_parts)

	# 2. Waterfall sheets behind the stage.
	var fall_mat := U.unshaded("#c1e4ec", 0.52, U.waterfall_texture(), true)
	_add_merged(layer, [
		_part(U.quad(13.0, 30.0), fall_mat, U.xf(Vector3(0.0, 2.2, -56.0))),
		_part(U.quad(5.0, 20.0), fall_mat, U.xf(Vector3(-11.5, -1.5, -55.0))),
		_part(U.quad(5.0, 20.0), fall_mat, U.xf(Vector3(11.5, -1.5, -55.0))),
	])

	# 3. Painted storm backdrop (guarantees the cyan-orange read).
	var storm_mat := U.unshaded("#ffffff", 0.78, U.storm_texture(), true)
	storm_mat.set_flag(BaseMaterial3D.FLAG_DISABLE_FOG, true)
	var storm_wall := MeshInstance3D.new()
	storm_wall.name = "StormWall"
	storm_wall.mesh = U.quad(190.0, 46.0)
	storm_wall.material_override = storm_mat
	storm_wall.position = Vector3(0.0, 8.0, -74.0)
	layer.add_child(storm_wall)

	# 4. River plane below the falls.
	var water := MeshInstance3D.new()
	water.name = "RiverPlane"
	water.mesh = _heightfield(180.0, 100.0, 20, 10, 0.35)
	water.material_override = U.shaded("#2d5963", 0.42, 0.18)
	water.position = Vector3(0.0, -10.8, -46.0)
	layer.add_child(water)

	# 5. Waterfall spray.
	var spray_count := maxi(30, int(round(80.0 * float(tier["particle_scale"]))))
	var spray_mat := U.additive("#c9f0f5", 0.55, U.glow_texture(U.rgb("#c9f0f5")))
	var spray := U.make_multimesh(U.quad(0.46, 0.46), spray_mat, spray_count)
	layer.add_child(spray)
	var vmm := spray.multimesh
	var spray_seeds: Array = []
	for i in spray_count:
		spray_seeds.append({
			"x": rng.range(-18.0, 18.0), "y": rng.range(-1.0, 3.0), "z": rng.range(-24.0, -10.0),
			"phase": rng.next(), "speed": rng.range(0.055, 0.16), "sway": rng.range(0.3, 1.1),
		})
		vmm.set_instance_transform(i, Transform3D())

	# 6. Drifting autumn leaves.
	var leaf_count := maxi(44, int(round(86.0 * (0.6 + float(tier["particle_scale"]) * 0.4))))
	var leaf_mat := U.unshaded("#ffffff", 1.0, null, true)
	leaf_mat.vertex_color_use_as_albedo = true
	var leaves := U.make_multimesh(U.quad(0.42, 0.24), leaf_mat, leaf_count, true)
	layer.add_child(leaves)
	var lmm := leaves.multimesh
	var leaf_seeds: Array = []
	var leaf_colors: Array = ["#e08c33", "#c35a2b", "#f0b64a", "#9e3b2b"]
	for i in leaf_count:
		leaf_seeds.append({
			"x": rng.range(-16.0, 16.0), "y": rng.range(0.0, 11.0), "z": rng.range(-14.0, 6.0),
			"phase": rng.range(0.0, TAU), "speed": rng.range(0.22, 0.56),
			"sway": rng.range(0.4, 1.7), "spin": rng.range(0.6, 2.1),
		})
		lmm.set_instance_color(i, U.rgb(leaf_colors[i % leaf_colors.size()]))
		lmm.set_instance_transform(i, Transform3D())

	# 7. Bruised storm cloud banks.
	var cloud_mat := U.shaded("#21434e", 1.0)
	var clouds: Array = []
	for i in 6:
		clouds.append(_part(U.rock(1.0, 1, 0.2, 0x0a20 + i), cloud_mat, U.xf(
			Vector3(-28.0 + i * 12.0, 12.5 + float(i % 3) * 1.8, -52.0 - float(i % 4) * 3.0),
			Vector3(0.0, float(i), 0.0),
			Vector3(12.0 - float(i % 3) * 1.5, 2.1 + float(i % 3) * 0.35, 5.0 + float(i % 2)))))
	_add_merged(layer, clouds)

	layer.tick = func(_delta: float, elapsed: float) -> void:
		for i in spray_seeds.size():
			var s: Dictionary = spray_seeds[i]
			var phase: float = float(s["phase"])
			var cycle := fposmod(phase + elapsed * float(s["speed"]), 1.0)
			vmm.set_instance_transform(i, Transform3D(Basis(), Vector3(
				float(s["x"]) + sin(elapsed * 0.8 + phase * 8.1) * float(s["sway"]),
				float(s["y"]) + cycle * 5.2,
				float(s["z"]) + cos(elapsed * 0.5 + phase * 5.3) * float(s["sway"]) * 0.5)))
		for i in leaf_seeds.size():
			var s: Dictionary = leaf_seeds[i]
			var t: float = elapsed * 0.7 + float(s["phase"])
			var y := fposmod(fposmod(float(s["y"]) - elapsed * float(s["speed"]), 12.0) + 12.0, 12.0) - 1.0
			var basis := Basis.from_euler(Vector3(
				t * float(s["spin"]), t * float(s["spin"]) * 0.6, t * float(s["spin"]) * 0.35))
			lmm.set_instance_transform(i, Transform3D(basis, Vector3(
				float(s["x"]) + sin(t * 0.8) * float(s["sway"]),
				y,
				float(s["z"]) + cos(t * 0.55) * float(s["sway"]) * 0.6)))
		fall_mat.albedo_color.a = 0.48 + (sin(elapsed * 0.7) * 0.5 + 0.5) * 0.08


# ----------------------------------------------------------------------- jojo

## Morioh night carnival: Ferris wheel silhouette, street lamps, string
## lights, big top, floating halftone panels, stars, confetti.
static func _jojo(layer: ThemeLayer, rng: Rng, tier: Dictionary) -> void:
	var silhouette_mat := U.shaded("#221530", 0.95)
	var gold_mat := U.additive("#ffd76a", 0.92)
	var wheel_x := -23.0
	var wheel_y := 1.8
	var wheel_z := -38.0
	var wheel_radius := 9.5
	var sil: Array = []
	var gold: Array = []

	# 1. Ferris wheel silhouette (rings, spokes, hub, legs, base).
	sil.append(_part(U.torus(wheel_radius, 0.22, 36), silhouette_mat, U.xf(
		Vector3(wheel_x, wheel_y, wheel_z), Vector3(PI / 2.0, 0.0, 0.0))))
	sil.append(_part(U.torus(wheel_radius - 2.4, 0.12, 28), silhouette_mat, U.xf(
		Vector3(wheel_x, wheel_y, wheel_z), Vector3(PI / 2.0, 0.0, 0.0))))
	for i in 6:
		sil.append(_part(U.box(Vector3(wheel_radius * 2.0, 0.11, 0.1)), silhouette_mat, U.xf(
			Vector3(wheel_x, wheel_y, wheel_z - 0.05), Vector3(0.0, 0.0, (float(i) / 6.0) * PI))))
	sil.append(_part(U.cylinder(0.55, 0.55, 0.9, 10), silhouette_mat, U.xf(
		Vector3(wheel_x, wheel_y, wheel_z), Vector3(PI / 2.0, 0.0, 0.0))))
	for sx: float in [-1.0, 1.0]:
		sil.append(_part(U.box(Vector3(0.36, 13.0, 0.36)), silhouette_mat, U.xf(
			Vector3(wheel_x + sx * 4.6, wheel_y - 6.4, wheel_z + 0.8), Vector3(0.0, 0.0, sx * 0.32))))
	sil.append(_part(U.box(Vector3(12.0, 0.42, 0.8)), silhouette_mat, U.xf(
		Vector3(wheel_x, wheel_y - 12.5, wheel_z + 0.8))))

	# 2. Street lamps (three, merged into the silhouette batch).
	var lamp_glow_positions: Array = []
	for lamp: Array in [[-13.0, -12.0, -3.0, 8.4], [14.5, -13.0, -4.0, 9.2], [-10.0, -17.0, -5.0, 10.2]]:
		_add_street_lamp(sil, lamp_glow_positions, float(lamp[0]), float(lamp[1]), float(lamp[2]), float(lamp[3]), silhouette_mat)

	# 3. String-light wire across the back + bulbs on the wheel rim.
	var wire_points: Array = []
	for i in 13:
		var t := float(i) / 12.0
		wire_points.append(Vector3(-22.0 + 44.0 * t, 8.4 - sin(t * PI) * 1.1, -19.0))
	sil.append(_part(U.tube_along(wire_points, 0.02, 4), silhouette_mat, Transform3D()))
	var bulb_positions: Array = []
	for i in 16:
		var angle := (float(i) / 16.0) * TAU
		bulb_positions.append(Vector3(
			wheel_x + cos(angle) * wheel_radius,
			wheel_y + sin(angle) * wheel_radius,
			wheel_z + 0.1))
	for i in 14:
		var t := (float(i) + 0.5) / 14.0
		bulb_positions.append(Vector3(-22.0 + 44.0 * t, 8.4 - sin(t * PI) * 1.1 - 0.15, -19.0))

	# 4. Big top silhouette opposite the wheel + gold ring and star.
	sil.append(_part(U.box(Vector3(16.0, 6.0, 10.0)), silhouette_mat, U.xf(Vector3(25.0, -5.0, -36.0))))
	var tent_roof := U.shaded("#b23a83", 0.8)
	tent_roof.emission_enabled = true
	tent_roof.emission = U.rgb("#4a1237")
	tent_roof.emission_energy_multiplier = 0.6
	sil.append(_part(U.cone(11.0, 6.0, 8), tent_roof, U.xf(Vector3(25.0, 1.0, -36.0))))
	gold.append(_part(U.torus(10.6, 0.12, 8), gold_mat, U.xf(Vector3(25.0, -1.9, -36.0), Vector3(PI / 2.0, 0.0, 0.0))))
	gold.append(_part(U.star_xy(1.4, 0.6, 5), gold_mat, U.xf(Vector3(25.0, 4.8, -36.0))))
	for star: Array in [[-12.0, 11.0, -26.0, 1.1], [11.0, 12.0, -30.0, 0.9], [-8.0, 3.2, -18.0, 0.65], [9.0, 5.5, -14.0, 0.55]]:
		gold.append(_part(U.star_xy(1.5, 0.62, 5), gold_mat, U.xf(
			Vector3(float(star[0]), float(star[1]), float(star[2])),
			Vector3(0.0, 0.0, 0.3), Vector3.ONE * float(star[3]))))
	_add_merged(layer, sil)
	_add_merged(layer, gold)

	# Bulbs + lamp glows: two static instanced glow fields.
	var bulb_mat := U.additive("#ffd98a", 0.9, U.glow_texture(U.rgb("#ffd98a")))
	_static_quad_field(layer, bulb_mat, bulb_positions, 0.4)
	var lamp_glow_mat := U.additive("#ffb45f", 0.9, U.glow_texture(U.rgb("#ffb45f")))
	_static_quad_field(layer, lamp_glow_mat, lamp_glow_positions, 1.1)

	# 5. Floating halftone manga panels (bob in update).
	var panel_mat := U.unshaded("#ffffff", 1.0, U.halftone_panel_texture(), true)
	panel_mat.vertex_color_use_as_albedo = true
	var panel_seeds: Array = [
		{"x": -17.0, "y": 6.5, "z": -15.0, "rot_y": 0.3, "rot_z": 0.06, "phase": 0.4, "scale": 1.15},
		{"x": -21.0, "y": 9.5, "z": -26.0, "rot_y": 0.45, "rot_z": -0.08, "phase": 1.9, "scale": 1.4},
		{"x": -12.5, "y": 3.4, "z": -11.0, "rot_y": 0.2, "rot_z": 0.04, "phase": 3.1, "scale": 0.8},
		{"x": 17.0, "y": 7.0, "z": -18.0, "rot_y": -0.35, "rot_z": 0.05, "phase": 0.9, "scale": 1.2},
		{"x": 21.0, "y": 4.8, "z": -28.0, "rot_y": -0.5, "rot_z": -0.06, "phase": 2.5, "scale": 1.5},
		{"x": 13.0, "y": 10.0, "z": -23.0, "rot_y": -0.25, "rot_z": 0.08, "phase": 4.2, "scale": 0.95},
		{"x": 15.5, "y": 2.8, "z": -12.0, "rot_y": -0.18, "rot_z": -0.03, "phase": 5.4, "scale": 0.75},
	]
	var panels := U.make_multimesh(U.quad(2.7, 3.4), panel_mat, panel_seeds.size(), true)
	layer.add_child(panels)
	var pmm := panels.multimesh
	var panel_tints: Array = ["#fff1dc", "#ffd9e8", "#e9ddff", "#ffe9c9"]
	for i in panel_seeds.size():
		pmm.set_instance_color(i, U.rgb(panel_tints[i % panel_tints.size()]))
		pmm.set_instance_transform(i, Transform3D())

	# 6. Falling confetti cards.
	var confetti_count := maxi(80, int(round(156.0 * float(tier["particle_scale"]))))
	var confetti_mat := U.unshaded("#ffffff", 0.92, U.confetti_texture(), true)
	confetti_mat.vertex_color_use_as_albedo = true
	var confetti := U.make_multimesh(U.quad(0.48, 0.48), confetti_mat, confetti_count, true)
	layer.add_child(confetti)
	var cmm := confetti.multimesh
	var confetti_seeds: Array = []
	var confetti_palette: Array = ["#ff4f9a", "#ffd76a", "#fff1dc", "#a56bff", "#63d8ff"]
	for i in confetti_count:
		confetti_seeds.append({
			"x": rng.range(-24.0, 24.0), "y": rng.range(0.0, 14.0), "z": rng.range(-22.0, 8.0),
			"phase": rng.range(0.0, TAU), "speed": rng.range(0.27, 0.75), "sway": rng.range(0.4, 1.6),
		})
		cmm.set_instance_color(i, U.rgb(confetti_palette[i % confetti_palette.size()]))
		cmm.set_instance_transform(i, Transform3D())

	layer.tick = func(_delta: float, elapsed: float) -> void:
		for i in panel_seeds.size():
			var s: Dictionary = panel_seeds[i]
			var phase: float = float(s["phase"])
			var basis := Basis.from_euler(Vector3(0.0,
				float(s["rot_y"]) + sin(elapsed * 0.35 + phase) * 0.06,
				float(s["rot_z"]) + sin(elapsed * 0.7 + phase) * 0.05)) * Basis.from_scale(Vector3.ONE * float(s["scale"]))
			pmm.set_instance_transform(i, Transform3D(basis, Vector3(
				float(s["x"]), float(s["y"]) + sin(elapsed * 0.5 + phase) * 0.38, float(s["z"]))))
		for i in confetti_seeds.size():
			var s: Dictionary = confetti_seeds[i]
			var phase: float = float(s["phase"])
			var y := fposmod(fposmod(float(s["y"]) - elapsed * float(s["speed"]), 14.0) + 14.0, 14.0) - 1.0
			cmm.set_instance_transform(i, Transform3D(
				Basis.from_euler(Vector3(0.0, 0.0, elapsed * 1.5 + phase)),
				Vector3(
					float(s["x"]) + sin(elapsed * 0.9 + phase) * float(s["sway"]),
					y,
					float(s["z"]) + cos(elapsed * 0.6 + phase) * float(s["sway"]) * 0.5)))
		bulb_mat.albedo_color.a = 0.78 + (sin(elapsed * 2.1) * 0.5 + 0.5) * 0.18
		lamp_glow_mat.albedo_color.a = 0.72 + (sin(elapsed * 1.7 + 2.2) * 0.5 + 0.5) * 0.2


# --------------------------------------------------------------------- bleach

## Soul Society rooftops: plaster buildings + dark tiled roofs, distant
## white towers, split banners, a cold moon, drifting reishi motes.
static func _bleach(layer: ThemeLayer, rng: Rng, tier: Dictionary) -> void:
	var white_mat := U.shaded("#d5dde5", 0.9)
	var dark_mat := U.shaded("#19212e", 0.95)
	var window_mat := U.unshaded("#a9c9e8", 0.85)

	# 1. Rooftop buildings (white plaster + dark roofs + lit windows).
	var white_parts: Array = []
	var dark_parts: Array = []
	var window_parts: Array = []
	for b: Array in [[-30.0, -34.0, 16.0, 7.0, 10.0], [-14.0, -40.0, 14.0, 9.0, 10.0], [2.0, -30.0, 10.0, 6.0, 8.0], [18.0, -42.0, 18.0, 8.0, 11.0], [32.0, -30.0, 14.0, 10.0, 9.0], [-21.0, -22.0, 14.0, 7.0, 10.0], [23.0, -24.0, 15.0, 8.0, 11.0]]:
		_add_rooftop(white_parts, dark_parts, window_parts,
			float(b[0]), float(b[1]), float(b[2]), float(b[3]), float(b[4]),
			white_mat, dark_mat, window_mat)

	# 2. Distant white towers.
	for t: Array in [[-38.0, -72.0, 30.0, 3.4], [6.0, -84.0, 36.0, 4.2], [36.0, -66.0, 26.0, 3.0]]:
		_add_tower(white_parts, dark_parts, float(t[0]), float(t[1]), float(t[2]), float(t[3]), white_mat, dark_mat)
	_add_merged(layer, white_parts)
	_add_merged(layer, dark_parts)
	_add_merged(layer, window_parts)

	# 3. Split black/white banners on horizontal poles (cloth flutters).
	var banner_seeds: Array = [
		{"x": -18.0, "top": 7.2, "z": -21.0, "phase": 0.4, "tilt": 0.03},
		{"x": -13.0, "top": 6.6, "z": -22.0, "phase": 1.3, "tilt": -0.02},
		{"x": -7.0, "top": 7.6, "z": -20.0, "phase": 2.2, "tilt": 0.025},
		{"x": 7.0, "top": 7.4, "z": -20.0, "phase": 0.8, "tilt": -0.03},
		{"x": 13.0, "top": 6.8, "z": -22.0, "phase": 3.1, "tilt": 0.02},
		{"x": 18.0, "top": 7.3, "z": -21.0, "phase": 4.4, "tilt": -0.025},
	]
	var pole_parts: Array = []
	for seed: Dictionary in banner_seeds:
		pole_parts.append(_part(U.cylinder(0.06, 0.06, 2.0, 5), dark_mat, U.xf(
			Vector3(float(seed["x"]), float(seed["top"]) + 0.1, float(seed["z"])),
			Vector3(0.0, 0.0, PI / 2.0))))
	_add_merged(layer, pole_parts)

	var banner_mat := U.textured("#ffffff", U.split_banner_texture(), true, 0.9)
	banner_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	banner_mat.alpha_scissor_threshold = 0.3
	var banners := U.make_multimesh(U.quad(1.35, 3.6), banner_mat, banner_seeds.size())
	layer.add_child(banners)
	var bmm := banners.multimesh
	for i in banner_seeds.size():
		bmm.set_instance_transform(i, Transform3D())

	# 4. Cold moon (fog disabled so it stays crisp behind the rooftops).
	var moon_mat := U.unshaded("#e8f2ff", 1.0, U.moon_texture(), true)
	moon_mat.set_flag(BaseMaterial3D.FLAG_DISABLE_FOG, true)
	var moon := MeshInstance3D.new()
	moon.name = "Moon"
	moon.mesh = U.quad(16.0, 16.0)
	moon.material_override = moon_mat
	moon.position = Vector3(-44.0, 19.0, -108.0)
	layer.add_child(moon)

	# 5. Drifting reishi motes.
	var mote_count := maxi(36, int(round(96.0 * float(tier["particle_scale"]))))
	var mote_mat := U.additive("#cfe6ff", 0.8, U.glow_texture(U.rgb("#cfe6ff")))
	var motes := U.make_multimesh(U.quad(0.4, 0.4), mote_mat, mote_count)
	layer.add_child(motes)
	var mmm := motes.multimesh
	var mote_seeds: Array = []
	for i in mote_count:
		mote_seeds.append({
			"x": rng.range(-18.0, 18.0), "y": rng.range(0.0, 10.0), "z": rng.range(-18.0, 4.0),
			"phase": rng.next(), "speed": rng.range(0.04, 0.12), "sway": rng.range(0.3, 1.2),
		})
		mmm.set_instance_transform(i, Transform3D())

	layer.tick = func(_delta: float, elapsed: float) -> void:
		for i in banner_seeds.size():
			var s: Dictionary = banner_seeds[i]
			var phase: float = float(s["phase"])
			var basis := Basis.from_euler(Vector3(0.0,
				sin(elapsed * 0.4 + phase) * 0.08,
				float(s["tilt"]) + sin(elapsed * 0.9 + phase) * 0.05))
			bmm.set_instance_transform(i, Transform3D(basis, Vector3(
				float(s["x"]), float(s["top"]) - 1.8, float(s["z"]))))
		for i in mote_seeds.size():
			var s: Dictionary = mote_seeds[i]
			var phase: float = float(s["phase"])
			var cycle := fposmod(phase + elapsed * float(s["speed"]), 1.0)
			mmm.set_instance_transform(i, Transform3D(Basis(), Vector3(
				float(s["x"]) + sin(elapsed * 0.5 + phase * 7.3) * float(s["sway"]),
				float(s["y"]) + cycle * 6.5,
				float(s["z"]) + cos(elapsed * 0.4 + phase * 5.7) * float(s["sway"]) * 0.6)))
		moon_mat.albedo_color.a = 0.9 + (sin(elapsed * 0.4) * 0.5 + 0.5) * 0.1


# --------------------------------------------------------------------- neutral

## Fallback dressing for unknown theme ids: a quiet rock ring, no lights.
static func _neutral(layer: ThemeLayer, rng: Rng) -> void:
	var stone := U.shaded("#3a3348", 1.0)
	var parts: Array = []
	for i in 9:
		var a := (float(i) / 9.0) * TAU
		parts.append(_part(U.rock(rng.range(2.0, 5.0), 1, 0.3, 0x9e00 + i), stone, U.xf(
			Vector3(cos(a) * rng.range(24.0, 40.0), rng.range(-6.0, 2.0), sin(a) * rng.range(14.0, 26.0) - 18.0),
			Vector3(rng.range(0.0, PI), rng.range(0.0, PI), rng.range(0.0, PI)))))
	_add_merged(layer, parts)


# ------------------------------------------------------------------- internals

static func _part(mesh: Mesh, material: Material, transform: Transform3D,
		color: Color = Color.WHITE, has_color := false) -> Dictionary:
	var part := {"mesh": mesh, "material": material, "transform": transform}
	if has_color:
		part["color"] = color
	return part


## One MeshInstance3D per material (merge_by_material) — theme dressing is
## background presentation, so it never casts shadows.
static func _add_merged(parent: Node3D, parts: Array) -> void:
	for mi: MeshInstance3D in U.merge_by_material(parts, false):
		parent.add_child(mi)


## Faceted low-poly height field (three PlaneGeometry + vertex noise with
## flatShading). Per-face normals give the cel-ish low-poly read.
static func _heightfield(size_x: float, size_z: float, seg_x: int, seg_z: int, amp: float) -> ArrayMesh:
	var st := U.MeshState.new()
	var half_x := size_x * 0.5
	var half_z := size_z * 0.5
	for iz in seg_z:
		for ix in seg_x:
			var x0 := -half_x + (float(ix) / float(seg_x)) * size_x
			var x1 := -half_x + (float(ix + 1) / float(seg_x)) * size_x
			var z0 := -half_z + (float(iz) / float(seg_z)) * size_z
			var z1 := -half_z + (float(iz + 1) / float(seg_z)) * size_z
			var p00 := Vector3(x0, _swell_y(x0, z0, amp), z0)
			var p10 := Vector3(x1, _swell_y(x1, z0, amp), z0)
			var p01 := Vector3(x0, _swell_y(x0, z1, amp), z1)
			var p11 := Vector3(x1, _swell_y(x1, z1, amp), z1)
			st.tri(p00, p01, p11, Vector3.UP)
			st.tri(p00, p11, p10, Vector3.UP)
	return st.commit()


static func _swell_y(x: float, z: float, amp: float) -> float:
	return (sin(x * 0.18) * 0.35 + cos(z * 0.26) * 0.28) * amp


## Arc polyline in the XY plane (three TorusGeometry arc stand-in).
static func _arc_xy(radius: float, arc: float, samples: int) -> Array:
	var points: Array = []
	for i in samples:
		var a := -arc * 0.5 + (float(i) / float(maxi(samples - 1, 1))) * arc
		points.append(Vector3(cos(a) * radius, sin(a) * radius, 0.0))
	return points


## One festival pennant string: sagging wire tube + flag seeds along it.
static func _pennant_string(wire_parts: Array, flag_seeds: Array, rng: Rng,
		wire_mat: Material, x0: float, y0: float, x1: float, y1: float, z: float, sag: float) -> void:
	var points: Array = []
	var samples := 8
	for i in samples + 1:
		var t := float(i) / samples
		points.append(Vector3(
			x0 + (x1 - x0) * t,
			y0 + (y1 - y0) * t - sin(t * PI) * sag,
			z + sin(t * PI) * 0.2))
	wire_parts.append(_part(U.tube_along(points, 0.026, 4), wire_mat, Transform3D()))
	var flags := 9
	for i in flags:
		var t := (float(i) + 0.5) / flags
		var dy := (y1 - y0) - PI * sag * cos(t * PI)
		flag_seeds.append({
			"x": x0 + (x1 - x0) * t,
			"y": y0 + (y1 - y0) * t - sin(t * PI) * sag,
			"z": z + sin(t * PI) * 0.2,
			"phase": rng.range(0.0, TAU),
			"angle": atan2(dy, x1 - x0),
		})


## Ship silhouette: hull, bow cone, decks, three masts + sails + top flags.
static func _add_ship(ship_parts: Array, flag_parts: Array, cx: float, cz: float, scale: float,
		ship_mat: Material, flag_mat: Material) -> void:
	_ship_part(ship_parts, U.box(Vector3(22.0, 3.0, 7.0)), ship_mat, cx, cz, scale, 0.0, 1.5, 0.0)
	_ship_part(ship_parts, U.box(Vector3(2.2, 3.6, 7.0)), ship_mat, cx, cz, scale, -11.6, 1.7, 0.0)
	_ship_part(ship_parts, U.cone(3.6, 7.0, 4), ship_mat, cx, cz, scale, 12.5, 1.8, 0.0, Vector3(0.0, 0.0, -PI / 2.0), 1.0, 1.0, 0.82)
	_ship_part(ship_parts, U.box(Vector3(8.0, 0.18, 0.18)), ship_mat, cx, cz, scale, 15.5, 3.6, 0.0, Vector3(0.0, 0.0, -0.18))
	_ship_part(ship_parts, U.box(Vector3(16.0, 0.5, 5.8)), ship_mat, cx, cz, scale, 0.0, 3.3, 0.0)
	_ship_part(ship_parts, U.box(Vector3(6.0, 2.8, 4.4)), ship_mat, cx, cz, scale, 1.5, 4.7, 0.0)
	_ship_part(ship_parts, U.box(Vector3(7.0, 0.4, 5.2)), ship_mat, cx, cz, scale, 1.5, 6.2, 0.0)
	for mast: Array in [[-5.0, 15.0], [1.5, 19.0], [7.5, 16.0]]:
		var mx: float = mast[0]
		var height: float = mast[1]
		_ship_part(ship_parts, U.cylinder(0.4, 0.5, height, 6), ship_mat, cx, cz, scale, mx, 3.4 + height * 0.5, 0.5)
		_ship_part(ship_parts, U.box(Vector3(7.5, 0.34, 0.34)), ship_mat, cx, cz, scale, mx, 3.4 + height * 0.7, 0.55)
		_ship_part(ship_parts, U.box(Vector3(5.4, 8.8, 0.08)), ship_mat, cx, cz, scale, mx, 3.4 + height - 4.4, 0.3, Vector3(0.0, 0.0, -0.03))
		flag_parts.append(_part(U.pennant_xy(2.2, 1.4), flag_mat, U.xf(
			Vector3(cx + (mx + 0.1) * scale, -11.1 + (3.4 + height + 0.2) * scale, cz + 0.3 * scale),
			Vector3.ZERO, Vector3.ONE * scale)))


static func _ship_part(parts: Array, mesh: Mesh, mat: Material, cx: float, cz: float, scale: float,
		px: float, py: float, pz: float, rot := Vector3.ZERO, sx := 1.0, sy := 1.0, sz := 1.0) -> void:
	parts.append(_part(mesh, mat, U.xf(
		Vector3(cx + px * scale, -11.1 + py * scale, cz + pz * scale),
		rot, Vector3(sx * scale, sy * scale, sz * scale))))


## One colossal guardian statue (statueParts + accentParts, TS statue()).
static func _add_statue(statue_parts: Array, accent_parts: Array, side: float,
		stone_mat: Material, accent_mat: Material) -> void:
	var ox := side * 14.4
	var oz := -25.5
	var o := Vector3(ox, 0.0, oz)
	_statue_part(statue_parts, stone_mat, o, U.box(Vector3(8.6, 0.7, 6.2)), 0.0, -9.4, 0.0)
	_statue_part(statue_parts, stone_mat, o, U.box(Vector3(7.4, 2.8, 5.2)), 0.0, -7.7, 0.0)
	_statue_part(statue_parts, stone_mat, o, U.box(Vector3(6.4, 0.8, 4.6)), 0.0, -5.9, 0.0)
	_statue_part(statue_parts, stone_mat, o, U.cylinder(2.3, 3.2, 7.5, 4), 0.0, -2.4, 0.0,
		Vector3(0.0, PI / 4.0, 0.0), Vector3(1.0, 1.0, 0.72))
	_statue_part(statue_parts, stone_mat, o, U.box(Vector3(8.2, 1.4, 3.4)), 0.0, 1.4, 0.0)
	_statue_part(statue_parts, stone_mat, o, U.cylinder(1.1, 1.3, 1.4, 6), 0.0, 2.7, 0.0)
	_statue_part(statue_parts, stone_mat, o, U.rock(2.15, 1, 0.08, 0x0a01 + (2 if side > 0.0 else 1)), 0.0, 4.9, 0.0,
		Vector3.ZERO, Vector3(1.0, 1.15, 0.95))
	for sx: float in [-1.0, 1.0]:
		_statue_part(statue_parts, stone_mat, o, U.box(Vector3(1.5, 5.4, 1.9)), sx * 3.9, -2.1, 0.0,
			Vector3(0.0, 0.0, sx * 0.16))
		_statue_part(statue_parts, stone_mat, o, U.box(Vector3(1.15, 1.2, 1.3)), sx * 4.25, -4.9, 0.15)
	for i in 5:
		var angle := (float(i) / 5.0) * TAU
		_statue_part(statue_parts, stone_mat, o, U.cone(0.45, 2.4, 4),
			cos(angle) * 1.2, 6.55, sin(angle) * 1.2,
			Vector3(cos(angle) * 0.35, 0.0, -sin(angle) * 0.35))
	# Cool war-paint accents catching the storm light.
	accent_parts.append(_part(U.box(Vector3(1.8, 0.16, 0.12)), accent_mat, U.xf(Vector3(ox, 5.15, oz + 2.12))))
	accent_parts.append(_part(U.box(Vector3(0.5, 0.5, 0.12)), accent_mat, U.xf(
		Vector3(ox, 5.85, oz + 2.0), Vector3(0.0, 0.0, PI / 4.0))))
	accent_parts.append(_part(U.box(Vector3(6.4, 0.12, 0.12)), accent_mat, U.xf(Vector3(ox, 1.42, oz + 1.76))))


static func _statue_part(parts: Array, mat: Material, origin: Vector3, mesh: Mesh,
		lx: float, ly: float, lz: float, rot := Vector3.ZERO, s := Vector3.ONE) -> void:
	parts.append(_part(mesh, mat, U.xf(origin + Vector3(lx, ly, lz), rot, s)))


## One street lamp silhouette; the glow position feeds the lamp glow field.
static func _add_street_lamp(parts: Array, glow_positions: Array, x: float, z: float,
		base_y: float, height: float, mat: Material) -> void:
	var top := base_y + height
	parts.append(_part(U.cylinder(0.2, 0.32, 0.4, 8), mat, U.xf(Vector3(x, base_y + 0.2, z))))
	parts.append(_part(U.cylinder(0.13, 0.2, height, 6), mat, U.xf(Vector3(x, base_y + height * 0.5, z))))
	parts.append(_part(U.box(Vector3(1.5, 0.14, 0.14)), mat, U.xf(Vector3(x + 0.35, top - 0.2, z))))
	parts.append(_part(U.box(Vector3(0.72, 1.0, 0.72)), mat, U.xf(Vector3(x + 0.9, top + 0.15, z))))
	parts.append(_part(U.cone(0.62, 0.42, 4), mat, U.xf(
		Vector3(x + 0.9, top + 0.86, z), Vector3(0.0, PI / 4.0, 0.0))))
	glow_positions.append(Vector3(x + 0.9, top + 0.18, z))


## One Soul Society building: plaster block, dark tiled roof, finial, windows.
static func _add_rooftop(white_parts: Array, dark_parts: Array, window_parts: Array,
		x: float, z: float, width: float, height: float, depth: float,
		white_mat: Material, dark_mat: Material, window_mat: Material) -> void:
	var base := -8.0
	var top := base + height
	white_parts.append(_part(U.box(Vector3(width, height, depth)), white_mat, U.xf(Vector3(x, base + height * 0.5, z))))
	dark_parts.append(_part(U.box(Vector3(width * 1.12, 0.22, depth * 1.12)), dark_mat, U.xf(Vector3(x, top + 0.08, z))))
	dark_parts.append(_part(U.cone(width * 0.76, 2.3, 4), dark_mat, U.xf(
		Vector3(x, top + 1.2, z), Vector3(0.0, PI / 4.0, 0.0), Vector3(1.0, 1.0, depth / width))))
	dark_parts.append(_part(U.box(Vector3(width * 0.05, 0.5, 0.05)), dark_mat, U.xf(Vector3(x, top + 2.6, z))))
	for i in 3:
		var offset := (float(i) - 1.0) * width * 0.28
		window_parts.append(_part(U.box(Vector3(width * 0.13, height * 0.16, 0.06)), window_mat, U.xf(
			Vector3(x + offset, top - height * 0.34, z + depth * 0.5 + 0.04))))


## One distant white tower: shaft, collar ring, torus band, dark spire.
static func _add_tower(white_parts: Array, dark_parts: Array, x: float, z: float,
		height: float, radius: float, white_mat: Material, dark_mat: Material) -> void:
	var base := -10.0
	white_parts.append(_part(U.cylinder(radius * 0.72, radius, height, 8), white_mat, U.xf(Vector3(x, base + height * 0.5, z))))
	white_parts.append(_part(U.cylinder(radius * 1.05, radius * 1.05, 0.5, 8), white_mat, U.xf(Vector3(x, base + height * 0.72, z))))
	white_parts.append(_part(U.torus(radius * 0.88, 0.14, 12), white_mat, U.xf(Vector3(x, base + height * 0.9, z))))
	dark_parts.append(_part(U.cone(radius * 0.9, 3.2, 4), dark_mat, U.xf(
		Vector3(x, base + height + 1.3, z), Vector3(0.0, PI / 4.0, 0.0))))


## Static instanced glow quads at fixed positions (bulbs, lamp glows).
static func _static_quad_field(parent: Node3D, mat: Material, positions: Array, size: float) -> void:
	var field := U.make_multimesh(U.quad(size, size), mat, positions.size())
	parent.add_child(field)
	var mm := field.multimesh
	for i in positions.size():
		var p: Vector3 = positions[i]
		mm.set_instance_transform(i, Transform3D(Basis(), p))
