extends SceneTree
## Headless unit tests for the W34 FormLayer (scripts/render_ext/form_layer.gd).
##   godot --headless -s scripts/render_ext/form_layer_test.gd
##
## Covers the visibility contract (built-visible; hidden only when the
## form/tag is absent), per-vfxTag accessory families, tint overlays, the
## longHair geometry scale swap, restore_base, null-form safety (the base rig
## is NEVER hidden), set_visible, and seeded lightning determinism.

const FormLayerGd := preload("res://scripts/render_ext/form_layer.gd")

const FAMILIES := ["aura", "crackle", "wings", "orbs", "susanoo", "chakra", "hair", "stand"]

var _failures := 0
var _count := 0
var _rigs: Array = []


func _initialize() -> void:
	# In -s mode the root joins the tree on the first frame; wait so
	# get_global_transform() is valid.
	await process_frame
	print("=== stickverse W34 form layer tests ===")
	_test_families_for_tags()
	_test_built_visible()
	_test_tag_visibility()
	_test_restore_base()
	_test_null_form()
	_test_set_visible()
	_test_hair_scale_swap()
	_test_tints()
	_test_fade_and_stand()
	_test_lightning_seeded()
	_test_real_form_json()
	for rig in _rigs:
		if is_instance_valid(rig):
			(rig as Node).free()
	print("RESULT: %d/%d passed" % [_count - _failures, _count])
	quit(1 if _failures > 0 else 0)


func _check(name: String, condition: bool) -> void:
	_count += 1
	if condition:
		print("  ok  ", name)
	else:
		_failures += 1
		print("FAIL  ", name)


func _sphere_mesh(r: float, albedo: Color) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	var mat := StandardMaterial3D.new()
	mat.albedo_color = albedo
	m.material = mat
	return m


## Stub rig per the rig contract: Node3D root + bone proxies + exactly two
## dummy MeshInstance3D (body + hair). Bones cover the anchors FormLayer reads.
func _make_rig(hair_type: String, stand: bool) -> Dictionary:
	var rig_root := Node3D.new()
	rig_root.name = "rig_root"
	root.add_child(rig_root)
	_rigs.append(rig_root)
	var skeleton := Node3D.new()
	skeleton.name = "skeleton"
	rig_root.add_child(skeleton)
	var bone_pos := {
		"chest": Vector3(0.0, 1.2, 0.0),
		"head": Vector3(0.0, 1.62, 0.0),
		"hair_1": Vector3(0.0, 1.72, -0.06),
		"hand_l": Vector3(-0.42, 1.05, 0.12),
		"hand_r": Vector3(0.42, 1.05, 0.12),
		"upperarm_l": Vector3(-0.25, 1.28, 0.0),
		"upperarm_r": Vector3(0.25, 1.28, 0.0),
	}
	var bones := {}
	for bone_name in bone_pos:
		var b := Node3D.new()
		b.name = bone_name
		b.position = bone_pos[bone_name]
		skeleton.add_child(b)
		bones[bone_name] = b
	var body := MeshInstance3D.new()
	body.name = "body_mesh"
	body.mesh = _sphere_mesh(0.5, Color(0.1, 0.2, 0.5))
	rig_root.add_child(body)
	var hair := MeshInstance3D.new()
	hair.name = "hair_mesh"
	hair.mesh = _sphere_mesh(0.3, Color(0.2, 0.15, 0.1))
	hair.position = Vector3(0.0, 1.75, 0.0)
	rig_root.add_child(hair)
	var rig := {
		"root": rig_root,
		"skeleton": skeleton,
		"bones": bones,
		"meshes": [body, hair],
		"hair_type": hair_type,
		"fx_seed": "w34-fx",
	}
	if stand:
		rig["stand_style"] = "spectral"
	return rig


func _form(tags: Array) -> Dictionary:
	return {
		"vfxTags": tags,
		"aura": "#ffaa33",
		"appearance": {
			"hairColor": "#ffe066",
			"eyeColor": "#67e8f9",
			"accent": "#ff8844",
		},
	}


func _test_families_for_tags() -> void:
	var fam := FormLayerGd.families_for_tags(["aura", "lightning"], false, false)
	_check("aura+lightning -> aura+crackle", bool(fam["aura"]) and bool(fam["crackle"]) and not bool(fam["wings"]))
	var nothing := FormLayerGd.families_for_tags(["timeStop", "precognition"], false, false)
	_check("unknown tags contribute nothing", not nothing.values().any(func(v): return bool(v)))
	_check("truthOrbs -> orbs", bool(FormLayerGd.families_for_tags(["truthOrbs"], false, false)["orbs"]))
	_check("truth_orbs snake_case normalises", bool(FormLayerGd.families_for_tags(["truth_orbs"], false, false)["orbs"]))
	var shells := FormLayerGd.families_for_tags(["susanoo", "bijuCloak", "chakraArms"], false, false)
	_check("susanoo/biju/chakra shells", bool(shells["susanoo"]) and bool(shells["chakra"]))
	_check("wingedArmor -> wings", bool(FormLayerGd.families_for_tags(["wingedArmor"], false, false)["wings"]))
	_check("whiteHair -> hair", bool(FormLayerGd.families_for_tags(["whiteHair"], false, false)["hair"]))
	_check("goldKi colour variant -> aura", bool(FormLayerGd.families_for_tags(["goldKi"], false, false)["aura"]))
	_check("crackle tag -> crackle family", bool(FormLayerGd.families_for_tags(["crackle"], false, false)["crackle"]))
	var spiky := FormLayerGd.families_for_tags(["aura"], true, true)
	_check("spiky hair keeps long-hair family", bool(spiky["hair"]))
	_check("stand users show stand on any form", bool(spiky["stand"]))
	var nostand := FormLayerGd.families_for_tags(["standAura"], false, false)
	_check("standAura without stand rig: aura only", not bool(nostand["stand"]) and bool(nostand["aura"]))
	_check("no tags = nothing on", not FormLayerGd.families_for_tags([], true, true).values().any(func(v): return bool(v)))


func _test_built_visible() -> void:
	var rig := _make_rig("short", false)
	var layer := FormLayerGd.new()
	layer.attach(rig)
	var all_built := true
	var all_children := true
	var all_visible := true
	var parts_visible := true
	for fam in FAMILIES:
		var g := layer.family_group(fam)
		if g == null:
			all_built = false
			continue
		if fam == "hair":
			continue # hair sheets hang on the rig bone, checked below
		if g.get_child_count() == 0:
			all_children = false
		if not g.visible:
			all_visible = false
		var first := g.get_child(0) as Node3D
		if first == null or not first.visible:
			parts_visible = false
	_check("all 8 families built with children", all_built and all_children)
	_check("groups VISIBLE right after attach (KO lesson)", all_visible)
	_check("accessory parts visible after attach", parts_visible)
	_check("aura light built", layer.get_node_or_null("form_aura_light") != null)
	_check("attach never touches rig meshes", (rig["meshes"][0] as MeshInstance3D).visible and (rig["meshes"][1] as MeshInstance3D).visible and (rig["root"] as Node3D).visible)
	var bones: Dictionary = rig["bones"]
	var hair_bone := bones["hair_1"] as Node3D
	var sheets_visible := hair_bone.get_child_count() == 2
	for i in hair_bone.get_child_count():
		if not (hair_bone.get_child(i) as Node3D).visible:
			sheets_visible = false
	_check("long-hair sheets built VISIBLE on the hair bone", sheets_visible)
	layer.detach()
	_check("detach frees bone-anchored sheets", hair_bone.get_child_count() == 0)
	_check("detach unparents the layer", layer.get_parent() == null)
	layer.free()


## The hair family's sheets hang on the rig's hair bone (TS bone-local sway),
## so "accessories exist and are visible" is checked through the bone there.
func _family_accessories_visible(layer: FormLayerGd, rig: Dictionary, family: String) -> bool:
	if family == "hair":
		var bones: Dictionary = rig["bones"]
		var hair_bone := bones["hair_1"] as Node3D
		if hair_bone == null or hair_bone.get_child_count() == 0:
			return false
		for i in hair_bone.get_child_count():
			if not (hair_bone.get_child(i) as Node3D).visible:
				return false
		return true
	var g := layer.family_group(family)
	if g == null or not g.visible or g.get_child_count() == 0:
		return false
	return (g.get_child(0) as Node3D) != null and (g.get_child(0) as Node3D).visible


func _test_tag_visibility() -> void:
	var cases := [
		["aura", "aura"], ["lightning", "crackle"], ["crackle", "crackle"],
		["wings", "wings"], ["truthOrbs", "orbs"], ["susanoo", "susanoo"],
		["chakraArms", "chakra"], ["longHair", "hair"],
	]
	for c in cases:
		var rig := _make_rig("short", false)
		var layer := FormLayerGd.new()
		layer.attach(rig)
		layer.apply_form(_form([c[0]]))
		_check("tag %s -> family %s visible" % [c[0], c[1]], _family_accessories_visible(layer, rig, String(c[1])))
		# An unrelated family must be explicitly hidden when its tag is absent.
		var other := "orbs" if String(c[1]) != "orbs" else "wings"
		_check("absent family (%s vs %s) hidden" % [other, c[0]], not layer.family_group(other).visible)
		layer.update(1.0 / 60.0, 0.5, true)
		_check("update runs for tag %s" % [c[0]], true)
		layer.free()
	var stand_layer := FormLayerGd.new()
	stand_layer.attach(_make_rig("short", true))
	stand_layer.apply_form(_form(["standAura"]))
	var sg := stand_layer.family_group("stand")
	_check("standAura + stand rig -> stand family visible", sg != null and sg.visible and sg.get_child_count() > 0)
	stand_layer.free()
	var no_stand := FormLayerGd.new()
	no_stand.attach(_make_rig("short", false))
	no_stand.apply_form(_form(["standAura"]))
	_check("standAura without stand rig -> stand hidden", not no_stand.family_group("stand").visible)
	no_stand.free()


func _test_restore_base() -> void:
	var rig := _make_rig("short", false)
	var layer := FormLayerGd.new()
	layer.attach(rig)
	layer.apply_form(_form(["aura", "wings", "longHair"]))
	_check("families on before restore", layer.family_group("aura").visible and layer.family_group("wings").visible)
	var rbones: Dictionary = rig["bones"]
	var rhair := rbones["hair_1"] as Node3D
	var sheets_on := false
	for i in rhair.get_child_count():
		if (rhair.get_child(i) as Node3D).visible:
			sheets_on = true
	_check("hair sheets visible before restore", sheets_on)
	layer.update(1.0 / 60.0, 0.5, false)
	layer.restore_base()
	var all_hidden := true
	for fam in FAMILIES:
		var g := layer.family_group(fam)
		if g != null and g.visible:
			all_hidden = false
	_check("restore_base hides every family", all_hidden)
	var sheets_hidden := true
	for i in rhair.get_child_count():
		if (rhair.get_child(i) as Node3D).visible:
			sheets_hidden = false
	_check("restore hides bone-anchored hair sheets", sheets_hidden)
	var meshes: Array = rig["meshes"]
	var hair_mi := meshes[1] as MeshInstance3D
	_check("restore clears tint overlays", hair_mi.material_overlay == null)
	_check("restore keeps rig meshes visible", (meshes[0] as MeshInstance3D).visible and hair_mi.visible)
	_check("restore returns base hair scale", hair_mi.scale == Vector3.ONE)
	layer.update(0.5, 1.0, false)
	var light := layer.get_node("form_aura_light") as OmniLight3D
	_check("update after restore keeps the light off", light != null and light.light_energy == 0.0)
	layer.free()


func _test_null_form() -> void:
	var rig := _make_rig("short", false)
	var layer := FormLayerGd.new()
	layer.attach(rig)
	layer.restore_base()
	layer.apply_form(null)
	var meshes: Array = rig["meshes"]
	var meshes_visible := true
	for m in meshes:
		if not (m as MeshInstance3D).visible:
			meshes_visible = false
	_check("apply_form(null) never hides the rig", (rig["root"] as Node3D).visible and meshes_visible)
	layer.apply_form({})
	_check("apply_form({}) is the same base pass", not layer.family_group("aura").visible and (rig["root"] as Node3D).visible)
	_check("form state cleared", layer.get_form().is_empty() and layer.get_tags().is_empty())
	layer.free()


func _test_set_visible() -> void:
	var rig := _make_rig("short", false)
	var layer := FormLayerGd.new()
	layer.attach(rig)
	layer.apply_form(_form(["wings"]))
	layer.set_accessories_visible(false)
	_check("set_accessories_visible(false) hides accessories", not layer.family_group("wings").visible)
	_check("set_accessories_visible(false) never touches the rig", (rig["root"] as Node3D).visible and (rig["meshes"][0] as MeshInstance3D).visible)
	layer.set_accessories_visible(true)
	_check("set_accessories_visible(true) restores tag families", layer.family_group("wings").visible and not layer.family_group("orbs").visible)
	layer.free()


func _test_hair_scale_swap() -> void:
	var rig := _make_rig("short", false)
	var layer := FormLayerGd.new()
	layer.attach(rig)
	var hair_mi := (rig["meshes"][1] as MeshInstance3D)
	layer.apply_form(_form(["aura"]))
	_check("non-longHair form keeps hair geometry scale", hair_mi.scale == Vector3.ONE)
	layer.apply_form(_form(["longHair"]))
	_check("longHair grows hair geometry", hair_mi.scale.y > 1.0 and hair_mi.scale.x > 1.0)
	layer.restore_base()
	_check("restore returns base hair scale", hair_mi.scale == Vector3.ONE)
	var spiky_layer := FormLayerGd.new()
	spiky_layer.attach(_make_rig("spiky", false))
	spiky_layer.apply_form(_form(["aura"]))
	_check("spiky hair keeps long-hair family on any form", spiky_layer.has_family("hair"))
	spiky_layer.free()
	layer.free()


func _test_tints() -> void:
	var rig := _make_rig("short", false)
	var layer := FormLayerGd.new()
	layer.attach(rig)
	var meshes: Array = rig["meshes"]
	var body := meshes[0] as MeshInstance3D
	var hair := meshes[1] as MeshInstance3D
	layer.apply_form(_form(["aura"]))
	var hair_ov := hair.material_overlay as StandardMaterial3D
	var body_ov := body.material_overlay as StandardMaterial3D
	_check("hair mesh gets a tint overlay", hair_ov != null)
	_check("body mesh gets a tint overlay", body_ov != null)
	if hair_ov != null:
		var want := Color(0.2, 0.15, 0.1).lerp(Color(1.0, 0.878, 0.4), 0.72)
		_check("hair overlay matches the TS hair mix", absf(hair_ov.albedo_color.r - want.r) < 0.01 and absf(hair_ov.albedo_color.g - want.g) < 0.01)
	if body_ov != null:
		var want_b := Color(0.1, 0.2, 0.5).lerp(Color(1.0, 0.533, 0.267), 0.24)
		_check("body overlay uses the accent tint", absf(body_ov.albedo_color.r - want_b.r) < 0.01 and absf(body_ov.albedo_color.g - want_b.g) < 0.01)
	var base_hair_mat := (hair.mesh as PrimitiveMesh).material as StandardMaterial3D
	_check("base material untouched by tinting", base_hair_mat != null and base_hair_mat.albedo_color == Color(0.2, 0.15, 0.1))
	layer.restore_base()
	_check("restore drops overlays", hair.material_overlay == null and body.material_overlay == null)
	layer.free()


func _test_fade_and_stand() -> void:
	var rig := _make_rig("short", true)
	var layer := FormLayerGd.new()
	layer.attach(rig)
	layer.apply_form(_form(["aura", "standAura"]))
	layer.set_aura_intensity(1.0)
	var t := 0.0
	for i in 30:
		t += 1.0 / 60.0
		layer.update(1.0 / 60.0, t, false)
	var plane := layer.family_group("aura").get_child(0) as MeshInstance3D
	var rim := plane.material_override as StandardMaterial3D
	_check("aura fades in with set_aura_intensity", rim != null and rim.albedo_color.a > 0.05)
	_check("presence tracks the fade", layer.get_presence() > 0.5)
	layer.set_aura_intensity(0.0)
	for i in 60:
		t += 1.0 / 60.0
		layer.update(1.0 / 60.0, t, false)
	_check("aura fades out to zero", rim != null and is_zero_approx(rim.albedo_color.a))
	_check("stand family stays visible through updates", layer.family_group("stand").visible)
	layer.set_aura_intensity(1.0)
	for i in 12:
		t += 1.0 / 60.0
		layer.update(1.0 / 60.0, t, true)
	var light := layer.get_node("form_aura_light") as OmniLight3D
	_check("attacking pulse boosts the form light", light != null and light.light_energy > 0.0)
	layer.free()


func _test_lightning_seeded() -> void:
	var a := FormLayerGd.new()
	var b := FormLayerGd.new()
	a.attach(_make_rig("short", false))
	b.attach(_make_rig("short", false))
	a.apply_form(_form(["lightning"]))
	b.apply_form(_form(["lightning"]))
	var t := 0.0
	for i in 40:
		t += 1.0 / 60.0
		a.update(1.0 / 60.0, t, true)
		b.update(1.0 / 60.0, t, true)
	var arc_a := a.family_group("crackle").get_node("form_arc_0") as MeshInstance3D
	var arc_b := b.family_group("crackle").get_node("form_arc_0") as MeshInstance3D
	_check("arcs reseeded away from origin", arc_a != null and arc_a.position.length() > 0.01)
	_check("same fx_seed => identical arcs (seeded)", arc_a != null and arc_b != null and arc_a.position == arc_b.position)
	var flare := a.family_group("crackle").get_child(0) as MeshInstance3D
	_check("crackle flares spin with elapsed", flare != null and absf(flare.rotation.y) > 0.0)
	a.free()
	b.free()


func _test_real_form_json() -> void:
	var path := "res://data/fighters/goku.json"
	if not FileAccess.file_exists(path):
		print("  skip  real form json (data file missing)")
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		_check("goku.json parses", false)
		return
	var data: Dictionary = parsed
	var forms: Array = data["forms"]
	_check("goku has forms", forms.size() > 0)
	var style: Dictionary = data["style"]
	var rig := _make_rig(String(style["hairType"]), false)
	var layer := FormLayerGd.new()
	layer.attach(rig)
	layer.apply_form(forms[0] as Dictionary)
	_check("goku SSJ: aura family on", layer.has_family("aura"))
	_check("goku SSJ: lightning family on", layer.has_family("crackle"))
	_check("goku SSJ: spiky long-hair family on", layer.has_family("hair"))
	_check("goku SSJ: wings stay off", not layer.has_family("wings"))
	_check("goku SSJ: families visible", layer.family_group("aura").visible and layer.family_group("crackle").visible)
	var hair_mi := (rig["meshes"][1] as MeshInstance3D)
	_check("goku SSJ: hair geometry grew", hair_mi.scale.y > 1.0)
	layer.free()

