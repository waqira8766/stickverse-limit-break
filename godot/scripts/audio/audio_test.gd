extends SceneTree
## W14 audio suite — run from the godot/ project root:
##   godot --headless -s scripts/audio/audio_test.gd
##
## Headless-safe: no audio device required (the dummy driver accepts bus setup
## and generator pushes; the stream clock is driven through the debug seam).
## Covers: full id catalog + alias map, render smoke, dedupe windows, charge
## bed, voice cap with drop policy, double init/dispose survival, event-bus
## wiring, and the adaptive music scheduler (mode caps, crossfade, stop).

const SynthsGd := preload("res://scripts/audio/synths.gd")
const EngineGd := preload("res://scripts/audio/audio_engine.gd")
const DirectorGd := preload("res://scripts/audio/music_director.gd")
const AttachGd := preload("res://scripts/audio/audio_attach.gd")
const BusGd := preload("res://scripts/core/event_bus.gd")

var _failures := 0
var _count := 0


func _initialize() -> void:
	print("=== w14 audio tests ===")
	_test_catalog()
	_test_render_smoke()
	_test_engine_init_dedupe_and_charge()
	_test_voice_cap()
	_test_attach_wiring()
	_test_music_director()
	_test_dispose_survival()
	print("RESULT: %d/%d passed" % [_count - _failures, _count])
	quit(1 if _failures > 0 else 0)


func _check(test_name: String, condition: bool) -> void:
	_count += 1
	if condition:
		print("  ok  ", test_name)
	else:
		_failures += 1
		print("FAIL  ", test_name)


# --------------------------------------------------------------- catalog ----

func _test_catalog() -> void:
	var ids: Array = SynthsGd.sfx_ids()
	_check("49 canonical ids (README tables + attach-only cues + fallback)", ids.size() == 49)
	var catalog_ok := true
	for id: String in ids:
		var resolved: Dictionary = SynthsGd.resolve(id)
		if resolved["id"] != id or bool(resolved["unknown"]):
			catalog_ok = false
			break
		var m: Dictionary = resolved["meta"]
		if str(m.get("family", "")) == "" or float(m.get("duration", 0.0)) <= 0.0:
			catalog_ok = false
			break
	_check("every canonical id resolves to itself with full meta", catalog_ok)
	_check("fallback is directly selectable", SynthsGd.resolve("fallback")["id"] == "fallback")

	# Exact alias map from src/audio/README.md.
	var expect := {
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
		"swing_light": "swing",
		# form_loop/form_end are canonical ids in the TS library too — the
		# SFX_LIBRARY lookup wins over their (dead) alias entries, so they
		# resolve to themselves exactly like in resolveSfx.
		"form_loop": "form_loop", "form_end": "form_end",
	}
	var aliases_ok := true
	for alias: String in expect.keys():
		var resolved: Dictionary = SynthsGd.resolve(alias)
		if resolved["id"] != expect[alias] or bool(resolved["unknown"]):
			aliases_ok = false
			print("    alias mismatch: ", alias, " -> ", resolved["id"], " (want ", expect[alias], ")")
			break
	_check("all %d aliases map to their canonical cue" % expect.size(), aliases_ok)

	# Token guessing for unknown ids (never throws, never silent).
	_check("token guess: ult -> ultimate_start", SynthsGd.resolve("ult")["id"] == "ultimate_start")
	_check("token guess: menu_thing -> menu_hover", SynthsGd.resolve("menu_thing")["id"] == "menu_hover")
	_check("token guess: guard_x -> guard_up", SynthsGd.resolve("guard_x")["id"] == "guard_up")
	_check("token guess: solar_thing -> beam_fire", SynthsGd.resolve("solar_thing")["id"] == "beam_fire")
	var weird: Dictionary = SynthsGd.resolve("zzz_weird")
	_check("unknown id falls back and is flagged", weird["id"] == "fallback" and bool(weird["unknown"]))
	_check("is_known accepts canonical + alias", SynthsGd.is_known("hit_slam") and SynthsGd.is_known("guardbreak"))
	_check("is_known rejects unknown", not SynthsGd.is_known("zzz_weird"))


# ---------------------------------------------------------- render smoke ----

func _test_render_smoke() -> void:
	var ids := ["swing", "swing_heavy", "hit_light", "hit_heavy", "hit_void", "block",
		"parry", "counter", "dash", "jump", "charge_tick", "guard_break", "denied",
		"menu_hover", "rush_start", "barrier", "fallback"]
	var all_ok := true
	var total_samples := 0
	for id: String in ids:
		var buffer := SynthsGd.render(id)
		total_samples += buffer.size()
		if buffer.size() < 400:
			all_ok = false
			print("    buffer too short: ", id)
			break
		var peak := 0.0
		var finite := true
		for i in range(0, buffer.size(), 97):
			var s := buffer[i]
			if not is_finite(s):
				finite = false
				break
			peak = maxf(peak, absf(s))
		if not finite or peak < 0.01 or peak > 2.0:
			all_ok = false
			print("    bad buffer: ", id, " peak=", peak, " finite=", finite)
			break
	_check("rendered cues non-empty, finite, sane peak (%d samples)" % total_samples, all_ok)

	# Determinism: two fresh voices for the same cue are bit-identical.
	var a := SynthsGd.Voice.new(0.4, 1.0, 7)
	var b := SynthsGd.Voice.new(0.4, 1.0, 7)
	SynthsGd._render_cue("hit_light", a)
	SynthsGd._render_cue("hit_light", b)
	var identical := a.buf.size() == b.buf.size()
	if identical:
		for i in a.buf.size():
			if a.buf[i] != b.buf[i]:
				identical = false
				break
	_check("cue synthesis is deterministic per seed", identical)
	_check("render cache returns the same buffer", SynthsGd.render("hit_light") == SynthsGd.render("hit_light"))


# ------------------------------------------- init, volumes, dedupe, charge ----

func _test_engine_init_dedupe_and_charge() -> void:
	var engine := EngineGd.new()
	root.add_child(engine)
	var buses_before := AudioServer.bus_count
	engine.init()
	_check("init creates the runtime bus set (+3 buses +6 pan buses)", AudioServer.bus_count == buses_before + 9)
	_check("SFX/Music/ShrineReverb buses exist",
		AudioServer.get_bus_index("SFX") >= 0 and AudioServer.get_bus_index("Music") >= 0
		and AudioServer.get_bus_index("ShrineReverb") >= 0)
	var master := AudioServer.get_bus_index("Master")
	_check("master chain has compressor + hard limiter",
		engine._find_effect_index(master, "sv_compressor") >= 0 and engine._find_effect_index(master, "sv_limiter") >= 0)
	var effects_before := AudioServer.get_bus_effect_count(master)
	var buses_after_init := AudioServer.bus_count
	engine.init()
	_check("double init is idempotent (buses + effects unchanged)",
		AudioServer.bus_count == buses_after_init and AudioServer.get_bus_effect_count(master) == effects_before)

	# Volume ramp: 60 ms linear ramp of the pow(v, 1.3) perceptual curve.
	engine.set_volumes(0.5, 1.0, 0.0)
	engine._pump(0.1)
	var want_master := linear_to_db(pow(0.5, 1.3))
	_check("master volume ramps to the perceptual target",
		absf(AudioServer.get_bus_volume_db(master) - want_master) < 0.5)
	_check("music volume 0 is respected exactly (-80 dB)",
		AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Music")) <= -79.9)
	engine.set_volumes(0.8, 0.85, 0.55)
	engine._pump(0.1)

	# Exact-id window: same id within 12 ms is suppressed.
	engine.play_sfx("menu_select")
	_check("first play lands", engine.debug_plays == 1 and engine.debug_last_id == "menu_select")
	engine.play_sfx("menu_select")
	_check("in-window repeat suppressed (exact 12 ms)", engine.debug_plays == 1 and engine.debug_suppressed == 1)
	engine.shift_dedupe_clock(0.1)
	engine.play_sfx("menu_select")
	_check("out-of-window repeat plays", engine.debug_plays == 2)

	# Family windows: impact 14 ms, parry 60-80 ms.
	engine.shift_dedupe_clock(0.1)
	engine.play_sfx("hit_light")
	var plays := engine.debug_plays
	engine.play_sfx("hit_heavy")
	_check("impact family suppresses a follow-up heavy", engine.debug_plays == plays)
	engine.shift_dedupe_clock(0.03)
	engine.play_sfx("hit_heavy")
	_check("impact family clears after 14 ms", engine.debug_plays == plays + 1)
	engine.play_sfx("parry")
	plays = engine.debug_plays
	engine.play_sfx("counter")
	_check("parry family suppresses an immediate counter", engine.debug_plays == plays)
	engine.shift_dedupe_clock(0.09)
	engine.play_sfx("counter")
	_check("counter plays after the parry window", engine.debug_plays == plays + 1)

	# Unknown id resolves to fallback and plays (never breaks the game).
	engine.shift_dedupe_clock(0.1)
	engine.play_sfx("zzz_weird")
	_check("unknown id plays the fallback cue", engine.debug_last_id == "fallback")

	# Charge bed: start opens it, charge_stop is a silent control cue, pause
	# stops it (README "Charge bed").
	engine.shift_dedupe_clock(0.2)
	engine.play_sfx("charge_start")
	_check("charge_start opens the bed", engine.debug_charge_active())
	var plays_before_stop := engine.debug_plays
	engine.play_sfx("charge_stop")
	_check("charge_stop is silent control (no extra play)", engine.debug_plays == plays_before_stop)
	_check("charge_stop fades the bed", not engine.debug_charge_active())
	engine.shift_dedupe_clock(0.2)
	engine.play_sfx("charge_start")
	engine.set_paused(true)
	_check("pause stops the charge bed", not engine.debug_charge_active())
	engine.debug_advance_stream(0.4)
	engine._pump(0.016)
	_check("pause ducks music to 28%", engine.get_music_director() != null \
		and engine.get_music_director().duck_value(engine.stream_now()) < 0.5)
	engine.set_paused(false)

	# dispose is exercised last in _test_dispose_survival.
	engine.set_meta("w14_keep", true)


# ---------------------------------------------------------------- voices ----

func _test_voice_cap() -> void:
	var engine := EngineGd.new()
	root.add_child(engine)
	engine.init()
	engine.debug_plays = 0
	engine.debug_drops = 0
	# The cap test must run through the synthesis path, so pick a long-tailed
	# cue that has no licensed res://assets/audio/sfx/<id>.ogg replacement
	# (the engine prefers files when present, exactly as specified).
	var cap_id := ""
	for candidate in ["ultimate_start", "transform_end", "void_zone", "charge_start", "beam_fire"]:
		if not ResourceLoader.exists("res://assets/audio/sfx/%s.ogg" % candidate):
			cap_id = str(candidate)
			break
	if cap_id == "":
		print("  skip  voice cap (every long cue has a licensed file)")
		engine.dispose()
		engine.free()
		return
	# 40 plays at 0.6 s spacing stay inside the ~6 s tail, so the 30-voice
	# cap must bite and drop the excess rather than stealing a voice.
	for i in 40:
		engine.play_sfx(cap_id)
		engine.shift_dedupe_clock(0.6)
	_check("voice cap holds at 30 (%s)" % cap_id, engine.debug_active_voices() == 30)
	_check("excess cues dropped, not stolen", engine.debug_drops == 10 and engine.debug_plays == 30)
	engine.dispose()
	engine.free()


# ---------------------------------------------------------------- attach ----

func _test_attach_wiring() -> void:
	var engine := EngineGd.new()
	root.add_child(engine)
	engine.init()
	# Same script as the SvcEvents autoload; a fresh instance keeps the test
	# isolated from any other subscriber.
	var bus := BusGd.new()
	root.add_child(bus)
	var attach := AttachGd.new()
	var detach := attach.attach(engine, bus)
	_check("attach returns a detach callable", detach.is_valid())
	_check("re-attach is idempotent", attach.attach(engine, bus) == detach)

	bus.emit_event(&"hit", {"damage": 200.0, "combo": 0, "impact": "heavy", "point": Vector3(6, 1, 0)})
	_check("hit impact heavy -> hit_heavy", engine.debug_last_id == "hit_heavy")
	engine.shift_dedupe_clock(0.05)
	bus.emit_event(&"hit", {"damage": 40.0, "combo": 2, "impact": "energy", "x": -6.0, "y": 1.0, "z": 0.0})
	_check("hit impact energy -> hit_energy (flattened payload)", engine.debug_last_id == "hit_energy")
	engine.shift_dedupe_clock(0.05)
	bus.emit_event(&"hit", {"damage": 30.0, "impact": "fist"})
	_check("hit default -> hit_light", engine.debug_last_id == "hit_light")
	engine.shift_dedupe_clock(0.05)
	bus.emit_event(&"block", {"point": {"x": -5.0, "y": 1.0, "z": 0.0}})
	_check("block event -> block", engine.debug_last_id == "block")
	engine.shift_dedupe_clock(0.05)
	bus.emit_event(&"parry", {"rawDamage": 0.0, "critical": true})
	_check("parry rawDamage 0 + critical -> counter", engine.debug_last_id == "counter")
	engine.shift_dedupe_clock(0.15)
	bus.emit_event(&"parry", {"rawDamage": 30.0, "critical": false})
	_check("plain parry -> parry", engine.debug_last_id == "parry")

	engine.shift_dedupe_clock(0.5)
	bus.emit_event(&"announce", {"text": "FIGHT!"})
	_check("announce FIGHT! -> fight_call", engine.debug_last_id == "fight_call")
	engine.shift_dedupe_clock(0.5)
	bus.emit_event(&"announce", {"text": "K.O."})
	_check("announce K.O. -> ko_call", engine.debug_last_id == "ko_call")
	engine.shift_dedupe_clock(0.5)
	bus.emit_event(&"announce", {"text": "DOUBLE K.O."})
	_check("announce DOUBLE K.O. -> ko_call", engine.debug_last_id == "ko_call")
	engine.shift_dedupe_clock(0.5)
	bus.emit_event(&"announce", {"text": "GUARD BREAK"})
	_check("announce GUARD BREAK -> guard_break", engine.debug_last_id == "guard_break")
	engine.shift_dedupe_clock(0.5)
	bus.emit_event(&"announce", {"text": "TIME"})
	_check("other announcements stay silent", engine.debug_last_id == "guard_break")

	engine.shift_dedupe_clock(0.5)
	bus.emit_event(&"combo", {"hits": 10})
	_check("combo 10 -> combo_accent", engine.debug_last_id == "combo_accent")
	engine.shift_dedupe_clock(0.3)
	bus.emit_event(&"combo", {"hits": 7})
	_check("combo 7 stays silent (not a multiple of 5)", engine.debug_last_id == "combo_accent")

	engine.shift_dedupe_clock(0.3)
	bus.emit_event(&"sfx", {"id": "menu_hover", "volume": 0.5})
	_check("sfx event passes id/volume through", engine.debug_last_id == "menu_hover")

	engine.shift_dedupe_clock(0.6)
	bus.emit_event(&"ultimateStart", {"side": "left", "fighterId": "shiro"})
	_check("ultimateStart -> ultimate_start", engine.debug_last_id == "ultimate_start")
	engine.shift_dedupe_clock(0.7)
	bus.emit_event(&"ultimateEnd", {"side": "right"})
	_check("ultimateEnd -> ultimate_finish", engine.debug_last_id == "ultimate_finish")
	engine.shift_dedupe_clock(0.7)
	bus.emit_event(&"transform", {"side": "left", "fighterId": "goku"})
	_check("transform -> transform", engine.debug_last_id == "transform")

	engine.shift_dedupe_clock(0.5)
	bus.emit_event(&"fighterEvent", {"side": "left", "type": "chargeStart"})
	_check("fighterEvent chargeStart opens the bed", engine.debug_charge_active())
	bus.emit_event(&"fighterEvent", {"side": "left", "type": "chargeTick"})
	bus.emit_event(&"fighterEvent", {"side": "left", "type": "chargeTick"})
	_check("every second chargeTick plays charge_tick", engine.debug_last_id == "charge_tick")
	engine.shift_dedupe_clock(0.1)
	bus.emit_event(&"fighterEvent", {"side": "right", "type": "transformEnd"})
	_check("fighterEvent transformEnd -> transform_end", engine.debug_last_id == "transform_end")
	engine.shift_dedupe_clock(0.4)
	bus.emit_event(&"fighterEvent", {"side": "right", "type": "formEnd"})
	_check("fighterEvent formEnd -> form_end", engine.debug_last_id == "form_end")

	# Detach: events stop landing even with the dedupe windows wide open.
	detach.call()
	engine.shift_dedupe_clock(2.0)
	var before := engine.debug_plays
	bus.emit_event(&"hit", {"damage": 50.0, "impact": "light", "combo": 0})
	bus.emit_event(&"announce", {"text": "FIGHT!"})
	bus.emit_event(&"sfx", {"id": "menu_select"})
	_check("detach stops event handling", engine.debug_plays == before)
	engine.dispose()
	bus.free()
	engine.free()


# ----------------------------------------------------------------- music ----

func _test_music_director() -> void:
	var engine := EngineGd.new()
	root.add_child(engine)
	engine.init()
	engine.set_intensity(1.0)
	engine.start_music("menu")
	var director := engine.get_music_director()
	_check("start_music creates the director", director != null)
	_check("menu mode selected", director.get_mode() == "menu")
	_check("menu is playing", director.is_playing())
	_check("menu caps effective intensity at 0.36", director.effective_intensity() <= 0.36)

	# Drive the scheduler on the stream clock (the pump is a wake-up call).
	for i in 80:
		engine._pump(1.0 / 60.0)
		engine.debug_advance_stream(1.0 / 60.0)
	_check("primed bar scheduled the step grid", director.step_index() >= 16)
	_check("stream clock advanced", engine.stream_now() > 1.0)

	# Crossfade to battle (0.44 s fade out + swap).
	engine.start_music("battle")
	for i in 80:
		engine._pump(1.0 / 60.0)
		engine.debug_advance_stream(1.0 / 60.0)
	_check("crossfade lands on battle mode", director.get_mode() == "battle" and director.is_playing())
	_check("battle intensity cap is 1.0", director.effective_intensity() <= 1.0)
	_check("perc layer target rises with intensity",
		engine._layer_targets[DirectorGd.LAYER_PERC] > 0.9)

	# Cinematic caps at 0.9 and drops the groove for choir/horn swells.
	engine.start_music("cinematic")
	for i in 80:
		engine._pump(1.0 / 60.0)
		engine.debug_advance_stream(1.0 / 60.0)
	_check("cinematic mode swaps in", director.get_mode() == "cinematic")
	_check("cinematic caps effective intensity at 0.9", director.effective_intensity() <= 0.9)

	# Pause duck on the music path.
	engine.set_paused(true)
	for i in 20:
		engine._pump(1.0 / 60.0)
		engine.debug_advance_stream(1.0 / 60.0)
	_check("pause ducks music to 28%", director.duck_value(engine.stream_now()) < 0.5)
	engine.set_paused(false)

	# stop_music fades out on the requested ramp.
	engine.stop_music(0.2)
	for i in 30:
		engine._pump(1.0 / 60.0)
		engine.debug_advance_stream(1.0 / 60.0)
	_check("stop fades the score out", not director.is_playing())

	# Resume same mode from a stopped state re-begins the cue.
	engine.start_music("battle")
	engine._pump(1.0 / 60.0)
	_check("restart after stop resumes playing", director.is_playing() and director.get_mode() == "battle")
	engine.dispose()
	engine.free()


# --------------------------------------------------------------- dispose ----

func _test_dispose_survival() -> void:
	# The engine kept from the init test: dispose must be terminal, safe to
	# repeat, and leave the bus graph usable (a future engine reuses buses).
	var engine: EngineGd = null
	for child in root.get_children():
		if child is EngineGd and child.has_meta("w14_keep"):
			engine = child
			break
	_check("kept engine found for dispose test", engine != null)
	if engine == null:
		return
	var plays_before := engine.debug_plays
	engine.dispose()
	engine.dispose()
	_check("double dispose is safe", true)
	engine.play_sfx("hit_light")
	engine.play_sfx("menu_select")
	engine.start_music("battle")
	_check("calls after dispose are inert", engine.debug_plays == plays_before \
		and engine.get_music_director() == null)
	_check("buses survive dispose for the next engine",
		AudioServer.get_bus_index("SFX") >= 0 and AudioServer.get_bus_index("Music") >= 0)
	engine.free()
	# A fresh engine re-inits on the surviving bus graph without duplicating.
	var reborn := EngineGd.new()
	root.add_child(reborn)
	var buses_now := AudioServer.bus_count
	reborn.init()
	reborn.play_sfx("menu_back")
	_check("fresh engine reuses the bus graph", AudioServer.bus_count == buses_now \
		and reborn.debug_plays == 1)
	reborn.dispose()
	reborn.free()
