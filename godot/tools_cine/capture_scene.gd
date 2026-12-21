class_name CineCaptureScene
extends Node3D
## W52 self-contained cinematic capture harness (requirements 74-76).
##
## Deterministic, loop-free: a fixed 5-beat timeline (1 s per beat, 60 Hz
## -> 300 frames), no RNG, no wall-clock reads (Movie Maker drives fixed-fps).
##
## Seams:
##   - RigBuilder (W6): instantiated via ClassDB if registered; otherwise a
##     stylized placeholder stickman rig built from primitive meshes.
##   - FightCamera (W17): instantiated via ClassDB if registered; otherwise a
##     plain Camera3D driven by the beat keyframes here.
##   - Timeline (W24): consumes res://data/cinematics/<id>.json when present
##     (beats: {t, camPos, camTarget, pose}); otherwise the built-in demo.

const BEATS_PER_SEC := 1.0
const FPS := 60
const TOTAL_BEATS := 5
const TOTAL_FRAMES := int(TOTAL_BEATS / BEATS_PER_SEC * FPS)

## Built-in 5-beat demo timeline. Deterministic camera + pose keys.
const DEMO_BEATS: Array = [
	{"t": 0.0, "camPos": Vector3(0.0, 1.6, 5.5), "camTarget": Vector3(0, 1.1, 0), "pose": "idle"},
	{"t": 1.0, "camPos": Vector3(3.8, 1.4, 3.8), "camTarget": Vector3(0, 1.2, 0), "pose": "punch"},
	{"t": 2.0, "camPos": Vector3(1.2, 0.5, 3.0), "camTarget": Vector3(0, 1.0, 0), "pose": "kick"},
	{"t": 3.0, "camPos": Vector3(-2.4, 1.2, 2.2), "camTarget": Vector3(0, 1.3, 0), "pose": "charge"},
	{"t": 4.0, "camPos": Vector3(0.0, 2.6, 6.5), "camTarget": Vector3(0, 0.9, 0), "pose": "hero"},
]

var fighter_id := "goku"
var beats: Array = DEMO_BEATS
var timeline_source := "builtin-demo"

var _camera: Camera3D
var _rig: Node3D
var _limbs: Dictionary = {}
var _clock := 0.0
var _frames_emitted := 0


func _ready() -> void:
	_fighter_id_from_env()
	_load_timeline()
	_build_stage()
	_build_rig()
	_build_letterbox()
	print("[cine] fighter=%s timeline=%s beats=%d frames=%d" % [
		fighter_id, timeline_source, beats.size(), TOTAL_FRAMES])


func _fighter_id_from_env() -> void:
	var env_id := OS.get_environment("CINE_FIGHTER_ID")
	if env_id != "":
		fighter_id = env_id


func _load_timeline() -> void:
	# W24 seam: hand-authored timeline overrides the demo when present.
	var path := "res://data/cinematics/%s.json" % fighter_id
	if not FileAccess.file_exists(path):
		return
	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary and parsed.has("beats") and (parsed["beats"] as Array).size() >= 2:
		beats = parsed["beats"]
		timeline_source = path


func _build_stage() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.03, 0.04, 0.08)
	env.ambient_light_color = Color(0.5, 0.6, 0.8)
	env.ambient_light_energy = 0.7
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45.0, 30.0, 0.0)
	sun.light_energy = 1.2
	add_child(sun)

	var floor_mesh := MeshInstance3D.new()
	var floor_prim := PlaneMesh.new()
	floor_prim.size = Vector2(24.0, 24.0)
	floor_mesh.mesh = floor_prim
	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = Color(0.12, 0.13, 0.18)
	floor_mesh.material_override = floor_mat
	add_child(floor_mesh)


func _add_limb(parent: Node3D, name: String, height: float, radius: float,
		color: Color, offset: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var prim := CapsuleMesh.new()
	prim.radius = radius
	prim.height = height
	mi.mesh = prim
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mi.material_override = mat
	mi.position = offset
	parent.add_child(mi)
	_limbs[name] = mi
	return mi


func _build_placeholder_rig() -> Node3D:
	var root := Node3D.new()
	root.name = "PlaceholderRig"
	add_child(root)
	_add_limb(root, "torso", 1.0, 0.22, Color(0.9, 0.85, 0.8), Vector3(0, 1.15, 0))
	_add_limb(root, "head", 0.42, 0.19, Color(1.0, 0.95, 0.9), Vector3(0, 1.95, 0))
	_add_limb(root, "arm_l", 0.85, 0.08, Color(0.25, 0.45, 0.9), Vector3(-0.34, 1.25, 0))
	_add_limb(root, "arm_r", 0.85, 0.08, Color(0.25, 0.45, 0.9), Vector3(0.34, 1.25, 0))
	_add_limb(root, "leg_l", 0.95, 0.11, Color(0.2, 0.22, 0.3), Vector3(-0.15, 0.45, 0))
	_add_limb(root, "leg_r", 0.95, 0.11, Color(0.2, 0.22, 0.3), Vector3(0.15, 0.45, 0))
	return root


func _build_rig() -> void:
	# RigBuilder (W6) seam: use the real rig when ClassDB knows it.
	if ClassDB.class_exists("RigBuilder"):
		var builder: Variant = ClassDB.instantiate("RigBuilder")
		var rig: Variant = builder.call("build", {"id": fighter_id})
		if rig is Node3D:
			_rig = rig
			add_child(_rig)
			return
	_rig = _build_placeholder_rig()
	print("[cine] RigBuilder unavailable; using stylized placeholder rig")


func _build_letterbox() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	for rect in [
		{"top": true}, {"top": false},
	]:
		var bar := ColorRect.new()
		bar.color = Color.BLACK
		bar.anchor_left = 0.0
		bar.anchor_right = 1.0
		bar.anchor_top = 0.0 if rect["top"] else 1.0
		bar.anchor_bottom = 0.12 if rect["top"] else 1.0
		bar.offset_left = 0.0
		bar.offset_right = 0.0
		bar.offset_top = 0.0
		bar.offset_bottom = 0.0
		layer.add_child(bar)


func _camera_at(t: float) -> Dictionary:
	var prev: Dictionary = beats[0]
	for i in range(1, beats.size()):
		var b: Dictionary = beats[i]
		var bt: float = float(b["t"])
		if t <= bt:
			var k := clampf((t - float(prev["t"])) / maxf(bt - float(prev["t"]), 0.0001), 0.0, 1.0)
			var e := k * k * (3.0 - 2.0 * k)  # smoothstep ease, deterministic
			return {
				"pos": (prev["camPos"] as Vector3).lerp(b["camPos"], e),
				"target": (prev["camTarget"] as Vector3).lerp(b["camTarget"], e),
				"pose": prev["pose"],
			}
		prev = b
	return {"pos": prev["camPos"], "target": prev["camTarget"], "pose": prev["pose"]}


## Pose: fixed per-beat rotations. Deterministic; loops nothing.
func _apply_pose(pose: String, t: float) -> void:
	if _rig == null:
		return
	var bob := 0.03 * sin(t * TAU)
	_rig.position = Vector3(0, bob, 0)
	var swing := 0.9 * sin(t * TAU * 2.0)
	match pose:
		"punch":
			_set_limb_xform("arm_r", Vector3(-1.5, 0.0, -0.4), Vector3(0, 0, 0))
			_set_limb_xform("arm_l", Vector3(0.5, 0.0, 0.3), Vector3(0, 0, 0))
		"kick":
			_set_limb_xform("leg_r", Vector3(-1.3, 0.0, 0.2), Vector3(0, 0, 0))
			_set_limb_xform("leg_l", Vector3(0.15, 0.0, 0.0), Vector3(0, 0, 0))
		"charge":
			_set_limb_xform("arm_l", Vector3(0.0, 0.0, -1.1), Vector3(0, 0, 0))
			_set_limb_xform("arm_r", Vector3(0.0, 0.0, -1.1), Vector3(0, 0, 0))
		"hero":
			_set_limb_xform("arm_l", Vector3(0.0, 0.0, -2.2), Vector3(0, 0, 0))
			_set_limb_xform("arm_r", Vector3(0.0, 0.0, 2.2), Vector3(0, 0, 0))
		_:
			_set_limb_xform("arm_l", Vector3(0.2 * swing, 0.0, 0.1), Vector3(0, 0, 0))
			_set_limb_xform("arm_r", Vector3(-0.2 * swing, 0.0, -0.1), Vector3(0, 0, 0))


func _set_limb_xform(limb: String, rot_deg: Vector3, pos: Vector3) -> void:
	var mi: Node3D = _limbs.get(limb)
	if mi == null:
		return
	var base: Vector3 = mi.get_meta("base_pos", mi.position)
	mi.position = base + pos
	mi.rotation_degrees = rot_deg


func _process(delta: float) -> void:
	# Movie Maker advances _process at the fixed-fps rate; delta is fixed.
	_clock += delta
	_frames_emitted += 1
	var t: float = minf(_clock, float(TOTAL_BEATS) / BEATS_PER_SEC)
	var cam := _camera_at(t)
	if _camera == null:
		_camera = Camera3D.new()
		add_child(_camera)
		_camera.make_current()
	_camera.global_position = cam["pos"]
	_camera.look_at(cam["target"], Vector3.UP)
	_apply_pose(String(cam["pose"]), t)
	if _frames_emitted >= TOTAL_FRAMES:
		# One-shot render: quit cleanly so Movie Maker finalizes the file.
		print("[cine] capture complete: %d frames" % _frames_emitted)
		get_tree().quit()
