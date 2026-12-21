class_name RigBuilder
extends RefCounted
## Assembles a complete fighter rig: contract skeleton + body + hair + weapon +
## inverted-hull outline pass. Meshes are skinned with identity bind poses
## because every vertex is authored in bone-local space.
##
## Public surface (matches the wave-6 contract):
##   build(spec, quality = 1, forms = []) -> {
##       root, skeleton, bones, meshes, main_meshes, outlines,
##       apply_form(form), set_damage_flash(amount), set_outline(on),
##       set_energy(t), set_visible(on), restore_visibility(), visible_rig() }
##
##   build_rig(spec, quality = 1) -> Node3D
##       Portrait/capture seam: takes a fighter envelope, a style dict, or a
##       bare manifest entry ({"id": ...}, resolved against data/fighters/)
##       and returns the rig root so callers that want a Node3D (portrait
##       generator, cine tools) don't need to know the Dictionary shape.
##
## Form geometry is prebuilt and cached per form key when `forms` is supplied
## (the fighter JSON `forms` array), so a mid-fight transformation swaps meshes
## instead of rebuilding them (no hit-spike on activation).
##
## KO/ragdoll rule: nothing ships hidden. Every mesh reports visible on build;
## only the outline pass is toggleable (default on at every quality) and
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
var _form_key := "base"
var _flash := 0.0
var _energy := 0.0
var _geometry: Dictionary = {}   # form key -> {body: ArrayMesh, hair: ArrayMesh}


func build(spec: Dictionary, quality: int = 1, forms: Array = []) -> Dictionary:
	_style_dict = _flatten_spec(spec)
	_base_data = RigStyleData.from_style(_style_dict)
	_data = _base_data
	_quality = clampi(quality, 0, 2)
	_form_key = "base"
	_flash = 0.0
	_energy = 0.0
	_geometry.clear()

	root = Node3D.new()
	root.name = "%s-rig" % _base_data.id
	skeleton = SkeletonFactory.build_skeleton(_style_dict)
	root.add_child(skeleton)

	bones.clear()
	for i in range(skeleton.get_bone_count()):
		bones[StringName(skeleton.get_bone_name(i))] = i

	_skin = _make_skin()
	_materials = _make_materials()

	# Base appearance first, then any form blueprints the caller supplied.
	var base := _compose({})
	var base_geo := _geometry_for(base)
	_body_mi = _instance("Body", base_geo["body"], true)
	main_meshes.append(_body_mi)
	_hair_mi = _instance("Hair", base_geo["hair"], true)
	main_meshes.append(_hair_mi)
	_build_weapon()
	_build_outline()

	for form in forms:
		if form is Dictionary and not (form as Dictionary).is_empty():
			var composed := _compose(form)
			_geometry_for(composed)
	# If the style dict carries its own forms array, honour it too.
	var embedded: Variant = _style_dict.get("forms", [])
	if embedded is Array:
		for form in embedded:
			if form is Dictionary and not (form as Dictionary).is_empty():
				_geometry_for(_compose(form))

	SkeletonFactory.apply_pose_degrees(skeleton, SkeletonFactory.default_stance())

	var rig := {
		"root": root,
		"skeleton": skeleton,
		"bones": bones,
		"meshes": meshes,
		"main_meshes": main_meshes,
		"outlines": _outlines,
		"builder": self,
		"style": _base_data,
		"hair_mesh": _hair_mi,
		"bone_order": SkeletonFactory.BONE_NAMES,
		"form_keys": _geometry.keys(),
		"apply_form": Callable(self, "apply_form"),
		"set_damage_flash": Callable(self, "set_damage_flash"),
		"set_outline": Callable(self, "set_outline"),
		"set_energy": Callable(self, "set_energy"),
		"set_visible": Callable(self, "set_visible"),
		"restore_visibility": Callable(self, "restore_visibility"),
		"visible_rig": Callable(self, "visible_rig"),
		# Consumer info keys (FormLayer/StandRig seam, docs/FORMS_GODOT.md):
		"hair_type": _base_data.hair_type,
		"fighter_id": _base_data.id,
		"quality": _quality,
		"palette": _base_data.palette,
	}
	return rig


# spec resolution -----------------------------------------------------------

## Accepts the three spec shapes that exist in the project and returns one
## flat style Dictionary:
##   * legacy TS style (flat colours, hairType, outfit, weapon, traits);
##   * the fighter JSON envelope (style nested under "style", forms at the
##     top level) — the fight_scene.gd / ko_visibility_test.gd seam;
##   * a manifest entry, which build_rig() resolves via load_fighter_spec().
## Envelope keys (id, universe, forms, ...) are kept so build() can prebuild
## the embedded forms array.
static func _flatten_spec(spec: Dictionary) -> Dictionary:
	var nested: Variant = spec.get("style", null)
	if not (nested is Dictionary):
		return spec.duplicate(true)
	var flat: Dictionary = spec.duplicate(true)
	var style: Dictionary = nested
	for key in style.keys():
		flat[key] = style[key]
	flat.erase("style")
	return flat


## Full fighter envelope for `fighter_id` from the exported roster
## (data/fighters/<id>.json), or {} when the file is missing/malformed.
static func load_fighter_spec(fighter_id: String) -> Dictionary:
	if fighter_id == "":
		return {}
	var path := "res://data/fighters/%s.json" % fighter_id
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		return parsed
	return {}


## Portrait/scene seam (portrait_gen.gd's detection contract): takes whatever
## spec shape the caller has and returns the rig root Node3D, or null when the
## build failed so the caller can take its own fallback path. A manifest-shaped
## spec (no style fields) is resolved against the fighter JSON so a portrait
## shows the real fighter, not the style defaults.
func build_rig(spec: Dictionary, quality: int = 1) -> Node3D:
	var resolved: Dictionary = spec
	var bare := not spec.has("style") and not spec.has("palette") and not spec.has("hairType")
	if bare:
		var loaded := load_fighter_spec(str(spec.get("id", "")))
		if not loaded.is_empty():
			resolved = loaded
	var rig := build(resolved, quality)
	var node := rig.get("root", null) as Node3D
	if node == null:
		return null
	# portrait_gen reports rig-vs-placeholder through this spec flag (its
	# per-fighter "done" line reads it); Dictionaries pass by reference.
	if not spec.is_read_only():
		spec["_used_rig"] = true
	return node


# assembly -----------------------------------------------------------------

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
	mats[&"eyes"] = _mat(Color.WHITE, 0.90, 0.0, true)
	mats[&"glow"] = _iris_material(_base_data.color_of(&"eye"))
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


## Iris/aura layer. Opaque and unshaded on purpose: an additive iris turns
## white over the sclera and the character's eye colour disappears. The colour
## lives on the material so apply_form can retint eyes without new geometry.
func _iris_material(colour: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = colour
	mat.vertex_color_use_as_albedo = false
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.disable_receive_shadows = true
	mat.emission_enabled = true
	mat.emission = colour
	mat.emission_energy_multiplier = 1.1
	return mat


func _outline_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.045, 0.036, 0.068, 1.0)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_FRONT
	mat.grow = [0.012, 0.016, 0.021][_quality]
	mat.disable_receive_shadows = true
	mat.render_priority = -1
	return mat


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


func _build_weapon() -> void:
	var bucket := WeaponMesh.new(_base_data, skeleton, _quality).build()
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
		var weapon_outline := _instance("WeaponOutline", _weapon_mi.mesh, false)
		weapon_outline.material_override = mat


# forms --------------------------------------------------------------------

## Turns a form dict (fighter schema `appearance` nested or flat) into the
## style variant + hair override + eye colour used to build/cache geometry.
func _compose(form: Dictionary) -> Dictionary:
	if form.is_empty():
		return {
			"key": "base",
			"data": _base_data,
			"hair": _base_data.color_of(&"hair"),
			"eye": _base_data.color_of(&"eye"),
			"active": false,
		}

	var look: Dictionary = {}
	var raw: Variant = form.get("appearance", {})
	if raw is Dictionary:
		look = raw
	var hair_hex := str(look.get("hairColor", form.get("hairColor", "")))
	var eye_hex := str(look.get("eyeColor", form.get("eyeColor", "")))
	var accent_hex := str(look.get("accent", form.get("accent", "")))
	var name := str(form.get("name", form.get("shortName", "form")))
	var key := "%s|%s|%s|%s" % [name, hair_hex, eye_hex, accent_hex]

	var hair_colour := _base_data.color_of(&"hair")
	var eye_colour := _base_data.color_of(&"eye")
	var accent_colour := Color(0.0, 0.0, 0.0, 0.0)
	var active := hair_hex != ""
	if active:
		hair_colour = Color.from_string(hair_hex, hair_colour)
	if eye_hex != "":
		eye_colour = Color.from_string(eye_hex, eye_colour)
	if accent_hex != "":
		accent_colour = Color.from_string(accent_hex, Color.TRANSPARENT)
	var data := _base_data
	if active or accent_colour.a > 0.0:
		data = _base_data.with_colors(hair_colour, accent_colour)
	return {"key": key, "data": data, "hair": hair_colour, "eye": eye_colour, "active": active}


## Builds (once) and returns the body/hair meshes for a composed appearance.
func _geometry_for(composed: Dictionary) -> Dictionary:
	var key: String = composed["key"]
	var cached: Variant = _geometry.get(key, null)
	if cached != null:
		return cached
	var data: RigStyleData = composed["data"]
	var active: bool = composed["active"]
	var override: Color = composed["hair"] if active else Color(0.0, 0.0, 0.0, 0.0)

	var body_bucket := BodyMesh.new(data, skeleton, _quality).build()
	var body_mesh := body_bucket.commit()
	_apply_slots(body_mesh, body_bucket)

	var hair_bucket := HairMesh.new(data, skeleton, _quality).build(override, active)
	var hair_mesh := hair_bucket.commit()
	hair_mesh.surface_set_material(0, _materials[&"hair"])

	var entry := {"body": body_mesh, "hair": hair_mesh}
	_geometry[key] = entry
	return entry


# runtime ------------------------------------------------------------------

## Applies a form's palette. Empty dictionary restores the base appearance.
func apply_form(form: Dictionary) -> void:
	var composed := _compose(form)
	var key: String = composed["key"]
	if key == _form_key:
		return
	var geo := _geometry_for(composed)
	_form_key = key
	_data = composed["data"]
	_body_mi.mesh = geo["body"]
	_hair_mi.mesh = geo["hair"]
	_outline_body.mesh = geo["body"]
	_outline_hair.mesh = geo["hair"]
	_set_eye_color(composed["eye"])


func _set_eye_color(colour: Color) -> void:
	var iris: StandardMaterial3D = _materials[&"glow"]
	iris.albedo_color = colour
	iris.emission = colour
	iris.emission_energy_multiplier = 0.9 + _energy * 1.0


## Hit flash: red emissive push, presentation only.
func set_damage_flash(amount: float) -> void:
	_flash = clampf(amount, 0.0, 1.0)
	for role in [&"skin", &"outfit", &"trim", &"hair", &"metal"]:
		var mat: StandardMaterial3D = _materials.get(role, null)
		if mat == null:
			continue
		mat.emission_enabled = _flash > 0.001
		mat.emission = Color(1.0, 0.30, 0.20).lerp(Color(1.0, 0.72, 0.55), 1.0 - _flash)
		mat.emission_energy_multiplier = _flash


## 0..1 energy drives the eye/aura glow. Aura volumes are W8's job.
func set_energy(energy: float) -> void:
	_energy = clampf(energy, 0.0, 1.0)
	var iris: StandardMaterial3D = _materials[&"glow"]
	iris.emission_energy_multiplier = 0.75 + _energy * 1.3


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


## Round reset / ragdoll hand-back (KO contract): everything the rig shipped
## with becomes visible again — root plus every mesh, outline included, i.e.
## exactly the "as built" state. Always safe to call.
func restore_visibility() -> void:
	if root != null and is_instance_valid(root):
		root.visible = true
	for mi in meshes:
		if is_instance_valid(mi):
			mi.visible = true


## Convenience for KO/ragdoll hand-off and scene teardown.
func dispose() -> void:
	if root != null and is_instance_valid(root):
		root.queue_free()
	root = null
	meshes.clear()
	main_meshes.clear()
	_outlines.clear()
	_geometry.clear()
