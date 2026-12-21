class_name CineBuilder
extends RefCounted
## Procedural ultimate-timeline generator. Emits a DISTINCT CineTimeline JSON
## per fighter id: structure comes from the fighter's ARCHETYPE profile, the
## envelope comes from the browser roster's ultimate data (name/kind/element/
## duration/damageMultiplier, read out of src/fighters/roster/universes/*.ts),
## and the per-id variation comes from Rng(id) — the same seeded xorshift the
## sim uses. Same id in → same timeline out, forever.
##
## Every generated timeline shares this spine (see docs/CINEMATICS.md):
##   announce -> letterbox -> opening cut -> charge clip -> sfx -> aura vfx
##   -> montage cuts+impacts -> domain_color + hold (the domain beat)
##   -> BURST BAR (6-12 rapid cuts) -> big impact -> finish set -> damage.
## The damage beat is the total scripted ultimate damage
## (round(maxHealth * damageMultiplier), the TS formula from
## src/abilities/Cinematics.ts) and is always the final beat.

const RngScript := preload("res://scripts/core/rng.gd")
const Schema := preload("res://scripts/cinematics/timeline_schema.gd")

## element -> #rrggbb, exact port of ELEMENT_COLORS in src/abilities/Cinematics.ts.
const ELEMENT_COLORS := {
	"fire": "#ff6a2a", "lightning": "#7dd9ff", "energy": "#ffd34d",
	"void": "#8f7bff", "water": "#57c8ff", "wind": "#b6f5d8",
	"ice": "#aeeaff", "haki": "#ff4f74", "stand": "#f0c96a",
	"spirit": "#d9f2ff", "gravity": "#b78cff", "blade": "#d6e7ff",
	"clone": "#ffb45e", "ash": "#ff8d5c", "sound": "#d4a6ff",
}

## Fallback roster (the browser build's 25 ids, in universe-file order).
## Values lifted from src/fighters/roster/universes/*.ts so the generator can
## run before W5 emits godot/data/fighters/*.json. `duration`/`damage_mult`
## come from each spec's ultimate block, `max_hp` from stats.maxHealth.
const ROSTER := {
	"ichigo": {"archetype": "rushdown", "universe": "bleach", "name": "ICHIGO", "max_hp": 980, "energy": "#7fb4ff", "ult_name": "Mugetsu", "ult_kind": "domain", "element": "void", "duration": 600, "damage_mult": 0.44},
	"aizen": {"archetype": "trickster", "universe": "bleach", "name": "AIZEN", "max_hp": 1010, "energy": "#b9a5ff", "ult_name": "Hogyoku Ascension", "ult_kind": "domain", "element": "void", "duration": 600, "damage_mult": 0.4},
	"kenpachi": {"archetype": "tank", "universe": "bleach", "name": "KENPACHI", "max_hp": 1180, "energy": "#e8b84a", "ult_name": "Bankai Rampage", "ult_kind": "rush", "element": "blade", "duration": 480, "damage_mult": 0.42},
	"byakuya": {"archetype": "speed", "universe": "bleach", "name": "BYAKUYA", "max_hp": 950, "energy": "#ffb7d0", "ult_name": "Shukei Hakuteiken", "ult_kind": "beam", "element": "blade", "duration": 540, "damage_mult": 0.4},
	"yamamoto": {"archetype": "zoner", "universe": "bleach", "name": "YAMAMOTO", "max_hp": 1080, "energy": "#ffb347", "ult_name": "Zanka no Tachi", "ult_kind": "domain", "element": "fire", "duration": 600, "damage_mult": 0.45},
	"goku": {"archetype": "balanced", "universe": "dragonball", "name": "GOKU", "max_hp": 1000, "energy": "#ffd34d", "ult_name": "Supreme Kamehameha", "ult_kind": "beam", "element": "energy", "duration": 540, "damage_mult": 0.37},
	"vegeta": {"archetype": "rushdown", "universe": "dragonball", "name": "VEGETA", "max_hp": 980, "energy": "#8fc2ff", "ult_name": "Final Explosion", "ult_kind": "domain", "element": "fire", "duration": 600, "damage_mult": 0.4},
	"broly": {"archetype": "grappler", "universe": "dragonball", "name": "BROLY", "max_hp": 1080, "energy": "#b3ff66", "ult_name": "Gigantic Catastrophe", "ult_kind": "rush", "element": "gravity", "duration": 480, "damage_mult": 0.43},
	"gohan": {"archetype": "speed", "universe": "dragonball", "name": "GOHAN", "max_hp": 950, "energy": "#ffe27a", "ult_name": "Special Beam Cannon", "ult_kind": "beam", "element": "energy", "duration": 540, "damage_mult": 0.41},
	"frieza": {"archetype": "zoner", "universe": "dragonball", "name": "FRIEZA", "max_hp": 930, "energy": "#d17bff", "ult_name": "Supernova", "ult_kind": "meteor", "element": "fire", "duration": 510, "damage_mult": 0.45},
	"jotaro": {"archetype": "rushdown", "universe": "jojo", "name": "JOTARO", "max_hp": 920, "energy": "#cdb2ff", "ult_name": "Star Platinum: The World", "ult_kind": "domain", "element": "stand", "duration": 540, "damage_mult": 0.39},
	"dio": {"archetype": "zoner", "universe": "jojo", "name": "DIO", "max_hp": 880, "energy": "#ffe27a", "ult_name": "The World", "ult_kind": "stand", "element": "stand", "duration": 540, "damage_mult": 0.4},
	"giorno": {"archetype": "trickster", "universe": "jojo", "name": "GIORNO", "max_hp": 900, "energy": "#ffe27a", "ult_name": "Return to Zero", "ult_kind": "domain", "element": "void", "duration": 600, "damage_mult": 0.36},
	"josuke": {"archetype": "stand", "universe": "jojo", "name": "JOSUKE", "max_hp": 960, "energy": "#d4b3ff", "ult_name": "Shining Restoration", "ult_kind": "barrage", "element": "spirit", "duration": 480, "damage_mult": 0.41},
	"diavolo": {"archetype": "speed", "universe": "jojo", "name": "DIAVOLO", "max_hp": 890, "energy": "#ff7a9c", "ult_name": "Crimson Fate", "ult_kind": "domain", "element": "void", "duration": 540, "damage_mult": 0.38},
	"naruto": {"archetype": "rushdown", "universe": "naruto", "name": "NARUTO", "max_hp": 1030, "energy": "#ffd34d", "ult_name": "Six Paths Barrage", "ult_kind": "barrage", "element": "spirit", "duration": 540, "damage_mult": 0.36},
	"sasuke": {"archetype": "speed", "universe": "naruto", "name": "SASUKE", "max_hp": 960, "energy": "#b65cff", "ult_name": "Indra's Arrow", "ult_kind": "beam", "element": "lightning", "duration": 600, "damage_mult": 0.39},
	"madara": {"archetype": "tank", "universe": "naruto", "name": "MADARA", "max_hp": 1140, "energy": "#ff5a3c", "ult_name": "Tengai Shinsei", "ult_kind": "meteor", "element": "gravity", "duration": 600, "damage_mult": 0.45},
	"kakashi": {"archetype": "balanced", "universe": "naruto", "name": "KAKASHI", "max_hp": 1000, "energy": "#9fe8ff", "ult_name": "Kamui Shuriken", "ult_kind": "beam", "element": "void", "duration": 540, "damage_mult": 0.38},
	"obito": {"archetype": "trickster", "universe": "naruto", "name": "OBITO", "max_hp": 1010, "energy": "#8f7bff", "ult_name": "Six Paths Cataclysm", "ult_kind": "domain", "element": "void", "duration": 600, "damage_mult": 0.42},
	"luffy": {"archetype": "rushdown", "universe": "onepiece", "name": "LUFFY", "max_hp": 1000, "energy": "#ffe9a8", "ult_name": "Bajrang Gun", "ult_kind": "meteor", "element": "haki", "duration": 540, "damage_mult": 0.4},
	"zoro": {"archetype": "weapon", "universe": "onepiece", "name": "ZORO", "max_hp": 1080, "energy": "#8fe36b", "ult_name": "King of Hell Three-Sword Serpent", "ult_kind": "rush", "element": "haki", "duration": 540, "damage_mult": 0.36},
	"sanji": {"archetype": "speed", "universe": "onepiece", "name": "SANJI", "max_hp": 940, "energy": "#ff6a1a", "ult_name": "Boeuf Burst", "ult_kind": "rush", "element": "fire", "duration": 480, "damage_mult": 0.35},
	"shanks": {"archetype": "balanced", "universe": "onepiece", "name": "SHANKS", "max_hp": 1020, "energy": "#ff4a4a", "ult_name": "Divine Departure", "ult_kind": "beam", "element": "haki", "duration": 540, "damage_mult": 0.4},
	"law": {"archetype": "trickster", "universe": "onepiece", "name": "LAW", "max_hp": 980, "energy": "#7fd8ff", "ult_name": "Puncture Wille", "ult_kind": "beam", "element": "void", "duration": 540, "damage_mult": 0.38},
}

## Archetype grammar. Field meanings:
##   tone           announce tone ("hero" | "void" | "omen" | "triumph")
##   opening/domain/finisher shots from CineTimeline.SHOTS
##   shots/burst_shots  cut pools (first `shots` entry opens the montage)
##   beat_gap       [min, max) ticks between montage cuts (pacing identity)
##   impact_count   [min, max) impact_frame beats sprinkled through montage
##   burst_cuts     [min, max) rapid cuts in the middle burst bar (task: 6-12)
##   burst_gap      [min, max) ticks between burst cuts
##   domain_hold    [min, max) hold ticks of the domain_color section
##   domain_strength [min, max) grade strength of domain_color
##   fov/fov_burst  [min, max) camera fov pools for montage/burst
##   roll           [-max, max) roll jitter degrees (identity: weapon spins,
##                  speed and trickster lean hard)
##   shake          [min, max) shake trauma per impact
##   speedlines     identity strength (0 = rare; >0.6 = burst ramp every cut)
##   hold_count     [min, max) extra dramatic hold beats in montage
##   fakeout        dark flash + inverted impact + silence before the burst
##   slam           slam_down finisher: ground burst + heavy shake + hold
##   burst_invert   alternate inverted impact frames in the burst (jarring)
##   domain_vfx/finish_vfx  vfx kinds for the domain/finish beats
##   vfx_pool       montage impact vfx kinds (all exist in the TS vfx set)
const PROFILES := {
	"rushdown": {
		"label": "Rushdown", "tone": "hero",
		"opening": "wide_establish", "domain": "over_shoulder", "finisher": "impact_push",
		"shots": ["close_face", "over_shoulder", "low_hero", "impact_push"],
		"burst_shots": ["close_face", "impact_push", "over_shoulder"],
		"beat_gap": [8, 15], "impact_count": [5, 8], "burst_cuts": [8, 12],
		"burst_gap": [2, 4], "domain_hold": [18, 30], "domain_strength": [0.35, 0.5],
		"fov": [22, 40], "fov_burst": [16, 26], "roll": [8.0, 8.0],
		"shake": [0.25, 0.6], "speedlines": 0.3, "hold_count": [0, 1],
		"fakeout": false, "slam": false, "burst_invert": false,
		"domain_vfx": "ultimate_energy_gather", "finish_vfx": "ultimate_finish",
		"vfx_pool": ["ultimate_rush", "ultimate_hit", "ultimate_teleport"],
	},
	"zoner": {
		"label": "Zoner", "tone": "omen",
		"opening": "wide_establish", "domain": "wide_establish", "finisher": "impact_push",
		"shots": ["wide_establish", "over_shoulder", "spin_orbit"],
		"burst_shots": ["wide_establish", "spin_orbit"],
		"beat_gap": [18, 30], "impact_count": [2, 4], "burst_cuts": [6, 8],
		"burst_gap": [5, 8], "domain_hold": [48, 80], "domain_strength": [0.6, 0.85],
		"fov": [34, 55], "fov_burst": [26, 40], "roll": [4.0, 4.0],
		"shake": [0.15, 0.5], "speedlines": 0.2, "hold_count": [1, 2],
		"fakeout": false, "slam": false, "burst_invert": false,
		"domain_vfx": "domain_open", "finish_vfx": "ultimate_sun_beam",
		"vfx_pool": ["domain_ring", "ultimate_energy_gather", "ultimate_hit"],
	},
	"grappler": {
		"label": "Grappler", "tone": "triumph",
		"opening": "low_hero", "domain": "low_hero", "finisher": "slam_down",
		"shots": ["low_hero", "over_shoulder", "slam_down"],
		"burst_shots": ["low_hero", "slam_down", "close_face"],
		"beat_gap": [14, 24], "impact_count": [3, 5], "burst_cuts": [6, 8],
		"burst_gap": [4, 7], "domain_hold": [30, 48], "domain_strength": [0.4, 0.6],
		"fov": [26, 44], "fov_burst": [20, 32], "roll": [6.0, 6.0],
		"shake": [0.5, 0.95], "speedlines": 0.25, "hold_count": [2, 3],
		"fakeout": false, "slam": true, "burst_invert": false,
		"domain_vfx": "ultimate_ground_burst", "finish_vfx": "ultimate_finish",
		"vfx_pool": ["ultimate_ground_burst", "ultimate_hit", "domain_ring"],
	},
	"tank": {
		"label": "Tank", "tone": "triumph",
		"opening": "low_hero", "domain": "low_hero", "finisher": "slam_down",
		"shots": ["low_hero", "wide_establish", "over_shoulder"],
		"burst_shots": ["low_hero", "wide_establish"],
		"beat_gap": [24, 40], "impact_count": [2, 4], "burst_cuts": [6, 7],
		"burst_gap": [6, 10], "domain_hold": [40, 64], "domain_strength": [0.45, 0.65],
		"fov": [28, 46], "fov_burst": [22, 34], "roll": [3.0, 3.0],
		"shake": [0.4, 0.9], "speedlines": 0.1, "hold_count": [2, 3],
		"fakeout": false, "slam": true, "burst_invert": false,
		"domain_vfx": "ultimate_energy_gather", "finish_vfx": "ultimate_finish",
		"vfx_pool": ["ultimate_ground_burst", "ultimate_energy_gather", "ultimate_hit"],
	},
	"weapon": {
		"label": "Weapon", "tone": "hero",
		"opening": "wide_establish", "domain": "spin_orbit", "finisher": "impact_push",
		"shots": ["spin_orbit", "over_shoulder", "close_face", "low_hero"],
		"burst_shots": ["spin_orbit", "close_face", "impact_push"],
		"beat_gap": [12, 20], "impact_count": [4, 6], "burst_cuts": [7, 10],
		"burst_gap": [3, 5], "domain_hold": [28, 44], "domain_strength": [0.5, 0.7],
		"fov": [24, 42], "fov_burst": [18, 30], "roll": [12.0, 12.0],
		"shake": [0.3, 0.7], "speedlines": 0.35, "hold_count": [1, 2],
		"fakeout": false, "slam": false, "burst_invert": false,
		"domain_vfx": "void_slash", "finish_vfx": "ultimate_finish",
		"vfx_pool": ["void_slash", "ultimate_hit", "ultimate_teleport"],
	},
	"stand": {
		"label": "Stand", "tone": "void",
		"opening": "wide_establish", "domain": "wide_establish", "finisher": "impact_push",
		"shots": ["close_face", "over_shoulder", "impact_push", "low_hero"],
		"burst_shots": ["close_face", "impact_push", "over_shoulder"],
		"beat_gap": [6, 12], "impact_count": [5, 7], "burst_cuts": [9, 12],
		"burst_gap": [2, 4], "domain_hold": [36, 56], "domain_strength": [0.65, 0.9],
		"fov": [20, 38], "fov_burst": [14, 24], "roll": [10.0, 10.0],
		"shake": [0.3, 0.7], "speedlines": 0.3, "hold_count": [1, 2],
		"fakeout": false, "slam": false, "burst_invert": true,
		"domain_vfx": "domain_open", "finish_vfx": "black_hole_collapse",
		"vfx_pool": ["void_threads", "ultimate_hit", "void_slash"],
	},
	"speed": {
		"label": "Speed", "tone": "hero",
		"opening": "low_hero", "domain": "low_hero", "finisher": "impact_push",
		"shots": ["close_face", "over_shoulder", "impact_push", "low_hero"],
		"burst_shots": ["close_face", "impact_push", "over_shoulder", "low_hero"],
		"beat_gap": [7, 13], "impact_count": [4, 7], "burst_cuts": [10, 12],
		"burst_gap": [2, 3], "domain_hold": [16, 28], "domain_strength": [0.3, 0.5],
		"fov": [18, 36], "fov_burst": [12, 22], "roll": [14.0, 14.0],
		"shake": [0.25, 0.6], "speedlines": 0.85, "hold_count": [0, 1],
		"fakeout": false, "slam": false, "burst_invert": false,
		"domain_vfx": "ultimate_rush", "finish_vfx": "ultimate_finish",
		"vfx_pool": ["ultimate_rush", "ultimate_teleport", "ultimate_hit"],
	},
	"trickster": {
		"label": "Trickster", "tone": "void",
		"opening": "wide_establish", "domain": "spin_orbit", "finisher": "impact_push",
		"shots": ["over_shoulder", "close_face", "low_hero", "spin_orbit"],
		"burst_shots": ["close_face", "over_shoulder", "impact_push"],
		"beat_gap": [9, 16], "impact_count": [3, 5], "burst_cuts": [7, 10],
		"burst_gap": [3, 6], "domain_hold": [24, 40], "domain_strength": [0.5, 0.75],
		"fov": [22, 44], "fov_burst": [16, 28], "roll": [16.0, 16.0],
		"shake": [0.2, 0.55], "speedlines": 0.3, "hold_count": [1, 2],
		"fakeout": true, "slam": false, "burst_invert": false,
		"domain_vfx": "void_pull", "finish_vfx": "black_hole_collapse",
		"vfx_pool": ["void_teleport", "void_pull", "ultimate_hit"],
	},
	"balanced": {
		"label": "Balanced", "tone": "hero",
		"opening": "wide_establish", "domain": "wide_establish", "finisher": "impact_push",
		"shots": ["low_hero", "over_shoulder", "close_face", "wide_establish"],
		"burst_shots": ["close_face", "low_hero", "impact_push"],
		"beat_gap": [12, 20], "impact_count": [3, 5], "burst_cuts": [7, 9],
		"burst_gap": [3, 6], "domain_hold": [28, 44], "domain_strength": [0.45, 0.65],
		"fov": [24, 44], "fov_burst": [18, 30], "roll": [8.0, 8.0],
		"shake": [0.25, 0.65], "speedlines": 0.3, "hold_count": [1, 2],
		"fakeout": false, "slam": false, "burst_invert": false,
		"domain_vfx": "ultimate_energy_gather", "finish_vfx": "ultimate_finish",
		"vfx_pool": ["ultimate_energy_gather", "ultimate_hit", "ultimate_charge_final"],
	},
}

const ARCHETYPE_ORDER: Array[String] = [
	"rushdown", "zoner", "grappler", "tank", "weapon", "stand", "speed",
	"trickster", "balanced",
]

## Roster ids in universe-file order (fallback when no fighter JSON exists yet).
static func known_ids() -> Array[String]:
	var ids: Array[String] = []
	for id in ROSTER:
		ids.append(str(id))
	return ids


static func archetype_for(fighter_id: String) -> String:
	var row: Dictionary = ROSTER.get(fighter_id, {})
	if row.has("archetype"):
		return str(row["archetype"])
	# Unknown id: deterministic pick so generated timelines are still stable.
	return ARCHETYPE_ORDER[RngScript.hash_text(fighter_id) % ARCHETYPE_ORDER.size()]


## Total scripted ultimate damage — the TS formula: round(maxHealth * mult).
static func ultimate_damage(fighter_id: String) -> int:
	var meta := _meta(fighter_id)
	return int(round(float(meta["max_hp"]) * float(meta["damage_mult"])))


## Build the full timeline dictionary for one fighter (serializable JSON).
static func build(fighter_id: String) -> Dictionary:
	var rng := RngScript.new(fighter_id)
	var meta := _meta(fighter_id)
	var profile: Dictionary = PROFILES[meta["archetype"]]
	var duration: int = int(meta["duration"])
	var color: String = _ultimate_color(meta)
	var seq := _Seq.new()

	# Author positions left-facing (attacker on the left); W16 mirrors x when
	# the attacker is on the right. Nominal staging copied from the TS build.
	var mirror := 1 if rng.next_uint() % 2 == 0 else -1
	var attacker_x := -3.1 * mirror
	var defender_x := 2.6 * mirror
	var hit_x := 2.2 * mirror

	# -- intro (fixed shape, jittered values) --------------------------------
	seq.at(0, "announce", {
		"text": str(meta["ult_name"]).to_upper(),
		"sub": "%s // %s" % [str(meta["universe"]).to_upper(), str(profile["label"]).to_upper()],
		"tone": str(profile["tone"]),
	})
	seq.at(1, "letterbox", {"amount": 1.0})
	seq.at(2, "camera_cut", {
		"shot": str(profile["opening"]),
		"fov": _f(rng.range(float(profile["fov"][0]), float(profile["fov"][1]))),
		"roll": 0.0,
	})
	seq.at(4, "animation", {"clip": "%s_ult_charge" % fighter_id, "layer": 0})
	seq.at(6, "sfx", {"id": "ultimate_start", "volume": 1.0, "pitch": _f(rng.range(0.9, 1.1))})
	seq.at(9, "vfx", {"kind": "ultimate_aura_start", "x": _f(attacker_x), "y": 1.0, "z": 0.0, "scale": 2.0})
	seq.next(2, "shake", {"trauma": _f(rng.range(0.1, 0.2))})

	# -- montage: archetype-paced cuts with impacts/holds/speedlines ---------
	var montage_end: int = maxi(seq.t + 1, int(duration * 0.50))
	var impacts_left: int = rng.int_in(int(profile["impact_count"][0]), int(profile["impact_count"][1]) + 1)
	var holds_left: int = rng.int_in(int(profile["hold_count"][0]), int(profile["hold_count"][1]) + 1)
	var cut_index := 0
	while seq.t < montage_end - int(profile["beat_gap"][1]) and cut_index < 12:
		cut_index += 1
		var shot: String = str(profile["shots"][0]) if cut_index == 1 else str(rng.pick(profile["shots"]))
		seq.next(rng.int_in(int(profile["beat_gap"][0]), int(profile["beat_gap"][1]) + 1), "camera_cut", {
			"shot": shot,
			"fov": _f(rng.range(float(profile["fov"][0]), float(profile["fov"][1]))),
			"roll": _f(rng.range(-float(profile["roll"][0]), float(profile["roll"][0]))),
		})
		if impacts_left > 0 and cut_index % 2 == 1:
			impacts_left -= 1
			seq.next(1, "impact_frame", {"strength": _f(rng.range(0.25, 0.55)), "invert": false})
			seq.next(1, "shake", {"trauma": _f(rng.range(float(profile["shake"][0]), float(profile["shake"][1])))})
			seq.next(1, "vfx", {
				"kind": str(rng.pick(profile["vfx_pool"])),
				"x": _f(hit_x + rng.range(-0.4, 0.4)), "y": _f(rng.range(1.0, 1.8)), "z": 0.0,
				"scale": _f(rng.range(0.9, 1.5)),
			})
			seq.next(1, "sfx", {"id": "cinematic_hit", "volume": 0.7, "pitch": _f(rng.range(0.85, 1.2))})
		elif holds_left > 0 and rng.chance(0.25):
			holds_left -= 1
			seq.next(1, "hold", {"ticks": rng.int_in(12, 32)})
		if float(profile["speedlines"]) > 0.0 and rng.chance(0.25 + 0.5 * float(profile["speedlines"])):
			seq.next(1, "speedlines", {"strength": _f(rng.range(float(profile["speedlines"]) * 0.5, float(profile["speedlines"])))})

	# -- domain section: domain_color + hold (every archetype) + reveal cut --
	seq.jump_to(maxi(seq.t + 1, int(duration * 0.52)))
	seq.next(1, "domain_color", {
		"color": color,
		"strength": _f(rng.range(float(profile["domain_strength"][0]), float(profile["domain_strength"][1]))),
	})
	seq.next(2, "vfx", {
		"kind": str(profile["domain_vfx"]),
		"x": _f(0.2 * mirror), "y": _f(rng.range(1.0, 1.6)), "z": 0.0,
		"scale": _f(rng.range(2.0, 3.2)),
	})
	seq.next(rng.int_in(2, 5), "hold", {"ticks": rng.int_in(int(profile["domain_hold"][0]), int(profile["domain_hold"][1]) + 1)})
	seq.next(rng.int_in(2, 5), "camera_cut", {
		"shot": str(profile["domain"]),
		"fov": _f(rng.range(float(profile["fov"][0]), float(profile["fov"][1]))),
		"roll": _f(rng.range(-float(profile["roll"][0]), float(profile["roll"][0]))),
	})
	seq.next(2, "shake", {"trauma": _f(rng.range(0.15, 0.35))})

	# -- trickster fake-out: big tell, silence, then the real burst ----------
	if bool(profile["fakeout"]):
		seq.next(rng.int_in(3, 6), "flash", {"color": "#05030c", "opacity": 0.8})
		seq.next(1, "impact_frame", {"strength": 0.65, "invert": true})
		seq.next(1, "shake", {"trauma": _f(rng.range(0.4, 0.6))})
		seq.next(1, "hold", {"ticks": rng.int_in(14, 22)})

	# -- burst bar: 6-12 rapid cuts, rising pitch and pressure ---------------
	seq.jump_to(maxi(seq.t + 1, int(duration * 0.62)))
	seq.at(seq.t, "animation", {"clip": "%s_ult_barrage" % fighter_id, "layer": 0})
	var burst_end: int = int(duration * 0.80)
	var burst_n: int = rng.int_in(int(profile["burst_cuts"][0]), int(profile["burst_cuts"][1]) + 1)
	for i in burst_n:
		if seq.t + 4 > burst_end:
			break
		seq.next(2 if i == 0 else rng.int_in(int(profile["burst_gap"][0]), int(profile["burst_gap"][1]) + 1), "camera_cut", {
			"shot": str(rng.pick(profile["burst_shots"])),
			"fov": _f(rng.range(float(profile["fov_burst"][0]), float(profile["fov_burst"][1]))),
			"roll": _f(rng.range(-float(profile["roll"][0]), float(profile["roll"][0]))),
		})
		var rising := float(i) / float(maxi(1, burst_n - 1))
		if i % 2 == 0 or i == burst_n - 1:
			seq.next(1, "impact_frame", {
				"strength": _f(0.3 + 0.4 * rising),
				"invert": bool(profile["burst_invert"]) and i % 4 == 3,
			})
			seq.next(1, "shake", {"trauma": _f(rng.range(float(profile["shake"][0]), float(profile["shake"][1])))})
			seq.next(1, "vfx", {
				"kind": str(rng.pick(profile["vfx_pool"])),
				"x": _f(hit_x + rng.range(-0.5, 0.5)), "y": _f(rng.range(1.0, 1.8)), "z": 0.0,
				"scale": _f(1.0 + rising),
			})
			seq.next(1, "sfx", {"id": "cinematic_hit", "volume": 0.7, "pitch": _f(0.9 + 0.5 * rising)})
		if float(profile["speedlines"]) >= 0.6:
			seq.next(1, "speedlines", {"strength": _f(0.5 + 0.5 * rising)})

	# -- post-burst punctuation: inverted impact + white flash + max shake ---
	seq.jump_to(maxi(seq.t + 1, int(duration * 0.82)))
	seq.next(1, "impact_frame", {"strength": 0.9, "invert": true})
	seq.next(1, "flash", {"color": "#ffffff", "opacity": 0.9})
	seq.next(1, "shake", {"trauma": _f(maxf(0.8, float(profile["shake"][1])))})
	seq.next(1, "speedlines", {"strength": 1.0})

	# -- finish set + the single final damage beat ----------------------------
	seq.jump_to(maxi(seq.t + 1, int(duration * 0.86)))
	seq.at(seq.t, "animation", {"clip": "%s_ult_finish" % fighter_id, "layer": 0})
	seq.next(2, "camera_cut", {
		"shot": str(profile["finisher"]),
		"fov": _f(rng.range(float(profile["fov_burst"][0]) + 2.0, float(profile["fov_burst"][1]))),
		"roll": _f(rng.range(-float(profile["roll"][0]) * 0.5, float(profile["roll"][0]) * 0.5)),
	})
	if bool(profile["slam"]):
		seq.next(3, "vfx", {"kind": "ultimate_ground_burst", "x": _f(defender_x), "y": 0.1, "z": 0.0, "scale": 3.0})
		seq.next(2, "shake", {"trauma": 0.95})
		seq.next(2, "hold", {"ticks": rng.int_in(10, 18)})
	seq.next(2, "sfx", {"id": "ultimate_finish", "volume": 1.2, "pitch": _f(rng.range(0.95, 1.05))})
	seq.next(2, "vfx", {
		"kind": str(profile["finish_vfx"]),
		"x": _f(0.2 * mirror), "y": _f(rng.range(1.2, 1.6)), "z": 0.0, "scale": 3.0,
	})
	seq.next(2, "flash", {"color": "#ffffff", "opacity": 0.95})
	seq.next(2, "shake", {"trauma": 1.0})
	seq.next(2, "speedlines", {"strength": 0.8})

	# The damage beat terminates the timeline; W16 applies it as an
	# unblockable critical and ends the cinematic.
	seq.at(duration, "damage", {
		"amount": int(round(float(meta["max_hp"]) * float(meta["damage_mult"]))),
		"unblockable": true,
	})

	return {
		"id": fighter_id,
		"archetype": str(meta["archetype"]),
		"source": Schema.SOURCE_GENERATED,
		"version": Schema.SCHEMA_VERSION,
		"title": str(meta["ult_name"]).to_upper(),
		"subtitle": "%s // %s" % [str(meta["universe"]).to_upper(), str(profile["label"]).to_upper()],
		"tone": str(profile["tone"]),
		"color": color,
		"accent": str(meta["energy"]),
		"duration_ticks": duration,
		"beats": seq.out,
	}


## Build timelines for every known roster id (fallback set or W5's exported set).
static func generate_all() -> Array[Dictionary]:
	var timelines: Array[Dictionary] = []
	for id in known_ids():
		timelines.append(build(id))
	return timelines


## Envelope values for one id, with deterministic fallbacks for ids that are
## not in the browser roster (so W5 can add fighters without touching this).
static func _meta(fighter_id: String) -> Dictionary:
	var row: Dictionary = ROSTER.get(fighter_id, {})
	return {
		"archetype": archetype_for(fighter_id),
		"universe": str(row.get("universe", "unknown")),
		"name": str(row.get("name", fighter_id.capitalize())),
		"max_hp": int(row.get("max_hp", 1000)),
		"energy": str(row.get("energy", "#ffd34d")),
		"ult_name": str(row.get("ult_name", "Limit Break")),
		"element": str(row.get("element", "energy")),
		"duration": int(row.get("duration", 540)),
		"damage_mult": float(row.get("damage_mult", 0.36)),
	}


## Exact TS color rule: void gets its own hue, then the element table, then
## the fighter's energy color (src/abilities/Cinematics.ts buildGeneratedScript).
static func _ultimate_color(meta: Dictionary) -> String:
	var element := str(meta["element"])
	if element == "void":
		return "#9d8dff"
	return str(ELEMENT_COLORS.get(element, meta["energy"]))


## 2-decimal float so the JSON stays clean and diffs stay readable.
static func _f(value: float) -> float:
	return snapped(value, 0.01)


## Strictly-increasing beat emitter; `jump_to` moves forward to a section
## boundary without ever going backwards.
class _Seq:
	extends RefCounted
	var t: int = 0
	var last: int = -1
	var out: Array = []

	func at(tick: int, kind: String, payload: Dictionary) -> void:
		# Generator-owned invariant: emitted ticks strictly increase. Emit at
		# `tick` when it is past the last emitted beat (tick 0 is a valid
		# first beat); otherwise clamp forward one tick so a section budget
		# can never collide with a previous beat.
		t = tick if tick > last else last + 1
		last = t
		out.append({"tick": t, "kind": kind, "payload": payload})

	func next(gap: int, kind: String, payload: Dictionary) -> void:
		at(t + maxi(1, gap), kind, payload)

	## Move the section cursor forward (never backwards); emits nothing.
	func jump_to(tick: int) -> void:
		t = maxi(t, tick)
