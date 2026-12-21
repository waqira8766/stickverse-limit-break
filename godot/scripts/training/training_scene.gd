class_name TrainingScene
extends Node3D
## Self-contained training harness root (W28). Builds the world, the config
## panel and — ONLY when the real battle classes exist — the training loop.
## It consumes other workers' types through documented seams and degrades to a
## static demo when they are absent, so it never crashes a half-built project.
##
## SEAMS (full list in godot/docs/TRAINING.md):
##   - class_name "CelestialArena" (W13): instantiated if ClassDB knows it.
##   - class_name "FightCamera"    (W17): instantiated if ClassDB knows it.
##   - class_name "RigBuilder"     (W6):  `build(fighter_cfg) -> Node3D`.
##   - script res://scripts/combat/battle.gd (W3): preferred tick seam is
##     `simulate_tick(p1_frame: Dictionary, p2_frame: Dictionary)`.
##   - script res://scripts/fighters/fighter_sim.gd (W4): state Dictionaries
##     read via `fighter_state(index)` when present.

const TrainingConfigScript := preload("res://scripts/training/training_config.gd")
const TrainingDummyScript := preload("res://scripts/training/training_dummy.gd")
const FrameDataOverlayScript := preload("res://scripts/training/frame_data_overlay.gd")
const HitboxDebugScript := preload("res://scripts/training/hitbox_debug.gd")

## Sample move used by the overlay in static-demo mode (schema per CONTRACTS.md).
const DEMO_MOVE := {
	"id": "demo_n0", "name": "Jab", "startup": 5, "active": 4, "recovery": 16,
	"damage": 30, "hitstun": 12, "hitstop": 4, "guardDamage": 6,
	"reach": 1.1, "hitLevel": "mid",
}

var config: TrainingConfig
var dummy: TrainingDummy
var frame_overlay: FrameDataOverlay
var hitbox_debug: HitboxDebug
var _battle: Object = null
var _live_mode := false
var _last_p1_frame: Dictionary = SimInput.EMPTY
var _prev_held := 0
var _panel: VBoxContainer
var _input_label: Label
var _demo_bob_t := 0.0
var _demo_player: MeshInstance3D


func _ready() -> void:
	config = TrainingConfig.new()
	dummy = TrainingDummyScript.new(config)
	_build_world()
	_build_panel()
	_try_enter_live_mode()
	_apply_config()


func _exit_tree() -> void:
	Engine.time_scale = 1.0


# --- World ---------------------------------------------------------------

func _build_world() -> void:
	var arena := _try_spawn_class("CelestialArena")
	if arena == null:
		_build_fallback_floor()
	var cam := _try_spawn_class("FightCamera")
	if cam == null:
		var fallback := Camera3D.new()
		fallback.name = "FallbackCamera"
		fallback.position = Vector3(0.0, 3.4, 8.5)
		fallback.rotation_degrees = Vector3(-18.0, 0.0, 0.0)
		add_child(fallback)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-52.0, 24.0, 0.0)
	light.light_color = Color(1.0, 0.96, 0.9)
	light.shadow_enabled = true
	add_child(light)
	hitbox_debug = HitboxDebugScript.new()
	hitbox_debug.name = "HitboxDebug"
	add_child(hitbox_debug)


func _build_fallback_floor() -> void:
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(SimConst.Arena.MAX_X - SimConst.Arena.MIN_X + 6.0, 14.0)
	floor_mesh.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.14, 0.13, 0.2)
	floor_mesh.material_override = mat
	add_child(floor_mesh)
	# Static demo props: a "dummy" capsule and an idling player capsule.
	_demo_player = _capsule(Color(0.3, 0.55, 1.0))
	_demo_player.position = Vector3(-2.0, 1.0, 0.0)
	add_child(_demo_player)
	var prop := _capsule(Color(0.85, 0.4, 0.2))
	prop.position = Vector3(2.0, 1.0, 0.0)
	add_child(prop)


func _capsule(color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.35
	cap.height = 1.7
	mi.mesh = cap
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mi.material_override = mat
	return mi


## Spawns a foreign class by name if (and only if) it is registered.
func _try_spawn_class(class_name_str: String) -> Node:
	if not ClassDB.class_exists(class_name_str):
		return null
	var inst: Variant = ClassDB.instantiate(class_name_str)
	if inst == null or not (inst is Node):
		return null
	var node: Node = inst
	node.name = class_name_str
	add_child(node)
	# Optional rig seam (RigBuilder exposes build(fighter_cfg) -> Node3D).
	if node.has_method("build"):
		var rig: Variant = node.call("build", {})
		if rig is Node:
			add_child(rig)
	return node


# --- Panel -----------------------------------------------------------------

func _build_panel() -> void:
	var canvas := CanvasLayer.new()
	canvas.name = "TrainingUI"
	add_child(canvas)
	_panel = VBoxContainer.new()
	_panel.name = "Panel"
	_panel.position = Vector2(16.0, 16.0)
	_panel.custom_minimum_size = Vector2(360.0, 0.0)
	canvas.add_child(_panel)
	_add_title("TRAINING")
	var behaviour := OptionButton.new()
	for b_name in ["Stand", "Block all", "Crouch block", "Jab only", "Random AI"]:
		behaviour.add_item(b_name)
	behaviour.selected = int(config.dummy_behaviour)
	behaviour.item_selected.connect(func(idx: int) -> void: config.dummy_behaviour = idx)
	_panel.add_child(behaviour)
	_add_toggle("Infinite health", config.infinite_health, func(v: bool) -> void: config.infinite_health = v)
	_add_toggle("Infinite meter", config.infinite_meter, func(v: bool) -> void: config.infinite_meter = v)
	_add_toggle("Hitbox display", config.hitbox_display, func(v: bool) -> void: config.hitbox_display = v)
	_add_toggle("Frame data", config.frame_data_readout, func(v: bool) -> void: config.frame_data_readout = v)
	_add_toggle("Input display", config.input_display, func(v: bool) -> void: config.input_display = v)
	var slow := OptionButton.new()
	for s_name in ["Speed 1.0x", "Slow 0.5x", "Slow 0.25x"]:
		slow.add_item(s_name)
	slow.selected = int(config.slow_motion)
	slow.item_selected.connect(func(idx: int) -> void: config.slow_motion = idx)
	_panel.add_child(slow)
	frame_overlay = FrameDataOverlayScript.new()
	_panel.add_child(frame_overlay)
	frame_overlay.set_move(DEMO_MOVE)
	_input_label = Label.new()
	_panel.add_child(_input_label)
	config.changed.connect(_apply_config)


func _add_title(text: String) -> void:
	var label := Label.new()
	label.text = text
	_panel.add_child(label)


func _add_toggle(text: String, initial: bool, on_set: Callable) -> void:
	var check := CheckButton.new()
	check.text = text
	check.button_pressed = initial
	check.toggled.connect(on_set)
	_panel.add_child(check)


# --- Loop ------------------------------------------------------------------

## Live mode requires the real battle script; otherwise we stay a static demo.
func _try_enter_live_mode() -> void:
	var battle_script: Variant = load("res://scripts/combat/battle.gd")
	if battle_script == null or not (battle_script is Script):
		_live_mode = false
		return
	var candidate: Variant = (battle_script as Script).new()
	if candidate == null or not (candidate is Object) or not (candidate as Object).has_method("simulate_tick"):
		_live_mode = false
		return
	_battle = candidate
	if _battle is Node:
		add_child(_battle)
	_live_mode = true


func _physics_process(_delta: float) -> void:
	if _live_mode and _battle != null:
		var p1 := _sample_keyboard_frame()
		var p2 := dummy.tick()
		_last_p1_frame = p1
		# Preferred seam: battle.simulate_tick(p1_frame, p2_frame).
		_battle.call("simulate_tick", p1, p2)
		_enforce_infinite()
		_push_state_to_overlays()
	else:
		_static_demo_tick(_delta)


## P1 harness input: sampled once per tick into an immutable SimInput frame.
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
	var dir_x := (1.0 if (held & SimConst.BTN.RIGHT) != 0 else 0.0) - (1.0 if (held & SimConst.BTN.LEFT) != 0 else 0.0)
	var dir_y := 1.0 if (held & SimConst.BTN.DOWN) != 0 else 0.0
	# `pressed` is the down-edge only, matching human input semantics.
	var pressed := held & ~_prev_held
	_prev_held = held
	return SimInput.make(held, pressed, dir_x, dir_y)


## Config-driven restore hooks. Uses optional battle methods when present;
## otherwise silently skips (documented in TRAINING.md for the orchestrator).
func _enforce_infinite() -> void:
	if _battle == null:
		return
	if config.infinite_health and _battle.has_method("restore_health"):
		_battle.call("restore_health", 0)
	if config.infinite_meter and _battle.has_method("restore_meter"):
		_battle.call("restore_meter", 0)


func _push_state_to_overlays() -> void:
	if frame_overlay == null:
		return
	var attacker: Dictionary = {}
	var defender: Dictionary = {}
	if _battle != null and _battle.has_method("fighter_state"):
		var a: Variant = _battle.call("fighter_state", 0)
		var d: Variant = _battle.call("fighter_state", 1)
		if a is Dictionary:
			attacker = a
		if d is Dictionary:
			defender = d
	frame_overlay.set_live_state(attacker, defender)
	if hitbox_debug != null and config.hitbox_display:
		hitbox_debug.update_boxes([], [], [])


## Static demo: gentle idle bob, presentation-only (render delta is fine here).
func _static_demo_tick(delta: float) -> void:
	if _demo_player == null:
		return
	_demo_bob_t += delta
	_demo_player.position.y = 1.0 + sin(_demo_bob_t * 3.0) * 0.04


# --- Config application (presentation side) --------------------------------

func _apply_config() -> void:
	# Slow motion is PRESENTATION ONLY: Engine.time_scale stretches real time;
	# the sim still advances identical 60 Hz ticks (see TrainingConfig docs).
	Engine.time_scale = config.time_scale()
	if hitbox_debug != null:
		hitbox_debug.visible = config.hitbox_display
		if not config.hitbox_display:
			hitbox_debug.clear_boxes()
	if frame_overlay != null:
		frame_overlay.visible = config.frame_data_readout
	if _input_label != null:
		_input_label.visible = config.input_display
		if config.input_display and not _last_p1_frame.is_empty():
			_input_label.text = "P1 in: held %d pressed %d" % [int(_last_p1_frame.get("held", 0)), int(_last_p1_frame.get("pressed", 0))]
		elif config.input_display:
			_input_label.text = "P1 in: (static demo)"


func _process(_delta: float) -> void:
	if config != null and config.input_display and _input_label != null and not _last_p1_frame.is_empty():
		_input_label.text = "P1 in: held %d pressed %d" % [int(_last_p1_frame.get("held", 0)), int(_last_p1_frame.get("pressed", 0))]
