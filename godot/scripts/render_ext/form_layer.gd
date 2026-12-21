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
##     form/tag is absent: apply_form(), restore_base(),
##     set_accessories_visible(false).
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
## "hair_type", "stand_style", "has_stand", "fighter_id", "palette",
## "quality", "fx_seed", "anchors" (see docs/FORMS_GODOT.md). Parents this
## layer under rig.root, builds every accessory family VISIBLE, and leaves
## them that way — settle with restore_base()/apply_form().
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
	if _stand_rig != null and _stand_rig.has_method("fade"):
		_stand_rig.call("fade", 0.0) # the StandRig way to dismiss the body
	if _stand_rig != null and _stand_rig.has_method("restore_base"):
		_stand_rig.call("restore_base")


## Hides (or re-shows) the accessories ONLY. Never touches the rig — not its
## nodes, not their visibility. Use for KO/ragdoll hand-offs where the view
## owns what the fighter looks like.
##
## RENAMED (Godot 4.8 correction): this used to be `set_visible`, banking on
## the claim that script methods shadow native property setters for explicit
## calls. They do not — native methods win every call site (verified: the
## call silently set this node's own `visible` instead). The accessory kill
## switch needs its own name to be reachable at all.
func set_accessories_visible(accessories: bool) -> void:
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
## Delegates to a real StandRig as set_owner_transform (y pinned to the ground;
## the view can drive the stand directly for airborne owners).
func set_pose(x: float, z: float, facing: float, walk_phase: float, walking: bool) -> void:
	_stand_x = x + facing * 0.6
	_stand_z = z - 0.34
	_stand_reach = 0.08 + ((1.0 - cos(walk_phase)) * 0.05 if walking else 0.0)
	_walking = walking
	if _stand_rig != null and _stand_rig.has_method("set_owner_transform"):
		_stand_rig.call("set_owner_transform", x, 0.0, z, facing)


## Counter-swing when the fighter commits to an attack (TS punchNow).
func punch_now() -> void:
	_punch = 1.0
	if _stand_rig != null and _stand_rig.has_method("punch"):
		_stand_rig.call("punch", 1.0)


## Presentation frame tick. dt: frame delta (render-side only). elapsed:
## monotonic animation clock owned by the view. attacking: an attack is
## committed right now (pulse boost, stand swing).
func update(dt: float, elapsed: float, attacking: bool) -> void:
	if not _attached:
		return
	_time = elapsed
	var target := clampf(_aura_target, 0.0, 1.0)
	if _fade < target:
		_fade = minf(target, _fade + dt * FADE_IN)
	else:
		_fade = maxf(target, _fade - dt * FADE_OUT)
	if attacking:
		_pulse = minf(1.0, _pulse + dt * PULSE_UP)
	else:
		_pulse = maxf(0.0, _pulse - dt * PULSE_DOWN)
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
		_update_stand(presence, dt)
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
	# Godot 4.8 removed GeometryInstance3D.render_priority (the node write was a
	# runtime error that aborted _part BEFORE add_child, leaving every family
	# group empty). Render order lives on the material now — one material per
	# family, uniform priority per material, so this is equivalent.
	if mat is BaseMaterial3D:
		(mat as BaseMaterial3D).render_priority = priority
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
		arc.scale = Vector3(1.0, 1.0, 0.02) # stub until the first seeded re-pick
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


func _build_long_hair() -> void:
	var g := _make_group("hair")
	# TS hangs the sheets on the hairBack bone so animator sway carries them;
	# the Godot rig names that bone hair_1 (pose-library mapping).
	var anchor := _hair_anchor()
	var fallback := _anchor_pos("head") + Vector3(0.0, 0.1, 0.0)
	var offsets := [Vector3(0.0, -0.44, -0.1), Vector3(0.0, -0.26, -0.16)]
	var scales := [Vector3(0.78, 2.3, 0.34), Vector3(0.86, 1.6, 0.4)]
	var radii := [0.3, 0.24]
	for i in 2:
		var parent: Node3D = g
		if anchor != null:
			parent = anchor
		var sheet := _part(parent, _sphere(float(radii[i])), _hair_sheet_mat, "form_long_hair_%d" % i, -2)
		sheet.scale = scales[i] as Vector3
		if anchor != null:
			sheet.position = offsets[i] as Vector3
			_external_parts.append(sheet) # lives under a rig bone: free by hand
		else:
			sheet.position = fallback + (offsets[i] as Vector3)
		_hair_sheets.append(sheet)


func _build_stand() -> void:
	var g := _make_group("stand")
	if _has_stand and ClassDB.class_exists("StandRig"):
		# Real StandRig (W32) present: delegate the stand. It stays unbuilt
		# (a cheap empty node) unless the rig names a fighter with a stand.
		var inst: Variant = ClassDB.instantiate("StandRig")
		if inst is Node:
			_stand_rig = inst
			g.add_child(inst)
			var fighter_id := String(_rig.get("fighter_id", ""))
			if fighter_id != "" and _stand_rig.has_method("stand_id_for_owner"):
				var stand_id := String(_stand_rig.call("stand_id_for_owner", fighter_id))
				if stand_id != "" and _stand_rig.has_method("build"):
					_stand_rig.call("build", stand_id, _rig.get("palette", {}), int(_rig.get("quality", 1)))
			return
	# TS fallback stand (FormLayer.ts buildStand): blobby low-poly segments —
	# Godot has no horn-torus primitive, unit spheres with the TS scale
	# triples give the same silhouette at the same offsets.
	var body := Node3D.new()
	body.name = "form_stand_body"
	g.add_child(body)
	var segs := [
		[Vector3(0.3, 0.23, 0.23), Vector3(0.0, 1.18, 0.0), 0.0],
		[Vector3(0.2, 0.21, 0.13), Vector3(0.0, 0.7, 0.0), 0.0],
		[Vector3(0.21, 0.1, 0.15), Vector3(0.15, 1.4, 0.0), 0.6],
		[Vector3(0.21, 0.1, 0.15), Vector3(-0.15, 1.4, 0.0), -0.6],
		[Vector3(0.09, 0.25, 0.065), Vector3(0.17, 0.25, 0.0), 0.0],
		[Vector3(0.09, 0.25, 0.065), Vector3(-0.17, 0.25, 0.0), 0.0],
	]
	var seg_mesh := _sphere(2.0) # TS TorusGeometry(1, 1) spans ±2 pre-scale
	for i in segs.size():
		var spec: Array = segs[i]
		var seg := _part(body, seg_mesh, _stand_mat, "form_stand_seg_%d" % i, 3)
		seg.scale = spec[0] as Vector3
		seg.position = spec[1] as Vector3
		seg.rotation.z = float(spec[2])
	var head := _part(body, _sphere(0.15), _stand_mat, "form_stand_head", 3)
	head.scale = Vector3(0.9, 1.06, 0.9)
	head.position = Vector3(0.0, 1.62, 0.02)
	var arms := _part(body, _sphere(0.1), _stand_mat, "form_stand_arms", 3)
	arms.scale = Vector3(1.5, 0.55, 0.8)
	arms.position = Vector3(0.06, 1.3, 0.08)
	var fist := _part(body, _sphere(0.14), _stand_mat, "form_stand_fist", 3)
	fist.position = Vector3(0.14, 1.34, 0.2)
	if _stand_style == "giant":
		body.scale = Vector3(1.35, 1.35, 1.35)
	_stand_parts = [body, arms, fist, head] # TS standParts order


# ------------------------------------------------------------------- updates

func _update_aura(presence: float, breath: float, flicker: float, boost: float) -> void:
	# TS: rim 0.15*boost*presence*flicker, core 0.26*boost*presence*breath.
	_aura_rim_mat.albedo_color = Color(_aura_color, 0.15 * boost * presence * flicker)
	_aura_core_mat.albedo_color = Color(_aura2_color, 0.26 * boost * presence * breath)
	_aura_planes[0].rotation.y = _time * 0.35 + PI * 0.25
	_aura_planes[1].rotation.y = -_time * 0.35 - PI * 0.25


func _update_crackle(presence: float, dt: float, flicker: float) -> void:
	var bursts := pow(0.5 + 0.5 * sin(_time * 9.1 + sin(_time * 3.3)), 5.0)
	_crackle_mat.albedo_color = Color(_aura2_color, 0.3 * presence * (0.55 + 0.45 * bursts) * flicker)
	_crackle_flares[0].rotation = Vector3(-0.3, _time * 2.1, sin(_time * 5.0) * 0.12)
	_crackle_flares[1].rotation = Vector3(0.32, -_time * 1.4, 0.0)
	_arc_timer += dt
	if _arc_timer >= ARC_RESEED:
		_arc_timer -= ARC_RESEED
		_reseed_arcs()


## Arcs jump between seeded bone pairs; the presentation Rng stream keeps the
## crackle deterministic for a given fx_seed (no randi()/randf() anywhere).
func _reseed_arcs() -> void:
	if _arc_pairs.is_empty() or _arcs.is_empty():
		return
	for arc in _arcs:
		var pair: Array = _fx_rng.pick(_arc_pairs)
		var a := _anchor_pos(String(pair[0])) + _jitter()
		var b := _anchor_pos(String(pair[1])) + _jitter()
		var mid := (a + b) * 0.5
		var dir := b - a
		var arc_len := maxf(dir.length(), 0.02)
		dir = dir / arc_len
		var up := Vector3.UP
		if absf(dir.dot(Vector3.UP)) > 0.99:
			up = Vector3.BACK
		arc.transform = Transform3D(Basis.looking_at(dir, up), mid)
		arc.scale = Vector3(1.0, 1.0, arc_len)
		arc.visible = _fx_rng.chance(0.75)


func _jitter() -> Vector3:
	return Vector3(_fx_rng.range(-0.07, 0.07), _fx_rng.range(-0.07, 0.07), _fx_rng.range(-0.07, 0.07))


func _update_wings(presence: float) -> void:
	_wing_mat.albedo_color = Color(_aura_color.lerp(_aura2_color, 0.4), 0.34 * presence)
	var flap := sin(_time * 2.6) * 0.2
	var anchor := _anchor_pos("back")
	_wings[0].position = anchor + Vector3(0.07, 0.14, -0.16)
	_wings[1].position = anchor + Vector3(-0.07, 0.14, -0.16)
	_wings[0].rotation.z = flap
	_wings[1].rotation.z = -flap


func _update_orbs(presence: float, breath: float, dt: float) -> void:
	_orb_mat.albedo_color = Color(_aura2_color.lerp(Color.BLACK, 0.5), 0.6 * presence * (0.85 + 0.15 * breath))
	var center := _anchor_pos("chest") + Vector3(0.0, -0.06, 0.0)
	var k := clampf(dt * 12.0, 0.0, 1.0)
	for i in _orbs.size():
		# TS phase offset is the "lag"; the positional damp trails fast moves.
		var angle := _time * 0.9 + float(i) / float(_orbs.size()) * TAU
		var target := center + Vector3(
			cos(angle) * ORB_RADIUS,
			sin(_time * 1.3 + float(i) * 1.7) * 0.08,
			sin(angle) * ORB_RADIUS)
		_orbs[i].position = _orbs[i].position.lerp(target, k)
		_orbs[i].rotation.y = _time * 1.6 + float(i)


func _update_shells(presence: float, breath: float) -> void:
	# Susanoo is a dense armour giant; biju/chakra shells read lighter (TS).
	var heavy := bool(_family_on.get("susanoo", false))
	_avatar_mat.albedo_color = Color(_aura_color.lerp(Color.BLACK, 0.48 if heavy else 0.26), (0.22 + 0.06 * breath + _pulse * 0.12) * presence)
	_chakra_mat.albedo_color = Color(_aura2_color, (0.3 + 0.1 * breath + _pulse * 0.12) * presence)
	var chest := _anchor_pos("chest")
	var pulse_scale := 1.0 + _pulse * 0.04
	_susanoo_group.scale = Vector3(pulse_scale, pulse_scale, pulse_scale)
	_susanoo_group.rotation.y = sin(_time * 0.9) * 0.05
	_susanoo_group.position = chest
	_shell_skull.position = (_anchor_pos("head") - chest) + Vector3(0.0, 0.55, 0.04)
	for i in _shell_arms.size():
		var bone_name := "upperarm_r" if i == 0 else "upperarm_l"
		_shell_arms[i].position = (_anchor_pos(bone_name) - chest) + _shell_arm_offsets[i]
	_chakra_group.position = chest + Vector3(0.0, -0.2, 0.0)
	_chakra_shell.scale = CHAKRA_SCALE * (1.0 + _pulse * 0.05)


func _update_long_hair(presence: float) -> void:
	_hair_sheet_mat.albedo_color = Color(_aura_color, 0.15 * presence)
	_hair_sheets[0].rotation.x = sin(_time * 2.2) * 0.07
	_hair_sheets[1].rotation.x = sin(_time * 2.2 + 0.8) * 0.05


func _update_stand(presence: float, dt: float) -> void:
	if _stand_rig != null:
		# Real StandRig seam: update(dt, elapsed) + fade(presence) as the
		# form-intensity mapping (unknown methods are skipped by design).
		if _stand_rig.has_method("update"):
			_stand_rig.call("update", dt, _time)
		if _stand_rig.has_method("fade"):
			_stand_rig.call("fade", clampf(presence, 0.0, 1.0))
		return
	var amount := maxf(presence, (1.0 - presence) * IDLE_STAND)
	var on := amount > 0.004
	for p in _stand_parts:
		p.visible = on
	if not on:
		return
	_stand_mat.albedo_color = Color(_stand_tint, (0.4 if _stand_tagged else 0.32) * amount)
	var body := _stand_parts[0]
	body.position.x += (_stand_x - body.position.x) * 0.32
	body.position.z += (_stand_z - body.position.z) * 0.32
	body.position.y = absf(sin(_time * 6.5)) * 0.02 if _walking else 0.0
	body.rotation.y = sin(_time * 0.7) * 0.05
	var swing := maxf(_punch, _pulse * 0.35)
	_stand_parts[1].rotation.x = -0.15 - swing * 1.15
	var fist := _stand_parts[2]
	fist.position = Vector3(0.14 + _stand_reach * 0.3, 1.34 + swing * 0.06, 0.2 + _stand_reach + swing * 0.4)
	fist.scale = Vector3.ONE * (0.9 + swing * 0.45)


# -------------------------------------------------------------------- tints

func _apply_tints(appearance: Dictionary) -> void:
	_clear_overlays()
	var hair_color := _opt_color(appearance, "hairColor")
	var eye_color := _opt_color(appearance, "eyeColor")
	var accent := _aura_color # TS tints the outfit toward the aura colour...
	if appearance.has("accent"):
		accent = Color.from_string(String(appearance["accent"]), _aura_color) # ...unless accent says otherwise
	for mi in _tint_meshes:
		var kind := String(_mesh_kinds.get(mi, "body"))
		var target: Color
		var strength := OUTFIT_TINT
		if kind == "hair" and hair_color != null:
			target = hair_color
			strength = HAIR_TINT
		elif kind == "eye" and eye_color != null:
			target = eye_color
			strength = EYE_TINT
		else:
			target = accent
		var overlay := _tint_overlay(mi, target, strength)
		mi.material_overlay = overlay
		_overlays.append({"mesh": mi, "mat": overlay})


func _opt_color(data: Dictionary, key: String) -> Variant:
	if not data.has(key):
		return null
	return Color.from_string(String(data[key]), Color.WHITE)


## Duplicates the mesh's active material and lerps its albedo toward the form
## colour. The base material is never modified — restore just drops overlays.
func _tint_overlay(mi: MeshInstance3D, target: Color, strength: float) -> Material:
	var base: Material = null
	# get_surface_count() is a Mesh method — calling it on the MeshInstance3D
	# was a runtime error that aborted _apply_tints (no overlay ever applied).
	if mi.mesh != null and mi.mesh.get_surface_count() > 0:
		base = mi.get_active_material(0)
	if base is BaseMaterial3D:
		var bm := (base.duplicate() as BaseMaterial3D)
		bm.albedo_color = bm.albedo_color.lerp(target, strength)
		return bm
	if base is ShaderMaterial:
		var sm := (base.duplicate() as ShaderMaterial)
		var cur: Variant = sm.get_shader_parameter("albedo")
		if cur is Color:
			sm.set_shader_parameter("albedo", (cur as Color).lerp(target, strength))
		else:
			# Unknown toon shader: pass the target through the two conventional
			# uniform names; the rig's shader decides which it honours.
			sm.set_shader_parameter("albedo", target)
			sm.set_shader_parameter("tint", target)
		return sm
	var std := StandardMaterial3D.new()
	std.albedo_color = target
	return std


func _clear_overlays() -> void:
	for entry in _overlays:
		var mi: MeshInstance3D = entry["mesh"]
		if is_instance_valid(mi):
			mi.material_overlay = null # overlay resources are refcounted away
	_overlays.clear()


## longHair family: grow the rig's own hair meshes (recorded base scale).
func _apply_hair_swap(on: bool) -> void:
	for mi in _hair_meshes:
		var base: Vector3 = _hair_base_scale[mi]
		if on:
			mi.scale = base * HAIR_GROW
		else:
			mi.scale = base


# -------------------------------------------------------------------- utils

func _collect_meshes(meshes_in: Array) -> void:
	_tint_meshes = []
	_mesh_kinds = {}
	_hair_meshes = []
	_hair_base_scale = {}
	var found: Array = meshes_in
	if found.is_empty() and _rig_root != null:
		found = _rig_root.find_children("*", "MeshInstance3D", true, false)
	for m in found:
		var mi := m as MeshInstance3D
		if mi == null:
			continue
		_tint_meshes.append(mi)
		var lower := mi.name.to_lower()
		var kind := "body"
		if lower.contains("hair"):
			kind = "hair"
		elif lower.contains("eye"):
			kind = "eye"
		_mesh_kinds[mi] = kind
		if kind == "hair":
			_hair_meshes.append(mi)
			_hair_base_scale[mi] = mi.scale


func _build_pairs() -> void:
	_arc_pairs = []
	for i in ARC_BONES.size():
		for j in range(i + 1, ARC_BONES.size()):
			_arc_pairs.append([ARC_BONES[i], ARC_BONES[j]])


func _sync_visibility() -> void:
	for fam in _family_groups:
		var g := _family_groups[fam] as Node3D
		if g != null:
			g.visible = _accessories_on and bool(_family_on.get(fam, false))
	# Long-hair sheets hang on the rig's hair bone (TS sway), so the family
	# switch must reach outside this node's subtree explicitly.
	var hair_on := _accessories_on and bool(_family_on.get("hair", false))
	for sheet in _external_parts:
		if is_instance_valid(sheet):
			sheet.visible = hair_on
	if _aura_light != null:
		_aura_light.visible = _accessories_on and _form_active


func _is_spiky() -> bool:
	return SPIKY_HAIR.has(_hair_type.to_lower())


func _has_norm_tag(norm_tag: String) -> bool:
	for raw in _tags:
		if _norm(raw) == norm_tag:
			return true
	return false


func _anchor(name: String) -> Node3D:
	var anchors: Dictionary = _rig.get("anchors", {})
	if anchors.get(name) is Node3D:
		var a: Node3D = anchors[name]
		return a
	if _bones.get(name) is Node3D:
		var b: Node3D = _bones[name]
		return b
	return null


## rig-local position of an anchor bone, with bind-pose fallback. The "back"
## anchor falls back to the chest bone (wings sit behind the chest).
func _anchor_pos(name: String) -> Vector3:
	var node := _anchor(name)
	if node == null and name == "back":
		node = _anchor("chest")
	if node != null:
		return to_local(node.get_global_position())
	return _fallback_pos(name)


func _fallback_pos(name: String) -> Vector3:
	if BONE_FALLBACK.has(name):
		var v: Vector3 = BONE_FALLBACK[name]
		return v
	var c: Vector3 = BONE_FALLBACK["chest"]
	return c


## hair_1..hair_4 (pose library maps hairBack -> hair_1), then the head.
func _hair_anchor() -> Node3D:
	var anchors: Dictionary = _rig.get("anchors", {})
	if anchors.get("hair") is Node3D:
		var h: Node3D = anchors["hair"]
		return h
	for b in ["hair_1", "hair_2", "hair_3", "hair_4"]:
		if _bones.get(b) is Node3D:
			var node: Node3D = _bones[b]
			return node
	if _bones.get("head") is Node3D:
		var head: Node3D = _bones["head"]
		return head
	return null


# ------------------------------------------------------------------ teardown

func _teardown() -> void:
	for sheet in _external_parts:
		if is_instance_valid(sheet):
			sheet.free() # parented under rig bones — not swept with the groups
	_external_parts = []
	for fam in _family_groups:
		var g := _family_groups[fam] as Node3D
		if g != null and is_instance_valid(g):
			g.free()
	_family_groups = {}
	_stand_rig = null
	_aura_planes = []
	_crackle_flares = []
	_arcs = []
	_wings = []
	_orbs = []
	_susanoo_ribs = []
	_shell_arms = []
	_shell_arm_offsets = []
	_hair_sheets = []
	_stand_parts = []
	_shell_skull = null
	_chakra_shell = null
	_susanoo_group = null
	_chakra_group = null
	_arc_pairs = []
	_family_on = {}


## TS dispose(): clears overlays/scales, frees accessories, unparents the
## layer. The rig is untouched; the caller may free() the node afterwards.
func detach() -> void:
	_clear_overlays()
	_apply_hair_swap(false)
	_teardown()
	_attached = false
	_form_active = false
	if get_parent() != null:
		get_parent().remove_child(self)



