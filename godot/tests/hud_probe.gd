extends Node
## HUD render probe — instantiates scenes/ui/hud.tscn, pins a static mid-fight
## state into it (the exact update()/advance() calls fight_scene.gd must make)
## and saves a PNG after the HUD settles. Run under xvfb:
##   xvfb-run godot --path . --rendering-method gl_compatibility \
##     --resolution 1280x720 res://scenes/hud_probe.tscn
## Output path: HUD_PROBE_OUT env var (default /tmp/opencode/hud_probe.png).

const HudScene := preload("res://scenes/ui/hud.tscn")

var _hud: BattleHud
var _frames := 0


func _ready() -> void:
	_hud = HudScene.instantiate() as BattleHud
	add_child(_hud)
	_hud.update(_p1(), _p2(), _battle())


func _process(_delta: float) -> void:
	_frames += 1
	# Same per-frame cadence the wired fight scene uses.
	_hud.update(_p1(), _p2(), _battle())
	_hud.advance(1.0 / 60.0)
	if _frames == 30:
		_capture()


func _capture() -> void:
	var out := OS.get_environment("HUD_PROBE_OUT")
	if out.is_empty():
		out = "/tmp/opencode/hud_probe.png"
	var img := get_viewport().get_texture().get_image()
	img.save_png(out)
	print("HUD_PROBE_SAVED %s %dx%d" % [out, img.get_width(), img.get_height()])
	get_tree().quit(0)


## Static mid-fight state — real FighterSim contract keys (CONTRACTS.md).
func _p1() -> Dictionary:
	return {
		"x": -1.2, "y": 0.0, "z": 0.0, "vx": 0.0, "vy": 0.0, "vz": 0.0,
		"facing": 1, "state": "attack", "state_age": 6, "move_id": "goku_n1",
		"move_tick": 6, "health": 620.0, "max_health": 1000.0, "meter": 72.0,
		"energy": 40.0, "combo_hits": 3, "airborne": false, "grounded": true,
		"crouching": false, "blocking": false, "transform_ticks_left": 0,
		"form_index": 0, "hitstun_ticks": 0, "knockdown_ticks": 0,
		"invuln_ticks": 0, "rounds_won": 1,
	}


func _p2() -> Dictionary:
	return {
		"x": 1.2, "y": 0.0, "z": 0.0, "vx": 0.0, "vy": 0.0, "vz": 0.0,
		"facing": -1, "state": "hitstun", "state_age": 4, "move_id": "",
		"move_tick": 0, "health": 415.0, "max_health": 1000.0, "meter": 31.0,
		"energy": 12.0, "combo_hits": 0, "airborne": false, "grounded": true,
		"crouching": false, "blocking": false, "transform_ticks_left": 0,
		"form_index": 0, "hitstun_ticks": 8, "knockdown_ticks": 0,
		"invuln_ticks": 0, "rounds_won": 0,
	}


func _battle() -> Dictionary:
	return {
		"round": 2, "rounds_to_win": 2, "max_rounds": 3, "phase": "fight",
		"paused": false, "cinematic": false, "round_timer_ticks": 74 * 60,
		"round_time_seconds": 74, "winner": -1, "match_winner": -1,
		"hitstop_ticks": 0, "screen_shake": 0,
	}
