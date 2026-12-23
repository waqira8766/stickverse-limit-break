class_name FightScene
extends Node3D
## Playable battle scene root (W45 integration).
##
## Instantiates every fight subsystem behind an availability check and falls
## back to something visible when a module is missing, so the scene always
## loads and never crashes a half-built project:
##
##   StageManager (W13)   -> ArenaFx (W27) -> bare plane
##   LightingRig (W35)    -> one DirectionalLight3D
##   RigBuilder (W6)      -> SkeletonFactory+BodyMesh -> capsule
##   FighterAnimator (W7) -> rest stance (never a T-pose)
##   FightCamera (W17)    -> static Camera3D
##   VfxManager (W8)      -> ImpactFx + pooled layers + a bus router
##   BattleHud (W11)      -> (skipped; announce events just log)
##   AudioEngine (W14)    -> (skipped; SFX events just log)
##
## Nothing here mutates combat state; presentation only. The deterministic
## loop lives in MatchController (same module).

@export var auto_start := true
@export var default_p1_id := "goku"
@export var default_p2_id := "luffy"
@export var default_cpu := true
@export var default_ai_difficulty := "standard"
@export var default_quality := "high"

## Minimal spec used when a fighter JSON cannot be loaded. It synthesises a
## jab/heavy/blast kit so the fight stays playable without data files.
const FALLBACK_SPEC := {
	"id": "stick", "name": "Stick", "universe": "core", "archetype": "balanced",
	"stats": {"maxHealth": 1000, "walkSpeed": 3.2, "runSpeed": 6.4, "jumpSpeed": 11.2,
		"weight": 1.0, "damageMultiplier": 1.0, "energyRegen": 0.05},
	"style": {"bulk": 1.0, "hairType": "spiky", "outfit": "gi", "weapon": "none",
		"palette": {"primary": "#1a56db", "secondary": "#f59e0b", "accent": "#fbbf24",
			"skin": "#f3c9a5", "hair": "#231a10", "energy": "#ffcf5c"}},
	"normalSet": {"lightChain": ["fb_n0"], "heavy": "fb_n1", "forwardHeavy": "",
		"downHeavy": "", "airLight": "", "airHeavy": ""},
	"specials": ["fb_s0", "", "", ""], "ultimate": "", "forms": [], "moves": [
		{"id": "fb_n0", "name": "Jab", "kind": "normal", "startup": 5, "active": 4,
			"recovery": 12, "duration": 21, "damage": 30, "hitLevel": "mid",
			"hitOffsetX": 0.8, "hitOffsetY": 1.1, "hitRadius": 0.42, "hitstun": 12,
			"blockstun": 8, "hitstop": 4, "guardDamage": 6, "impact": "fist",
			"knockback": {"x": 2.2, "y": 0.0}, "launch": false, "knockdown": false,
			"chains": [], "airOk": false, "groundOk": true, "motion": "jab"},
		{"id": "fb_n1", "name": "Smash", "kind": "normal", "startup": 9, "active": 3,
			"recovery": 18, "duration": 30, "damage": 62, "hitLevel": "mid",
			"hitOffsetX": 0.95, "hitOffsetY": 1.15, "hitRadius": 0.5, "hitstun": 20,
			"blockstun": 12, "hitstop": 7, "guardDamage": 12, "impact": "heavy",
			"knockback": {"x": 4.5, "y": 2.0}, "launch": true, "knockdown": false,
			"chains": [], "airOk": false, "groundOk": true, "motion": "hammer"},
		{"id": "fb_s0", "name": "Blast", "kind": "special", "startup": 10, "active": 2,
			"recovery": 20, "duration": 32, "damage": 58, "hitLevel": "mid",
			"hitOffsetX": 1.0, "hitOffsetY": 1.1, "hitRadius": 0.5, "hitstun": 16,
			"blockstun": 10, "hitstop": 5, "guardDamage": 10, "impact": "energy",
			"knockback": {"x": 3.0, "y": 1.0}, "launch": false, "knockdown": false,
			"chains": [], "airOk": true, "groundOk": true, "motion": "palm",
			"ability": {"kind": "projectile", "element": "energy", "damage": 58,
				"speed": 14.0, "radius": 0.45, "projectileLife": 90, "color": "#ffcf5c"}},
	],
}

const QUALITY_TIERS := ["low", "medium", "high", "ultra"]

## Spawn registry: `class_name` when the global class cache knows it, else a
## direct script path. The cache goes stale between import passes (workers
## land files continuously), so every optional subsystem is probed through
## BOTH, and only when the script actually instantiates.
const SPAWN_PATHS := {
	"StageManager": "res://scripts/arenas/stage_manager.gd",
	"CelestialArena": "res://scripts/arenas/celestial_arena.gd",
	"LightingRig": "res://scripts/render_ext/lighting_rig.gd",
	"FightCamera": "res://scripts/camera/fight_camera.gd",
	"VfxManager": "res://scripts/vfx/vfx_manager.gd",
	"ImpactFx": "res://scripts/vfx/impact.gd",
	"ScreenFx": "res://scripts/vfx/screen_fx.gd",
	"ArenaFx": "res://scripts/vfx/arena_fx.gd",
	"BattleHud": "res://scripts/ui/hud/battle_hud.gd",
	"TouchControls": "res://scripts/ui/touch_controls.gd",
	"AudioEngine": "res://scripts/audio/audio_engine.gd",
	"RigBuilder": "res://scripts/render/rig_builder.gd",
}

## Contract bone names (CONTRACTS.md) used to build the animator bone map.
const CONTRACT_BONES := [
	"hips", "spine", "chest", "neck", "head",
	"shoulder_l", "shoulder_r", "upperarm_l", "upperarm_r",
	"lowerarm_l", "lowerarm_r", "hand_l", "hand_r",
	"thigh_l", "thigh_r", "shin_l", "shin_r", "foot_l", "foot_r",
	"hair_1", "hair_2", "hair_3", "hair_4", "sash_1", "sash_2",
	"weapon_l", "weapon_r",
]

var controller: MatchController = null
var camera: Camera3D = null
var hud: CanvasLayer = null
var screen_fx: CanvasLayer = null
var stage_manager: Node3D = null
var impact_fx: Node3D = null
var fx_layers: Node3D = null
var particles_fx: Node3D = null
var afterimages_fx: Node3D = null
var audio_engine: Node = null
var touch_controls: Control = null
var touch_source: RefCounted = null

var _stage_root: Node3D = null
var _fighters_root: Node3D = null
var _fx_root: Node3D = null
var _ui_root: Node = null
var _lighting: Node = null
var _lighting_rig: Node3D = null
var _arena_fx: RefCounted = null
var _audio_attach: RefCounted = null
var _fx_elapsed := 0.0
var _vfx_router_on := false
var _missing_tags := {}


func _ready() -> void:
	_ensure_containers()
	_build_stage()
	_build_lighting()
	_build_camera()
	_build_vfx()
	_build_hud()
	_build_audio()
	_build_touch()
	_build_controller()
	if auto_start:
		start_match({})


func _exit_tree() -> void:
	if audio_engine != null:
		_duck_call(audio_engine, ["dispose"], [])
		audio_engine = null
	_audio_attach = null


func _process(delta: float) -> void:
	var paused := controller != null and controller.is_paused()
	if not paused:
		_fx_elapsed += delta
	_tick_presentation(delta, _fx_elapsed)


# --------------------------------------------------------------------------- #
# Public surface (the orchestrator may call these on the scene root)
# --------------------------------------------------------------------------- #

func start_match(config: Dictionary = {}) -> void:
	var merged := {
		"p1_id": default_p1_id,
		"p2_id": default_p2_id,
		"cpu": default_cpu,
		"ai_difficulty": default_ai_difficulty,
		"quality": default_quality,
		"seed": "limit-break",
	}
	for key in config.keys():
		merged[key] = config[key]
	var stage_id := String(merged.get("stage", "celestial-torii"))
	if stage_manager != null:
		_duck_call(stage_manager, ["set_stage"], [stage_id])
	if _lighting_rig != null:
		_duck_call(_lighting_rig, ["set_theme_palette_name"], [stage_id])
	if audio_engine != null:
		_duck_call(audio_engine, ["start_music"], ["battle"])
	if controller != null:
		controller.start_match(merged)


func rematch() -> void:
	if controller != null:
		controller.rematch()


func set_paused(value: bool) -> void:
	if controller != null:
		controller.set_paused(value)


# --------------------------------------------------------------------------- #
# Containers (declared in fight.tscn; created here when the tscn is bare)
# --------------------------------------------------------------------------- #

func _ensure_containers() -> void:
	_stage_root = _container_node("World/Stage", true)
	_fighters_root = _container_node("World/Fighters", true)
	_fx_root = _container_node("World/Fx", true)
	_ui_root = _container_node("Ui", false)


func _container_node(path: String, _spatial: bool) -> Node3D:
	var found := get_node_or_null(NodePath(path))
	if found is Node3D:
		return found
	# A Node3D works as a parent for CanvasLayer/UI children too, so one type
	# keeps the fallback simple when the .tscn is missing its containers.
	var node := Node3D.new()
	node.name = String(path.get_file())
	var parent := get_node_or_null(NodePath(path.get_base_dir()))
	if parent == null:
		parent = self
	(parent as Node).add_child(node)
	return node


func get_fighters_root() -> Node3D:
	return _fighters_root


# --------------------------------------------------------------------------- #
# Subsystem construction (each step optional; each logs once when missing)
# --------------------------------------------------------------------------- #

func _build_stage() -> void:
	for class_name_str in ["StageManager", "CelestialArena", "ArenaStage", "ArenaManager"]:
		var node := _try_spawn_class(class_name_str)
		if node != null:
			if node is Node3D:
				stage_manager = node as Node3D
			_stage_root.add_child(node)
			return
	_log_missing("StageManager (W13)")
	# Fallback 1: W27's procedural sky/fog helpers.
	var arena_fx: Variant = _try_make("ArenaFx")
	if arena_fx is RefCounted:
		_arena_fx = arena_fx
		var palette := {
			"sky": Color("#141b33"), "cloud": Color("#3a4a7a"),
			"fog": Color("#0c1020"), "water": Color("#1b3b6f"),
			"sun": Color("#ffd9a0"), "energy": Color("#ffcf5c"),
		}
		var sky: Variant = _duck_call(arena_fx, ["build_sky"], ["torii", palette])
		if sky is MeshInstance3D:
			_stage_root.add_child(sky as MeshInstance3D)
		var fog: Variant = _duck_call(arena_fx, ["build_fog"], [palette])
		if fog is MeshInstance3D:
			_stage_root.add_child(fog as MeshInstance3D)
		return
	_log_missing("ArenaFx (W27)")
	# Fallback 2: bare plane.
	var floor_mesh := MeshInstance3D.new()
	floor_mesh.name = "FallbackFloor"
	var plane := PlaneMesh.new()
	plane.size = Vector2(SimConst.Arena.MAX_X - SimConst.Arena.MIN_X + 6.0, 16.0)
	floor_mesh.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.14, 0.13, 0.2)
	floor_mesh.material_override = mat
	_stage_root.add_child(floor_mesh)


func _build_lighting() -> void:
	if stage_manager != null:
		return  # StageManager/CelestialArena already owns ArenaEnvironment (BG_SKY) and lights.
	var node := _try_spawn_class("LightingRig")
	if node is Node3D:
		_lighting_rig = node as Node3D
		_stage_root.add_child(_lighting_rig)
		return
	_log_missing("LightingRig (W35)")
	var light := DirectionalLight3D.new()
	light.name = "FallbackLight"
	light.rotation_degrees = Vector3(-52.0, 24.0, 0.0)
	light.light_color = Color(1.0, 0.96, 0.9)
	light.light_energy = 1.1
	light.shadow_enabled = true
	_stage_root.add_child(light)
	var fill := OmniLight3D.new()
	fill.name = "FallbackFill"
	fill.light_energy = 0.35
	fill.omni_range = 26.0
	fill.position = Vector3(-7.0, 5.5, 6.0)
	_stage_root.add_child(fill)


func _build_camera() -> void:
	var node := _try_spawn_class("FightCamera")
	if node is Camera3D:
		camera = node as Camera3D
		_stage_root.add_child(camera)
		camera.make_current()
		return
	_log_missing("FightCamera (W17)")
	var fallback := Camera3D.new()
	fallback.name = "FallbackCamera"
	fallback.position = Vector3(0.0, 3.4, 9.5)
	fallback.rotation_degrees = Vector3(-16.0, 0.0, 0.0)
	_stage_root.add_child(fallback)
	camera = fallback
	camera.make_current()


func _build_vfx() -> void:
	var manager := _try_spawn_class("VfxManager")
	if manager != null:
		_fx_root.add_child(manager)
		return  # A real manager subscribes to the bus itself; no router needed.
	_log_missing("VfxManager (W8)")
	# Assemble the available W8/W27 pieces individually.
	var impact := _try_spawn_class("ImpactFx")
	if impact is Node3D:
		impact_fx = impact
		_fx_root.add_child(impact)
	else:
		_log_missing("ImpactFx (W8)")
	var layers: Variant = _safe_instance("res://scripts/vfx/layers.gd")
	if layers is Node3D:
		fx_layers = layers as Node3D
		_fx_root.add_child(fx_layers)
		fx_layers.set_name("FxLayers")
	else:
		_log_missing("vfx layers (W8)")
	var particles: Variant = _safe_instance("res://scripts/vfx/particles.gd")
	if particles is Node3D:
		particles_fx = particles as Node3D
		_fx_root.add_child(particles_fx)
	var after: Variant = _safe_instance("res://scripts/vfx/afterimages.gd")
	if after is Node3D:
		afterimages_fx = after as Node3D
		_fx_root.add_child(afterimages_fx)
	# Screen fx subscribes itself to the bus (flash/letterbox/shake visuals).
	var screen: Variant = _try_spawn_class("ScreenFx")
	if screen is CanvasLayer:
		screen_fx = screen as CanvasLayer
		_ui_root.add_child(screen_fx)
	else:
		_log_missing("ScreenFx (W27)")
	_route_vfx_events()


func _build_hud() -> void:
	var node := _try_spawn_class("BattleHud")
	if node is CanvasLayer:
		hud = node as CanvasLayer
		_ui_root.add_child(hud)
		return
	_log_missing("BattleHud (W11)")


func _build_audio() -> void:
	for class_name_str in ["AudioEngine", "GameAudio", "AudioDirector"]:
		var node := _try_spawn_class(class_name_str)
		if node is Node:
			audio_engine = node
			_ui_root.add_child(node)
			_duck_call(audio_engine, ["init"], [])
			var attach_inst: Variant = _safe_instance("res://scripts/audio/audio_attach.gd")
			var bus := event_bus()
			if attach_inst is RefCounted and bus != null:
				_audio_attach = attach_inst as RefCounted
				_duck_call(_audio_attach, ["attach"], [audio_engine, bus])
			return
	_log_missing("AudioEngine (W14)")


func _build_touch() -> void:
	if not (OS.has_feature("android") or OS.has_feature("ios") or OS.has_feature("web_android") or OS.has_feature("web_ios")):
		return
	var src: Variant = _safe_instance("res://scripts/input/touch_source.gd")
	if src is RefCounted:
		touch_source = src as RefCounted
	var overlay: Variant = null
	if ResourceLoader.exists("res://scenes/ui/touch_overlay.tscn"):
		overlay = load("res://scenes/ui/touch_overlay.tscn").instantiate()
	if overlay is Control:
		touch_controls = overlay
	elif ClassDB.class_exists("TouchControls"):
		var inst: Variant = ClassDB.instantiate("TouchControls")
		if inst is Control:
			touch_controls = inst
	if touch_controls == null:
		_log_missing("TouchControls (W15)")
		return
	touch_controls.name = "TouchOverlay"
	if touch_controls is Control:
		(touch_controls as Control).set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui_root.add_child(touch_controls)
	if touch_source != null:
		_duck_call(touch_controls, ["set_source"], [touch_source])
	_duck_call(touch_controls, ["set_active", "activate"], [true])
	touch_controls.visible = true


func _build_controller() -> void:
	controller = MatchController.new()
	controller.name = "MatchController"
	add_child(controller)
	controller.setup(self)


# --------------------------------------------------------------------------- #
# Fighter data
# --------------------------------------------------------------------------- #

## Loads a fighter spec by id from godot/data/fighters/<id>.json, falling back
## to the built-in kit (plus the requested id/name) when data is missing.
func load_fighter_spec(fighter_id: String) -> Dictionary:
	var spec: Dictionary = FALLBACK_SPEC.duplicate(true)
	if str(fighter_id) != "":
		var path := "res://data/fighters/%s.json" % str(fighter_id)
		if ResourceLoader.exists(path) or FileAccess.file_exists(path):
			var file := FileAccess.open(path, FileAccess.READ)
			if file != null:
				var parsed: Variant = JSON.parse_string(file.get_as_text())
				file.close()
				if parsed is Dictionary and not (parsed as Dictionary).is_empty():
					return parsed as Dictionary
			_log_missing("fighter json '%s'" % str(fighter_id))
		else:
			_log_missing("fighter json '%s'" % str(fighter_id))
	spec["id"] = str(fighter_id) if str(fighter_id) != "" else "stick"
	spec["name"] = String(spec.get("name", spec["id"]))
	return spec


# --------------------------------------------------------------------------- #
# Fighter views (rig + animator; visible by default, always)
# --------------------------------------------------------------------------- #

## Builds one fighter view record:
##   { index, spec, node, rig_root, skeleton, animator, clips, rig, raw_moves }
## `node` is positioned by MatchController from sim state; `rig_root` carries
## the animator's authored root offset. Both stay visible unless a real
## ragdoll takes over (KO contract).
func create_fighter_view(spec: Dictionary, index: int, quality: int) -> Dictionary:
	var node := Node3D.new()
	node.name = "Fighter%d" % (index + 1)
	var rig_root := Node3D.new()
	rig_root.name = "Rig"
	rig_root.visible = true
	node.add_child(rig_root)
	var gap := float(SimConst.Arena.START_GAP)
	node.position = Vector3(-gap if index == 0 else gap, 0.0, 0.0)
	node.rotation.y = (PI * 0.5) if index == 0 else (-PI * 0.5)
	_fighters_root.add_child(node)

	var view := {
		"index": index,
		"spec": spec,
		"node": node,
		"rig_root": rig_root,
		"skeleton": null,
		"animator": null,
		"clips": {},
		"rig": {},
		"raw_moves": _raw_moves_of(spec),
		"form_layer": null,
		"applied_form_index": -2,
		"shadow_blob": null,
		"ragdoll": null,
		"ragdoll_attempted": false,
		"hidden_for_ragdoll": false,
	}

	var skeleton: Skeleton3D = _build_skeleton(spec, quality, view, rig_root)
	view["skeleton"] = skeleton
	if skeleton != null:
		view["animator"] = _build_animator(spec, skeleton, rig_root, view, index)
	else:
		_log_missing("fighter rig (W6)")
	var form_layer: Variant = _safe_instance("res://scripts/render_ext/form_layer.gd")
	var rig_dict: Variant = view.get("rig", {})
	if form_layer is Object and rig_dict is Dictionary and not (rig_dict as Dictionary).is_empty():
		_duck_call(form_layer, ["attach"], [rig_dict])
		view["form_layer"] = form_layer
	var blob: Variant = _safe_instance("res://scripts/render_ext/shadow_blob.gd")
	if blob is Node3D and _stage_root != null:
		var blob_node := blob as Node3D
		blob_node.name = "ShadowBlobP%d" % (index + 1)
		_stage_root.add_child(blob_node)
		_duck_call(blob_node, ["set_enabled"], [true])
		view["shadow_blob"] = blob_node
	return view


func _raw_moves_of(spec: Dictionary) -> Dictionary:
	var out := {}
	var moves: Variant = spec.get("moves", [])
	if moves is Array:
		for entry in moves as Array:
			if entry is Dictionary:
				var move: Dictionary = entry
				var move_id := String(move.get("id", ""))
				if move_id != "":
					out[move_id] = move
	return out


func _build_skeleton(spec: Dictionary, quality: int, view: Dictionary, rig_root: Node3D) -> Skeleton3D:
	var style: Variant = spec.get("style", {})
	# Preferred: W6's RigBuilder (build(...) -> Node3D or rig Dictionary).
	var builder: Variant = _try_make("RigBuilder")
	if builder is Object:
		var built: Variant = _duck_call(builder, ["build"], [spec, quality])
		built = built if built != null else _duck_call(builder, ["build"], [spec])
		built = built if built != null else _duck_call(builder, ["build"], [style, quality])
		var skeleton := _adopt_built_rig(built, rig_root, view)
		if skeleton != null:
			return skeleton
	# Fallback: the landed W6 parts (factory + body mesh), driven dynamically.
	var factory: Variant = _safe_instance("res://scripts/render/skeleton_factory.gd")
	var skeleton: Skeleton3D = null
	if factory is Object:
		var built: Variant = _duck_call(factory, ["build_skeleton"], [style])
		if built is Skeleton3D:
			skeleton = built
			rig_root.add_child(skeleton)
			skeleton.reset_bone_poses()
			_apply_default_stance(factory, skeleton)
	if skeleton == null:
		_build_capsule_fallback(spec, rig_root)
		return null
	_attach_body_mesh(spec, skeleton, quality)
	return skeleton


## Adopts whatever RigBuilder returned (Node3D subtree or rig Dictionary).
func _adopt_built_rig(built: Variant, rig_root: Node3D, view: Dictionary) -> Skeleton3D:
	if built is Node3D:
		rig_root.add_child(built as Node3D)
		var skeleton := _find_skeleton(built as Node3D)
		view["rig"] = {"root": built, "skeleton": skeleton}
		return skeleton
	if built is Dictionary:
		var rig: Dictionary = built
		view["rig"] = rig
		var skeleton: Variant = rig.get("skeleton", null)
		var root: Variant = rig.get("root", null)
		if root is Node3D and (root as Node3D).get_parent() == null:
			rig_root.add_child(root as Node3D)
		if skeleton is Skeleton3D:
			if (skeleton as Skeleton3D).get_parent() == null:
				rig_root.add_child(skeleton as Skeleton3D)
			return skeleton
	return null


func _find_skeleton(from: Node) -> Skeleton3D:
	if from is Skeleton3D:
		return from
	for child in from.get_children():
		var found := _find_skeleton(child)
		if found != null:
			return found
	return null


func _apply_default_stance(factory: Variant, skeleton: Skeleton3D) -> void:
	var stance: Variant = _duck_call(factory, ["default_stance"], [])
	if stance is Dictionary and not (stance as Dictionary).is_empty():
		_duck_call(factory, ["apply_pose_degrees"], [skeleton, stance])


func _attach_body_mesh(spec: Dictionary, skeleton: Skeleton3D, quality: int) -> void:
	var style: Variant = spec.get("style", {})
	var style_helper: Variant = _safe_instance("res://scripts/render/rig_style.gd")
	var style_data: Variant = _duck_call(style_helper, ["from_style"], [style])
	if style_data == null:
		style_data = style_helper
	var body: Variant = _safe_instance("res://scripts/render/body_mesh.gd", [style_data, skeleton, quality])
	if not (body is Object):
		_log_missing("BodyMesh (W6)")
		return
	var bucket: Variant = _duck_call(body, ["build"], [])
	if not (bucket is Object):
		return
	var mesh: Variant = _duck_call(bucket, ["commit"], [])
	if not (mesh is ArrayMesh):
		return
	var mi := MeshInstance3D.new()
	mi.name = "Body"
	mi.mesh = mesh as ArrayMesh
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.9
	mi.material_override = mat
	skeleton.add_child(mi)
	# Skinning binds through the parent Skeleton3D path.
	mi.skeleton = mi.get_path_to(skeleton)


func _build_capsule_fallback(spec: Dictionary, rig_root: Node3D) -> void:
	var style: Variant = spec.get("style", {})
	var palette: Variant = {}
	if style is Dictionary:
		palette = (style as Dictionary).get("palette", {})
	var primary := Color("#1a56db")
	if palette is Dictionary and (palette as Dictionary).has("primary"):
		primary = Color.from_string(String((palette as Dictionary)["primary"]), primary)
	var mi := MeshInstance3D.new()
	mi.name = "FallbackBody"
	var cap := CapsuleMesh.new()
	cap.radius = 0.34
	cap.height = 1.7
	mi.mesh = cap
	mi.position = Vector3(0.0, 0.95, 0.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = primary
	mi.material_override = mat
	rig_root.add_child(mi)


func _build_animator(spec: Dictionary, skeleton: Skeleton3D, rig_root: Node3D, view: Dictionary, index: int) -> Variant:
	var animator: Variant = _safe_instance("res://scripts/animation/animator.gd")
	if not (animator is Object):
		_log_missing("FighterAnimator (W7)")
		return null
	var bones := {}
	for i in skeleton.get_bone_count():
		bones[skeleton.get_bone_name(i)] = i
	var rig := {
		"skeleton": skeleton,
		"root": rig_root,
		"bones": bones,
	}
	var existing: Dictionary = view.get("rig", {})
	for key in existing.keys():
		if not rig.has(key):
			rig[key] = existing[key]
	view["rig"] = rig
	_duck_call(animator, ["attach"], [rig])
	var clips := _compile_clips(spec, index)
	view["clips"] = clips
	_duck_call(animator, ["bind_clips"], [clips])
	if clips.is_empty():
		# No clips compiled: hold the rest stance so the rig is never a T-pose.
		var factory: Variant = _safe_instance("res://scripts/render/skeleton_factory.gd")
		if factory is Object:
			_apply_default_stance(factory, skeleton)
	return animator


func _compile_clips(spec: Dictionary, index: int) -> Dictionary:
	var clips := {}
	var pose_lib: Variant = _safe_instance("res://scripts/animation/pose_library.gd")
	var compiler: Variant = _safe_instance("res://scripts/animation/clip_compiler.gd")
	if not (pose_lib is Object) or not (compiler is Object):
		_log_missing("PoseLibrary/ClipCompiler (W7)")
		return clips
	var profile: Variant = _duck_call(pose_lib, ["derive_profile_from_spec"], [spec])
	if not (profile is Dictionary) or (profile as Dictionary).is_empty() or not (profile as Dictionary).has("idle_ticks"):
		profile = _duck_call(pose_lib, ["derive_motion_profile"], [spec.get("style", {}), String(spec.get("archetype", "balanced")), String(spec.get("id", ""))])
	if not (profile is Dictionary) or not (profile as Dictionary).has("idle_ticks"):
		_log_missing("motion profile (W7)")
		return clips
	var seed_text := "%s:%d" % [String(spec.get("id", "fighter")), index]
	var common: Variant = _duck_call(compiler, ["compile_common"], [profile])
	if common is Dictionary:
		clips = common
	# One action clip per authored move so every attack reads on screen.
	var moves: Variant = spec.get("moves", [])
	if moves is Array:
		for entry in moves as Array:
			if not (entry is Dictionary):
				continue
			var move: Dictionary = entry
			var move_id := String(move.get("id", ""))
			if move_id == "" or clips.has(move_id):
				continue
			var move_seed := seed_text + ":" + move_id
			var ability: Variant = move.get("ability", null)
			var kind := String(move.get("kind", "normal"))
			var clip: Variant = null
			if kind == "special" and ability is Dictionary:
				clip = _duck_call(compiler, ["build_special_clip"],
					[move_id, move, String((ability as Dictionary).get("kind", "beam")), profile, move_seed])
			if clip == null:
				var motion := String(move.get("animation", move.get("motion", "jab")))
				var normalized: Variant = _duck_call(pose_lib, ["normalize_motion"], [motion])
				if not (normalized is String) or String(normalized) == "":
					normalized = motion
				var heavy := float(move.get("damage", 0.0)) >= 60.0
				var air := bool(move.get("airOk", move.get("air_ok", false)))
				var poses: Variant = _duck_call(pose_lib, ["build_strike_poses"],
					[profile, normalized, move_seed, {"heavy": heavy}])
				if poses is Dictionary and (poses as Dictionary).has("contact"):
					clip = _duck_call(compiler, ["build_move_clip"], [move_id, move, poses, move_seed, air])
			if clip is Dictionary:
				clips[move_id] = clip
	return clips


func clear_fighter_views(views: Array) -> void:
	for entry in views:
		if not (entry is Dictionary):
			continue
		var view: Dictionary = entry
		var blob: Variant = view.get("shadow_blob", null)
		if blob is Node and is_instance_valid(blob as Node):
			(blob as Node).queue_free()
		var node: Variant = view.get("node", null)
		if node is Node:
			(node as Node).queue_free()
		view.clear()


# --------------------------------------------------------------------------- #
# Presentation ticking + the vfx bus router
# --------------------------------------------------------------------------- #

func _tick_presentation(delta: float, elapsed: float) -> void:
	if stage_manager != null:
		_duck_call(stage_manager, ["update"], [delta, elapsed])
	if _lighting_rig != null:
		_duck_call(_lighting_rig, ["update"], [delta, elapsed])
	if _arena_fx != null:
		_duck_call(_arena_fx, ["update"], [delta, elapsed])
	if impact_fx != null:
		_duck_call(impact_fx, ["update"], [delta, elapsed])
	if particles_fx != null:
		_duck_call(particles_fx, ["advance", "update"], [delta, elapsed])
	if afterimages_fx != null:
		_duck_call(afterimages_fx, ["update"], [delta, elapsed])
	if controller != null and controller.battle != null:
		var fighters: Array = controller.battle.get("fighters")
		for i in controller.views.size():
			var view: Dictionary = controller.views[i]
			var fl: Variant = view.get("form_layer", null)
			if fl is Object:
				var attacking := false
				if i < fighters.size() and fighters[i] is Dictionary:
					attacking = String((fighters[i] as Dictionary).get("state", "")) == "attack"
				_duck_call(fl, ["update"], [delta, elapsed, attacking])


## Bridges SvcEvents "vfx" payloads to the pooled fx nodes until a real
## VfxManager (W8) exists and takes over the subscription itself.
func _route_vfx_events() -> void:
	var bus := event_bus()
	if bus == null:
		return
	bus.subscribe(&"vfx", Callable(self, "_on_vfx_event"))
	_vfx_router_on = true


func _on_vfx_event(payload: Dictionary) -> void:
	if not _vfx_router_on:
		return
	var kind := String(payload.get("kind", ""))
	if kind == "":
		return
	var pos := Vector3(
		float(payload.get("x", 0.0)),
		float(payload.get("y", 0.0)),
		float(payload.get("z", 0.0)))
	var color := Color.from_string(String(payload.get("color", "#ffcf5c")), Color("#ffcf5c"))
	var scale_value := clampf(float(payload.get("scale", 1.0)), 0.2, 2.5)
	if impact_fx != null:
		var facing := int(payload.get("dirX", 1))
		var normal := Vector3(-float(facing), 0.35, 0.9).normalized()
		_duck_call(impact_fx, ["spawn_hit", "impact"], [pos, normal, scale_value, kind, color])
	if fx_layers != null:
		var strength := clampf(float(payload.get("intensity", scale_value)), 0.3, 1.6)
		if kind in ["shockwave", "ko_burst", "transform_burst", "transform_ring",
				"jump_ring", "counter_reflect", "projectile_hit"]:
			_duck_call(fx_layers, ["spawn_ring"], [pos, color, 0.25, 0.9 + scale_value * 0.9, strength])
		elif kind in ["dash_burst", "air_dash", "teleport_streak", "behind_teleport"]:
			_duck_call(fx_layers, ["spawn_smear"], [pos, color, scale_value, float(payload.get("dirX", 1.0)) * PI * 0.5, 0.22])
		elif kind in ["ground_dust", "land_dust", "ground_crack", "wakeup"]:
			_duck_call(fx_layers, ["spawn_decal"], [pos, color, 0.9 + scale_value * 0.6, 5.0, 0.4])


func set_quality_tier(tier_name: String) -> int:
	var idx := QUALITY_TIERS.find(String(tier_name))
	if idx < 0:
		idx = QUALITY_TIERS.find("high")
	if idx < 0:
		idx = 1
	if _lighting_rig != null:
		_duck_call(_lighting_rig, ["apply_quality"], [idx])
	if impact_fx != null:
		_duck_call(impact_fx, ["set_quality"], [idx])
	if screen_fx != null:
		_duck_call(screen_fx, ["set_quality"], [String(tier_name)])
	if particles_fx != null:
		_duck_call(particles_fx, ["set_quality"], [float(idx + 1) * 0.5, String(tier_name)])
	return idx


# --------------------------------------------------------------------------- #
# Defensive helpers (shared pattern with TRAINING.md; never crash on gaps)
# --------------------------------------------------------------------------- #

func event_bus() -> Node:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(^"SvcEvents")


func _try_spawn_class(class_name_str: String) -> Node:
	var inst: Variant = _try_make(class_name_str)
	if not (inst is Node):
		return null
	var node: Node = inst
	node.name = class_name_str
	return node


## ClassDB first, then the SPAWN_PATHS registry. Runs synchronously on the main
## thread (WorkerThreadPool lambdas leaked RefCounted instances and are unsafe
## in single-threaded WebAssembly exports).
func _try_make(class_name_str: String) -> Variant:
	var made: Variant = _make_unguarded(class_name_str)
	if made == null:
		_log_missing(class_name_str)
	return made


func _make_unguarded(class_name_str: String) -> Variant:
	if ClassDB.class_exists(class_name_str):
		var candidate: Variant = ClassDB.instantiate(class_name_str)
		if candidate is Object:
			return candidate
	var path := String(SPAWN_PATHS.get(class_name_str, ""))
	if path.is_empty():
		return null
	var inst: Variant = _safe_instance(path)
	if inst != null:
		return inst
	return null


## load() + can_instantiate() guard; returns the constructed instance or
## null. `ctor_args` are forwarded to _init (Script.new semantics). Missing
## files are pre-checked so the engine does not spam load errors.
func _safe_instance(path: String, ctor_args: Array = []) -> Variant:
	if path.is_empty() or not (ResourceLoader.exists(path) or FileAccess.file_exists(path)):
		return null
	var script: Variant = load(path)
	if not (script is Script):
		return null
	if not (script as Script).can_instantiate():
		return null
	return (script as Script).callv("new", ctor_args)


## Calls the first method in `methods` whose argument range fits `args`
## (extra args are truncated; required args must be provided; defaulted args may
## be omitted). Returns null when nothing matched, so gaps degrade to no-ops.
func _duck_call(target: Object, methods: Array, args: Array) -> Variant:
	if target == null:
		return null
	for method_name in methods:
		if not target.has_method(method_name):
			continue
		var range_info := _method_argc(target, method_name)
		var max_argc: int = range_info.y
		if max_argc < 0:
			max_argc = args.size()
		if args.size() < range_info.x:
			continue
		var call_args := args.duplicate()
		if call_args.size() > max_argc:
			call_args.resize(max_argc)
		return target.callv(method_name, call_args)
	return null


## Returns Vector2i(min_required, max_total); (0, -1) when the method is unknown.
func _method_argc(target: Object, method_name: String) -> Vector2i:
	for info in target.get_method_list():
		if String(info.get("name", "")) == method_name:
			var total := int((info.get("args", []) as Array).size())
			var defaults := int((info.get("default_args", []) as Array).size())
			return Vector2i(total - defaults, total)
	return Vector2i(0, -1)


func _log_missing(tag: String) -> void:
	if _missing_tags.has(tag):
		return
	_missing_tags[tag] = true
	print("[fight] optional subsystem missing, using fallback: ", tag)
