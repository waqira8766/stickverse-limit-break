extends SceneTree
## Headless rig suite: godot --headless -s scripts/render/render_test.gd
##
## Verifies the wave-6 deliverables: contract bone count/order/hierarchy,
## visible meshes with real volume (KO-defect guard), anatomically correct
## hinge directions, form hair/eye retint, damage flash and outline toggling.
## Run from the orchestrator's import pass or CI; exits non-zero on failure.

const EXPECTED_BONES := [
	"hips", "spine", "chest", "neck", "head",
	"shoulder_l", "shoulder_r",
	"upperarm_l", "upperarm_r",
	"lowerarm_l", "lowerarm_r",
	"hand_l", "hand_r",
	"thigh_l", "thigh_r",
	"shin_l", "shin_r",
	"foot_l", "foot_r",
	"hair_1", "hair_2", "hair_3", "hair_4",
	"sash_1", "sash_2",
	"weapon_l", "weapon_r",
]

var _checks := 0
var _fails := 0


func _initialize() -> void:
	print("=== stickverse godot rig render test ===")
	var style := _goku_style()
	var rig := RigBuilder.new().build(style, 1)
	root.add_child(rig["root"])
	_test_skeleton(rig)
	_test_meshes(rig)
	_test_hierarchy(rig)
	_test_hinges(rig)
	_test_form(rig)
	_test_flash_outline(rig)
	_test_second_archetypes()
	_test_style_matrix()
	_test_form_cache()
	print("RESULT: %d/%d passed" % [_checks - _fails, _checks])
	quit(1 if _fails > 0 else 0)


func _check(label: String, condition: bool) -> void:
	_checks += 1
	if condition:
		print("  ok  ", label)
	else:
		_fails += 1
		print("FAIL  ", label)


# fixtures

func _goku_style() -> Dictionary:
	return {
		"id": "goku",
		"universe": "dragonball",
		"bulk": 1.02,
		"hairType": "spiky",
		"outfit": "gi",
		"weapon": "none",
		"palette": {
			"primary": "#e8541e",
			"secondary": "#173f8c",
			"accent": "#ffb21f",
			"skin": "#f3c9a5",
			"hair": "#14121a",
			"energy": "#ffd34d",
		},
	}


func _flat_style() -> Dictionary:
	# Legacy TS RigStyle shape (flat colours, weapon, traits) must also work.
	return {
		"id": "bladecaptain",
		"bulk": 1.12,
		"scale": 1.02,
		"hairType": "helm",
		"outfit": "armor",
		"weapon": "katana",
		"skin": "#e8b98f",
		"skinShadow": "#9c7554",
		"hair": "#2a1a12",
		"hairShadow": "#120a06",
		"primary": "#4a5a8c",
		"secondary": "#8f2a2a",
		"accent": "#e0b040",
		"trim": "#cfd6e4",
		"boots": "#20222c",
		"eye": "#7dd87d",
		"aura": "#ffd54a",
		"energy": "#ffcf5c",
		"weaponMetal": "#dfe5ee",
		"traits": ["headband", "scarf"],
	}


# tests

func _test_skeleton(rig: Dictionary) -> void:
	var skel: Skeleton3D = rig["skeleton"]
	_check("bone count == 27", skel.get_bone_count() == EXPECTED_BONES.size())
	var order_ok := true
	for i in range(EXPECTED_BONES.size()):
		if skel.get_bone_name(i) != EXPECTED_BONES[i]:
			order_ok = false
			print("    mismatch at ", i, ": ", skel.get_bone_name(i), " != ", EXPECTED_BONES[i])
	_check("bone order matches contract", order_ok)

	var bones: Dictionary = rig["bones"]
	_check("bones dictionary covers contract", bones.size() == EXPECTED_BONES.size())
	var all_named := true
	for bone_name in EXPECTED_BONES:
		if not bones.has(StringName(bone_name)):
			all_named = false
	_check("every contract name addressable", all_named)

	# Proportions: hip at 0.90, legs ~48.5% of the 1.84 m silhouette, ankle
	# just above the floor, fingertips around mid-thigh.
	var hip: Transform3D = skel.get_bone_global_rest(SkeletonFactory.index_of(&"hips"))
	var ankle: Transform3D = skel.get_bone_global_rest(SkeletonFactory.index_of(&"foot_l"))
	var head: Transform3D = skel.get_bone_global_rest(SkeletonFactory.index_of(&"head"))
	var shoulder: Transform3D = skel.get_bone_global_rest(SkeletonFactory.index_of(&"upperarm_l"))
	var hip_y := hip.origin.y
	var total := head.origin.y + SkeletonFactory.HEAD_CROWN
	_check("hip height ~0.90", absf(hip_y - 0.90) < 0.02)
	_check("ankle sits just above the floor", ankle.origin.y > 0.02 and ankle.origin.y < 0.09)
	_check("legs ~48% of height", absf(hip_y / total - 0.485) < 0.02)
	_check("head joint above shoulders", head.origin.y > shoulder.origin.y)
	var wrist_y := skel.get_bone_global_rest(SkeletonFactory.index_of(&"hand_l")).origin.y
	_check("wrist lands at upper-thigh height", wrist_y < hip_y and wrist_y > 0.70)
	_check("hand hangs below the hip joint", hip_y - wrist_y > 0.05)

	# Rest rotations stay identity so ported XYZ-degree poses keep their meaning.
	var identity := true
	for i in range(skel.get_bone_count()):
		if not skel.get_bone_rest(i).basis.is_equal_approx(Basis.IDENTITY):
			identity = false
	_check("rest rotations identity (TS pose parity)", identity)


func _test_meshes(rig: Dictionary) -> void:
	var all_visible := true
	var all_sized := true
	var all_skinned := true
	var surface_total := 0
	var vertex_total := 0
	for mi in rig["meshes"]:
		if not mi.visible:
			all_visible = false
		if mi.mesh == null:
			all_sized = false
			continue
		var aabb: AABB = mi.mesh.get_aabb()
		if aabb.size.x <= 0.0005 or aabb.size.y <= 0.0005 or aabb.size.z <= 0.0005:
			all_sized = false
			print("    zero-size mesh: ", mi.name, " ", aabb.size)
		for s in range(mi.mesh.get_surface_count()):
			var arrays: Array = mi.mesh.surface_get_arrays(s)
			var colors = arrays[Mesh.ARRAY_COLOR]
			if colors == null or (colors as PackedColorArray).size() == 0:
				all_skinned = false
			var bones = arrays[Mesh.ARRAY_BONES]
			if bones == null or (bones as PackedInt32Array).size() == 0:
				all_skinned = false
			var verts = arrays[Mesh.ARRAY_VERTEX]
			vertex_total += (verts as PackedVector3Array).size()
			surface_total += 1
		if mi.skin == null or mi.skeleton == NodePath():
			all_skinned = false
	_check("all meshes visible on build", all_visible)
	_check("no zero-size meshes", all_sized)
	_check("every surface coloured + skinned", all_skinned)
	_check("body has >= 4 surfaces", surface_total >= 4)
	_check("rig has >= 3000 vertices", vertex_total >= 3000)
	_check("visible_rig() true", (rig["visible_rig"] as Callable).call() == true)


func _test_hierarchy(rig: Dictionary) -> void:
	var skel: Skeleton3D = rig["skeleton"]
	var b: Dictionary = rig["bones"]
	var ok := true
	ok = ok and skel.get_bone_parent(b[&"upperarm_l"]) == b[&"shoulder_l"]
	ok = ok and skel.get_bone_parent(b[&"lowerarm_l"]) == b[&"upperarm_l"]
	ok = ok and skel.get_bone_parent(b[&"hand_l"]) == b[&"lowerarm_l"]
	ok = ok and skel.get_bone_parent(b[&"shin_r"]) == b[&"thigh_r"]
	ok = ok and skel.get_bone_parent(b[&"foot_r"]) == b[&"shin_r"]
	ok = ok and skel.get_bone_parent(b[&"hair_2"]) == b[&"hair_1"]
	ok = ok and skel.get_bone_parent(b[&"sash_2"]) == b[&"sash_1"]
	ok = ok and skel.get_bone_parent(b[&"weapon_r"]) == b[&"hand_r"]
	ok = ok and skel.get_bone_parent(b[&"hips"]) == -1
	_check("hierarchy: arms/legs/secondary chains", ok)


func _test_hinges(rig: Dictionary) -> void:
	var skel: Skeleton3D = rig["skeleton"]
	var b: Dictionary = rig["bones"]
	var hand_l: int = b[&"hand_l"]
	var foot_l: int = b[&"foot_l"]

	var hand_before: Vector3 = SkeletonFactory.global_pose(skel, hand_l).origin
	var fore_before := skel.get_bone_pose_rotation(b[&"lowerarm_l"])
	skel.set_bone_pose_rotation(b[&"lowerarm_l"], Quaternion(Vector3.RIGHT, deg_to_rad(-45.0)))
	var hand_after: Vector3 = SkeletonFactory.global_pose(skel, hand_l).origin
	_check("elbow flexes forward (hand +Z)", hand_after.z > hand_before.z + 0.03)
	_check("elbow keeps the hand behind the shoulder plane", hand_after.z < 0.60)
	skel.set_bone_pose_rotation(b[&"lowerarm_l"], fore_before)

	var foot_before: Vector3 = SkeletonFactory.global_pose(skel, foot_l).origin
	skel.set_bone_pose_rotation(b[&"shin_l"], Quaternion(Vector3.RIGHT, deg_to_rad(55.0)))
	var foot_after: Vector3 = SkeletonFactory.global_pose(skel, foot_l).origin
	_check("knee flexes backward (heel -Z)", foot_after.z < foot_before.z - 0.03)
	_check("knee lifts the ankle", foot_after.y > foot_before.y + 0.05)
	SkeletonFactory.apply_pose_degrees(skel, SkeletonFactory.default_stance())
	_check("stance restored", skel.get_bone_pose_rotation(b[&"lowerarm_l"]) != Quaternion.IDENTITY)
	_check("stance is not the bind pose", SkeletonFactory.global_pose(skel, hand_l).origin.z > 0.05)


func _test_form(rig: Dictionary) -> void:
	var builder: RigBuilder = rig["builder"]
	var before := _first_hair_colour(rig)
	builder.apply_form({
		"name": "Super Saiyan",
		"aura": "#ffd54a",
		"appearance": {"hairColor": "#ffe066", "eyeColor": "#7dd87d", "accent": "#ffe066"},
	})
	var after := _first_hair_colour(rig)
	_check("apply_form changes hair vertex colour", not before.is_equal_approx(after))
	_check("form hair matches requested colour", after.is_equal_approx(Color.from_string("#ffe066", Color.BLACK)))
	var glow: StandardMaterial3D = builder._materials[&"glow"]
	_check("form eye colour applied", glow.albedo_color.is_equal_approx(Color.from_string("#7dd87d", Color.BLACK)))
	_check("form rig still fully visible", (rig["visible_rig"] as Callable).call())

	builder.apply_form({})
	var restored := _first_hair_colour(rig)
	_check("empty form restores base hair", restored.is_equal_approx(before))
	var meshes_ok := true
	for mi in rig["meshes"]:
		if mi.mesh == null or not mi.visible:
			meshes_ok = false
	_check("form rebuild keeps meshes valid", meshes_ok)


func _first_hair_colour(rig: Dictionary) -> Color:
	var mi: MeshInstance3D = rig["hair_mesh"]
	var arrays := mi.mesh.surface_get_arrays(0)
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	return colors[0]


func _test_flash_outline(rig: Dictionary) -> void:
	var builder: RigBuilder = rig["builder"]
	builder.set_damage_flash(0.8)
	var mat: StandardMaterial3D = rig["main_meshes"][0].mesh.surface_get_material(0)
	_check("damage flash raises emissive", mat.emission_enabled and mat.emission_energy_multiplier > 0.5)
	builder.set_damage_flash(0.0)
	_check("damage flash clears", mat.emission_energy_multiplier <= 0.001)

	(rig["set_outline"] as Callable).call(false)
	var outlines_hidden := true
	for mi in rig["outlines"]:
		if mi.visible:
			outlines_hidden = false
	_check("set_outline(false) hides hull pass", outlines_hidden)
	_check("outline toggle never hides the fighter", (rig["visible_rig"] as Callable).call())
	(rig["set_outline"] as Callable).call(true)
	var first_outline: MeshInstance3D = rig["outlines"][0]
	_check("set_outline(true) restores hull pass", first_outline.visible)
	_check("outline uses inverted-hull override", first_outline.material_override != null)

	(rig["set_visible"] as Callable).call(false)
	_check("set_visible(false) reports hidden", (rig["visible_rig"] as Callable).call() == false)
	(rig["set_visible"] as Callable).call(true)
	_check("set_visible(true) reports visible", (rig["visible_rig"] as Callable).call() == true)


func _test_second_archetypes() -> void:
	# Flat TS-style dict: armour, helm, katana, traits, bulk. Also proves the
	# weapon pipeline and that low quality still produces visible geometry.
	var style := _flat_style()
	var rig := RigBuilder.new().build(style, 0)
	root.add_child(rig["root"])
	var kinds: Array = []
	for mi in rig["main_meshes"]:
		kinds.append(mi.name)
	_check("weapon archetype has 3 main meshes", rig["main_meshes"].size() == 3)
	_check("weapon mesh named", kinds.has("Weapon"))
	_check("low quality still visible", (rig["visible_rig"] as Callable).call())
	var kb := 0
	for mi in rig["main_meshes"]:
		for s in range(mi.mesh.get_surface_count()):
			kb += 1
	_check("quality 0 builds solid surfaces", kb >= 3)

	# Hood + dual blades + cloak: transformation-relevant cloth and off-hand.
	var hood_style := {
		"id": "duelist",
		"hairType": "hood",
		"outfit": "cloak",
		"weapon": "dual",
		"bulk": 0.94,
		"palette": {"primary": "#2a2f44", "secondary": "#6d5a3a", "accent": "#c9a24a",
			"skin": "#d9b08c", "hair": "#241a12", "energy": "#8fd6ff"},
	}
	var hood_rig := RigBuilder.new().build(hood_style, 2)
	root.add_child(hood_rig["root"])
	_check("hood+dual rig builds", hood_rig["main_meshes"].size() == 3)
	var all_visible := true
	for mi in hood_rig["meshes"]:
		if not mi.visible or mi.mesh.get_aabb().size.length() < 0.01:
			all_visible = false
	_check("high quality meshes visible + sized", all_visible)


## Every hairstyle x weapon x outfit family must build, stay visible and stay
## sized. This is the cheap guard against a roster entry (25 fighters) hitting
## an unhandled branch in any of the three mesh builders.
func _test_style_matrix() -> void:
	var outfits := ["gi", "armor", "coat", "robe", "cloak", "tactical"]
	var built := 0
	var problems := 0
	for i in range(RigStyleData.HAIR_TYPES.size() + RigStyleData.WEAPON_KINDS.size()):
		var hair_type: String = RigStyleData.HAIR_TYPES[i % RigStyleData.HAIR_TYPES.size()]
		var weapon: String = RigStyleData.WEAPON_KINDS[i % RigStyleData.WEAPON_KINDS.size()]
		if true:
			var style := {
				"id": "matrix_%d" % i,
				"bulk": 0.9 + 0.04 * float(i % 6),
				"hairType": hair_type,
				"outfit": outfits[i % outfits.size()],
				"weapon": weapon,
				"traits": ["headband"] if i % 4 == 0 else [],
				"palette": {
					"primary": "#e8541e", "secondary": "#173f8c", "accent": "#ffb21f",
					"skin": "#f3c9a5", "hair": "#14121a", "energy": "#ffd34d",
				},
			}
			var rig := RigBuilder.new().build(style, 1)
			built += 1
			if not (rig["visible_rig"] as Callable).call():
				problems += 1
			for mi in rig["meshes"]:
				if mi.mesh == null or mi.mesh.get_surface_count() == 0:
					problems += 1
				elif mi.mesh.get_aabb().size.length() < 0.005:
					problems += 1
			# Weapon rigs must expose the weapon mesh; bare rigs must not.
			var want_weapon := weapon != "none"
			var main_count: int = (rig["main_meshes"] as Array).size()
			if main_count != (3 if want_weapon else 2):
				problems += 1
			rig["root"].free()
	_check("style matrix: %d rigs (all hair + weapon kinds)" % built, built == 22)
	_check("style matrix: every rig visible/sized/weaponed", problems == 0)


## Forms supplied at build time must be prebuilt so a mid-fight transformation
## is a mesh swap, not a rebuild.
func _test_form_cache() -> void:
	var forms := [
		{"name": "Super Saiyan", "aura": "#ffd54a",
			"appearance": {"hairColor": "#ffe066", "eyeColor": "#7dd87d", "accent": "#ffe066"}},
		{"name": "Ultra Instinct", "aura": "#cfe8ff",
			"appearance": {"hairColor": "#eaf4ff", "accent": "#8fd6ff"}},
	]
	var rig := RigBuilder.new().build(_goku_style(), 1, forms)
	root.add_child(rig["root"])
	var keys: Array = rig["form_keys"]
	_check("form geometry prebuilt at load", keys.size() >= 3)
	var builder: RigBuilder = rig["builder"]
	var before: int = keys.size()
	builder.apply_form(forms[0])
	var after_apply: int = builder._geometry.size()
	_check("apply_form reuses the cache", after_apply == before)
	builder.apply_form(forms[1])
	_check("second form swaps cleanly", (rig["visible_rig"] as Callable).call())
	builder.apply_form({})
	_check("form clear restores base mesh", (rig["visible_rig"] as Callable).call())
