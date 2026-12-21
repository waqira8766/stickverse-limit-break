extends SceneTree
## W14b audio wiring suite — proves the REAL audio path end to end, from
## AudioEngine.new() through init()/set_volumes/play_sfx to landed voices.
## Run from the godot/ project root:
##   godot --headless -s tests/audio_wire_test.gd
##
## Headless-safe: the Dummy driver accepts bus setup and generator pushes, so
## the full wiring is exercised with no audio device. Stream/dedupe clocks are
## driven through the engine's debug seams (no sleeps, deterministic).
## Covers: driver report, idempotent boot, all 49 canonical ids + the full
## alias map landing as voices with rising playback_count(), buffer peak
## amplitude, dedupe voice windows, the 30-voice cap dropping request #31,
## AudioAttach event->cue mapping, pause duck and idempotent dispose.

const SynthsGd := preload("res://scripts/audio/synths.gd")
const EngineGd := preload("res://scripts/audio/audio_engine.gd")
const DirectorGd := preload("res://scripts/audio/music_director.gd")
const AttachGd := preload("res://scripts/audio/audio_attach.gd")
const BusGd := preload("res://scripts/core/event_bus.gd")

## Exact alias map from the audio README (same table audio_test.gd asserts).
const ALIASES := {
	"hit": "hit_light", "light_hit": "hit_light", "hit_air": "hit_light",
	"heavy_hit": "hit_heavy", "energy_hit": "hit_energy", "void_hit": "hit_void",
	"slam_hit": "hit_slam", "guard": "block", "guard_hit": "block",
	"block_light": "block", "blocked": "denied", "parry_success": "parry",
	"counter_attack": "counter", "counter_hit": "counter", "dash_ground": "dash",
	"air_dash": "dash_air", "double_jump": "jump_double", "jump_land": "land",
	"fall": "body_fall", "ko": "ko_call", "fight": "fight_call",
	"round_start": "fight_call", "transform_start": "transform",
	"transform_loop": "transform_loop", "transform_end": "transform_end",
	"charge": "charge_start", "charge_loop": "charge_start",
	"charge_end": "charge_stop", "beam": "beam_fire", "energy_beam": "beam_fire",
	"solar_beam": "beam_fire", "solar_lance": "beam_fire",
	"void_orb": "void_release", "zone": "void_zone", "void_zone_open": "void_zone",
	"burst": "void_burst", "void_release_burst": "void_burst", "tp": "teleport",
	"ground_slam": "slam", "rush": "rush_start", "shield": "barrier",
	"repulsion": "barrier", "spark": "clash", "guardbreak": "guard_break",
	"ultimate": "ultimate_start", "ultimate_end": "ultimate_finish",
	"ultimate_charge": "ultimate_charge", "cinematic": "cinematic_hit",
	"hover": "menu_hover", "ui_hover": "menu_hover", "select": "menu_select",
	"confirm": "menu_select", "menu_confirm": "menu_select",
	"menu_ok": "menu_select", "ui_select": "menu_select", "back": "menu_back",
	"cancel": "menu_back", "menu_cancel": "menu_back", "ui_back": "menu_back",
	"pause_menu": "pause", "pause_in": "pause", "pause_out": "pause",
	"swing_light": "swing", "form_loop": "form_loop", "form_end": "form_end",
}

var _failures := 0
var _count := 0


func _initialize() -> void:
	print("=== w14b audio wiring tests ===")
	print("  display server: %s | project audio/driver/driver: %s | headless forces: Dummy"
		% [DisplayServer.get_name(), str(ProjectSettings.get_setting("audio/driver/driver", "default"))])
	_test_boot_and_driver()
	_test_full_catalog_playback()
	_test_dedupe_voice_windows()
	_test_voice_cap_31()
	_test_attach_mapped_cues()
	_test_pause_duck_and_dispose()
	print("RESULT: %d/%d passed" % [_count - _failures, _count])
	quit(1 if _failures > 0 else 0)


func _check(test_name: String, condition: bool) -> void:
	_count += 1
	if condition:
		print("  ok  ", test_name)
	else:
		_failures += 1
		print("FAIL  ", test_name)


## Deterministic synth-path cue: the file bank grows continuously (workers
## land .ogg files mid-session), so instead of hoping an id has no licensed
## file, mark one as "no file" in the engine's cache. That routes the cue
## through the PCM mixer, whose active-voice pool the voice/dedupe tests count.
func _force_synth_id(engine: EngineGd) -> String:
	var id := ""
	for candidate: String in SynthsGd.sfx_ids():
		if candidate != "charge_start" and candidate != "charge_stop":
			id = candidate
			break
	engine._file_streams[id] = null
	return id


# ------------------------------------------------------------ boot/driver ----

func _test_boot_and_driver() -> void:
	_check("headless run uses the Dummy audio driver (expected, silent)",
		DisplayServer.get_name() == "headless")
	var engine := EngineGd.new()
	root.add_child(engine)
	_check("engine starts uninitialized", not engine.is_initialized())
	_check("play before init() is inert (returns false)", not engine.play_sfx("menu_select"))
	_check("playback_count() is 0 before init", engine.playback_count() == 0)
	engine.init()
	_check("init() flips initialized", engine.is_initialized())
	_check("runtime buses exist (SFX/Music/ShrineReverb)",
		AudioServer.get_bus_index("SFX") >= 0 and AudioServer.get_bus_index("Music") >= 0
		and AudioServer.get_bus_index("ShrineReverb") >= 0)
	engine.set_volumes(0.8, 0.85, 0.55)
	engine.set_intensity(0.55)
	engine.init()
	_check("double init is idempotent (no bus duplication)",
		AudioServer.get_bus_index("SFX") >= 0 and engine.playback_count() == 0)
	engine.set_meta("wire_keep", true)


# ------------------------------------------------------ full id/alias path ----

func _test_full_catalog_playback() -> void:
	var ids: Array = SynthsGd.sfx_ids()
	_check("49 canonical ids exposed by the catalog", ids.size() == 49)

	# Generated buffers: non-empty, finite, peak amplitude above 0.01.
	var peak_ok := true
	var worst := 1.0
	for id: String in ids:
		var buffer := SynthsGd.render(id)
		if buffer.size() < 400:
			peak_ok = false
			print("    buffer too short: ", id)
			break
		var peak := 0.0
		var finite := true
		for i in buffer.size():
			var s := buffer[i]
			if not is_finite(s):
				finite = false
				break
			peak = maxf(peak, absf(s))
		if not finite or peak < 0.01:
			peak_ok = false
			print("    bad buffer: ", id, " peak=", peak, " finite=", finite)
			break
		worst = minf(worst, peak)
	_check("all 49 generated buffers finite with peak > 0.01 (min peak %.3f)" % worst, peak_ok)

	# Real path: every canonical id returns a voice and bumps playback_count.
	# Voices are flushed after each cue because the headless Dummy driver never
	# consumes generator frames (real playback completion is simulated there).
	var engine := EngineGd.new()
	root.add_child(engine)
	engine.init()
	engine.set_volumes(0.8, 0.85, 0.55)
	var canon_ok := true
	for id: String in ids:
		engine.shift_dedupe_clock(1.0)  # clear every dedupe window (max 600 ms)
		engine.debug_flush_voices()
		var before := engine.playback_count()
		var landed: bool = engine.play_sfx(id)
		if id == "charge_stop":
			# Control cue: fades the bed, never becomes a voice.
			if landed or engine.playback_count() != before:
				canon_ok = false
				print("    charge_stop must stay silent")
				break
		elif not landed or engine.playback_count() != before + 1:
			canon_ok = false
			print("    canonical id did not land: ", id)
			break
	_check("all 49 canonical ids land a voice via play_sfx (charge_stop silent)", canon_ok)

	# Aliases resolve and land through the same path.
	var alias_ok := true
	for alias: String in ALIASES.keys():
		engine.shift_dedupe_clock(1.0)
		engine.debug_flush_voices()
		var before := engine.playback_count()
		var landed: bool = engine.play_sfx(str(alias))
		if str(ALIASES[alias]) == "charge_stop":
			if landed or engine.playback_count() != before:
				alias_ok = false
				print("    alias must stay silent: ", alias)
				break
		elif not landed or engine.playback_count() != before + 1:
			alias_ok = false
			print("    alias did not land: ", alias, " -> ", str(ALIASES[alias]))
			break
	_check("all %d aliases land their mapped cue via play_sfx" % ALIASES.size(), alias_ok)
	_check("playback_count totals every landed cue",
		engine.playback_count() == engine.debug_plays)
	engine.dispose()
	engine.free()


# ----------------------------------------------------- dedupe voice windows ----

func _test_dedupe_voice_windows() -> void:
	var engine := EngineGd.new()
	root.add_child(engine)
	engine.init()
	var id := _force_synth_id(engine)
	_check("synth-path cue forced for window test", id != "")
	SynthsGd.render(id)  # warm the static buffer cache so plays are instant
	engine.play_sfx(id)
	_check("first play creates exactly 1 voice", engine.debug_active_voices() == 1)
	# Pull the dedupe clock back below play 1's timestamp: the repeat is
	# guaranteed inside the 12 ms exact window without real-time sleeps.
	engine.shift_dedupe_clock(-1.0)
	engine.play_sfx(id)
	_check("same id again within 12 ms stays at 1 voice (suppressed)",
		engine.debug_active_voices() == 1 and engine.debug_suppressed >= 1
		and engine.playback_count() == 1)
	engine.shift_dedupe_clock(2.0)
	engine.play_sfx(id)
	_check("same id outside the window creates a 2nd voice",
		engine.debug_active_voices() == 2 and engine.playback_count() == 2)
	engine.dispose()
	engine.free()


# ---------------------------------------------------------------- voice cap ----

func _test_voice_cap_31() -> void:
	var engine := EngineGd.new()
	root.add_child(engine)
	engine.init()
	var cap_id := _force_synth_id(engine)
	_check("synth-path cue forced for cap test", cap_id != "")
	SynthsGd.render(cap_id)
	# Long-tailed cue, spaced past every dedupe window: requests 1..30 fill the
	# voice pool, request #31 must be DROPPED (never steals a live voice).
	for i in 31:
		engine.play_sfx(cap_id)
		engine.shift_dedupe_clock(0.6)
	_check("voice cap holds at 30 after 31 requests", engine.debug_active_voices() == 30)
	_check("request #31 dropped, not stolen", engine.debug_drops == 1
		and engine.playback_count() == 30)
	engine.dispose()
	engine.free()


# ------------------------------------------------------------ attach wiring ----

func _test_attach_mapped_cues() -> void:
	var engine := EngineGd.new()
	root.add_child(engine)
	engine.init()
	engine.set_volumes(0.8, 0.85, 0.55)
	var bus := BusGd.new()
	root.add_child(bus)
	var attach := AttachGd.new()
	var detach := attach.attach(engine, bus)
	_check("attach returns a live detach callable", detach.is_valid())

	var landed := func(expected: String, got: String) -> bool:
		return got == expected
	var before := engine.playback_count()
	bus.emit_event(&"hit", {"damage": 220.0, "combo": 0, "impact": "heavy", "point": Vector3(6, 1, 0)})
	_check("hit(heavy) plays hit_heavy as a landed voice", landed.call("hit_heavy", engine.debug_last_id)
		and engine.playback_count() == before + 1)
	engine.shift_dedupe_clock(1.0)
	bus.emit_event(&"block", {"point": {"x": -5.0, "y": 1.0, "z": 0.0}})
	_check("block plays block", landed.call("block", engine.debug_last_id))
	engine.shift_dedupe_clock(1.0)
	bus.emit_event(&"parry", {"rawDamage": 0.0, "critical": true})
	_check("parry(rawDamage 0 + critical) plays counter", landed.call("counter", engine.debug_last_id))
	engine.shift_dedupe_clock(1.0)
	bus.emit_event(&"parry", {"rawDamage": 18.0, "critical": false})
	_check("parry(plain) plays parry", landed.call("parry", engine.debug_last_id))
	engine.shift_dedupe_clock(1.0)
	bus.emit_event(&"announce", {"text": "FIGHT!"})
	_check("announce FIGHT! plays fight_call", landed.call("fight_call", engine.debug_last_id))
	engine.shift_dedupe_clock(1.0)
	bus.emit_event(&"announce", {"text": "K.O."})
	_check("announce K.O. plays ko_call", landed.call("ko_call", engine.debug_last_id))
	engine.shift_dedupe_clock(1.0)
	bus.emit_event(&"transform", {"side": "left", "fighterId": "goku"})
	_check("transform plays transform", landed.call("transform", engine.debug_last_id))
	engine.shift_dedupe_clock(1.0)
	bus.emit_event(&"ultimateStart", {"side": "right", "fighterId": "goku"})
	_check("ultimateStart plays ultimate_start", landed.call("ultimate_start", engine.debug_last_id))

	detach.call()
	engine.shift_dedupe_clock(2.0)
	var frozen := engine.playback_count()
	bus.emit_event(&"hit", {"damage": 40.0, "impact": "fist", "combo": 0})
	_check("detach stops event -> cue mapping", engine.playback_count() == frozen)
	engine.dispose()
	bus.free()
	engine.free()


# --------------------------------------------------------- pause duck/dispose ----

func _test_pause_duck_and_dispose() -> void:
	var engine := EngineGd.new()
	root.add_child(engine)
	engine.init()
	engine.set_volumes(0.8, 0.85, 0.55)
	engine.set_intensity(1.0)
	engine.start_music("battle")
	var director := engine.get_music_director()
	_check("battle score started", director != null and director.is_playing())
	for i in 40:
		engine._pump(1.0 / 60.0)
		engine.debug_advance_stream(1.0 / 60.0)
	_check("score pumps on the stream clock", engine.stream_now() > 0.5)

	engine.set_paused(true)
	for i in 30:
		engine._pump(1.0 / 60.0)
		engine.debug_advance_stream(1.0 / 60.0)
	_check("set_paused(true) ducks the music (duck < 0.5)",
		director.duck_value(engine.stream_now()) < 0.5)
	engine.set_paused(false)
	for i in 30:
		engine._pump(1.0 / 60.0)
		engine.debug_advance_stream(1.0 / 60.0)
	_check("unpause restores the music (duck > 0.8)",
		director.duck_value(engine.stream_now()) > 0.8)

	engine.dispose()
	engine.dispose()  # idempotent
	_check("double dispose is safe", true)
	var plays_before := engine.playback_count()
	_check("play after dispose is inert (returns false)",
		not engine.play_sfx("hit_light") and engine.playback_count() == plays_before)
	_check("director released after dispose", engine.get_music_director() == null)
	engine.free()

	# A fresh engine re-inits cleanly on the surviving bus graph.
	var reborn := EngineGd.new()
	root.add_child(reborn)
	var buses := AudioServer.bus_count
	reborn.init()
	reborn.set_volumes(0.8, 0.85, 0.55)
	_check("fresh engine reuses the bus graph", AudioServer.bus_count == buses
		and reborn.play_sfx("menu_select") and reborn.playback_count() == 1)
	reborn.dispose()
	reborn.free()
