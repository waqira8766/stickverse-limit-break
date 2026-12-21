class_name FormLayer
extends Node3D
## Presentation-only transformation dressing — port of src/fighters/FormLayer.ts.
##
## A form is pure data (colours + `vfxTags`) from `data/fighters/*.json`. This
## layer turns it into cheap primitive accessories parented to the rig, plus
## material-overlay tints on the rig's own meshes (hair / eye / outfit accent).
## It never touches combat state and owns no timers — the view hands dt and an
## elapsed clock into update() (renderer = presentation consumer only).
##
## VISIBILITY CONTRACT (the KO invisibility lesson):
##   * Every accessory is BUILT VISIBLE. Nothing is ever constructed hidden.
##   * Accessories are hidden ONLY by an explicit pass that runs when the
##     form/tag is absent: apply_form(), restore_base(), set_visible(false).
##     attach() itself leaves every family visible; the caller settles them
##     right after with restore_base() (untransformed) or apply_form(form).
##   * This layer NEVER hides the rig. restore_base() and apply_form(null)
##     restore base colours/scales and hide accessories only — rig meshes,
##     their visibility and base materials stay exactly as the rig builder
##     left them. Fighter visibility belongs to the fighter view.
##
## Tag families (full mapping in docs/FORMS_GODOT.md):
##   aura    crossed additive planes + ground ring + one omni light
##   crackle lightning: rotating torus flares + seeded arcs between bone pairs
##   wings   two procedural feather fans anchored at the back/chest
##   orbs    truth orbs: six black orbs orbiting the chest with lag
##   susanoo bone-anchored translucent ribs + skull + arm shells (heavy)
##   chakra  body-hugging emissive shell (+ chakra arm shells)
##   hair    long-hair sheets on the hair anchor + hair mesh scale swap
##   stand   spectral Stand — StandRig class if present (ClassDB), TS fallback

const RngGd := preload("res://scripts/core/rng.gd")

# --- TS FormLayer.ts constants (exact values) ------------------------------
const FADE_IN := 11.0
const FADE_OUT := 7.0
const PULSE_UP := 3.2
const PULSE_DOWN := 2.6
const PUNCH_DECAY := 3.4
const IDLE_STAND := 0.26
const HAIR_TINT := 0.72 # hair vertices follow appearance.hairColor
const EYE_TINT := 0.9
const OUTFIT_TINT := 0.24 # everything else picks up a faint accent
const DEFAULT_AURA := Color(1.0, 0.827, 0.302) # '#ffd34d'
const GOLD := Color(0.965, 0.827, 0.396) # '#f6d365'
const SPIKY_HAIR := ["spiky", "upright", "flame", "wild"]

# --- Godot-side constants ----------------------------------------------------
const HAIR_GROW := Vector3(1.05, 1.6, 1.05) # longHair hair-geometry scale swap
const CHAKRA_SCALE := Vector3(0.84, 1.96, 0.72) # TS auraCore shell scale
const ORB_COUNT := 6
const ORB_RADIUS := 0.42
const ARC_COUNT := 4
const ARC_RESEED := 0.12 # seconds between seeded arc re-picks
const ARC_BONES := ["hand_l", "hand_r", "head", "chest", "shoulder_l",
	"shoulder_r", "foot_l", "foot_r"]
const FAMILY_NAMES := ["aura", "crackle", "wings", "orbs", "susanoo",
	"chakra", "hair", "stand"]

# Bind-pose fallbacks (rig-local) used when the rig does not expose a bone.
const BONE_FALLBACK := {
	"chest": Vector3(0.0, 1.2, 0.0),
	"head": Vector3(0.0, 1.62, 0.0),
	"back": Vector3(0.0, 1.2, 0.0),
	"hair_1": Vector3(0.0, 1.72, -0.06),
	"hand_l": Vector3(-0.42, 1.05, 0.12),
	"hand_r": Vector3(0.42, 1.05, 0.12),
	"shoulder_l": Vector3(-0.18, 1.32, 0.0),
	"shoulder_r": Vector3(0.18, 1.32, 0.0),
	"upperarm_l": Vector3(-0.25, 1.28, 0.0),
	"upperarm_r": Vector3(0.25, 1.28, 0.0),
	"foot_l": Vector3(-0.16, 0.06, 0.0),
	"foot_r": Vector3(0.16, 0.06, 0.0),
}

# --- rig + form state ---------------------------------------------------------
var _rig: Dictionary = {}
var _rig_root: Node3D = null
var _bones: Dictionary = {}
var _tint_meshes: Array[MeshInstance3D] = []
var _mesh_kinds: Dictionary = {} # MeshInstance3D -> "hair"|"eye"|"body"
var _hair_meshes: Array[MeshInstance3D] = []
var _hair_base_scale: Dictionary = {} # MeshInstance3D -> Vector3
var _overlays: Array[Dictionary] = [] # {"mesh": mi, "mat": Material}

var _hair_type := ""
var _stand_style := ""
var _has_stand := false
var _fx_seed := "form-layer"
var _fx_rng: Rng = null

# --- accessory families -------------------------------------------------------
var _family_groups: Dictionary = {} # family -> Node3D group
var _family_on: Dictionary = {} # family -> bool (tags resolved)
var _aura_planes: Array[MeshInstance3D] = []
var _crackle_flares: Array[MeshInstance3D] = []
var _arcs: Array[MeshInstance3D] = []
var _arc_pairs: Array = [] # [bone_a, bone_b] name pairs
var _arc_timer := 0.0
var _wings: Array[MeshInstance3D] = []
var _orbs: Array[MeshInstance3D] = []
var _susanoo_group: Node3D = null
var _susanoo_ribs: Array[MeshInstance3D] = []
var _shell_arms: Array[MeshInstance3D] = []
var _shell_arm_offsets: Array[Vector3] = []
var _shell_skull: MeshInstance3D = null
var _chakra_group: Node3D = null
var _chakra_shell: MeshInstance3D = null
var _hair_sheets: Array[MeshInstance3D] = []
var _external_parts: Array[MeshInstance3D] = [] # parented to rig bones
var _stand_parts: Array[Node3D] = []
var _stand_rig: Node = null

# --- materials / light (shared per family, like the TS single materials) ------
var _aura_rim_mat: StandardMaterial3D
var _aura_core_mat: StandardMaterial3D
var _crackle_mat: StandardMaterial3D
var _wing_mat: StandardMaterial3D
var _orb_mat: StandardMaterial3D
var _avatar_mat: StandardMaterial3D
var _chakra_mat: StandardMaterial3D
var _hair_sheet_mat: StandardMaterial3D
var _stand_mat: StandardMaterial3D
var _aura_light: OmniLight3D

var _aura_color := DEFAULT_AURA
var _aura2_color := DEFAULT_AURA
var _stand_tint := Color(0.608, 0.42, 1.0) # '#9b6bff'
var _form: Dictionary = {}
var _tags: Array = []
var _form_active := false
var _stand_tagged := false
var _aura_target := 0.0
var _fade := 0.0
var _pulse := 0.0
var _punch := 0.0
var _time := 0.0
var _accessories_on := true
var _attached := false
var _energy_level := 1.0
var _stand_x := 0.0
var _stand_z := 0.0
var _stand_reach := 0.0
var _walking := false


func _init() -> void:
	# Additive glow family (TS additive materials). Unshaded + additive is the
	# toon pipeline's "emissive" read — no PBR emission pass needed.
	_aura_rim_mat = _additive_mat()
	_aura_core_mat = _additive_mat()
	_crackle_mat = _additive_mat()
	_orb_mat = _additive_mat()
	_stand_mat = _additive_mat()
	_hair_sheet_mat = _additive_mat()
	# Spectral avatars read as coloured mass, not light: alpha blended (TS).
	_wing_mat = _alpha_mat()
	_avatar_mat = _alpha_mat()
	_chakra_mat = _alpha_mat()
	# TS PointLight('#ffffff', 0, 4.6, 2): energy driven per update.
	_aura_light = OmniLight3D.new()
	_aura_light.name = "form_aura_light"
	_aura_light.omni_range = 4.6
	_aura_light.light_energy = 0.0
	_aura_light.shadow_enabled = false
	add_child(_aura_light)


# ---------------------------------------------------------------- public API

## rig contract (RigBuilder): { "root": Node3D, "skeleton": Skeleton3D,
## "bones": {name -> Node3D}, "meshes": [MeshInstance3D], plus optional
## "hair_type", "stand_style", "has_stand", "fx_seed", "anchors" (see
## docs/FORMS_GODOT.md). Parents this layer under rig.root, builds every
## accessory family VISIBLE, and leaves them that way — settle with
## restore_base()/apply_form().
func attach(rig: Dictionary) -> void:
	if not (rig.get("root") is Node3D):
		push_warning("FormLayer.attach: rig.root missing or not a Node3D — layer stays inert")
		return
	_teardown()
	_attached = true
	_rig = rig
	_rig_root = rig["root"]
	_bones = rig.get("bones", {})
	_hair_type = String(rig.get("hair_type", ""))
	_stand_style = String(rig.get("stand_style", ""))
	_has_stand = rig.has("stand_style") or bool(rig.get("has_stand", false))
	_fx_seed = String(rig.get("fx_seed", _fx_seed))
	_fx_rng = RngGd.new(_fx_seed)
	if get_parent() != null:
		get_parent().remove_child(self)
	_rig_root.add_child(self)
	_collect_meshes(rig.get("meshes", []))
	_build_pairs()
	_build_aura()
	_build_crackle()
	_build_wings()
	_build_orbs()
	_build_susanoo()
	_build_chakra()
	_build_long_hair()
	_build_stand()
	# Built-visible contract: every family group is VISIBLE right here. The
	# caller settles with restore_base() (base fighter) or apply_form(form).


## Applies a form Dictionary (or null/empty = base appearance). Tints the
## rig's hair/eye/outfit materials via overlays, swaps hair geometry scale
## when the longHair family is on, and shows exactly the tag families.
func apply_form(form: Variant = null) -> void:
	if not _attached:
		push_warning("FormLayer.apply_form before attach — ignored")
		return
	if not (form is Dictionary) or (form as Dictionary).is_empty():
		restore_base()
		return
	var f: Dictionary = form
	_form = f
	_tags = f.get("vfxTags", [])
	_form_active = true
	_aura_color = Color.from_string(String(f.get("aura", "")), DEFAULT_AURA)
	_aura2_color = Color.from_string(String(f.get("aura2", f.get("aura", ""))), _aura_color)
	_stand_tint = _aura_color.lerp(_aura2_color, 0.35)
	if _has_norm_tag("starplatinum") or _has_norm_tag("goldenhearts"):
		_stand_tint = _stand_tint.lerp(GOLD, 0.22) # TS: Star Platinum / GER gold
	_stand_tagged = _has_norm_tag("standaura")
	_family_on = families_for_tags(_tags, _has_stand, _is_spiky())
	_sync_visibility()
	_apply_tints(f.get("appearance", {}))
	_apply_hair_swap(bool(_family_on.get("hair", false)))
	if _stand_rig != null and _stand_rig.has_method("apply_form"):
		_stand_rig.call("apply_form", f)


## Back to base appearance: overlays cleared, hair scale restored, every
## accessory family hidden (tags absent). NEVER hides or recolours the rig.
func restore_base() -> void:
	_form = {}
	_tags = []
	_form_active = false
	_stand_tagged = false
	_family_on = {}
	for fam in FAMILY_NAMES:
		_family_on[fam] = false
	_sync_visibility()
	_clear_overlays()
	_apply_hair_swap(false)
	if _aura_light != null:
		_aura_light.light_energy = 0.0
	_pulse = 0.0
	_punch = 0.0
	if _stand_rig != null and _stand_rig.has_method("restore_base"):
		_stand_rig.call("restore_base")


## Hides (or re-shows) the accessories ONLY. Never touches the rig — not its
## nodes, not their visibility. Use for KO/ragdoll hand-offs where the view
## owns what the fighter looks like.
func set_visible(accessories: bool) -> void:
	_accessories_on = accessories
	_sync_visibility()


## Aura presence target in 0..1; update() eases _fade toward it
## (TS: fade in at 11/s, out at 7/s).
func set_aura_intensity(target: float) -> void:
	_aura_target = clampf(target, 0.0, 1.0)


## TS update() took an energy scalar; here it is a settable property instead.
func set_energy(e: float) -> void:
	_energy_level = clampf(e, 0.0, 1.0)


## Stand tracking sample (TS setPose): where the spectral stand should glide.
func set_pose(x: float, z: float, facing: float, walk_phase: float, walking: bool) -> void:
	_stand_x = x + facing * 0.6
	_stand_z = z - 0.34
	_stand_reach = 0.08 + ((1.0 - cos(walk_phase)) * 0.05 if walking else 0.0)
	_walking = walking
	if _stand_rig != null and _stand_rig.has_method("set_pose"):
		_stand_rig.call("set_pose", x, z, facing, walk_phase, walking)


## Counter-swing when the fighter commits to an attack (TS punchNow).
func punch_now() -> void:
	_punch = 1.0
	if _stand_rig != null and _stand_rig.has_method("punch_now"):
		_stand_rig.call("punch_now")


## Presentation frame tick. dt: frame delta (render-side only). elapsed:
## monotonic animation clock owned by the view. attacking: an attack is
## committed right now (pulse boost, stand swing).
func update(dt: float, elapsed: float, attacking: bool) -> void:
	if not _attached:
		return
	_time = elapsed
	var target := clampf(_aura_target, 0.0, 1.0)
	if _fade < target:
		.fade = minf(target, _fade + dt * FADE_IN)
	else:
		.fade = maxf(target, _fade - dt * FADE_OUT)
	if attacking:
		.pulse = minf(1.0, _pulse + dt * PULSE_UP)
	else:
		.pulse = maxf(0.0, _pulse - dt * PULSE_DOWN)
	_punch = maxf(0.0, _punch - dt * PUNCH_DECAY)
	if not _form_active:
		_aura_light.light_energy = 0.0
		return
	var presence := _fade
	var energy01 := clampf(_energy_level, 0.0, 1.0)
	var breath := 0.5 + 0.5 * sin(_time * 3.4)
	var flicker := 0.86 + 0.14 * sin(_time * 47.0)
	var boost := 0.6 + energy01 * 0.4 + _pulse * 0.28
	if bool(_family_on.get("aura", false)):
		_update_aura(presence, breath, flicker, boost)
	if bool(_family_on.get("crackle", false)):
		_update_crackle(presence, dt, flicker)
	if bool(_family_on.get("wings", false)):
		_update_wings(presence)
	if bool(_family_on.get("orbs", false)):
		_update_orbs(presence, breath, dt)
	if bool(_family_on.get("susanoo", false)) or bool(_family_on.get("chakra", false)):
		_update_shells(presence, breath)
	if bool(_family_on.get("hair", false)):
		_update_long_hair(presence)
	if bool(_family_on.get("stand", false)):
		_update_stand(presence)
	# TS keeps the form light on for any active form, not just aura tags.
	_aura_light.light_color = _aura_color
	_aura_light.light_energy = presence * (0.9 + energy01 * 1.1 + _pulse * 0.5)


func get_form() -> Dictionary:
	return _form


func get_tags() -> Array:
	return _tags


## Current aura presence 0..1 (TS presence getter).
func get_presence() -> float:
	return _fade


func has_family(family: String) -> bool:
	return bool(_family_on.get(family, false))


## Accessory group for a family ("aura".."stand") — null before attach.
func family_group(family: String) -> Node3D:
	return _family_groups.get(family) as Node3D


## Port of TS describeFormTags: pure mapping from tags to the primitive
## families they enable. Unknown tags contribute nothing. snake_case and
## camelCase are the same tag. Color-variant aura tags (redAura, goldKi,
## goldenReiatsu…) resolve to the aura family — TS left them inert, the Godot
## port honours the form's `aura` colour instead of dropping the glow.
static func families_for_tags(tags: Array, has_stand: bool, spiky: bool) -> Dictionary:
	var fam := {}
	for f in FAMILY_NAMES:
		fam[f] = false
	var active := tags.size() > 0
	for raw in tags:
		var t := _norm(raw)
		if t.is_empty():
			continue
		if t.contains("aura") or t.contains("reiatsu") or t.ends_with("ki") or t == "extrablades":
			fam["aura"] = true
		if t == "crackle" or t.contains("ightning"):
			fam["crackle"] = true
		if t.contains("wing"):
			fam["wings"] = true
		if t.contains("truthorb"):
			fam["orbs"] = true
		if t.contains("susanoo"):
			fam["susanoo"] = true
		if t.contains("chakra") or t.contains("biju"):
			fam["chakra"] = true
		if t.contains("longhair") or t.contains("whitehair"):
			fam["hair"] = true
	if active and spiky:
		fam["hair"] = true # spiky hair keeps the long-hair sheet on any form
	if active and has_stand:
		fam["stand"] = true # stand users show their stand while any form is up
	return fam


static func _norm(raw: Variant) -> String:
	return String(raw).to_lower().replace("_", "")


# ------------------------------------------------------------------ builders

func _make_group(family: String) -> Node3D:
	var g := Node3D.new()
	g.name = "form_" + family
	add_child(g)
	_family_groups[family] = g
	return g


func _part(parent: Node3D, mesh: Mesh, mat: Material, part_name: String, priority: int) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = part_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.render_priority = priority
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Built visible — the KO lesson: hiding is always an explicit later act.
	parent.add_child(mi)
	return mi


func _sphere(r: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	return m


func _additive_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = Color(1.0, 1.0, 1.0, 0.0)
	return m


func _alpha_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = Color(1.0, 1.0, 1.0, 0.0)
	return m


func _build_aura() -> void:
	var g := _make_group("aura")
	# Crossed additive planes around the body (Godot-specific silhouette).
	var plane_mesh := PlaneMesh.new()
	plane_mesh.size = Vector2(1.3, 2.2)
	plane_mesh.orientation = PlaneMesh.FACE_Z
	for i in 2:
		var plane := _part(g, plane_mesh, _aura_rim_mat, "form_aura_plane_%d" % i, -1)
		plane.position = Vector3(0.0, 1.05, 0.0)
		_aura_planes.append(plane)
	# TS ground ring: RingGeometry(0.42, 0.64, 22) as a flattened torus.
	var ring := TorusMesh.new()
	ring.inner_radius = 0.42
	ring.outer_radius = 0.64
	ring.rings = 22
	ring.ring_segments = 4
	var ring_mi := _part(g, ring, _aura_core_mat, "form_aura_ring", 3)
	ring_mi.position = Vector3(0.0, 0.035, 0.0)
	ring_mi.scale = Vector3(1.0, 0.08, 1.0)


func _build_crackle() -> void:
	var g := _make_group("crackle")
	# TS crackle flares: TorusGeometry(0.4, 0.012)/TorusGeometry(0.3, 0.01).
	# Godot tori already lie in the XZ plane, so only the TS tilt remains.
	var outer := TorusMesh.new()
	outer.inner_radius = 0.388
	outer.outer_radius = 0.412
	outer.rings = 18
	outer.ring_segments = 3
	var flare0 := _part(g, outer, _crackle_mat, "form_crackle_outer", 3)
	flare0.position = Vector3(0.0, 1.06, 0.0)
	var inner := TorusMesh.new()
	inner.inner_radius = 0.29
	inner.outer_radius = 0.31
	inner.rings = 14
	inner.ring_segments = 3
	var flare1 := _part(g, inner, _crackle_mat, "form_crackle_inner", 3)
	flare1.position = Vector3(0.0, 0.7, 0.0)
	_crackle_flares = [flare0, flare1]
	# Seeded lightning arcs between bone pairs (Godot addition on top of TS).
	var arc_mesh := BoxMesh.new()
	arc_mesh.size = Vector3(0.018, 0.018, 1.0)
	for i in ARC_COUNT:
		var arc := _part(g, arc_mesh, _crackle_mat, "form_arc_%d" % i, 3)
		arc.position = _anchor_pos("chest")
		_arcs.append(arc)


func _build_wings() -> void:
	var g := _make_group("wings")
	for i in 2:
		var sx := 1.0 if i == 0 else -1.0
		var wing := _part(g, _wing_mesh(sx), _wing_mat, "form_wing_%d" % i, -1)
		wing.position = _anchor_pos("back") + Vector3(sx * 0.07, 0.14, -0.16)
		_wings.append(wing)


## TS wing: two-triangle fan plane (FormLayer.ts buildWings vertex list).
func _wing_mesh(sx: float) -> ArrayMesh:
	var verts := PackedVector3Array([
		Vector3(0.0, 0.0, 0.0),
		Vector3(sx * 0.18, 0.54, -0.06),
		Vector3(sx * 0.94, 0.78, -0.3),
		Vector3(0.0, 0.14, 0.0),
		Vector3(sx * 0.94, 0.78, -0.3),
		Vector3(sx * 0.66, 0.2, -0.18),
	])
	var normals := PackedVector3Array()
	for t in 2:
		var a := verts[t * 3]
		var b := verts[t * 3 + 1]
		var c := verts[t * 3 + 2]
		var n := (b - a).cross(c - a).normalized()
		for k in 3:
			normals.append(n)
	var uvs := PackedVector2Array()
	for k in 6:
		uvs.append(Vector2.ZERO)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 3, 4, 5])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _build_orbs() -> void:
	var g := _make_group("orbs")
	var orb_mesh := _sphere(0.055)
	var center := _anchor_pos("chest") + Vector3(0.0, -0.06, 0.0)
	for i in ORB_COUNT:
		var orb := _part(g, orb_mesh, _orb_mat, "form_truth_orb_%d" % i, 3)
		var angle := float(i) / float(ORB_COUNT) * TAU
		orb.position = center + Vector3(cos(angle) * ORB_RADIUS, 0.0, sin(angle) * ORB_RADIUS)
		_orbs.append(orb)


func _build_susanoo() -> void:
	var g := _make_group("susanoo")
	_susanoo_group = g
	g.position = _anchor_pos("chest")
	# Translucent spectral ribs (stacked, elliptical like the TS torso shell).
	var rib_specs := [[0.55, 0.12], [0.5, 0.36], [0.42, 0.6]]
	for i in rib_specs.size():
		var spec: Array = rib_specs[i]
		var torus := TorusMesh.new()
		torus.inner_radius = float(spec[0]) - 0.05
		torus.outer_radius = float(spec[0]) + 0.05
		torus.rings = 14
		torus.ring_segments = 4
		var rib := _part(g, torus, _avatar_mat, "form_susanoo_rib", 3)
		rib.position = Vector3(0.0, float(spec[1]), 0.0)
		rib.scale = Vector3(1.0, 1.0, 0.72)
		_susanoo_ribs.append(rib)
	_shell_skull = _part(g, _sphere(0.22), _avatar_mat, "form_susanoo_skull", 3)
	_shell_skull.position = (_anchor_pos("head") - _anchor_pos("chest")) + Vector3(0.0, 0.55, 0.04)
	for i in 2:
		var sx := 1.0 if i == 0 else -1.0
		var arm := _part(g, _sphere(0.16), _avatar_mat, "form_susanoo_arm_%d" % i, 3)
		arm.scale = Vector3(0.9, 2.4, 0.9) # TS chakra-arm silhouette
		var bone_name := "upperarm_r" if i == 0 else "upperarm_l"
		arm.position = (_anchor_pos(bone_name) - _anchor_pos("chest")) + Vector3(sx * 0.41, -0.26, 0.14)
		_shell_arms.append(arm)
		_shell_arm_offsets.append(Vector3(sx * 0.41, -0.26, 0.14))


func _build_chakra() -> void:
	var g := _make_group("chakra")
	_chakra_group = g
	g.position = _anchor_pos("chest") + Vector3(0.0, -0.2, 0.0)
	# Body-hugging emissive shell (TS auraCore sphere, additive = emissive).
	_chakra_shell = _part(g, _sphere(0.46), _chakra_mat, "form_chakra_shell", 3)
	_chakra_shell.scale = CHAKRA_SCALE
	for i in 2:
		var sx := 1.0 if i == 0 else -1.0
		var arm := _part(g, _sphere(0.16), _chakra_mat, "form_chakra_arm_%d" % i, 3)
		arm.scale = Vector3(0.9, 2.4, 0.9)
		arm.position = Vector3(sx * 0.66, 0.02, 0.14)
	_shell_arms.append(arm) if false # placeholder no-op (kept for symmetry)


