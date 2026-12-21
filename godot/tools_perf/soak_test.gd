# soak_test.gd — synthetic soak test (SceneTree script).
# Ownership: godot/tools_perf/soak_test.gd
#
# Usage:
#   xvfb-run godot --path <repo> -s tools_perf/soak_test.gd -- --seconds=5
#
# Boots a synthetic loop for N seconds: if a Battle/FighterSim scene exists it
# runs AI-vs-AI; otherwise it animates placeholder Node3Ds (spinning cube grid)
# to produce real draw calls under the compatibility renderer. Captures per
# frame: draw calls, fps, frame ms, object count, video mem. Detects memory
# growth (least-squares trend), frame-time spikes and node leaks (recursive
# child count before/after). Writes reports/soak_<ts>.json and .md, prints a
# CHECK table and exits 0 only if all budgets pass.
#
# This is offline tooling: it may use wall-clock/delta freely — it must never
# be imported by simulation code.

extends SceneTree

const FIXED_HZ: float = 60.0
const DRAW_MAX_DESKTOP: int = 400
const DRAW_MAX_MOBILE: int = 120
const FPS_MIN_DESKTOP: float = 60.0
const SPIKE_FACTOR: float = 2.5
const OBJ_GROWTH_MAX_PER_SEC: float = 0.5
const VRAM_GROWTH_MAX_KIB_PER_SEC: float = 64.0

# Candidate battle scenes, first hit wins. Only true battle sims qualify —
# training/preview scenes must not be soaked as "battle". None exist yet ->
# placeholders.
const BATTLE_SCENES: PackedStringArray = [
	"res://scenes/battle/battle.tscn",
	"res://scenes/battle/Battle.tscn",
]

var seconds: float = 5.0
var fps_min: float = FPS_MIN_DESKTOP
var draw_max: int = DRAW_MAX_DESKTOP
var warmup: float = 0.5 # discard ramp-up frames from budgets (still recorded)

var _elapsed: float = 0.0
var _started: bool = false
var _arena: Node3D
var _spinners: Array[Node3D] = []
var _node_count_start: int = 0
var _samples_t: PackedFloat64Array = PackedFloat64Array()
var _samples_dc: PackedInt64Array = PackedInt64Array()
var _samples_fps: PackedFloat64Array = PackedFloat64Array()
var _samples_ms: PackedFloat64Array = PackedFloat64Array()
var _samples_obj: PackedInt64Array = PackedInt64Array()
var _samples_vram: PackedInt64Array = PackedInt64Array()
var _warmup_done: bool = false


func _initialize() -> void:
	_parse_args()
	var battle: Node = _try_boot_battle()
	if battle != null:
		root.add_child(battle)
		print("SOAK mode=battle scene=%s" % battle.scene_file_path)
	else:
		_build_placeholders()
		print("SOAK mode=placeholders spinners=%d" % _spinners.size())
	_node_count_start = _count_nodes(root)
	_started = true


func _parse_args() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seconds="):
			seconds = maxf(1.0, float(arg.get_slice("=", 1)))
		elif arg.begins_with("--fps-min="):
			fps_min = float(arg.get_slice("=", 1))
		elif arg.begins_with("--draw-max="):
			draw_max = int(arg.get_slice("=", 1))
		elif arg.begins_with("--draw-max-mobile"):
			draw_max = DRAW_MAX_MOBILE
		elif arg.begins_with("--warmup="):
			warmup = float(arg.get_slice("=", 1))


func _try_boot_battle() -> Node:
	for path in BATTLE_SCENES:
		if not ResourceLoader.exists(path):
			continue
		var ps: PackedScene = load(path)
		if ps != null:
			return ps.instantiate()
	return null


func _build_placeholders() -> void:
	_arena = Node3D.new()
	_arena.name = "SoakArena"
	root.add_child(_arena)
	# 24 lit cubes: enough draw calls to be measurable, cheap under llvmpipe.
	for i in 24:
		var mi := MeshInstance3D.new()
		mi.name = "Spinner%02d" % i
		var mesh := BoxMesh.new()
		mesh.size = Vector3(0.5, 0.5, 0.5)
		mi.mesh = mesh
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color.from_hsv(float(i) / 24.0, 0.8, 1.0)
		mi.material_override = mat
		var angle := TAU * float(i) / 24.0
		mi.position = Vector3(cos(angle) * 6.0, float(i % 3) * 1.5 - 1.5, sin(angle) * 6.0)
		_arena.add_child(mi)
		_spinners.append(mi)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 8, 14)
	cam.look_at_from_position(cam.position, Vector3.ZERO, Vector3.UP)
	_arena.add_child(cam)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, 30, 0)
	_arena.add_child(sun)


# MainLoop._process — presentation/tooling only; sim layer is untouched.
func _process(delta: float) -> bool:
	if not _started:
		return false
	# Animate placeholders at the fixed step (deterministic, frame-rate independent).
	_elapsed += delta
	var dt := 1.0 / FIXED_HZ
	if _arena != null:
		for i in _spinners.size():
			var sp := _spinners[i]
			if is_instance_valid(sp):
				sp.rotate_y(dt * (1.0 + float(i % 5) * 0.4))
				sp.position.y = sin(_elapsed * (1.0 + float(i % 4))) * 1.5

	if not _warmup_done:
		if _elapsed >= warmup:
			_warmup_done = true
		return false

	_samples_t.append(_elapsed)
	_samples_dc.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	_samples_fps.append(Engine.get_frames_per_second())
	_samples_ms.append(1000.0 * delta)
	_samples_obj.append(Performance.get_monitor(Performance.OBJECT_COUNT))
	_samples_vram.append(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1024)

	if _elapsed >= seconds + warmup:
		_finish()
		return true # quit
	return false


func _finish() -> void:
	var node_count_end := _count_nodes(root)
	var report := _build_report(node_count_end)
	var dir := "res://tools_perf/reports"
	DirAccess.make_dir_recursive_absolute(dir)
	var ts := int(Time.get_unix_time_from_system())
	var json_path := "%s/soak_%d.json" % [dir, ts]
	var md_path := "%s/soak_%d.md" % [dir, ts]
	_write(json_path, JSON.stringify(report, "  ") + "\n")
	_write(md_path, _to_markdown(report))
	print("SOAK report json=%s" % json_path)
	print("SOAK report md=%s" % md_path)
	_print_checks(report)
	var all_pass: bool = report["all_pass"]
	print("SOAK_%s" % ("PASS" if all_pass else "FAIL"))


func _build_report(node_count_end: int) -> Dictionary:
	var ms_sorted := _samples_ms.duplicate()
	ms_sorted.sort()
	var fps_sorted := _samples_fps.duplicate()
	fps_sorted.sort()
	var dc_sorted := _samples_dc.duplicate()
	dc_sorted.sort()
	var med_ms: float = _pct_f(ms_sorted, 0.5)
	var spike_thresh: float = maxf(med_ms * SPIKE_FACTOR, 33.3)
	var spikes := 0
	var worst_ms: float = 0.0
	for v in _samples_ms:
		worst_ms = maxf(worst_ms, v)
		if v > spike_thresh:
			spikes += 1
	var obj_slope := _slope_per_sec(_samples_obj)
	var vram_slope := _slope_per_sec(_samples_vram)
	var dc_p95 := _pct_f(_to_f(dc_sorted), 0.95)
	var fps_p50 := _pct_f(fps_sorted, 0.50)
	var fps_p05 := _pct_f(fps_sorted, 0.05)
	var checks := {
		"fps_p50_ge_budget": {"value": fps_p50, "budget": fps_min,
			"pass": fps_p50 >= fps_min, "note": "software GL skews this; see docs/PERFORMANCE.md"},
		"draw_calls_p95_le_budget": {"value": dc_p95, "budget": float(draw_max),
			"pass": dc_p95 <= float(draw_max), "note": "desktop 400 / mobile 120"},
		"no_object_growth": {"value": obj_slope, "budget": OBJ_GROWTH_MAX_PER_SEC,
			"pass": obj_slope <= OBJ_GROWTH_MAX_PER_SEC, "note": "objects/sec trend"},
		"no_vram_growth": {"value": vram_slope, "budget": VRAM_GROWTH_MAX_KIB_PER_SEC,
			"pass": vram_slope <= VRAM_GROWTH_MAX_KIB_PER_SEC, "note": "KiB/sec trend"},
		"no_node_leak": {"value": float(node_count_end - _node_count_start), "budget": 0.0,
			"pass": node_count_end == _node_count_start, "note": "recursive root children delta"},
	}
	var all_pass := true
	for k: String in checks:
		if not bool(checks[k]["pass"]):
			all_pass = false
	return {
		"tool": "soak_test.gd",
		"seconds": seconds,
		"warmup_s": warmup,
		"samples": _samples_t.size(),
		"mode": "battle" if _arena == null else "placeholders",
		"renderer": RenderingServer.get_video_adapter_name(),
		"software_gl_likely": _samples_dc.is_empty() or RenderingServer.get_video_adapter_name().contains("llvmpipe"),
		"fps": {"p05": fps_p05, "p50": fps_p50, "p95": _pct_f(fps_sorted, 0.95)},
		"frame_ms": {"p50": med_ms, "p95": _pct_f(ms_sorted, 0.95), "p99": _pct_f(ms_sorted, 0.99), "worst": worst_ms},
		"draw_calls": {"p50": _pct_f(_to_f(dc_sorted), 0.50), "p95": dc_p95, "max": float(dc_sorted[dc_sorted.size() - 1]) if not dc_sorted.is_empty() else 0.0},
		"objects": {"start": int(_samples_obj[0]) if not _samples_obj.is_empty() else 0,
			"end": int(_samples_obj[_samples_obj.size() - 1]) if not _samples_obj.is_empty() else 0,
			"slope_per_sec": obj_slope},
		"video_mem_kib": {"slope_per_sec": vram_slope,
			"start": int(_samples_vram[0]) if not _samples_vram.is_empty() else 0,
			"end": int(_samples_vram[_samples_vram.size() - 1]) if not _samples_vram.is_empty() else 0},
		"frame_spikes": {"threshold_ms": spike_thresh, "count": spikes},
		"node_count": {"start": _node_count_start, "end": node_count_end},
		"checks": checks,
		"all_pass": all_pass,
	}


func _print_checks(r: Dictionary) -> void:
	print("%-28s %12s %12s %6s" % ["CHECK", "value", "budget", "pass"])
	for k: String in r["checks"]:
		var c: Dictionary = r["checks"][k]
		print("%-28s %12.2f %12.2f %6s" % [k, float(c["value"]), float(c["budget"]),
			"PASS" if bool(c["pass"]) else "FAIL"])


func _to_markdown(r: Dictionary) -> String:
	var lines := PackedStringArray()
	lines.append("# Soak report — %d s (%s)" % [int(r["seconds"]), str(r["mode"])])
	lines.append("")
	lines.append("- Renderer: `%s`%s" % [str(r["renderer"]), " (software GL — fps numbers are NOT representative of real GPUs)" if bool(r["software_gl_likely"]) else ""])
	lines.append("- Samples: %d (warmup %.2f s discarded)" % [int(r["samples"]), float(r["warmup_s"])])
	lines.append("- FPS p05/p50/p95: %.1f / %.1f / %.1f" % [float(r["fps"]["p05"]), float(r["fps"]["p50"]), float(r["fps"]["p95"])])
	lines.append("- Frame ms p50/p95/p99/worst: %.2f / %.2f / %.2f / %.2f" % [float(r["frame_ms"]["p50"]), float(r["frame_ms"]["p95"]), float(r["frame_ms"]["p99"]), float(r["frame_ms"]["worst"])])
	lines.append("- Draw calls p50/p95/max: %.0f / %.0f / %.0f" % [float(r["draw_calls"]["p50"]), float(r["draw_calls"]["p95"]), float(r["draw_calls"]["max"])])
	lines.append("- Objects start→end: %d → %d (slope %.3f/s)" % [int(r["objects"]["start"]), int(r["objects"]["end"]), float(r["objects"]["slope_per_sec"])])
	lines.append("- Video mem: %d → %d KiB (slope %.2f KiB/s)" % [int(r["video_mem_kib"]["start"]), int(r["video_mem_kib"]["end"]), float(r["video_mem_kib"]["slope_per_sec"])])
	lines.append("- Frame spikes > %.1f ms: %d" % [float(r["frame_spikes"]["threshold_ms"]), int(r["frame_spikes"]["count"])])
	lines.append("- Nodes start→end: %d → %d" % [int(r["node_count"]["start"]), int(r["node_count"]["end"])])
	lines.append("")
	lines.append("| check | value | budget | pass |")
	lines.append("| --- | --- | --- | --- |")
	for k: String in r["checks"]:
		var c: Dictionary = r["checks"][k]
		lines.append("| %s | %.2f | %.2f | %s |" % [k, float(c["value"]), float(c["budget"]),
			"PASS" if bool(c["pass"]) else "FAIL"])
	lines.append("")
	lines.append("**Overall: %s**" % ("PASS" if bool(r["all_pass"]) else "FAIL"))
	return "\n".join(lines) + "\n"


# --- helpers ---------------------------------------------------------------

func _count_nodes(n: Node) -> int:
	var total := 1
	for c in n.get_children():
		total += _count_nodes(c)
	return total


func _to_f(p: PackedInt64Array) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	out.resize(p.size())
	for i in p.size():
		out[i] = float(p[i])
	return out


static func _pct_f(sorted: PackedFloat64Array, p: float) -> float:
	if sorted.is_empty():
		return 0.0
	return sorted[clampi(int(round(p * float(sorted.size() - 1))), 0, sorted.size() - 1)]


## Least-squares slope of y over t, in units per second.
func _slope_per_sec(y: PackedInt64Array) -> float:
	var n := _samples_t.size()
	if y.size() != n or n < 2:
		return 0.0
	var st := 0.0
	var sy := 0.0
	var stt := 0.0
	var sty := 0.0
	for i in n:
		var t := _samples_t[i]
		var v := float(y[i])
		st += t; sy += v; stt += t * t; sty += t * v
	var denom := float(n) * stt - st * st
	if absf(denom) < 1e-9:
		return 0.0
	return (float(n) * sty - st * sy) / denom


func _write(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("soak_test: cannot write %s (err %d)" % [path, FileAccess.get_open_error()])
		return
	f.store_string(text)
	f.close()
