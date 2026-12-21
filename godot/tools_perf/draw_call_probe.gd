# draw_call_probe.gd — per-scene draw-call measurement + structural breakdown.
# Ownership: godot/tools_perf/draw_call_probe.gd
#
# Usage (offline tooling only — never imported by simulation code):
#   xvfb-run godot --path <repo> -s tools_perf/draw_call_probe.gd -- \
#     --scene=res://scenes/main.tscn [--frames=60] [--warmup=120] [--json=out.json]
#
# Boots the requested scene, discards `--warmup` frames (shader compile,
# streaming), then samples `--frames` frames of
# Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME and prints p50/p95/max plus a
# structural breakdown (visible visual node counts by type, per-instance
# surface counts, shared-material groups). Draw-call counts are renderer
# independent; see docs/PERFORMANCE.md for the software-GL caveats.

extends SceneTree

const DEFAULT_WARMUP: int = 120
const DEFAULT_FRAMES: int = 60

var _scene_path: String = "res://scenes/main.tscn"
var _warmup: int = DEFAULT_WARMUP
var _frames: int = DEFAULT_FRAMES
var _json_out: String = ""

var _frame: int = 0
var _samples: PackedInt64Array = PackedInt64Array()
var _instance: Node = null
var _reported: bool = false

# Subtree bisection state: after the main sample, hide one top-level subtree at
# a time and re-sample, so the per-subsystem draw-call share is measured (not
# guessed from node counts).
var _bisecting: bool = false
var _bisect_idx: int = -1
var _bisect_roots: Array[Node] = []
var _bisect_samples: PackedInt64Array = PackedInt64Array()
var _bisect_results: Array = [] # {path, draw_calls}
var _bisect_hidden: Node = null


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--scene="):
			_scene_path = arg.substr(8)
		elif arg.begins_with("--frames="):
			_frames = maxi(10, int(arg.substr(9)))
		elif arg.begins_with("--warmup="):
			_warmup = maxi(0, int(arg.substr(9)))
		elif arg.begins_with("--json="):
			_json_out = arg.substr(7)
	var ps := load(_scene_path) as PackedScene
	if ps == null:
		push_error("draw_call_probe: cannot load %s" % _scene_path)
		quit(2)
		return
	_instance = ps.instantiate()
	if _instance != null:
		root.add_child(_instance)


func _process(_delta: float) -> bool:
	_frame += 1
	if _bisecting:
		return _process_bisect()
	if _frame > _warmup and _frame <= _warmup + _frames:
		_samples.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	if _frame == _warmup + _frames and not _reported:
		_reported = true
		_report()
		# Continue into bisection (10 frames per hidden state) before quitting.
		_start_bisect()
		if _bisect_roots.is_empty():
			return true
		_bisecting = true
		_frame = 0
	return false


func _start_bisect() -> void:
	# Bisect every CanvasLayer / Control / Node3D up to depth 2 under the scene
	# root, so top-level subsystems *and* their major children get attributed.
	# CanvasLayer is neither CanvasItem nor Node3D but still has `visible`.
	var stack: Array = [[_instance, 0]]
	while stack.size() > 0:
		var entry: Array = stack.pop_back()
		var n: Node = entry[0]
		var depth: int = entry[1]
		if n != _instance and (n is CanvasLayer or n is Control or n is Node3D):
			_bisect_roots.append(n)
		if depth >= 2:
			continue
		for c in n.get_children():
			stack.append([c, depth + 1])


func _process_bisect() -> bool:
	if _frame % 10 == 1:
		# Restore previous, hide next.
		if _bisect_hidden != null:
			_bisect_hidden.visible = true
			_bisect_hidden = null
		_bisect_idx += 1
		if _bisect_idx < _bisect_roots.size():
			var n := _bisect_roots[_bisect_idx]
			if n is CanvasLayer or n is CanvasItem or n is Node3D:
				n.visible = false
				_bisect_hidden = n
	elif _frame % 10 == 0:
		if _bisect_hidden != null:
			_bisect_results.append({
				"path": String(_bisect_hidden.get_path()),
				"draw_calls": float(_bisect_samples[_bisect_samples.size() - 1]),
			})
		_bisect_samples.clear()
	if _frame % 10 >= 3: # 7 steady samples per state, first 2 discarded
		_bisect_samples.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	if _frame >= 10 * (_bisect_roots.size() + 1):
		if _bisect_hidden != null:
			_bisect_hidden.visible = true
			_bisect_hidden = null
		_finish_bisect()
		return true
	return false


func _finish_bisect() -> void:
	var base := _samples[0] if _samples.size() > 0 else 0
	print("BISECT base_draw_calls=%d" % base)
	for r in _bisect_results:
		var dc := int(r["draw_calls"])
		print("BISECT hide=%-42s draw_calls=%4d  (-%d)" % [r["path"], dc, base - dc])


func _report() -> void:
	var sorted := _samples.duplicate()
	sorted.sort()
	var p50 := _pct(sorted, 0.5)
	var p95 := _pct(sorted, 0.95)
	var mx := float(sorted[sorted.size() - 1]) if sorted.size() > 0 else 0.0
	print("PROBE scene=%s samples=%d draw_calls p50=%.0f p95=%.0f max=%.0f" % [
		_scene_path, _samples.size(), p50, p95, mx])
	var breakdown := _breakdown(_instance)
	for line in breakdown["lines"]:
		print(line)
	if _json_out != "":
		var f := FileAccess.open(_json_out, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify({
				"scene": _scene_path,
				"samples": _samples.size(),
				"draw_calls": {"p50": p50, "p95": p95, "max": mx},
				"nodes": breakdown["nodes"],
			}, "  ") + "\n")
			f.close()


func _pct(sorted: PackedInt64Array, p: float) -> float:
	if sorted.is_empty():
		return 0.0
	return float(sorted[clampi(int(round(p * float(sorted.size() - 1))), 0, sorted.size() - 1)])


## Structural breakdown: counts of visible renderable node types and how many
## surfaces each carries (each surface is one geometry draw; shadow-casting
## meshes add a second draw per shadow pass when shadows are on).
func _breakdown(top: Node) -> Dictionary:
	var counts := {} # type -> {nodes, surfaces, shadow_on}
	var stack: Array[Node] = [top]
	while stack.size() > 0:
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		var kind := n.get_class()
		var cast: bool = false
		var surfaces := 0
		if n is GeometryInstance3D:
			cast = (n as GeometryInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if n is MeshInstance3D:
				var mesh := (n as MeshInstance3D).mesh
				surfaces = mesh.get_surface_count() if mesh != null else 0
			elif n is MultiMeshInstance3D:
				var mm := (n as MultiMeshInstance3D).multimesh
				surfaces = mm.mesh.get_surface_count() if mm != null and mm.mesh != null else 0
		var visible: bool = true
		if n is VisualInstance3D:
			visible = (n as VisualInstance3D).visible
			var p := n
			while visible and p != null and p != top:
				visible = visible and (p as Node3D if p is Node3D else p).visible if p is Node3D else visible
				p = p.get_parent()
		if n is CanvasItem:
			visible = (n as CanvasItem).visible
		if not visible:
			kind = kind + " (hidden)"
		if not counts.has(kind):
			counts[kind] = {"nodes": 0, "surfaces": 0, "shadow_casters": 0}
		counts[kind]["nodes"] = int(counts[kind]["nodes"]) + 1
		counts[kind]["surfaces"] = int(counts[kind]["surfaces"]) + surfaces
		if cast:
			counts[kind]["shadow_casters"] = int(counts[kind]["shadow_casters"]) + 1
	var lines: PackedStringArray = PackedStringArray()
	lines.append("%-34s %8s %10s %10s" % ["node type", "count", "surfaces", "shadowcast"])
	var keys := counts.keys()
	keys.sort()
	for k in keys:
		var v: Dictionary = counts[k]
		lines.append("%-34s %8d %10d %10d" % [k, int(v["nodes"]), int(v["surfaces"]), int(v["shadow_casters"])])
	return {"lines": lines, "nodes": counts}
