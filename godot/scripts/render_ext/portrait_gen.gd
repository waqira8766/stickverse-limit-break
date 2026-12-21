class_name PortraitGen
extends SceneTree
## Portrait generator (W41). SceneTree script, runnable under xvfb (GL
## Compatibility) or --headless (structure check only; headless cannot rasterize).
##
## Usage:
##   xvfb-run -a godot --path godot --script res://scripts/render_ext/portrait_gen.gd \
##     -- --fighters=goku,luffy
##
## For each fighter it renders 3 select-card angles (256x256) + 1 hero shot
## (512x512) with transparent background into res://assets/portraits/.
##
## Rig strategy: if a RigBuilder exists (engine class or W6 script), it is asked
## to build the rig; any absence/miss falls back to a deterministic procedural
## silhouette built from the fighter's universe palette. The generator NEVER
## fails to produce a file — a placeholder is always better than nothing for
## character select.

const OUT_DIR := "res://assets/portraits"
const MANIFEST_PATH := "res://data/roster_manifest.json"

## W6 (scripts/render/) owns the real rig pipeline. Consume defensively: if the
## script or its build entry point is missing we fall back, never crash.
const RIG_BUILDER_PATHS: PackedStringArray = [
	"res://scripts/render/rig_builder.gd",
	"res://scripts/render_ext/rig_builder.gd",
]

## Neutral-ish per-universe palettes: [primary, secondary, accent, skin].
## Original fan-prototype colors; no ripped textures.
const UNIVERSE_PALETTES := {
	"dragonball": [Color("f2a33c"), Color("2b4fd8"), Color("ffe27a"), Color("f5cba0")],
	"onepiece": [Color("c0392b"), Color("22303f"), Color("e8c268"), Color("f5cba0")],
	"naruto": [Color("e8842b"), Color("2c3e50"), Color("f0d264"), Color("f2cba4")],
	"jojo": [Color("3f7f6f"), Color("8e44ad"), Color("d9b23c"), Color("e8c39e")],
	"bleach": [Color("1f1f2e"), Color("b03a2e"), Color("9fd8e0"), Color("f0d0b0")],
}
const FALLBACK_PALETTE: Array = [
	Color("5d6d7e"), Color("2c3e50"), Color("f1c40f"), Color("f0c8a0"),
]

## Angle presets: select cards (256) + hero (512).
## pos relative to focus point, look target relative to fighter origin.
const ANGLES := [
	{"name": "front34", "size": 256, "cam": Vector3(1.6, 1.35, 2.3), "look": Vector3(0, 1.05, 0)},
	{"name": "profile", "size": 256, "cam": Vector3(2.9, 1.25, 0.05), "look": Vector3(0, 1.0, 0)},
	{"name": "lowhero", "size": 256, "cam": Vector3(0.9, 0.45, 2.2), "look": Vector3(0, 1.25, 0)},
	{"name": "hero", "size": 512, "cam": Vector3(1.15, 1.5, 1.55), "look": Vector3(0, 1.25, 0)},
]

var _rig_count := 0
var _placeholder_count := 0
var _files_written := 0


func _initialize() -> void:
	_run()


func _run() -> void:
	var fighter_ids := _parse_fighters_arg()
	if fighter_ids.is_empty():
		fighter_ids = _load_all_ids()
	if fighter_ids.is_empty():
		push_error("portrait_gen: no fighter ids (manifest missing and no --fighters given)")
		quit(1)
		return

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))

	var specs := _load_specs()
	for id in fighter_ids:
		var spec: Dictionary = specs.get(id, {"id": id, "universe": "unknown", "name": id})
		var rig := _build_rig_or_placeholder(spec)
		for angle in ANGLES:
			# _render_angle awaits process frames internally; must be awaited
			# or quit() races ahead of the raster.
			await _render_angle(rig, String(id), angle)
		rig.queue_free()
		print("portrait_gen: done %s (%s)" % [id, "rig" if spec.get("_used_rig", false) else "placeholder"])

	print("PORTRAIT_SUMMARY files=%d rigs=%d placeholders=%d" % [
		_files_written, _rig_count, _placeholder_count])
	quit(0)


# --- CLI / data -------------------------------------------------------------

func _parse_fighters_arg() -> PackedStringArray:
	for arg in OS.get_cmdline_user_args():
		var s := String(arg)
		if s.begins_with("--fighters="):
			var out := PackedStringArray()
			for part in s.substr(11).split(",", false):
				out.append(part.strip_edges())
			return out
	return PackedStringArray()


func _load_all_ids() -> PackedStringArray:
	if not FileAccess.file_exists(MANIFEST_PATH):
		return PackedStringArray()
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH))
	if not (parsed is Dictionary) or not (parsed["fighters"] is Array):
		return PackedStringArray()
	var out := PackedStringArray()
	for f in parsed["fighters"]:
		if f is Dictionary and f.has("id"):
			out.append(String(f["id"]))
	return out


func _load_specs() -> Dictionary:
	var specs := {}
	if not FileAccess.file_exists(MANIFEST_PATH):
		return specs
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH))
	if not (parsed is Dictionary) or not (parsed["fighters"] is Array):
		return specs
	for f in parsed["fighters"]:
		if f is Dictionary and f.has("id"):
			specs[String(f["id"])] = f
	return specs


# --- Rig acquisition --------------------------------------------------------

## Returns a Node3D to be photographed. Tries RigBuilder, then placeholders.
## The used-path is reported via the returned node's meta "portrait_source".
func _build_rig_or_placeholder(spec: Dictionary) -> Node3D:
	var rig := _try_rig_builder(spec)
	if rig != null:
		rig.set_meta("portrait_source", "rig")
		_rig_count += 1
		return rig
	var ph := _build_placeholder(spec)
	ph.set_meta("portrait_source", "placeholder")
	_placeholder_count += 1
	return ph


func _try_rig_builder(spec: Dictionary) -> Node3D:
	if ClassDB.class_exists("RigBuilder"):
		var inst: Object = ClassDB.instantiate("RigBuilder")
		if inst != null and inst.has_method("build_rig"):
			return inst.call("build_rig", spec) as Node3D
		if inst != null:
			inst.free()
	for path in RIG_BUILDER_PATHS:
		if not ResourceLoader.exists(path):
			continue
		var script: Script = load(path)
		if script == null:
			continue
		# Accept either a static call or an instanced builder; both must take
		# the fighter spec Dictionary and return a positioned Node3D.
		if script.has_method("build_rig"):
			return script.call("build_rig", spec) as Node3D
		var inst: Object = script.new()
		if inst is Node3D:
			return inst as Node3D
		if inst != null and inst.has_method("build_rig"):
			var built := inst.call("build_rig", spec) as Node3D
			if built == null and inst is Node3D:
				return inst as Node3D
			return built
	return null


## Deterministic anime stickman silhouette from palette. Pure CSG-free
## primitive meshes so it renders in GL Compatibility without imports.
func _build_placeholder(spec: Dictionary) -> Node3D:
	var pal: Array = UNIVERSE_PALETTES.get(String(spec.get("universe", "")), FALLBACK_PALETTE)
	# Deterministic per-fighter tint shift so twins in one universe differ.
	var h := _hash01(String(spec.get("id", "x")), 7)
	var primary: Color = (pal[0] as Color).lerp(pal[2] as Color, h * 0.35)
	var secondary: Color = pal[1] as Color
	var accent: Color = pal[2] as Color
	var skin: Color = pal[3] as Color

	var root := Node3D.new()
	root.name = "PortraitRig"

	var body := _part(CapsuleMesh.new(), primary)
	(body.mesh as CapsuleMesh).radius = 0.14
	(body.mesh as CapsuleMesh).height = 0.62
	body.position = Vector3(0, 1.16, 0)
	root.add_child(body)

	var head := _part(SphereMesh.new(), skin)
	(head.mesh as SphereMesh).radius = 0.155
	(head.mesh as SphereMesh).height = 0.31
	head.position = Vector3(0, 1.62, 0)
	root.add_child(head)

	# Anime hair cap + spikes: flat shell on the skull, deterministic count.
	var hair := _part(SphereMesh.new(), secondary)
	(hair.mesh as SphereMesh).radius = 0.17
	(hair.mesh as SphereMesh).height = 0.24
	hair.position = Vector3(0, 1.68, 0)
	root.add_child(hair)
	var spikes := 3 + int(h * 4.0)
	for i in spikes:
		var ang := TAU * float(i) / float(spikes) + h * 0.8
		var spike := _part(BoxMesh.new(), secondary)
		(spike.mesh as BoxMesh).size = Vector3(0.05, 0.22, 0.05)
		spike.position = Vector3(cos(ang) * 0.1, 1.78, sin(ang) * 0.1)
		spike.rotation = Vector3(sin(ang) * 0.5, 0, -cos(ang) * 0.5)
		root.add_child(spike)

	# Sash/belt as archetype accent.
	var belt := _part(BoxMesh.new(), accent)
	(belt.mesh as BoxMesh).size = Vector3(0.34, 0.07, 0.24)
	belt.position = Vector3(0, 0.92, 0)
	root.add_child(belt)

	# Limbs: slight A-pose so profile and 3/4 reads work.
	for side in [-1.0, 1.0]:
		var arm := _part(CapsuleMesh.new(), primary)
		(arm.mesh as CapsuleMesh).radius = 0.05
		(arm.mesh as CapsuleMesh).height = 0.52
		arm.position = Vector3(side * 0.26, 1.2, 0)
		arm.rotation.z = side * 0.35
		root.add_child(arm)

		var leg := _part(CapsuleMesh.new(), secondary)
		(leg.mesh as CapsuleMesh).radius = 0.06
		(leg.mesh as CapsuleMesh).height = 0.8
		leg.position = Vector3(side * 0.11, 0.42, 0)
		root.add_child(leg)

	# Small ground shadow puck so the hero angle anchors the figure.
	var shadow := _part(CylinderMesh.new(), Color(0, 0, 0, 0.35))
	(shadow.mesh as CylinderMesh).top_radius = 0.32
	(shadow.mesh as CylinderMesh).bottom_radius = 0.32
	(shadow.mesh as CylinderMesh).height = 0.01
	shadow.position = Vector3(0, 0.005, 0)
	root.add_child(shadow)

	return root


func _part(mesh: Mesh, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mat := StandardMaterial3D.new()
	# Toon-ish flat look without needing the universe style files (W6 owns
	# those); fixed shading mode keeps output deterministic across presets.
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mat.roughness = 0.9
	mat.metallic = 0.0
	mat.albedo_color = color
	mesh.material = mat
	mi.mesh = mesh
	return mi


func _hash01(s: String, salt: int) -> float:
	# FNV-1a; deterministic, no Math.random in tooling either.
	var h := 2166136261
	for b in (s + str(salt)).to_utf8_buffer():
		h = int((h ^ b) * 16777619) & 0x7FFFFFFF
	return float(h % 1000) / 1000.0


# --- Render -----------------------------------------------------------------

func _render_angle(rig: Node3D, fighter_id: String, angle: Dictionary) -> void:
	var size: int = int(angle["size"])
	var sv := SubViewport.new()
	sv.size = Vector2i(size, size)
	sv.transparent_bg = true
	sv.own_world_3d = true
	sv.render_target_update_mode = SubViewport.UPDATE_ONCE
	sv.msaa_3d = Viewport.MSAA_2X
	root.add_child(sv)

	var model := rig.duplicate() as Node3D
	sv.add_child(model)

	# Neutral 3-point lighting: key, cool fill, warm rim. Presentation only.
	var key := DirectionalLight3D.new()
	key.rotation = Vector3(deg_to_rad(-38), deg_to_rad(28), 0)
	key.light_energy = 1.15
	sv.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation = Vector3(deg_to_rad(-14), deg_to_rad(-115), 0)
	fill.light_energy = 0.4
	fill.light_color = Color(0.75, 0.82, 1.0)
	sv.add_child(fill)
	var rim := DirectionalLight3D.new()
	rim.rotation = Vector3(deg_to_rad(-24), deg_to_rad(158), 0)
	rim.light_energy = 0.85
	rim.light_color = Color(1.0, 0.93, 0.8)
	sv.add_child(rim)

	var cam := Camera3D.new()
	cam.fov = 38.0
	cam.position = angle["cam"] as Vector3
	sv.add_child(cam)
	# Pure transform math instead of Node3D.look_at(): during _initialize the
	# freshly added nodes are not yet flagged inside-tree, and look_at() errors.
	var look_xf := Transform3D(Basis(), cam.position)
	cam.transform = look_xf.looking_at(angle["look"] as Vector3, Vector3.UP)
	cam.current = true

	# Two frames: first sets up, second guarantees the UPDATE_ONCE raster.
	await process_frame
	await process_frame
	var img := sv.get_texture().get_image()
	var out_path := "%s/%s_%s.png" % [OUT_DIR, fighter_id, String(angle["name"])]
	print("portrait_gen: render %s img=%s" % [out_path, "null" if img == null else str(img.get_size())])
	if img != null and not img.is_empty():
		var err := img.save_png(ProjectSettings.globalize_path(out_path))
		if err == OK:
			_files_written += 1
		else:
			push_error("portrait_gen: save failed %s (%d)" % [out_path, err])
	else:
		push_error("portrait_gen: empty render for %s" % out_path)
	sv.queue_free()
