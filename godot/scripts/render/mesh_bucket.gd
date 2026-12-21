class_name MeshBucket
extends RefCounted
## One SurfaceTool per material slot, committed into a single ArrayMesh.
##
## Fighters are rigid-bound per bone: every vertex carries weight 1 for the bone
## that owns the piece. Keeping slots separate means one MeshInstance3D draws
## the whole body (one draw call per material family) while the hair slot can be
## rebuilt alone when a form changes its colour.

var _tools: Dictionary = {}   # StringName -> SurfaceTool
var _order: Array = []        # StringName, insertion order == surface order
var _vertices: Dictionary = {}  # StringName -> int
var _bound: Dictionary = {}   # StringName -> bone index currently bound


func tool(slot: StringName) -> SurfaceTool:
	var st: SurfaceTool = _tools.get(slot, null)
	if st == null:
		st = SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_tools[slot] = st
		_vertices[slot] = 0
		_order.append(slot)
	return st


## Rigid skin binding: only re-emit bones/weights when a piece changes bone.
## SurfaceTool state is sticky, so this keeps the attribute writes proportional
## to primitive count instead of vertex count (big build-time win).
func bind_bone(st: SurfaceTool, slot: StringName, bone: int) -> void:
	if int(_bound.get(slot, -100000)) == bone:
		return
	_bound[slot] = bone
	st.set_bones(PackedInt32Array([bone, 0, 0, 0]))
	st.set_weights(PackedFloat32Array([1.0, 0.0, 0.0, 0.0]))


func mark_vertex(slot: StringName, count: int = 1) -> void:
	_vertices[slot] = int(_vertices.get(slot, 0)) + count


func vertex_count(slot: StringName) -> int:
	return int(_vertices.get(slot, 0))


func is_empty() -> bool:
	for slot in _order:
		if vertex_count(slot) > 0:
			return false
	return true


## Slots that will actually produce a surface, in surface order.
func committed_slots() -> Array:
	var out: Array = []
	for slot in _order:
		if vertex_count(slot) > 0:
			out.append(slot)
	return out


## Appends every non-empty slot as a surface. Empty slots never reach the mesh
## so surface indices stay aligned with committed_slots().
func commit(existing: ArrayMesh = null) -> ArrayMesh:
	var mesh: ArrayMesh = existing
	for slot in committed_slots():
		var st: SurfaceTool = _tools[slot]
		mesh = st.commit(mesh)
	return mesh
