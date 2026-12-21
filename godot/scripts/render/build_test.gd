extends SceneTree
## build_test.gd — roster-wide build verification for the rig layer (W6).
##   godot --headless --path godot --script res://scripts/render/build_test.gd
##
## Builds every fighter exported to data/fighters/ through RigBuilder using
## the fighter-envelope seam (build(spec, quality) — the shape fight_scene.gd
## and the KO test call) and verifies per fighter:
##   * contract skeleton: 27 bones, exact CONTRACTS.md names and order;
##   * every MeshInstance3D is visible by default (nothing ships hidden);
##   * no mesh with a zero-size AABB;
##   * palette colours applied to body and hair vertex colours;
##   * first form retints hair + eye colour through apply_form.
## Finally it probes the portrait seam (ClassDB RigBuilder -> build_rig ->
## Node3D) headless, so capture_portraits.sh is verified before the xvfb run.
## Exits non-zero on any failure.

const FIGHTERS_DIR := "res://data/fighters"
const EXPECTED_ROSTER := 25
const FORM_SAMPLES := 5
## Vertex colours round-trip through float32 arrays, so colour comparisons
## use one 8-bit step of tolerance — the same quantization a render target
## applies anyway. Structural mismatches (wrong palette role) fail hard.
const COLOUR_STEP := 1.0 / 255.0

var _checks := 0
var _fails := 0
var _roster_pass := 0
var _roster_fail := 0


func _initialize() -> void:
	print("=== stickverse godot rig build test (25-fighter roster) ===")
	var ids := _fighter_ids()
	_check("roster holds %d fighter JSONs" % EXPECTED_ROSTER, ids.size() == EXPECTED_ROSTER)

	var form_specs: Array = []
	for id in ids:
		var spec := _load_spec(String(id))
		if spec.is_empty():
			print("FAIL  %s: fighter JSON unreadable" % id)
			_fails += 1
			_roster_fail += 1
			continue
		if _verify_fighter(String(id), spec):
			_roster_pass += 1
		else:
			_roster_fail += 1
		if form_specs.size() < FORM_SAMPLES and not _pick_hair_form(spec).is_empty():
			form_specs.append(spec)
	print("ROSTER_BUILD pass=%d fail=%d" % [_roster_pass, _roster_fail])

	for spec in form_specs:
		_verify_form_sample(spec as Dictionary)
	_probe_portrait_seam()

	print("RESULT: %d/%d passed" % [_checks - _fails, _checks])
	quit(1 if _fails > 0 or _roster_fail > 0 else 0)


func _check(label: String, condition: bool) -> void:
	_checks += 1
	if condition:
		print("  ok  ", label)
	else:
		_fails += 1
		print("FAIL  ", label)


# per-fighter verification ---------------------------------------------------

## Returns true when every contract check passes; prints one PASS/FAIL line
## per fighter so a roster regression names the exact fighter.
func _verify_fighter(id: String, spec: Dictionary) -> bool:
	var problems: Array[String] = []
	var rig := RigBuilder.new().build(spec, 1)
	root.add_child(rig["root"])

	var skel: Skeleton3D = rig["skeleton"]
	if skel.get_bone_count() != SkeletonFactory.CONTRACT_BONE_COUNT:
		problems.append("bone count %d != %d" % [skel.get_bone_count(), SkeletonFactory.CONTRACT_BONE_COUNT])
	var order_ok := skel.get_bone_count() == SkeletonFactory.BONE_NAMES.size()
	if order_ok:
		for i in range(skel.get_bone_count()):
			if skel.get_bone_name(i) != String(SkeletonFactory.BONE_NAMES[i]):
				problems.append("bone %d is %s" % [i, skel.get_bone_name(i)])
				order_ok = false
				break
	var bones: Dictionary = rig["bones"]
	if bones.size() != SkeletonFactory.BONE_NAMES.size():
		problems.append("bones dict size %d" % bones.size())
	for bone_name in SkeletonFactory.BONE_NAMES:
		if not bones.has(bone_name):
			problems.append("bones dict missing %s" % bone_name)
			break

	for mi in rig["meshes"]:
		if not mi.visible:
			problems.append("hidden mesh %s" % mi.name)
		if mi.mesh == null:
			problems.append("null mesh on %s" % mi.name)
			continue
		var aabb: AABB = mi.mesh.get_aabb()
		if aabb.size.x <= 0.0005 or aabb.size.y <= 0.0005 or aabb.size.z <= 0.0005:
			problems.append("zero-size AABB %s %s" % [mi.name, aabb.size])

	var data: RigStyleData = rig["style"]
	var body: MeshInstance3D = rig["main_meshes"][0]
	if not _mesh_has_colour(body, data.color_of(&"primary")):
		problems.append("primary colour not applied")
	if not _mesh_has_colour(body, data.color_of(&"secondary")):
		problems.append("secondary colour not applied")
	if not _mesh_has_colour(body, data.color_of(&"skin")):
		problems.append("skin colour not applied")
	var expected_hair := _expected_hair_colour(data)
	var first_hair := _first_colour(rig["hair_mesh"])
	if not _colours_match(expected_hair, first_hair):
		problems.append("hair colour %s != %s" % [first_hair.to_html(false), expected_hair.to_html(false)])
	if not bool((rig["visible_rig"] as Callable).call()):
		problems.append("visible_rig() false")

	var verts := _vertex_total(rig)
	(rig["root"] as Node3D).free()
	if problems.is_empty():
		print("PASS  %s (%s, %s, %d meshes, %d verts)" % [
			id, data.hair_type, data.weapon, (rig["meshes"] as Array).size(), verts])
		return true
	print("FAIL  %s: %s" % [id, "; ".join(problems)])
	return false


## The hair slot's lead colour by hair type: hair-driven styles paint the
## palette hair colour, hoods paint primary, helms paint metal, bald paints
## a lightened hair-shadow scalp (see HairMesh).
func _expected_hair_colour(data: RigStyleData) -> Color:
	match data.hair_type:
		"hood":
			return data.color_of(&"primary")
		"helm":
			return data.color_of(&"metal")
		"bald":
			return data.color_of(&"hair_shadow").lightened(0.08)
		_:
			return data.color_of(&"hair")


func _mesh_has_colour(mi: MeshInstance3D, target: Color) -> bool:
	if mi.mesh == null:
		return false
	for s in range(mi.mesh.get_surface_count()):
		var colors: PackedColorArray = mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_COLOR]
		for c in colors:
			if _colours_match(c, target):
				return true
	return false


func _first_colour(mi: MeshInstance3D) -> Color:
	var colors: PackedColorArray = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	return colors[0]


func _vertex_total(rig: Dictionary) -> int:
	var total := 0
	for mi in rig["meshes"]:
		for s in range(mi.mesh.get_surface_count()):
			total += (mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	return total


# form sample verification -----------------------------------------------------

## First real form that retints the hair (canonical data: byakuya/frieza forms
## keep the base hair colour, so "apply_form changes hair colour" must sample
## a form that actually requests a different one). Empty when none exists.
func _pick_hair_form(spec: Dictionary) -> Dictionary:
	var base_hair := str((spec.get("style", {}).get("palette", {}) as Dictionary).get("hair", ""))
	var forms: Variant = spec.get("forms", [])
	if not (forms is Array):
		return {}
	for raw in forms:
		if not (raw is Dictionary):
			continue
		var form: Dictionary = raw
		var appearance: Variant = form.get("appearance", {})
		if not (appearance is Dictionary):
			continue
		var hair_hex := str((appearance as Dictionary).get("hairColor", ""))
		if hair_hex != "" and hair_hex != base_hair:
			return form
	return {}


## Vertex-colour comparisons use COLOUR_STEP tolerance (see const above).
func _colours_match(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) <= COLOUR_STEP and absf(a.g - b.g) <= COLOUR_STEP \
		and absf(a.b - b.b) <= COLOUR_STEP and absf(a.a - b.a) <= COLOUR_STEP


## Rebuilds one fighter and applies its first hair-retinting form: hair + eye
## vertex colours must retint, the empty form must restore the base palette,
## and restore_visibility must bring a hidden rig back (KO round-reset path).
func _verify_form_sample(spec: Dictionary) -> void:
	var id := str(spec.get("id"))
	var form := _pick_hair_form(spec)
	var appearance: Dictionary = form.get("appearance", {})
	var hair_hex := str(appearance.get("hairColor", ""))
	var eye_hex := str(appearance.get("eyeColor", ""))

	var rig := RigBuilder.new().build(spec, 1, [form])
	root.add_child(rig["root"])
	var builder: RigBuilder = rig["builder"]
	var base_hair := _first_colour(rig["hair_mesh"])
	var iris: StandardMaterial3D = builder._materials[&"glow"]
	var base_eye: Color = iris.albedo_color

	builder.apply_form(form)
	var form_hair := _first_colour(rig["hair_mesh"])
	_check("%s: apply_form changes hair colour" % id, not _colours_match(form_hair, base_hair))
	_check("%s: form hair matches %s" % [id, hair_hex],
		_colours_match(form_hair, Color.from_string(hair_hex, Color.BLACK)))
	_check("%s: form eye matches %s" % [id, eye_hex],
		_colours_match(iris.albedo_color, Color.from_string(eye_hex, Color.BLACK)))
	_check("%s: form rig stays fully visible" % id, bool((rig["visible_rig"] as Callable).call()))

	builder.apply_form({})
	_check("%s: empty form restores base hair" % id, _colours_match(_first_colour(rig["hair_mesh"]), base_hair))
	_check("%s: empty form restores base eye" % id, _colours_match(iris.albedo_color, base_eye))

	(rig["set_visible"] as Callable).call(false)
	_check("%s: set_visible(false) reports hidden" % id, not bool((rig["visible_rig"] as Callable).call()))
	(rig["restore_visibility"] as Callable).call()
	_check("%s: restore_visibility shows the rig again" % id, bool((rig["visible_rig"] as Callable).call()))
	(rig["root"] as Node3D).free()


# portrait seam ----------------------------------------------------------------

## Reproduces portrait_gen.gd's acquisition order headless: ClassDB first,
## then the script fallback. Either path must yield a builder whose
## build_rig(manifest-shaped spec) returns a real Node3D rig.
func _probe_portrait_seam() -> void:
	var classdb := ClassDB.class_exists("RigBuilder")
	print("  ..  ClassDB knows RigBuilder: %s" % str(classdb))
	var builder: Object = null
	if classdb:
		builder = ClassDB.instantiate("RigBuilder") as Object
	if builder == null:
		builder = (load("res://scripts/render/rig_builder.gd") as GDScript).new()
	_check("portrait seam: builder instantiable with build_rig", builder != null and builder.has_method("build_rig"))

	var spec := {"id": "goku", "universe": "dragonball", "name": "Goku", "archetype": "balanced"}
	var node: Node3D = builder.call("build_rig", spec) as Node3D
	_check("portrait seam: build_rig(manifest spec) -> Node3D", node != null)
	if node == null:
		return
	_check("portrait seam: spec flagged _used_rig (portrait reporting)", bool(spec.get("_used_rig", false)))
	var skel := _find_skeleton(node)
	_check("portrait seam: rig root carries the contract skeleton",
		skel != null and skel.get_bone_count() == SkeletonFactory.CONTRACT_BONE_COUNT)
	root.add_child(node)
	var all_visible := true
	var found := 0
	for mi in _collect_meshes(node, []):
		found += 1
		if not mi.visible:
			all_visible = false
	_check("portrait seam: rig root has meshes, all visible", found > 0 and all_visible)
	node.free()


# helpers -----------------------------------------------------------------------

func _fighter_ids() -> PackedStringArray:
	var out := PackedStringArray()
	for file_name in DirAccess.get_files_at(FIGHTERS_DIR):
		if String(file_name).ends_with(".json"):
			out.append(String(file_name).trim_suffix(".json"))
	out.sort()
	return out


func _load_spec(id: String) -> Dictionary:
	var path := "%s/%s.json" % [FIGHTERS_DIR, id]
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		return parsed
	return {}


func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node
	for child in node.get_children():
		var found := _find_skeleton(child)
		if found != null:
			return found
	return null


func _collect_meshes(node: Node, out: Array) -> Array:
	for child in node.get_children():
		if child is MeshInstance3D:
			out.append(child)
		_collect_meshes(child, out)
	return out
