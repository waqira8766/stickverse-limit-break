class_name DevProbe
extends Node3D
## Minimal real-fight world for the dev overlay: a lit stage, one live
## Battle/FighterSim pair and the DevOverlay wired to both. Used manually
## (godot scenes/dev/dev_probe.tscn → F3) and by godot/tests/dev_overlay_test.gd,
## which drives `manual_tick()` deterministically instead of `_process`.
##
## Not the fight scene: no rigs, arenas or VFX — just enough 3D for the
## wireframes and the input sampler to mean something.

const BattleLib := preload("res://scripts/combat/battle.gd")
const SimLib := preload("res://scripts/fighters/fighter_sim.gd")

var battle: Variant = null
var overlay: DevOverlay = null

var _setup_done := false
var _accum := 0.0
var _prev_held := 0


func _ready() -> void:
	setup()


## Idempotent build (public so `-s` headless runs and tests can force it —
## SceneTree._initialize defers _ready until the main loop starts).
func setup() -> void:
	if _setup_done:
		return
	_setup_done = true
	overlay = get_node_or_null("DevOverlay") as DevOverlay
	if overlay != null:
		overlay.setup()
	var def_a := _make_def("probe_alpha")
	var def_b := _make_def("probe_beta")
	var sim_a: FighterSim = SimLib.new(def_a, 0, Rng.new(101))
	var sim_b: FighterSim = SimLib.new(def_b, 1, Rng.new(202))
	battle = BattleLib.new(null, {"seed": 7})
	battle.start_match(def_a, def_b, {"sims": [sim_a, sim_b]})
	if overlay != null:
		overlay.set_battle(battle)
		# Wireframes must live in the fight's world transform, not overlay space.
		overlay.set_box_parent(self)
	_build_stage()


## Interactive pump: fixed-step accumulator consumes render delta (presentation
## side only — the sim itself never sees delta), then one overlay pump.
func _process(delta: float) -> void:
	_accum += delta
	while _accum >= SimConst.FIXED_DT:
		_accum -= SimConst.FIXED_DT
		battle.tick(_sample_keyboard_frame(), SimInput.EMPTY)
	if overlay != null:
		overlay.update_frame()


## One deterministic battle tick + caller-driven overlay pump (test seam).
func manual_tick(p1: Dictionary, p2: Dictionary) -> void:
	if battle == null:
		return
	battle.tick(p1, p2)


## Keyboard sample identical in spirit to TrainingScene: J light, K heavy,
## U/I specials, L block; `pressed` is the down-edge only.
func _sample_keyboard_frame() -> Dictionary:
	var held := 0
	if Input.is_physical_key_pressed(KEY_A): held |= SimConst.BTN.LEFT
	if Input.is_physical_key_pressed(KEY_D): held |= SimConst.BTN.RIGHT
	if Input.is_physical_key_pressed(KEY_W): held |= SimConst.BTN.UP
	if Input.is_physical_key_pressed(KEY_S): held |= SimConst.BTN.DOWN
	if Input.is_physical_key_pressed(KEY_J): held |= SimConst.BTN.LIGHT
	if Input.is_physical_key_pressed(KEY_K): held |= SimConst.BTN.HEAVY
	if Input.is_physical_key_pressed(KEY_U): held |= SimConst.BTN.SPECIAL1
	if Input.is_physical_key_pressed(KEY_I): held |= SimConst.BTN.SPECIAL2
	if Input.is_physical_key_pressed(KEY_L): held |= SimConst.BTN.BLOCK
	var pressed := held & ~_prev_held
	_prev_held = held
	var dir_x := (1.0 if (held & SimConst.BTN.RIGHT) != 0 else 0.0) \
		- (1.0 if (held & SimConst.BTN.LEFT) != 0 else 0.0)
	return SimInput.make(held, pressed, dir_x, 0.0)


func _build_stage() -> void:
	var cam := Camera3D.new()
	cam.name = "ProbeCamera"
	cam.position = Vector3(0.0, 2.6, 8.2)
	cam.rotation_degrees = Vector3(-12.0, 0.0, 0.0)
	add_child(cam)
	cam.current = true

	var light := DirectionalLight3D.new()
	light.name = "ProbeSun"
	light.rotation_degrees = Vector3(-52.0, -24.0, 0.0)
	add_child(light)

	var floor_mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(26.0, 0.2, 6.0)
	floor_mesh.mesh = box
	floor_mesh.position = Vector3(0.0, -0.1, 0.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.12, 0.13, 0.18)
	floor_mesh.material_override = mat
	add_child(floor_mesh)


func _make_def(id: String) -> Dictionary:
	return {
		"id": id,
		"name": id.capitalize(),
		"universe": "probe",
		"archetype": "balanced",
		"stats": {
			"maxHealth": 1000.0, "walkSpeed": 3.2, "runSpeed": 6.4,
			"jumpSpeed": 11.5, "weight": 1.0, "damageMultiplier": 1.0,
			"energyRegen": 0.05,
		},
		"style": {"energy": "#7dd87d", "palette": {"energy": "#7dd87d"}},
		"moves": [{
			"id": id + "_n0", "name": "Jab", "kind": "normal", "button": "light",
			"startup": 2, "active": 5, "recovery": 12, "duration": 19,
			"cost": 0, "cooldown": 0, "ground_ok": true, "air_ok": false,
			"hits": [{
				"id": id + "_n0_h0", "start": 2, "end": 7,
				"offset": [0.8, 1.1, 0.0], "radius": 0.42,
				"damage": 30.0, "hit_level": "mid", "hitstun": 12,
				"blockstun": 8, "hitstop": 4,
				"knockback": [2.0, 0.0, 0.0], "launch": false,
				"knockdown": false, "impact": "fist",
			}],
		}],
		"normalSet": {"lightChain": [id + "_n0"]},
		"specials": [], "ultimate": "", "forms": [],
	}
