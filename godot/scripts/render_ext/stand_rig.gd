class_name StandRig
extends Node3D
## Independently animated spectral Stand entity (W32) — requirement 59.
##
## A Stand is a separate silhouette that shadows its fighter: NOT skinned to
## the fighter skeleton and NOT driven by sim state. It owns a full bone-mimic
## pivot set (contract bone names: hips, spine, chest, neck, head, shoulder_l/r,
## upperarm_l/r, lowerarm_l/r, hand_l/r, thigh_l/r, shin_l/r, foot_l/r) and a
## small procedural pose machine: idle float, counter-punch, guard. The rig
## builder (W6) places it beside the fighter; the battle view feeds it owner
## coordinates and triggers. Premium anime-stickman identity: stands are
## silhouettes with strong shape language, not realistic bodies.
##
## KO/visibility policy (the corrected TS lesson): a built rig is VISIBLE by
## default and hides ONLY through this API (fade(0) or visible = false).
## Nothing inside this rig auto-hides on ko/round events; the battle view
## decides, exactly like the fighter rig (hide only when a ragdoll actually
## takes over).
##
## Determinism: no Rng, no wall-clock, no OS ticks. All lag is fixed
## exponential easing, so identical update(dt) sequences produce identical
## motion. update() is a render-frame presentation call — never wire it into
## the 60 Hz sim.

const STAND_IDS: PackedStringArray = [
	"star_platinum", "the_world", "gold_experience", "crazy_diamond", "king_crimson",
]

## Fighter id -> stand id ("" for non-JoJo fighters).
const OWNER_TO_STAND := {
	"jotaro": "star_platinum",
	"dio": "the_world",
	"giorno": "gold_experience",
	"josuke": "crazy_diamond",
	"diavolo": "king_crimson",
}

# -- follow / lag tuning (presentation constants, deterministic) -----------

## Flank offset from the owner, in owner space: beside/behind the fighter.
const OFFSET_X := 0.62
## Hover lift: stands float, feet never quite touch the ground.
const OFFSET_Y := 0.08
## Depth separation so the stand trails behind the fighter from the camera
## (camera sits at +z looking back; negative z is away from the lens).
const OFFSET_Z := -0.32
const LAG_RATE := 13.0
const YAW_RATE := 9.0
const ALPHA_RATE := 6.0
const GUARD_RATE := 12.0
const GUARD_HOLD := 0.35
const DEFAULT_ALPHA := 0.88
const PUNCH_RISE := 0.07
const PUNCH_HOLD := 0.06
const PUNCH_FALL := 0.34
const MAX_DT := 0.05

## Per-stand silhouette spec. scale sizes the whole entity (stands tower over
## their users), bulk widens radii, shoulder_w sets stance width. Colors are
## canon fallbacks; build() prefers palette keys when provided.
const SPECS := {
	"star_platinum": {
		"scale": 1.18, "bulk": 1.16, "shoulder_w": 0.28, "fist_r": 0.092,
		"head_r": 0.15, "eye_rx": 0.034, "eye_ry": 0.028, "eye_roll": 0.0,
		"body": "#5d47c8", "accent": "#f6d365", "eye": "#a9e4ff",
		"crest": true, "slabs": true,
	},
	"the_world": {
		"scale": 1.24, "bulk": 1.12, "shoulder_w": 0.27, "fist_r": 0.088,
		"head_r": 0.15, "eye_rx": 0.042, "eye_ry": 0.013, "eye_roll": -4.0,
		"body": "#d8a83c", "accent": "#ff4d6d", "eye": "#7dffa8",
		"horns": true, "heart_chest": true,
	},
	"gold_experience": {
		"scale": 1.06, "bulk": 0.82, "shoulder_w": 0.22, "fist_r": 0.07,
		"head_r": 0.135, "eye_rx": 0.036, "eye_ry": 0.02, "eye_roll": 6.0,
		"body": "#c66aa2", "accent": "#e63946", "eye": "#9ff0c4",
		"ladybugs": true,
	},
	"crazy_diamond": {
		"scale": 1.16, "bulk": 1.06, "shoulder_w": 0.26, "fist_r": 0.09,
		"head_r": 0.145, "eye_rx": 0.032, "eye_ry": 0.026, "eye_roll": 0.0,
		"body": "#c9d2e6", "accent": "#ff8fc0", "eye": "#c9a6ff",
		"slabs": true, "diamonds": true,
	},
	"king_crimson": {
		"scale": 1.28, "bulk": 1.12, "shoulder_w": 0.27, "fist_r": 0.09,
		"head_r": 0.15, "eye_rx": 0.044, "eye_ry": 0.014, "eye_roll": -8.0,
		"body": "#b8233f", "accent": "#f2c9d4", "eye": "#8ef0c0",
		"horns": true, "face_plate": true, "arrows": true,
	},
}

var _stand_id := ""
var _quality := 1
var _built := false

# owner follow state
var _owner_x := 0.0
var _owner_y := 0.0
var _owner_z := 0.0
var _facing := 1.0
var _smooth := Vector3(OFFSET_X, OFFSET_Y, OFFSET_Z)
var _yaw := -PI * 0.5

# pose state
var _alpha := DEFAULT_ALPHA
var _alpha_target := DEFAULT_ALPHA
var _punch_time := 9.0
var _punch_power := 0.0
var _punch_side := -1
var _guard := 0.0
var _guard_hold := 0.0

# bone mimic + meshes
var _bones: Dictionary = {}
var _bone_base: Dictionary = {}
var _meshes: Array[MeshInstance3D] = []
var _mat_body: StandardMaterial3D
var _mat_accent: StandardMaterial3D
var _mat_eye: StandardMaterial3D
var _mat_fist: StandardMaterial3D
var _body_rgb := Color.WHITE
var _accent_rgb := Color.WHITE
var _eye_rgb := Color.WHITE
var _fist_rgb := Color.WHITE
var _glow_rgb := Color.WHITE


## Fighter id -> stand id; "" when the fighter has no stand.
static func stand_id_for_owner(fighter_id: String) -> String:
	return str(OWNER_TO_STAND.get(fighter_id, ""))


## Build the stand silhouette. Call once after adding this node to a
## STATIONARY group (arena root, not the moving fighter node — the rig tracks
## the owner through set_owner_transform in world coordinates).
##
## `palette` accepts either shape:
##   - the fighter JSON `style.palette` { primary, secondary, accent, skin,
##     hair, energy } — stand canon colors are used, accent/energy re-tint;
##   - the richer roster palette { aura, aura2, eye, energy, accent } — those
##     keys override the canon stand colors.
## `quality`: 0 low / 1 medium / 2 high — radial/cap counts only, never motion.
## The built rig is VISIBLE by default; hiding happens only via fade() or visible = false.
func build(stand_id: String, palette: Dictionary, quality: int) -> StandRig:
	if _built:
		return self
	if not SPECS.has(stand_id):
		push_warning("StandRig: unknown stand id '%s', falling back to star_platinum" % stand_id)
		stand_id = "star_platinum"
	_stand_id = stand_id
	_quality = clampi(quality, 0, 2)

	var spec: Dictionary = SPECS[_stand_id]
	_body_rgb = _resolve_color(palette, ["aura", "energy"], Color(str(spec["body"])))
	_accent_rgb = _resolve_color(palette, ["aura2", "accent"], Color(str(spec["accent"])))
	_eye_rgb = _resolve_color(palette, ["eye"], Color(str(spec["eye"])))
	_glow_rgb = _resolve_color(palette, ["energy"], _accent_rgb.lightened(0.25))
	_fist_rgb = _accent_rgb

	_mat_body = _make_mat(false)
	_mat_accent = _make_mat(false)
	_mat_fist = _make_mat(false)
	_mat_eye = _make_mat(true)
	_apply_materials(0.0, 0.0)

	var s := float(spec["scale"])
	var rf := s * float(spec["bulk"])
	var sh := float(spec["shoulder_w"]) * s
	var head_r := float(spec["head_r"]) * s
	var radial: int = [5, 7, 9][_quality]
	var rows: int = [3, 4, 5][_quality]
	var cap: int = [2, 2, 3][_quality]
	var ua := 0.28 * s
	var la := 0.26 * s
	var th := 0.40 * s
	var sn := 0.40 * s

	_add_bone("hips", "", Vector3(0.0, 0.92 * s, 0.0))
	_add_bone("spine", "hips", Vector3(0.0, 0.10 * s, 0.0))
	_add_bone("chest", "spine", Vector3(0.0, 0.15 * s, 0.0))
	_add_bone("neck", "chest", Vector3(0.0, 0.20 * s, 0.0))
	_add_bone("head", "neck", Vector3(0.0, 0.09 * s, 0.0))
	_add_bone("shoulder_l", "chest", Vector3(-sh, 0.21 * s, 0.0))
	_add_bone("shoulder_r", "chest", Vector3(sh, 0.21 * s, 0.0))
	_add_bone("upperarm_l", "shoulder_l", Vector3(0.0, -0.01 * s, 0.0))
	_add_bone("upperarm_r", "shoulder_r", Vector3(0.0, -0.01 * s, 0.0))
	_add_bone("lowerarm_l", "upperarm_l", Vector3(0.0, -ua, 0.0))
	_add_bone("lowerarm_r", "upperarm_r", Vector3(0.0, -ua, 0.0))
	_add_bone("hand_l", "lowerarm_l", Vector3(0.0, -la, 0.0))
	_add_bone("hand_r", "lowerarm_r", Vector3(0.0, -la, 0.0))
	_add_bone("thigh_l", "hips", Vector3(-0.09 * s, -0.01 * s, 0.0))
	_add_bone("thigh_r", "hips", Vector3(0.09 * s, -0.01 * s, 0.0))
	_add_bone("shin_l", "thigh_l", Vector3(0.0, -th, 0.0))
	_add_bone("shin_r", "thigh_r", Vector3(0.0, -th, 0.0))
	_add_bone("foot_l", "shin_l", Vector3(0.0, -sn, 0.0))
	_add_bone("foot_r", "shin_r", Vector3(0.0, -sn, 0.0))

	# torso chain
	var st_pelvis := _st()
	_column(st_pelvis, Vector3(0.0, -0.05 * s, 0.0), Vector3.UP, 0.10 * s, 0.13 * rf, 0.15 * rf, radial, cap)
	_sphere(st_pelvis, Vector3(-0.09 * s, -0.015 * s, 0.0), 0.07 * rf, radial, rows)
	_sphere(st_pelvis, Vector3(0.09 * s, -0.015 * s, 0.0), 0.07 * rf, radial, rows)
	_attach_mesh("hips", st_pelvis.commit(), _mat_body)

	var st_waist := _st()
	_column(st_waist, Vector3(0.0, -0.03 * s, 0.0), Vector3.UP, 0.16 * s, 0.15 * rf, 0.165 * rf, radial, cap)
	_attach_mesh("spine", st_waist.commit(), _mat_body)

	var st_chest := _st()
	_column(st_chest, Vector3.ZERO, Vector3.UP, 0.17 * s, 0.165 * rf, 0.148 * rf, radial, cap)
	_column(st_chest, Vector3(0.0, 0.17 * s, 0.0), Vector3.UP, 0.10 * s, 0.052 * rf, 0.06 * rf, radial, cap)
	_sphere(st_chest, Vector3(-sh, 0.205 * s, 0.0), 0.082 * rf, radial, rows)
	_sphere(st_chest, Vector3(sh, 0.205 * s, 0.0), 0.082 * rf, radial, rows)
	_attach_mesh("chest", st_chest.commit(), _mat_body)

	# head + eyes (front of the head is -z, matching rig forward)
	var st_head := _st()
	_sphere(st_head, Vector3(0.0, 0.10 * s, 0.0), head_r, radial, rows, Vector3(0.95, 1.06, 0.92))
	if bool(spec.get("horns", false)) and _stand_id == "king_crimson":
		_tube(st_head, Vector3(-0.085 * s, 0.19 * s, -0.03 * s), 0.028 * s, Vector3(-0.16 * s, 0.30 * s, -0.02 * s), 0.007 * s, radial)
		_tube(st_head, Vector3(0.085 * s, 0.19 * s, -0.03 * s), 0.028 * s, Vector3(0.16 * s, 0.30 * s, -0.02 * s), 0.007 * s, radial)
	_attach_mesh("head", st_head.commit(), _mat_body)

	var eye_z := -head_r * 0.92 - (0.038 if bool(spec.get("face_plate", false)) else 0.006)
	var st_eye := _st()
	for side_dir in [-1, 1]:
		var sd := float(side_dir)
		_plate(st_eye, _ellipse_outline(float(spec["eye_rx"]) * s, float(spec["eye_ry"]) * s, radial, 0.85), 0.012, _roll_basis(float(spec["eye_roll"]), sd), Vector3(sd * 0.048 * s, 0.105 * s, eye_z))
	_attach_mesh("head", st_eye.commit(), _mat_eye)

	# limbs (tapered columns + fist spheres + baked boot wedge in the shin)
	for side_dir in [-1, 1]:
		var nm := "r" if side_dir == 1 else "l"
		var st_ua := _st()
		_column(st_ua, Vector3(0.0, -0.01 * s, 0.0), Vector3.DOWN, ua + 0.01 * s, 0.052 * rf, 0.047 * rf, radial, cap)
		_attach_mesh("upperarm_" + nm, st_ua.commit(), _mat_body)
		var st_la := _st()
		_column(st_la, Vector3.ZERO, Vector3.DOWN, la, 0.047 * rf, 0.042 * rf, radial, cap)
		_attach_mesh("lowerarm_" + nm, st_la.commit(), _mat_body)
		var st_fist := _st()
		_sphere(st_fist, Vector3(0.0, -0.028 * s, 0.0), float(spec["fist_r"]) * s, radial, rows)
		_attach_mesh("hand_" + nm, st_fist.commit(), _mat_fist)
		var st_th := _st()
		_column(st_th, Vector3.ZERO, Vector3.DOWN, th, 0.072 * rf, 0.06 * rf, radial, cap)
		_attach_mesh("thigh_" + nm, st_th.commit(), _mat_body)
		var st_sh := _st()
		_column(st_sh, Vector3.ZERO, Vector3.DOWN, sn, 0.058 * rf, 0.048 * rf, radial, cap)
		_tube(st_sh, Vector3(0.0, -sn + 0.04 * s, 0.0), 0.05 * rf, Vector3(0.0, -sn - 0.02 * s, -0.1 * s), 0.034 * rf, radial)
		_attach_mesh("shin_" + nm, st_sh.commit(), _mat_body)

	# per-stand signature silhouettes
	match _stand_id:
		"star_platinum":
			_build_star_platinum(s, sh)
		"the_world":
			_build_the_world(s, rf, radial)
		"gold_experience":
			_build_gold_experience(s, rf, head_r, radial)
		"crazy_diamond":
			_build_crazy_diamond(s, rf, sh, head_r)
		"king_crimson":
			_build_king_crimson(s, rf, radial)

	_built = true
	_alpha = DEFAULT_ALPHA
	_alpha_target = DEFAULT_ALPHA
	visible = true
	return self


# -- public API --------------------------------------------------------------


## Owner world position + facing each render frame. facing: 1.0 = +x, -1.0 = -x
## (matches the FighterSim `facing` state key). The stand eases toward a
## flank slot beside/behind the owner with a fixed exponential lag.
func set_owner_transform(x: float, y: float, z: float, facing: float) -> void:
	_owner_x = x
	_owner_y = y
	_owner_z = z
	_facing = 1.0 if facing >= 0.0 else -1.0


## Counter-punch trigger: call when the owner COMMITS an attack (move entry),
## mirroring the TS FormLayer `punchNow()` policy — not on every hit event.
## `power` (0..2, ~damage/100) scales reach and fist swell. Repeated calls
## alternate arms, so barrage calls read as a rapid stand rush.
func punch(power: float) -> void:
	if not _built:
		return
	_punch_side = -_punch_side
	_punch_power = clampf(power, 0.0, 2.0)
	_punch_time = 0.0
	_guard_hold = 0.0


## Guard stance while the owner blocks. Call every frame the block state is
## held (or at least every GUARD_HOLD seconds to keep the pose); the stance
## blends out on its own once calls stop. A punch cancels it.
func guard() -> void:
	if not _built:
		return
	_guard_hold = GUARD_HOLD


## Fade the spectral body. 1 = full presence (default), 0 = fully
## transparent. Eased at ALPHA_RATE. fade(0) is the only way the stand body
## disappears on its own — nothing else hides it.
func fade(alpha: float) -> void:
	_alpha_target = clampf(alpha, 0.0, 1.0)


## Explicit visibility switch. Distinct from fade(): this hard-hides the
## node (intro/round logic, ragdoll takeover), while fade only dissolves the
## spectral body. REMOVED as a script method (Godot 4.8): redeclaring the
## native `set_visible` never executes — native methods win every call site —
## so it was dead code that also tripped the project's warning-as-error
## native_method_override diagnostic. Callers get the identical behaviour from
## the native property: `stand.visible = on` (or Node3D.set_visible(on)).


## Per-render-frame presentation update. `dt` drives lag/envelope easing,
## `elapsed` (fight clock seconds) drives idle bob phase. Never call from
## the fixed sim step.
func update(dt: float, elapsed: float) -> void:
	if not _built:
		return
	var step := clampf(dt, 0.0, MAX_DT)
	# Lagged follow — deterministic exponential ease, no clocks, no rng.
	var target := Vector3(
		_owner_x + _facing * OFFSET_X,
		_owner_y + OFFSET_Y,
		_owner_z + OFFSET_Z
	)
	_smooth = _smooth.lerp(target, 1.0 - exp(-LAG_RATE * step))
	position = _smooth
	_yaw = lerp_angle(_yaw, -_facing * PI * 0.5, 1.0 - exp(-YAW_RATE * step))
	rotation = Vector3(0.0, _yaw, 0.0)

	_alpha = lerpf(_alpha, _alpha_target, 1.0 - exp(-ALPHA_RATE * step))
	_punch_time += step
	var env := _punch_envelope(_punch_time)
	var power := clampf(_punch_power, 0.0, 2.0)
	_guard_hold = maxf(0.0, _guard_hold - step)
	var guard_target := 1.0 if _guard_hold > 0.0 else 0.0
	_guard = lerpf(_guard, guard_target, 1.0 - exp(-GUARD_RATE * step))

	_apply_pose(elapsed, env, power, _guard)
	_apply_materials(env, _guard)
	# Body meshes vanish under ~0 alpha to save fills; the NODE stays visible
	# (KO lesson): visibility state changes only through this class's API.
	var show_meshes := _alpha > 0.004
	for mi in _meshes:
		mi.visible = show_meshes


## Teleport the lag immediately (round start, intro placement).
func snap() -> void:
	_smooth = Vector3(_owner_x + _facing * OFFSET_X, _owner_y + OFFSET_Y, _owner_z + OFFSET_Z)
	_yaw = -_facing * PI * 0.5
	position = _smooth
	rotation = Vector3(0.0, _yaw, 0.0)


func get_stand_id() -> String:
	return _stand_id


func get_alpha() -> float:
	return _alpha


## Bone-mimic pivot access for external choreography (W7 ultimates). update()
## rewrites these pivots every frame, so external poses last one frame —
## for full external control, stop calling update() and drive bones directly.
func bone(bone_name: String) -> Node3D:
	var b = _bones.get(bone_name)
	if b is Node3D:
		return b
	return null


func bones() -> PackedStringArray:
	return PackedStringArray(_bones.keys())


# -- pose machine ------------------------------------------------------------


func _apply_pose(t: float, e: float, power: float, g: float) -> void:
	var twist := float(_punch_side)
	_rot("spine", sin(t * 1.1 + 0.4) * 1.5 + g * 4.0, twist * 4.0 * e, 0.0)
	_rot("chest", sin(t * 1.3) * 2.0 + g * 6.0, sin(t * 0.7) * 3.0 + twist * 12.0 * e, 0.0)
	_rot("neck", 2.0 + sin(t * 1.2) * 1.5, 0.0, 0.0)
	_rot("head", 2.5 + sin(t * 1.1) * 2.0 - e * 3.0 - g * 6.0, sin(t * 0.5) * 5.0, 0.0)
	# hips bob + punch lunge + guard lean (absolute, drift-free)
	var hips_base: Vector3 = _bone_base["hips"]
	var bob := sin(t * 1.7) * 0.018
	var lunge := e * (0.08 + 0.16 * power) + g * 0.05
	(_bones["hips"] as Node3D).position = hips_base + Vector3(0.0, bob, -lunge)
	_pose_arm(1, t, e, power, g)
	_pose_arm(-1, t, e, power, g)
	_pose_leg(1, t, e)
	_pose_leg(-1, t, e)


func _pose_arm(side: int, t: float, e: float, power: float, g: float) -> void:
	var nm := "r" if side == 1 else "l"
	var sd := float(side)
	var phase := t * 1.5 + sd * 0.9
	var idle_ua := 10.0 + sin(phase) * 4.0
	var idle_la := 18.0 + sin(phase + 0.6) * 5.0
	var idle_z := sd * (12.0 + sin(t * 1.7) * 3.0)
	# blend idle -> punch -> guard; only the punching arm takes the overlay
	var punch_amt := e if side == _punch_side else 0.0
	var ua := lerpf(lerpf(idle_ua, 88.0, punch_amt), 35.0, g)
	var la := lerpf(lerpf(idle_la, 12.0, punch_amt), 118.0, g)
	var uz := lerpf(lerpf(idle_z, sd * -6.0, punch_amt), sd * -14.0, g)
	_rot("upperarm_" + nm, ua, 0.0, uz)
	_rot("lowerarm_" + nm, la, 0.0, 0.0)
	_rot("hand_" + nm, lerpf(lerpf(10.0, 8.0, punch_amt), 25.0, g), 0.0, 0.0)
	_rot("shoulder_" + nm, 0.0, 0.0, sd * (6.0 - punch_amt * 10.0))
	# fist swell on the committed punch; envelope already eases the curve
	(_bones["hand_" + nm] as Node3D).scale = Vector3.ONE * (1.0 + punch_amt * 0.3 * (1.0 + power * 0.4))


func _pose_leg(side: int, t: float, e: float) -> void:
	var nm := "r" if side == 1 else "l"
	var sd := float(side)
	# Float stance: knees softly bent, never grounding (spectral hover).
	_rot("thigh_" + nm, 10.0 + sin(t * 1.2 + sd * 1.3) * 3.0 - e * 4.0, 0.0, sd * 7.0)
	_rot("shin_" + nm, -16.0 - e * 8.0, 0.0, 0.0)
	_rot("foot_" + nm, 6.0, 0.0, 0.0)


func _apply_materials(e: float, g: float) -> void:
	var pulse := maxf(e * (0.6 + 0.4 * clampf(_punch_power, 0.0, 2.0)), g * 0.35)
	var body_a := clampf(_alpha * (0.8 + 0.2 * pulse), 0.0, 1.0)
	_mat_body.albedo_color = Color(_body_rgb.r, _body_rgb.g, _body_rgb.b, body_a)
	_mat_accent.albedo_color = Color(_accent_rgb.r, _accent_rgb.g, _accent_rgb.b, clampf(_alpha * (0.9 + 0.25 * pulse), 0.0, 1.0))
	# Eyes fade last so the stand reads as present while dissolving.
	_mat_eye.albedo_color = Color(_eye_rgb.r, _eye_rgb.g, _eye_rgb.b, clampf(_alpha * 1.8, 0.0, 1.0))
	var glow := _fist_rgb.lerp(_glow_rgb, clampf(e, 0.0, 1.0) * 0.75)
	_mat_fist.albedo_color = Color(glow.r, glow.g, glow.b, body_a)


func _rot(bone_name: String, x_deg: float, y_deg: float, z_deg: float) -> void:
	var b = _bones.get(bone_name)
	if b is Node3D:
		(b as Node3D).rotation = Vector3(deg_to_rad(x_deg), deg_to_rad(y_deg), deg_to_rad(z_deg))


static func _punch_envelope(t: float) -> float:
	# rise / hold / fall — anticipation, contact, follow-through.
	if t < 0.0:
		return 0.0
	if t < PUNCH_RISE:
		return smoothstep(0.0, 1.0, t / PUNCH_RISE)
	if t < PUNCH_RISE + PUNCH_HOLD:
		return 1.0
	var f := (t - PUNCH_RISE - PUNCH_HOLD) / PUNCH_FALL
	if f >= 1.0:
		return 0.0
	return 1.0 - smoothstep(0.0, 1.0, f)


# -- per-stand silhouettes ---------------------------------------------------


func _build_star_platinum(s: float, sh: float) -> void:
	# Broad shoulder slabs + the warrior head crest (gold accents).
	var st := _st()
	_slab(st, Vector3(-sh, 0.21 * s, 0.0), Vector3(0.17 * s, 0.1 * s, 0.14 * s), 0.78)
	_slab(st, Vector3(sh, 0.21 * s, 0.0), Vector3(0.17 * s, 0.1 * s, 0.14 * s), 0.78)
	_attach_mesh("chest", st.commit(), _mat_accent)
	var sth := _st()
	_plate(sth, _fin_outline(0.17 * s, 0.15 * s), 0.03 * s, _fin_basis(), Vector3(0.0, 0.19 * s, 0.0))
	_attach_mesh("head", sth.commit(), _mat_accent)


func _build_the_world(s: float, rf: float, radial: int) -> void:
	# Twin horns on the head + heart plate on the chest.
	var sth := _st()
	_tube(sth, Vector3(-0.07 * s, 0.19 * s, 0.01 * s), 0.026 * s, Vector3(-0.125 * s, 0.31 * s, 0.05 * s), 0.007 * s, radial)
	_tube(sth, Vector3(0.07 * s, 0.19 * s, 0.01 * s), 0.026 * s, Vector3(0.125 * s, 0.31 * s, 0.05 * s), 0.007 * s, radial)
	_attach_mesh("head", sth.commit(), _mat_body)
	var st := _st()
	_plate(st, _heart_outline(0.1 * s, radial + 4), 0.02, Basis.IDENTITY, Vector3(0.0, 0.085 * s, -(0.168 * rf) - 0.012))
	_attach_mesh("chest", st.commit(), _mat_accent)


func _build_gold_experience(s: float, rf: float, head_r: float, radial: int) -> void:
	# Slender frame (spec bulk) + ladybug accents on chest and forehead.
	var st := _st()
	_plate(st, _ellipse_outline(0.024 * s, 0.024 * s, radial, 0.7), 0.014, Basis.IDENTITY, Vector3(-0.05 * s, 0.105 * s, -(0.158 * rf) - 0.01))
	_plate(st, _ellipse_outline(0.024 * s, 0.024 * s, radial, 0.7), 0.014, Basis.IDENTITY, Vector3(0.05 * s, 0.105 * s, -(0.158 * rf) - 0.01))
	_attach_mesh("chest", st.commit(), _mat_accent)
	var sth := _st()
	_plate(sth, _ellipse_outline(0.026 * s, 0.026 * s, radial, 0.7), 0.014, Basis.IDENTITY, Vector3(0.0, 0.112 * s, -head_r * 0.92 - 0.008))
	_attach_mesh("head", sth.commit(), _mat_accent)


func _build_crazy_diamond(s: float, rf: float, sh: float, head_r: float) -> void:
	# Angular beveled plates + diamond motifs on chest, head and forearms.
	var st := _st()
	_slab(st, Vector3(-sh, 0.21 * s, 0.0), Vector3(0.15 * s, 0.09 * s, 0.13 * s), 0.8)
	_slab(st, Vector3(sh, 0.21 * s, 0.0), Vector3(0.15 * s, 0.09 * s, 0.13 * s), 0.8)
	_plate(st, _diamond_outline(0.075 * s), 0.02, Basis.IDENTITY, Vector3(0.0, 0.09 * s, -(0.156 * rf) - 0.014))
	_attach_mesh("chest", st.commit(), _mat_accent)
	var sth := _st()
	_plate(sth, _diamond_outline(0.05 * s), 0.018, Basis.IDENTITY, Vector3(0.0, 0.115 * s, -head_r * 0.92 - 0.01))
	_attach_mesh("head", sth.commit(), _mat_accent)
	for side_dir in [-1, 1]:
		var nm := "r" if side_dir == 1 else "l"
		var sta := _st()
		_slab(sta, Vector3(0.0, -0.14 * s, -0.008), Vector3(0.1 * s, 0.13 * s, 0.09 * s), 0.8)
		_attach_mesh("lowerarm_" + nm, sta.commit(), _mat_accent)


func _build_king_crimson(s: float, rf: float, radial: int) -> void:
	# Horned face plate + arrow/chevron motifs down the torso and forearms.
	var sth := _st()
	_plate(sth, _ellipse_outline(0.088 * s, 0.104 * s, radial, 0.55), 0.03, Basis.IDENTITY, Vector3(0.0, 0.1 * s, -(0.15 * s) - 0.012))
	_attach_mesh("head", sth.commit(), _mat_accent)
	var st := _st()
	for i in 3:
		var y := (0.035 + 0.06 * float(i)) * s
		var r := (0.16 - 0.02 * float(i)) * rf
		_chevron(st, 0.16 * s, 0.026 * s, 0.014, Basis.IDENTITY, Vector3(0.0, y, -r - 0.012))
	_attach_mesh("chest", st.commit(), _mat_accent)
	for side_dir in [-1, 1]:
		var nm := "r" if side_dir == 1 else "l"
		var sta := _st()
		_chevron(sta, 0.09 * s, 0.018 * s, 0.012, Basis.IDENTITY, Vector3(0.0, -0.13 * s, -0.052 * rf))
		_attach_mesh("lowerarm_" + nm, sta.commit(), _mat_accent)


# -- skeleton / mesh assembly ------------------------------------------------


func _add_bone(bone_name: String, parent_name: String, pos: Vector3) -> void:
	var pivot := Node3D.new()
	pivot.name = bone_name
	if parent_name.is_empty():
		add_child(pivot)
	else:
		(_bones[parent_name] as Node3D).add_child(pivot)
	pivot.position = pos
	_bones[bone_name] = pivot
	_bone_base[bone_name] = pos


func _attach_mesh(bone_name: String, mesh: ArrayMesh, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = bone_name + "_mesh"
	mi.mesh = mesh
	mi.material_override = mat
	# Spectral entities cast no shadows (they are not physical bodies).
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	(_bones[bone_name] as Node3D).add_child(mi)
	_meshes.append(mi)
	return mi


static func _make_mat(additive: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if additive:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	return m


static func _resolve_color(palette: Dictionary, keys: Array, fallback: Color) -> Color:
	for key in keys:
		if palette.has(key):
			var c := _parse_color(palette[key], fallback)
			if c != fallback:
				return c
	return fallback


static func _parse_color(value, fallback: Color) -> Color:
	if value is Color:
		return value
	var s := str(value).strip_edges()
	if s.length() == 7 and s[0] == "#":
		return Color(s)
	return fallback


# -- procedural SurfaceTool geometry ------------------------------------------


static func _st() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


## Tapered tube between two arbitrary points: the limb primitive. Ring basis
## is derived from the axis, so horns/boots angle freely without pivots.
static func _tube(st: SurfaceTool, a: Vector3, ra: float, b: Vector3, rb: float, radial: int) -> void:
	var axis := b - a
	var length := axis.length()
	if length < 0.0001:
		axis = Vector3.UP
		length = 0.0001
	axis /= length
	var t1 := axis.cross(Vector3.UP)
	if t1.length_squared() < 0.0001:
		t1 = axis.cross(Vector3.RIGHT)
	t1 = t1.normalized()
	var t2 := axis.cross(t1).normalized()
	for k in radial:
		var a0 := TAU * float(k) / float(radial)
		var a1 := TAU * float(k + 1) / float(radial)
		var d00 := t1 * cos(a0) + t2 * sin(a0)
		var d01 := t1 * cos(a1) + t2 * sin(a1)
		st.add_vertex(a + d00 * ra)
		st.add_vertex(a + d01 * ra)
		st.add_vertex(b + d01 * rb)
		st.add_vertex(a + d00 * ra)
		st.add_vertex(b + d01 * rb)
		st.add_vertex(b + d00 * rb)


## Capsule-frustum column along `dir` from `base` (r0) to `base+dir*length`
## (r1), with stacked cap rings approximating hemispheres.
static func _column(st: SurfaceTool, base: Vector3, dir: Vector3, length: float, r0: float, r1: float, radial: int, cap_rings: int) -> void:
	var top := base + dir * length
	_tube(st, base, r0, top, r1, radial)
	var prev_a := base
	var prev_r := r0
	for c in range(1, cap_rings + 1):
		var frac := float(c) / float(cap_rings + 1)
		var ring_a := base - dir * (r0 * sin(frac * PI * 0.5))
		var ring_r := r0 * cos(frac * PI * 0.5)
		_tube(st, prev_a, prev_r, ring_a, ring_r, radial)
		prev_a = ring_a
		prev_r = ring_r
	_tube(st, prev_a, prev_r, base - dir * r0 * 0.99, 0.01, radial)
	var prev_b := top
	var prev_rb := r1
	for c in range(1, cap_rings + 1):
		var frac := float(c) / float(cap_rings + 1)
		var ring_b := top + dir * (r1 * sin(frac * PI * 0.5))
		var ring_rb := r1 * cos(frac * PI * 0.5)
		_tube(st, prev_b, prev_rb, ring_b, ring_rb, radial)
		prev_b = ring_b
		prev_rb = ring_rb
	_tube(st, prev_b, prev_rb, top + dir * r1 * 0.99, 0.01, radial)


## Lat-long sphere; `squash` scales per-axis (heads, fists, pads).
static func _sphere(st: SurfaceTool, center: Vector3, radius: float, radial: int, rows: int, squash: Vector3 = Vector3.ONE) -> void:
	for j in rows:
		var phi0 := PI * float(j) / float(rows) - PI * 0.5
		var phi1 := PI * float(j + 1) / float(rows) - PI * 0.5
		for k in radial:
			var t0 := TAU * float(k) / float(radial)
			var t1 := TAU * float(k + 1) / float(radial)
			var p00 := _sph(center, radius, phi0, t0, squash)
			var p01 := _sph(center, radius, phi0, t1, squash)
			var p10 := _sph(center, radius, phi1, t0, squash)
			var p11 := _sph(center, radius, phi1, t1, squash)
			st.add_vertex(p00)
			st.add_vertex(p10)
			st.add_vertex(p11)
			st.add_vertex(p00)
			st.add_vertex(p11)
			st.add_vertex(p01)


static func _sph(center: Vector3, r: float, phi: float, theta: float, squash: Vector3) -> Vector3:
	var cp := cos(phi)
	return center + Vector3(
		cp * cos(theta) * r * squash.x,
		sin(phi) * r * squash.y,
		cp * sin(theta) * r * squash.z
	)


## Extruded flat plate from a fan-triangulated outline (hearts, diamonds,
## fins, eyes). Faces the -z/+z axis; `basis`/`origin` place and orient it.
static func _plate(st: SurfaceTool, outline: PackedVector2Array, thickness: float, basis: Basis, origin: Vector3) -> void:
	var centroid := Vector2.ZERO
	var n := outline.size()
	for i in n:
		centroid += outline[i]
	centroid /= float(n)
	for i in n:
		_extruded_tri(st, outline[i], outline[(i + 1) % n], centroid, thickness, basis, origin)


## Extruded triangle: front/back faces + rim on edge a-b (fan unit for plates;
## centroid edges are interior and need no rim).
static func _extruded_tri(st: SurfaceTool, a: Vector2, b: Vector2, c: Vector2, thickness: float, basis: Basis, origin: Vector3) -> void:
	var half := thickness * 0.5
	var wa := origin + basis * Vector3(a.x, a.y, half)
	var wb := origin + basis * Vector3(b.x, b.y, half)
	var wc := origin + basis * Vector3(c.x, c.y, half)
	var wa2 := origin + basis * Vector3(a.x, a.y, -half)
	var wb2 := origin + basis * Vector3(b.x, b.y, -half)
	var wc2 := origin + basis * Vector3(c.x, c.y, -half)
	st.add_vertex(wa)
	st.add_vertex(wb)
	st.add_vertex(wc)
	st.add_vertex(wa2)
	st.add_vertex(wc2)
	st.add_vertex(wb2)
	_edge_rim(st, a, b, half, basis, origin)


## Extruded quad (front/back faces + rim on all four boundary edges) —
## chevron bands, which are two quads (non-convex, unsafe for a centroid fan).
static func _extruded_quad(st: SurfaceTool, a: Vector2, b: Vector2, c: Vector2, d: Vector2, thickness: float, basis: Basis, origin: Vector3) -> void:
	var half := thickness * 0.5
	var wa := origin + basis * Vector3(a.x, a.y, half)
	var wb := origin + basis * Vector3(b.x, b.y, half)
	var wc := origin + basis * Vector3(c.x, c.y, half)
	var wd := origin + basis * Vector3(d.x, d.y, half)
	var wa2 := origin + basis * Vector3(a.x, a.y, -half)
	var wb2 := origin + basis * Vector3(b.x, b.y, -half)
	var wc2 := origin + basis * Vector3(c.x, c.y, -half)
	var wd2 := origin + basis * Vector3(d.x, d.y, -half)
	st.add_vertex(wa)
	st.add_vertex(wb)
	st.add_vertex(wc)
	st.add_vertex(wa)
	st.add_vertex(wc)
	st.add_vertex(wd)
	st.add_vertex(wa2)
	st.add_vertex(wd2)
	st.add_vertex(wc2)
	st.add_vertex(wa2)
	st.add_vertex(wc2)
	st.add_vertex(wb2)
	_edge_rim(st, a, b, half, basis, origin)
	_edge_rim(st, b, c, half, basis, origin)
	_edge_rim(st, c, d, half, basis, origin)
	_edge_rim(st, d, a, half, basis, origin)


## Rim strip (two triangles) for one 2D outline edge, extruded to ±half.
static func _edge_rim(st: SurfaceTool, pa: Vector2, pb: Vector2, half: float, basis: Basis, origin: Vector3) -> void:
	var wa := origin + basis * Vector3(pa.x, pa.y, half)
	var wb := origin + basis * Vector3(pb.x, pb.y, half)
	var wa2 := origin + basis * Vector3(pa.x, pa.y, -half)
	var wb2 := origin + basis * Vector3(pb.x, pb.y, -half)
	st.add_vertex(wa)
	st.add_vertex(wa2)
	st.add_vertex(wb2)
	st.add_vertex(wa)
	st.add_vertex(wb2)
	st.add_vertex(wb)


## Angular beveled slab (crazy_diamond plates, star_platinum shoulder caps):
## a box whose top face is shrunk by `inset` for a chamfered armor read.
static func _slab(st: SurfaceTool, center: Vector3, size: Vector3, inset: float) -> void:
	var h := size * 0.5
	var top := Vector3(h.x * inset, h.y, h.z * inset)
	var b1 := center + Vector3(-h.x, -h.y, -h.z)
	var b2 := center + Vector3(h.x, -h.y, -h.z)
	var b3 := center + Vector3(h.x, -h.y, h.z)
	var b4 := center + Vector3(-h.x, -h.y, h.z)
	var t1 := center + Vector3(-top.x, top.y, -top.z)
	var t2 := center + Vector3(top.x, top.y, -top.z)
	var t3 := center + Vector3(top.x, top.y, top.z)
	var t4 := center + Vector3(-top.x, top.y, top.z)
	_quad(st, b1, b2, b3, b4)
	_quad(st, t4, t3, t2, t1)
	_quad(st, b1, b2, t2, t1)
	_quad(st, b2, b3, t3, t2)
	_quad(st, b3, b4, t4, t3)
	_quad(st, b4, b1, t1, t4)


static func _quad(st: SurfaceTool, p1: Vector3, p2: Vector3, p3: Vector3, p4: Vector3) -> void:
	st.add_vertex(p1)
	st.add_vertex(p2)
	st.add_vertex(p3)
	st.add_vertex(p1)
	st.add_vertex(p3)
	st.add_vertex(p4)


# -- outline shapes -----------------------------------------------------------


## Classic heart curve, normalized to `width`, centered on its visual middle.
static func _heart_outline(width: float, radial: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var sc := width / 32.0
	for i in radial:
		var t := TAU * float(i) / float(radial)
		var x := 16.0 * pow(sin(t), 3.0)
		var y := 13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t)
		pts.append(Vector2(x * sc, y * sc + width * 0.1875))
	return pts


## Rhombus (taller than wide) — diamond motif.
static func _diamond_outline(size: float) -> PackedVector2Array:
	var h := size * 0.5
	return PackedVector2Array([
		Vector2(0.0, h),
		Vector2(h * 0.7, 0.0),
		Vector2(0.0, -h),
		Vector2(-h * 0.7, 0.0),
	])


## Superellipse: `squareness` 1.0 = ellipse, lower = rounder-square
## (face plates, ladybug discs, eyes).
static func _ellipse_outline(rx: float, ry: float, radial: int, squareness: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in radial:
		var t := TAU * float(i) / float(radial)
		var c := cos(t)
		var sn := sin(t)
		var x := signf(c) * pow(absf(c), squareness) * rx
		var y := signf(sn) * pow(absf(sn), squareness) * ry
		pts.append(Vector2(x, y))
	return pts


## Head crest profile (star_platinum): teardrop fin in local XY.
static func _fin_outline(height: float, width: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(-width * 0.5, 0.0),
		Vector2(-width * 0.2, height * 0.55),
		Vector2(0.0, height),
		Vector2(width * 0.25, height * 0.5),
		Vector2(width * 0.5, 0.0),
		Vector2(0.0, height * 0.12),
	])


## Arrow/chevron band (king_crimson): two extruded quads forming a thick "^".
static func _chevron(st: SurfaceTool, width: float, stroke: float, thickness: float, basis: Basis, origin: Vector3) -> void:
	var w := width * 0.5
	var h := stroke * 1.6
	var b := -stroke * 0.4
	_extruded_quad(st, Vector2(-w, b), Vector2(0.0, h), Vector2(0.0, h - stroke), Vector2(-w, b + stroke), thickness, basis, origin)
	_extruded_quad(st, Vector2(0.0, h), Vector2(w, b), Vector2(w, b + stroke), Vector2(0.0, h - stroke), thickness, basis, origin)


## Maps an outline's XY into the YZ plane (thickness along X) — crest fins run
## front-to-back over the skull.
static func _fin_basis() -> Basis:
	return Basis(Vector3(0.0, 0.0, 1.0), Vector3(0.0, 1.0, 0.0), Vector3(1.0, 0.0, 0.0))


## Roll around the facing axis for tilted eyes (mirror = ±1 per eye).
static func _roll_basis(deg: float, mirror: float) -> Basis:
	var r := deg_to_rad(deg * mirror)
	var c := cos(r)
	var s := sin(r)
	return Basis(Vector3(c, s, 0.0), Vector3(-s, c, 0.0), Vector3(0.0, 0.0, 1.0))
