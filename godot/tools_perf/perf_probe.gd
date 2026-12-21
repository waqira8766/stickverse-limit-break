# perf_probe.gd — lightweight in-game performance probe.
# Ownership: godot/tools_perf/perf_probe.gd
#
# Samples engine monitors (fps, frame/process time, draw calls, object count,
# video memory) plus caller-registered custom counters (`mark` / `count`) into
# a rolling window, then reports p50/p95/p99 as JSON + a human table.
#
# Cost contract: disabled by default and hard-disabled in exported release
# templates unless explicitly force-enabled. When disabled, `_process` is
# turned off entirely — near-zero cost (one boolean check per frame is none;
# Godot does not call the callback at all).

class_name PerfProbe
extends Node

const WINDOW_SIZE: int = 600 # ~10 s of samples at 60 fps.
const VERSION: String = "1"

## Master switch. Default off; set via `enable()`.
var enabled: bool = false
## Allow enable() even in a release-template export (audited opt-in only).
var force_in_release: bool = false
## Where JSON dumps go. `res://` while developing in-repo, `user://` fallback.
var report_dir: String = "res://tools_perf/reports"

# Ring buffers (parallel arrays, oldest -> newest not preserved; we overwrite
# oldest and snapshot-sort on report — cheaper than shifting every frame).
var _fps: PackedFloat64Array = PackedFloat64Array()
var _frame_ms: PackedFloat64Array = PackedFloat64Array()
var _process_ms: PackedFloat64Array = PackedFloat64Array()
var _draw_calls: PackedInt64Array = PackedInt64Array()
var _objects: PackedInt64Array = PackedInt64Array()
var _vram_kib: PackedInt64Array = PackedInt64Array()
var _head: int = 0
var _count: int = 0

# Custom counters registered by callers.
var _marks: Dictionary = {} # label -> int occurrences
var _counts: Dictionary = {} # label -> summed n


func _ready() -> void:
	# Exported release builds must never pay for, or ship data from, the probe.
	if OS.has_feature("template_release"):
		enabled = false
		force_in_release = false
	set_process(enabled)
	DirAccess.make_dir_recursive_absolute(_resolve_report_dir())


## Explicit opt-in. Returns false if gating refused it.
func enable() -> bool:
	if OS.has_feature("template_release") and not force_in_release:
		push_warning("PerfProbe: refusing enable() in release template.")
		return false
	enabled = true
	set_process(true)
	return true


func disable() -> void:
	enabled = false
	set_process(false)


func _process(_delta: float) -> void:
	if not enabled:
		return
	_push(Engine.get_frames_per_second(),
		1000.0 * _last_frame_delta(),
		1000.0 * Performance.get_monitor(Performance.TIME_PROCESS),
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.OBJECT_COUNT),
		Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1024.0)


# Presentation-only frame delta; the probe never touches simulation state.
var _prev_usec: int = 0
func _last_frame_delta() -> float:
	var now := Time.get_ticks_usec()
	var d := 0.0166 if _prev_usec == 0 else float(now - _prev_usec) / 1e6
	_prev_usec = now
	return d


func _push(fps: float, frame_ms: float, proc_ms: float, dc: int, objs: int, vkib: float) -> void:
	var n: int = WINDOW_SIZE
	if _fps.size() < n:
		_fps.append(fps); _frame_ms.append(frame_ms); _process_ms.append(proc_ms)
		_draw_calls.append(dc); _objects.append(objs); _vram_kib.append(int(vkib))
		_head = (_head + 1) % n; _count += 1
	else:
		_fps[_head] = fps; _frame_ms[_head] = frame_ms; _process_ms[_head] = proc_ms
		_draw_calls[_head] = dc; _objects[_head] = objs; _vram_kib[_head] = int(vkib)
		_head = (_head + 1) % n


# --- Custom counters -------------------------------------------------------

## Record an occurrence of an event (e.g. mark("hit_connect")).
func mark(label: String) -> void:
	if not enabled:
		return
	_marks[label] = int(_marks.get(label, 0)) + 1


## Accumulate a quantity under a label (e.g. count("particles_spawned", 24)).
func count(label: String, n: int) -> void:
	if not enabled:
		return
	_counts[label] = int(_counts.get(label, 0)) + n


# --- Reporting -------------------------------------------------------------

## Percentile of an already-sorted copy; p in [0,1].
static func _pct(sorted: PackedFloat64Array, p: float) -> float:
	if sorted.is_empty():
		return 0.0
	var idx: int = clampi(int(round(p * float(sorted.size() - 1))), 0, sorted.size() - 1)
	return sorted[idx]


func snapshot() -> Dictionary:
	var fps_s := _fps.slice(0, _count)
	fps_s.sort()
	var fm_s := _frame_ms.slice(0, _count)
	fm_s.sort()
	var pm_s := _process_ms.slice(0, _count)
	pm_s.sort()
	var dc_s := PackedFloat64Array()
	for v in _draw_calls.slice(0, _count):
		dc_s.append(float(v))
	dc_s.sort()
	var ob_s := PackedFloat64Array()
	for v in _objects.slice(0, _count):
		ob_s.append(float(v))
	ob_s.sort()
	var vm_s := PackedFloat64Array()
	for v in _vram_kib.slice(0, _count):
		vm_s.append(float(v))
	vm_s.sort()

	var triple := func(a: PackedFloat64Array) -> Dictionary:
		return {
			"p50": snappedf(_pct(a, 0.50), 0.01),
			"p95": snappedf(_pct(a, 0.95), 0.01),
			"p99": snappedf(_pct(a, 0.99), 0.01),
			"min": snappedf(a[0] if not a.is_empty() else 0.0, 0.01),
			"max": snappedf(a[a.size() - 1] if not a.is_empty() else 0.0, 0.01),
		}
	return {
		"version": VERSION,
		"samples": _count,
		"fps": triple.call(fps_s),
		"frame_ms": triple.call(fm_s),
		"process_ms": triple.call(pm_s),
		"draw_calls": triple.call(dc_s),
		"objects": triple.call(ob_s),
		"video_mem_kib": triple.call(vm_s),
		"marks": _marks.duplicate(),
		"counts": _counts.duplicate(),
	}


## Human-readable table of the current window.
func format_table() -> String:
	var s := snapshot()
	var lines: PackedStringArray = PackedStringArray()
	lines.append("PerfProbe summary (%d samples)" % int(s["samples"]))
	lines.append("%-16s %10s %10s %10s %10s %10s" % ["metric", "min", "p50", "p95", "p99", "max"])
	for key in ["fps", "frame_ms", "process_ms", "draw_calls", "objects", "video_mem_kib"]:
		var t: Dictionary = s[key]
		lines.append("%-16s %10.2f %10.2f %10.2f %10.2f %10.2f" % [key,
			float(t["min"]), float(t["p50"]), float(t["p95"]), float(t["p99"]), float(t["max"])])
	for label: String in s["marks"]:
		lines.append("mark  %-24s x%d" % [label, int(s["marks"][label])])
	for label: String in s["counts"]:
		lines.append("count %-24s = %d" % [label, int(s["counts"][label])])
	return "\n".join(lines)


## Dump snapshot() as JSON next to the soak reports. Returns written path or "".
func dump_json(tag: String = "probe") -> String:
	var path := "%s/perf_%s_%d.json" % [_resolve_report_dir(), tag, Time.get_unix_time_from_system()]
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_warning("PerfProbe: cannot write %s" % path)
		return ""
	f.store_string(JSON.stringify(snapshot(), "  "))
	f.close()
	return path


func _resolve_report_dir() -> String:
	if report_dir.begins_with("res://") and DirAccess.dir_exists_absolute(report_dir):
		return report_dir
	DirAccess.make_dir_recursive_absolute(report_dir)
	return report_dir if DirAccess.dir_exists_absolute(report_dir) else "user://tools_perf/reports"
