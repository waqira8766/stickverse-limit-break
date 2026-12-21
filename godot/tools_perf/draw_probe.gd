# draw_probe.gd — per-scene steady-state draw-call probe (SceneTree script).
# Ownership: godot/tools_perf/draw_probe.gd
#
# Usage:
#   xvfb-run godot --path <repo> --rendering-method gl_compatibility \
#     -s tools_perf/draw_probe.gd -- --scene=res://scenes/main.tscn \
#     [--frames=120] [--sample=60] [--capture=/tmp/dir] [--tag=main]
#
# Boots a real scene, waits `--frames` (steady state), then samples
# RENDER_TOTAL_DRAW_CALLS_IN_FRAME for `--sample` frames and prints p50/max
# plus a breakdown of render primitives by node type (MeshInstance3D surfaces,
# MultiMeshInstances, particle nodes, Label3D, deco instances). Optionally
# saves a PNG of the steady-state frame for visual regression.
#
# Offline tooling: wall-clock and rendering server only — never imported by sim.

extends SceneTree

var scene_path := "res://scenes/main.tscn"
var warmup_frames := 120
var sample_frames := 60
var capture_dir := ""
var tag := "scene"
## Comma-separated node names to hide before sampling (draw-call isolation).
var hide_nodes := ""

var _instance: Node = null
var _waited := 0
var _sampled := 0
var _samples: PackedInt64Array = PackedInt64Array()


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--scene="):
			scene_path = arg.substr(8)
		elif arg.begins_with("--frames="):
			warmup_frames = maxi(1, int(arg.substr(9)))
		elif arg.begins_with("--sample="):
			sample_frames = maxi(1, int(arg.substr(9)))
		elif arg.begins_with("--capture="):
			capture_dir = arg.substr(10)
		elif arg.begins_with("--tag="):
			tag = arg.substr(6)
		elif arg.begins_with("--hide="):
			hide_nodes = arg.substr(7)
	var ps: PackedScene = load(scene_path)
	if ps == null:
		push_error("draw_probe: cannot load %s" % scene_path)
		quit(2)
		return
	_instance = ps.instantiate()
	root.add_child(_instance)
	# Draw-call isolation: hide subtrees by name before any frame is drawn.
	if hide_nodes != "":
		for hide_name: String in hide_nodes.split(","):
			var found := _instance.find_child(hide_name, true, false)
			if found != null:
				if found is CanvasItem:
					(found as CanvasItem).visible = false
				elif found is Node3D:
					(found as Node3D).visible = false
				print("DRAWPROBE_HIDE %s" % hide_name)
			else:
				print("DRAWPROBE_HIDE_MISS %s" % hide_name)


func _process(_delta: float) -> bool:
	if _instance == null:
		return true
	_waited += 1
	if _waited <= warmup_frames:
		return false
	_samples.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	_sampled += 1
	if _sampled < sample_frames:
		return false
	_finish()
	return true


func _finish() -> void:
	var sorted := _samples.duplicate()
	sorted.sort()
	var p50 := sorted[_samples.size() / 2]
	var p95 := sorted[mini(_samples.size() - 1, int(round(0.95 * float(_samples.size() - 1))))]
	print("DRAWPROBE scene=%s p50=%d p95=%d max=%d samples=%d" % [
		scene_path, p50, p95, sorted[sorted.size() - 1], _samples.size()])
	_print_breakdown()
	if capture_dir != "":
		_capture()
	print("DRAWPROBE_DONE")
	quit(0)


func _print_breakdown() -> void:
	# Lambdas capture locals by value, so counters live in a Dictionary
	# (reference capture) — plain int members would read as 0 afterwards.
	var agg := {
		"meshes": 0, "surfaces": 0, "multimesh": 0, "mm_instances": 0,
		"particles": 0, "label3d": 0, "decals": 0, "controls": 0,
	}
	var by_class := {}
	var instances_by_mesh := {}
	_walk(root, func(n: Node) -> void:
		var cn := n.get_class()
		by_class[cn] = int(by_class.get(cn, 0)) + 1
		if n is Control:
			agg["controls"] = int(agg["controls"]) + 1
		if n is MeshInstance3D:
			agg["meshes"] = int(agg["meshes"]) + 1
			var m := (n as MeshInstance3D).mesh
			if m != null:
				agg["surfaces"] = int(agg["surfaces"]) + maxi(1, m.get_surface_count())
				var label: String = m.resource_path
				if label.is_empty():
					label = m.get_class()
				instances_by_mesh[label] = int(instances_by_mesh.get(label, 0)) + 1
			else:
				agg["surfaces"] = int(agg["surfaces"]) + 1
		elif n is MultiMeshInstance3D:
			agg["multimesh"] = int(agg["multimesh"]) + 1
			var mm := (n as MultiMeshInstance3D).multimesh
			if mm != null:
				agg["mm_instances"] = int(agg["mm_instances"]) + mm.instance_count
		elif n is GPUParticles3D or n is CPUParticles3D:
			agg["particles"] = int(agg["particles"]) + 1
		elif n is Label3D:
			agg["label3d"] = int(agg["label3d"]) + 1
		elif n is Decal:
			agg["decals"] = int(agg["decals"]) + 1)
	print("DRAWPROBE_B meshes=%d mesh_surfaces=%d multimesh_nodes=%d multimesh_instances=%d particles=%d label3d=%d decals=%d controls=%d" % [
		int(agg["meshes"]), int(agg["surfaces"]), int(agg["multimesh"]), int(agg["mm_instances"]),
		int(agg["particles"]), int(agg["label3d"]), int(agg["decals"]), int(agg["controls"])])
	# Node-class census — shows where canvas items / render objects come from.
	var pairs: Array = []
	for k: String in by_class:
		pairs.append([k, by_class[k]])
	pairs.sort_custom(func(a, b): return int(a[1]) > int(b[1]))
	for i in mini(16, pairs.size()):
		print("DRAWPROBE_CLASS %4d x %s" % [int(pairs[i][1]), str(pairs[i][0])])
	# Top repeated mesh resources — batching candidates.
	var pairs2 := []
	for k: String in instances_by_mesh:
		pairs2.append([k, instances_by_mesh[k]])
	pairs2.sort_custom(func(a, b): return int(a[1]) > int(b[1]))
	for i in mini(14, pairs2.size()):
		print("DRAWPROBE_MESH %4d x %s" % [int(pairs2[i][1]), str(pairs2[i][0])])


func _walk(n: Node, fn: Callable) -> void:
	fn.call(n)
	for c in n.get_children():
		_walk(c, fn)


func _capture() -> void:
	var img := root.get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(capture_dir)
	var path := "%s/%s.png" % [capture_dir, tag]
	img.save_png(path)
	print("DRAWPROBE_CAPTURE %s" % path)
