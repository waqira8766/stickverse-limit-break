extends SceneTree
## TEMPORARY probe: replicates portrait_gen.gd's _try_rig_builder decision tree
## against the real rig_builder.gd to prove which branch fires. Delete after use.

func _initialize() -> void:
	print("ClassDB.class_exists(RigBuilder): ", ClassDB.class_exists("RigBuilder"))
	var path := "res://scripts/render/rig_builder.gd"
	print("ResourceLoader.exists: ", ResourceLoader.exists(path))
	var script: Script = load(path)
	print("script loaded null? ", script == null)
	var hm := script.has_method("build_rig")
	print("script.has_method(build_rig): ", hm)
	if hm:
		var via_static: Variant = script.call("build_rig", {"id": "goku", "universe": "dragonball"})
		print("script.call(build_rig) -> ", via_static, " (type ", typeof(via_static), ")")
	var inst: Object = script.new()
	print("script.new() is Node3D? ", inst is Node3D)
	print("inst.has_method(build_rig): ", inst != null and inst.has_method("build_rig"))
	var built: Variant = inst.call("build_rig", {"id": "luffy", "universe": "onepiece"})
	print("inst.call(build_rig) -> ", built, " type=", typeof(built), " is Node3D=", built is Node3D)
	if built is Node3D:
		var skel := _find_skeleton(built)
		print("skeleton in built root: ", skel != null, " bones=", skel.get_bone_count() if skel != null else -1)
	(built as Node3D).free()
	quit(0)

func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node
	for child in node.get_children():
		var found := _find_skeleton(child)
		if found != null:
			return found
	return null
