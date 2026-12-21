class_name RigBuilder
extends RefCounted
## Assembles a complete fighter rig: contract skeleton + body + hair + weapon +
## inverted-hull outline pass. Meshes are skinned with identity bind poses
## because every vertex is authored in bone-local space.
##
## Public surface (matches the wave-6 contract):
##   build(style, quality) -> {
##       root, skeleton, bones, meshes,
##       apply_form(form), set_damage_flash(amount), set_outline(on),
##       visible_rig() }
## plus `main_meshes`, `outlines`, `builder`, `style`, `hair_mesh`.
##
## KO/ragdoll rule: nothing ships hidden. Every mesh reports visible on build;
## only the outline pass is toggleable and it defaults on at every quality.
## `set_visible(false)` is the single hook the KO path uses when a ragdoll
## actually replaces the rig.

const RIG_AABB := AABB(Vector3(-1.3, -0.6, -1.3), Vector3(2.6, 3.2, 2.6))

var root: Node3D
var skeleton: Skeleton3D
var bones: Dictionary = {}
var meshes: Array[MeshInstance3D] = []
var main_meshes: Array[MeshInstance3D] = []

var _style_dict: Dictionary = {}
var _base_data: RigStyleData
var _data: RigStyleData
var _quality := 1
var _skin: Skin
var _materials: Dictionary = {}
var _outlines: Array[MeshInstance3D] = []
var _body_mi: MeshInstance3D
var _hair_mi: MeshInstance3D
var _weapon_mi: MeshInstance3D
var _outline_body: MeshInstance3D
var _outline_hair: MeshInstance3D
var _outline_weapon: MeshInstance3D
var _form_key := "base"
var _flash := 0.0
var _energy := 0.0


func build(style: Dictionary, quality: int = 1) -> Dictionary:
	_style_dict = style.duplicate(true)
	_base_data = RigStyleData.from_style(style)
	_data = _base_data
	_quality = clampi(quality, 0, 2)
	_form_key = "base"
	_flash = 0.0
	_energy = 0.0

	root = Node3D.new()
	root.name = "%s-rig" % _data.id
	skeleton = SkeletonFactory.build_skeleton(style)
	root.add_child(skeleton)

	bones.clear()
	for i in range(skeleton.get_bone_count()):
		bones[StringName(skeleton.get_bone_name(i))] = i

	_skin = _make_skin()
	_materials = _make_materials()
	_build_body_and_hair(_base_data, Color(0, 0, 0, 0), false)
	_build_weapon()
	_build_outline()

	# Ships in a guard stance, never in the bind T-pose.
	SkeletonFactory.apply_pose_degrees(skeleton, SkeletonFactory.default_stance())

	return {
		"root": root,
		"skeleton": skeleton,
		"bones": bones,
		"meshes": meshes,
		"main_meshes": main_meshes,
		"outlines": _outlines,
		"builder": self,
		"style": _data,
		"hair_mesh": _hair_mi,
		"bone_order": SkeletonFactory.BONE_NAMES,
		"apply_form": Callable(self, "apply_form"),
		"set_damage_flash": Callable(self, "set_damage_flash"),
		"set_outline": Callable(self, "set_outline"),
		"set_energy": Callable(self, "set_energy"),
		"set_visible": Callable(self, "set_visible"),
		"visible_rig": Callable(self, "visible_rig"),
	}


/* --------------------------------------------------------------- assembly */

func _make_skin() -> Skin:
	var skin := Skin.new()
	for i in range(skeleton.get_bone_count()):
		skin.add_bind(i, Transform3D.IDENTITY)
	return skin


func _make_materials() -> Dictionary:
	var mats := {}
	mats[&"skin"] = _mat(Color.WHITE, 0.66, 0.0, false)
	mats[&"outfit"] = _mat(Color.WHITE, 0.70, 0.0, false)
	mats[&"trim"] = _mat(Color.WHITE, 0.46, 0.15, false)
	mats[&"hair"] = _mat(Color.WHITE, 0.52, 0.0, false)
	mats[&"metal"] = _mat(Color.WHITE, 0.30, 0.78, false)
	mats[&"eyes"] = _mat(Color.WHITE, 0.9, 0.0, true)
	mats[&"glow"] = _glow_material(_data.color_of(&"eye"))
	return mats


func _mat(colour: Color, roughness: float, metallic: float, unshaded: bool) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = colour
	mat.vertex_color_use_as_albedo = true
	mat.roughness = roughness
	mat.metallic = metallic
	mat.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	mat.specular_mode = BaseMaterial3D.SPECULAR_TOON
	mat.emission_enabled = false
	mat.emission = Color(1.0, 0.32, 0.22)
	mat.emission_energy_multiplier = 0.0
	if unshaded:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.disable_receive_shadows = true
	return mat


func _glow_material(colour: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = colour
	mat.vertex_color_use_as_albedo = true
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.disable_receive_shadows = true
	mat.emission_enabled = true
	mat.emission = colour
	mat.emission_energy_multiplier = 0.8
	return mat


func _outline_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.040, 0.032, 0.062, 1.0)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_FRONT
	mat.grow = [0.012, 0.016, 0.021][_quality]
	mat.disable_receive_shadows = true
	mat.render_priority = -1
	return mat


func _build_body_and_hair(data: RigStyleData, hair_override: Color, form_active: bool) -> void:
	var body_bucket := BodyMesh.new(data, skeleton, _quality).build()
	var body_mesh := body_bucket.commit()
	_apply_slots(body_mesh, body_bucket)
	if _body_mi == null:
		_body_mi = _instance("Body", body_mesh, true)
		main_meshes.append(_body_mi)
	else:
		_body_mi.mesh = body_mesh
	if _outline_body != null:
		_outline_body.mesh = body_mesh

	var hair_bucket := HairMesh.new(data, skeleton, _quality).build(hair_override, form_active)
	var hair_mesh := hair_bucket.commit()
	hair_mesh.surface_set_material(0, _materials[&"hair"])
	if _hair_mi == null:
		_hair_mi = _instance("Hair", hair_mesh, true)
		main_meshes.append(_hair_mi)
	else:
		_hair_mi.mesh = hair_mesh
	if _outline_hair != null:
		_outline_hair.mesh = hair_mesh


func _build_weapon() -> void:
	var bucket := WeaponMesh.new(_data, skeleton, _quality).build()
	if bucket.is_empty():
		return
	var mesh := bucket.commit()
	_apply_slots(mesh, bucket)
	_weapon_mi = _instance("Weapon", mesh, true)
	main_meshes.append(_weapon_mi)


func _build_outline() -> void:
	var mat := _outline_material()
	_outline_body = _instance("BodyOutline", _body_mi.mesh, false)
	_outline_body.material_override = mat
	_outline_hair = _instance("HairOutline", _hair_mi.mesh, false)
	_outline_hair.material_override = mat
	if _weapon_mi != null:
		_outline_weapon = _instance("WeaponOutline", _weapon_mi.mesh, false)
		_outline_weapon.material_override = mat


func _instance(node_name: String, mesh: ArrayMesh, main: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.skin = _skin
	mi.custom_aabb = RIG_AABB
	mi.extra_cull_margin = 0.5
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if (main and _quality > 0) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	mi.skeleton = mi.get_path_to(skeleton)
	mi.visible = true
	meshes.append(mi)
	if not main:
		_outlines.append(mi)
	return mi


func _apply_slots(mesh: ArrayMesh, bucket: MeshBucket) -> void:
	var slots := bucket.committed_slots()
	for i in range(slots.size()):
		var mat: Material = _materials.get(slots[i], _materials[&"outfit"])
		mesh.surface_set_material(i, mat)


/* --------------------------------------------------------------- runtime */

## Form dictionary from the fighter schema (`appearance` nested or flat).
## Empty dictionary restores the base palette.
func apply_form(form: Dictionary) -> void:
	if form.is_empty():
		if _form_key == "base":
			return
		_form_key = "base"
		_data = _base_data
		_build_body_and_hair(_base_data, Color(0, 0, 0, 0), false)
		_set_eye_color(_base_data.color_of(&"eye"))
		return

	var look: Dictionary = {}
	var raw: Variant = form.get("appearance", {})
	if raw is Dictionary:
		look = raw
	var hair_hex := str(look.get("hairColor", form.get("hairColor", "")))
	var eye_hex := str(look.get("eyeColor", form.get("eyeColor", "")))
	var accent_hex := str(look.get("accent", form.get("accent", "")))
	var key := "%s|%s|%s" % [hair_hex, eye_hex, accent_hex]
	if key == _form_key:
		return
	_form_key = key

	var hair_colour := _base_data.color_of(&"hair")
	if hair_hex != "":
		hair_colour = Color.from_string(hair_hex, hair_colour)
	var accent_colour := Color(0.0, 0.0, 0.0, 0.0)
	if accent_hex != "":
		accent_colour = Color.from_string(accent_hex, Color.TRANSPARENT)
	var eye_colour := _base_data.color_of(&"eye")
	if eye_hex != "":
		eye_colour = Color.from_string(eye_hex, eye_colour)
	_data = _base_data.with_colors(hair_colour, accent_colour)
	_build_body_and_hair(_data, hair_colour, hair_hex != "")
	_set_eye_color(eye_colour)


func _set_eye_color(colour: Color) -> void:
	var glow: StandardMaterial3D = _materials[&"glow"]
	glow.albedo_color = colour
	glow.emission = colour
	# A form's aura carries into the eye energy.
	glow.emission_energy_multiplier = 0.7 + _energy * 0.9


## Hit flash: red emissive push, presentation only.
func set_damage_flash(amount: float) -> void:
	_flash = clampf(amount, 0.0, 1.0)
	for role in [&"skin", &"outfit", &"trim", &"hair", &"metal"]:
		var mat: StandardMaterial3D = _materials.get(role, null)
		if mat == null:
			continue
		mat.emission_enabled = _flash > 0.001
		mat.emission = Color(1.0, 0.30, 0.20).lerp(Color(1.0, 0.72, 0.55), 1.0 - _flash)
		mat.emission_energy_multiplier = _flash * 1.7


## 0..1 energy drives the eye/aura glow. Aura volumes are W8's job.
func set_energy(energy: float) -> void:
	_energy = clampf(energy, 0.0, 1.0)
	var glow: StandardMaterial3D = _materials[&"glow"]
	glow.emission_energy_multiplier = 0.55 + _energy * 1.4


func set_outline(enabled: bool) -> void:
	for mi in _outlines:
		mi.visible = enabled


func set_visible(enabled: bool) -> void:
	if root != null:
		root.visible = enabled


func visible_rig() -> bool:
	if root == null or not root.visible:
		return false
	for mi in main_meshes:
		if not mi.visible or mi.mesh == null:
			return false
	return true


## Convenience for KO/ragdoll hand-off and scene teardown.
func dispose() -> void:
	if root != null and is_instance_valid(root):
		root.queue_free()
	root = null
	meshes.clear()
	main_meshes.clear()
	_outlines.clear()
