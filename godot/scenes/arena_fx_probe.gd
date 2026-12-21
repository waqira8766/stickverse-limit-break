extends Node3D
## Probe scene (W27-owned): instantiates ArenaFx.build_for_stage for every
## stage universe in a real GL context, captures one PNG per stage, and logs
## per-stage brightness/variance so shader compile + visual presence is
## verifiable evidence. Run:
##   xvfb-run godot --path . res://scenes/arena_fx_probe.tscn -- --out=res://docs/evidence/arena_fx_probe

const OUT_DIR := "docs/evidence/arena_fx_probe"
const STAGES := ["celestial", "dragonball", "onepiece", "naruto", "jojo", "bleach"]

var _idx := 0
var _fx: RefCounted = null
var _root: Node3D = null
var _frames := 0
var _results: Array[String] = []


func _ready() -> void:
	_next_stage()


func _next_stage() -> void:
	if _root != null:
		_capture(_stage_name())
		_root.queue_free()
		_root = null
	if _fx != null:
		_fx.dispose()
		_fx = null
	if _idx >= STAGES.size():
		_finish()
		return
	var id: String = STAGES[_idx]
	var fx_script: GDScript = load("res://scripts/vfx/arena_fx.gd")
	_fx = fx_script.new()
	_root = _fx.build_for_stage(id, _palette_for(id), 2)
	assert(_root != null, "build_for_stage returned null for " + id)
	assert(_root.get_child_count() > 0, "no children for " + id)
	add_child(_root)
	_idx += 1
	_frames = 0


func _stage_name() -> String:
	return STAGES[_idx - 1]


func _process(_dt: float) -> void:
	if _fx == null or _root == null:
		return
	_fx.update(_dt, Time.get_ticks_msec() / 1000.0)
	_frames += 1
	if _frames == 30:
		_next_stage()


func _capture(id: String) -> void:
	var img := get_viewport().get_texture().get_image()
	var path := "%s/stage_%s.png" % [OUT_DIR, id]
	DirAccess.make_dir_recursive_absolute("res://" + OUT_DIR)
	img.save_png("res://" + path)
	# brightness / variance stats over a downscaled sample
	var small := img.duplicate()
	small.resize(64, 64)
	var sum := 0.0
	var sum2 := 0.0
	for y in 64:
		for x in 64:
			var l: float = small.get_pixel(x, y).get_luminance()
			sum += l
			sum2 += l * l
	var mean := sum / 4096.0
	var varc := sum2 / 4096.0 - mean * mean
	_results.append("%s: %s (%d bytes) mean=%.3f variance=%.4f" % [
		id, path, FileAccess.open("res://" + path, FileAccess.READ).get_length(), mean, varc])


func _finish() -> void:
	print("ARENA_FX_PROBE_BEGIN")
	for r in _results:
		print(r)
	print("ARENA_FX_PROBE_END")
	get_tree().quit()


func _palette_for(id: String) -> Dictionary:
	return {
		"sky": {"top": Color("#1a1938"), "mid": Color("#5a466f"), "horizon": Color("#f3a466"), "sun": Color("#ffe6b0")},
		"tint": Color("#4b2731"),
		"water_color": Color("#2a7f9c"), "deep_color": Color("#0a2a42"),
		"energy": Color("#ffcf5c"),
		"panel_tints": [Color("#fff1dc"), Color("#ffd9e8")],
	}
