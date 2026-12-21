class_name MusicDirector
extends RefCounted
## Adaptive shrine score — port of src/audio/MusicDirector.ts.
##
## Original 8-bar, 92 BPM D-hirajoshi/minor cue (Dm add9 - Bbmaj7 - Gm add9 -
## A7sus4 - Dm - Fmaj7 - Gm7 - Asus4) with the same 4 intensity bands, layer
## targets and mode caps as the browser build: menu caps at 0.36, cinematic at
## 0.9, battle runs full adaptive layers up to 1.
##
## Clock: note times are computed from the engine's audio-stream position
## (frames consumed by AudioServer via the generator playback) and scheduled
## 180 ms ahead. The per-frame pump is only a wake-up call — it can never
## shift the grid, exactly like the 25 ms interval in the TS version.
##
## Synthesis happens in the engine's job queue (budgeted per frame) because
## PCM rendering costs real time here, unlike free WebAudio nodes. The first
## bar of a cue is primed immediately at begin() so its buffers are rendered
## before the first note is due (BEGIN_LEAD runway).

const BPM := 92.0
const BEAT_SECONDS := 60.0 / BPM
const STEP_SECONDS := BEAT_SECONDS / 4.0
const STEPS_PER_BAR := 16
const BARS := 8
const STEPS_PER_LOOP := STEPS_PER_BAR * BARS
const LOOKAHEAD_SECONDS := 0.18

## Stream-time runway before the first bar becomes audible (synthesis budget).
const BEGIN_LEAD := 1.0
const SWAP_LEAD := 0.35
## How much of the cue is scheduled upfront at begin() (one bar + lookahead).
const PRIME_SECONDS := 2.78

## Ten mix layers; the engine smooths their gains toward our targets.
const LAYER_NAMES := ["drone", "pad", "bass", "perc", "koto", "lead", "choir", "bell", "air", "horn"]
const LAYER_DRONE := 0
const LAYER_PAD := 1
const LAYER_BASS := 2
const LAYER_PERC := 3
const LAYER_KOTO := 4
const LAYER_LEAD := 5
const LAYER_CHOIR := 6
const LAYER_BELL := 7
const LAYER_AIR := 8
const LAYER_HORN := 9

## Stereo seating of the ensemble (LAYER_PAN in MusicDirector.ts).
const LAYER_PAN := {
	"drone": 0.0, "pad": 0.0, "bass": 0.0, "perc": 0.05, "koto": -0.22,
	"lead": 0.14, "choir": 0.0, "bell": -0.16, "air": 0.28, "horn": 0.0,
}

const CHORDS := [
	[50, 53, 57, 64],  # Dm add9: D3 F3 A3 E4
	[46, 50, 53, 57],  # Bbmaj7: Bb2 D3 F3 A3
	[43, 46, 50, 57],  # Gm add9: G2 Bb2 D3 A3
	[45, 50, 52, 55],  # A7sus4: A2 D3 E3 G3
	[50, 53, 57, 64],
	[41, 45, 48, 52],  # Fmaj7: F2 A2 C3 E3
	[43, 46, 50, 53],  # Gm7: G2 Bb2 D3 F3
	[45, 50, 52, 57],  # Asus4: A2 D3 E3 A3
]
const BASS_ROOTS := [38, 34, 31, 33, 38, 29, 31, 33]
## Koto hook: [step, midi, velocity] per bar.
const KOTO := [
	[[0, 62, 0.55], [3, 65, 0.4], [6, 69, 0.45], [10, 65, 0.34]],
	[[0, 58, 0.45], [3, 57, 0.34], [7, 62, 0.4], [12, 65, 0.36]],
	[[0, 62, 0.45], [4, 65, 0.38], [8, 69, 0.42], [11, 70, 0.34]],
	[[2, 69, 0.44], [5, 65, 0.35], [9, 64, 0.34], [13, 62, 0.48]],
	[[0, 62, 0.5], [3, 64, 0.34], [6, 65, 0.4], [10, 69, 0.38]],
	[[0, 70, 0.42], [4, 69, 0.35], [8, 65, 0.38], [12, 64, 0.34]],
	[[0, 74, 0.36], [4, 70, 0.34], [8, 69, 0.4], [12, 65, 0.34]],
	[[0, 64, 0.36], [4, 65, 0.34], [8, 69, 0.38], [12, 62, 0.48]],
]
## Shakuhachi lead phrases: [step, midi, duration_steps, velocity] per bar.
const FLUTE := [
	[[0, 50, 9, 0.75], [11, 57, 4, 0.5]],
	[[0, 58, 7, 0.62], [9, 57, 6, 0.48]],
	[[2, 50, 7, 0.7], [10, 53, 5, 0.52]],
	[[0, 52, 5, 0.58], [7, 50, 8, 0.72]],
	[],
	[[4, 57, 7, 0.55]],
	[[0, 53, 9, 0.62]],
	[[8, 50, 7, 0.68]],
]

var _engine  ## AudioEngine (untyped to avoid a script reference cycle).
var _mode := "battle"
var _playing := false
var _scheduling := false
var _disposed := false

var _anchor := 0.0
var _step := 0
var _next_time := 0.0
var _stop_at := 0.0
var _swap_at := 0.0
var _pending_mode := ""

var _intensity_target := 0.4
var _intensity := 0.4
var _last_intensity_at := 0.0

var _fade_from := 0.0
var _fade_to := 0.0
var _fade_t0 := 0.0
var _fade_dur := 0.01
var _duck_from := 1.0
var _duck_to := 1.0
var _duck_t0 := 0.0
var _duck_dur := 0.01

var _targets := {}
var _last_targets := {}


func _init(engine, initial_intensity: float = 0.4) -> void:
	_engine = engine
	_intensity_target = clampf(initial_intensity, 0.0, 1.0)
	_intensity = _intensity_target
	for layer_name in LAYER_NAMES:
		_targets[layer_name] = 0.0
		_last_targets[layer_name] = -1.0
	_apply_layer_targets(_engine.stream_now(), true)


func set_intensity(value: float) -> void:
	_intensity_target = clampf(value, 0.0, 1.0)


func is_playing() -> bool:
	return _playing


func get_mode() -> String:
	return _mode


func step_index() -> int:
	return _step


func intensity() -> float:
	return _intensity


## Cap effective intensity per mode: menu 0.36, cinematic 0.9, battle 1.
func effective_intensity() -> float:
	var cap := 1.0
	if _mode == "menu":
		cap = 0.36
	elif _mode == "cinematic":
		cap = 0.9
	return minf(_intensity_target, cap)


func fade_value(now: float) -> float:
	var u := clampf((now - _fade_t0) / _fade_dur, 0.0, 1.0)
	return _fade_from + (_fade_to - _fade_from) * u


func duck_value(now: float) -> float:
	var u := clampf((now - _duck_t0) / _duck_dur, 0.0, 1.0)
	return _duck_from + (_duck_to - _duck_from) * u


## Start / resume / crossfade the score (AudioEngine.startMusic port).
func start(mode: String) -> void:
	if _disposed:
		return
	var now: float = _engine.stream_now()
	if not _playing:
		begin(mode, now + BEGIN_LEAD)
		return
	# Cancel a fade-out. Same mode resumes; another mode goes through swap.
	if _stop_at > 0.0:
		_stop_at = 0.0
		if _mode == mode:
			_scheduling = true
			_pending_mode = ""
			reanchor(now)
			_ramp_fade(1.0, now, 0.35)
		else:
			_pending_mode = mode
			_scheduling = false
			_swap_at = now + 0.3
			_ramp_fade(0.0, now, 0.26)
		return
	if _mode == mode and _pending_mode == "":
		_ramp_fade(1.0, now, 0.2)
		return
	# Crossfade: stop the old grid, close the fade, start the new cue at the
	# bottom of the ramp.
	_pending_mode = mode
	_scheduling = false
	_swap_at = now + 0.48
	_ramp_fade(0.0, now, 0.44)


func stop(fade_seconds: float = 0.8) -> void:
	if _disposed or (not _playing and _pending_mode == ""):
		return
	var now: float = _engine.stream_now()
	var fade := maxf(0.01, fade_seconds)
	_pending_mode = ""
	_swap_at = 0.0
	_scheduling = false
	_ramp_fade(0.0, now, fade)
	_stop_at = now + fade


## Pause duck: music drops to 28% over 0.3 s (never suspended — menus keep it).
func set_paused(paused: bool) -> void:
	if _disposed:
		return
	var now: float = _engine.stream_now()
	_ramp_duck(0.28 if paused else 1.0, now, 0.3)


func dispose() -> void:
	if _disposed:
		return
	_disposed = true
	_playing = false
	_scheduling = false
	_pending_mode = ""
	_engine = null


## Wake-up call driven by the engine's audio-stream clock. Note times are
## always derived from `now` (stream position), never from frame counts.
func pump(now: float, delta: float) -> void:
	if _disposed:
		return
	if not _playing:
		return
	if _pending_mode != "" and now >= _swap_at:
		var next := _pending_mode
		_pending_mode = ""
		begin(next, now + SWAP_LEAD)
	if _stop_at > 0.0 and now >= _stop_at:
		finish_stop()
		return
	if _scheduling:
		# A late wake-up re-anchors the grid rather than bursting past notes.
		# The primed first bar legitimately runs up to PRIME_SECONDS ahead,
		# so only an absurd horizon (real drift) re-anchors.
		if _next_time < now - 0.08 or _next_time > now + PRIME_SECONDS + 1.5:
			reanchor(now)
		var horizon := now + LOOKAHEAD_SECONDS
		var guard := 0
		while _next_time < horizon and guard < 64:
			schedule_step(_step, _next_time)
			_step += 1
			_next_time = _anchor + float(_step) * STEP_SECONDS
			guard += 1
	_update_intensity(now)
	_apply_layer_targets(now, false)


func begin(mode: String, at: float) -> void:
	_mode = mode
	_anchor = at
	_step = 0
	_next_time = at
	_scheduling = true
	_playing = true
	_stop_at = 0.0
	_pending_mode = ""
	_last_intensity_at = _engine.stream_now()
	_ramp_fade(1.0, _last_intensity_at, 0.9)
	# Prime one bar so PCM synthesis lands before the first note is due.
	var horizon := at + PRIME_SECONDS
	var guard := 0
	while _next_time < horizon and guard < 96:
		schedule_step(_step, _next_time)
		_step += 1
		_next_time = _anchor + float(_step) * STEP_SECONDS
		guard += 1


func finish_stop() -> void:
	_playing = false
	_scheduling = false
	_pending_mode = ""
	_swap_at = 0.0
	_stop_at = 0.0
	var now: float = (_engine.stream_now() if _engine != null else 0.0)
	_fade_from = 0.0
	_fade_to = 0.0
	_fade_t0 = now
	_fade_dur = 0.01


func reanchor(now: float) -> void:
	_anchor = now + 0.08
	_step = 0
	_next_time = _anchor


# ------------------------------------------------------------ scheduling ----

func schedule_step(abs_step: int, time: float) -> void:
	var step_in_loop := ((abs_step % STEPS_PER_LOOP) + STEPS_PER_LOOP) % STEPS_PER_LOOP
	var bar := step_in_loop / STEPS_PER_BAR
	var step := step_in_loop % STEPS_PER_BAR
	var loop_index := abs_step / STEPS_PER_LOOP
	var intensity := effective_intensity()
	if step == 0:
		schedule_bar(bar, time, intensity, loop_index)
	schedule_pulse(bar, step, time, intensity)


func schedule_bar(bar: int, time: float, intensity: float, loop_index: int) -> void:
	var chord: Array = CHORDS[bar]
	var bar_seconds := float(STEPS_PER_BAR) * STEP_SECONDS
	# Pad: root/fifth/colour tones, ninth sitting high and quiet.
	var pad_level := 0.036 + 0.012 * intensity
	for i in chord.size():
		var volscale := pad_level * 1.2 if i == 0 else pad_level
		_spawn_pad(float(chord[i]), time, bar_seconds * 0.92, volscale)
	# Choir bloom on the two anchor bars once the fight escalates.
	if intensity > 0.52 and (bar == 0 or bar == 4):
		_spawn_choir(float(chord[2]), time + 0.06, bar_seconds * 1.1, 1.2, 0.026 + 0.018 * intensity)
		_spawn_choir(float(chord[3]), time + 0.12, bar_seconds * 0.9, 1.1, 0.02 + 0.012 * intensity)
	if bar % 4 == 0:
		var drone_hold := bar_seconds * 4.0 * 0.88
		_spawn_drone(38.0, time, drone_hold, 2.2, 0.056)
		_spawn_drone(45.0, time, drone_hold, 2.2, 0.038)
	if bar == 0 or (bar == 4 and (_mode != "battle" or intensity > 0.3)):
		if bar == 0:
			_spawn_bowl(62.0, time, 0.24 + (0.05 if loop_index % 2 == 0 else 0.0))
			_spawn_bowl(69.0, time + 0.03, 0.13)
		else:
			_spawn_bowl(69.0, time, 0.11)
	if bar == 0 or bar == 4:
		_spawn_air(time, bar_seconds * 4.0, 0.014)
	# Koto hook: sparse at low intensity, full at high.
	var koto_index := 0
	for entry: Array in KOTO[bar]:
		var step := int(entry[0])
		var midi := float(entry[1])
		var vel := float(entry[2])
		if koto_audible(koto_index, step, intensity):
			_spawn_koto(midi, time + float(step) * STEP_SECONDS, 1.15, 0.072 * vel)
		koto_index += 1
	if bar == 7 and intensity > 0.52:
		var strum := [50.0, 57.0, 62.0]
		for i in strum.size():
			_spawn_koto(strum[i], time + 12.0 * STEP_SECONDS + float(i) * 0.017, 0.7, 0.032, true)
	# Shakuhachi-like lead, kept low so it never turns into a whistle solo.
	if lead_audible(intensity):
		for entry: Array in FLUTE[bar]:
			var flute_step := int(entry[0])
			var flute_midi := float(entry[1])
			var flute_steps := int(entry[2])
			var flute_vel := float(entry[3])
			if flute_audible(bar, intensity):
				var peak := (0.05 if _mode == "menu" else 0.085) * flute_vel
				_spawn_flute(flute_midi, time + float(flute_step) * STEP_SECONDS, float(flute_steps) * STEP_SECONDS, peak)
	if _mode == "cinematic" and bar == 0:
		_spawn_horn(38.0, time, bar_seconds * 2.6, 2.2, 0.05)


func schedule_pulse(bar: int, step: int, time: float, intensity: float) -> void:
	var root := float(BASS_ROOTS[bar])
	# Bass pulse per mode (menu roots on 1, cinematic on 1 and 3, battle
	# adaptive with offbeat pushes at higher intensity).
	if _mode == "menu":
		if step == 0:
			_spawn_bass(root, time, 0.4 + 0.2 * intensity)
	elif _mode == "cinematic":
		if step == 0 or step == 8:
			_spawn_bass(root, time, 0.48 + 0.2 * intensity)
	elif step == 0:
		_spawn_bass(root, time, 0.55 + 0.3 * intensity)
	elif intensity > 0.35 and step == 10:
		_spawn_bass(root, time, 0.45 + 0.2 * intensity)
	elif intensity > 0.7 and step == 6:
		_spawn_bass(root, time, 0.4 + 0.2 * intensity)
	if intensity > 0.55 and (bar == 3 or bar == 7) and step == 14:
		_spawn_bass(root + 7.0, time, 0.5)

	var kind := ""
	var vel := 0.0
	if _mode == "menu":
		if step == 0:
			kind = "don"
			vel = 0.14 + 0.12 * intensity
		elif step == 10 and intensity > 0.16:
			kind = "ka"
			vel = 0.08
	elif _mode == "cinematic":
		if step == 0:
			kind = "don"
			vel = 0.28 + 0.24 * intensity
		elif bar % 4 == 0 and step == 8:
			kind = "tsu"
			vel = 0.16
		elif intensity > 0.6 and bar % 2 == 1 and step == 12:
			kind = "ka"
			vel = 0.1
	else:
		var hit := battle_taiko(step, bar, intensity)
		if not hit.is_empty():
			kind = str(hit["kind"])
			vel = float(hit["velocity"])
	if kind != "":
		_spawn_taiko(kind, time, vel)
	if _mode == "battle" and intensity > 0.66 and (step == 2 or step == 6 or step == 10 or step == 14):
		_spawn_shaker(time, 0.34 + 0.2 * intensity)


## Turnaround fill on the last bar of each four-bar phrase, then the layered
## groove — exact port of MusicDirector.ts battleTaiko.
func battle_taiko(step: int, bar: int, intensity: float) -> Dictionary:
	if bar % 4 == 3 and step >= 13 and intensity > 0.6:
		if step == 15:
			return {"kind": "don", "velocity": 0.22 + 0.1 * intensity}
		return {"kind": "ka", "velocity": 0.13 + float(step - 13) * 0.02}
	if step == 0:
		return {"kind": "don", "velocity": 0.42 + 0.3 * intensity}
	if intensity > 0.22 and step == 8:
		return {"kind": "don", "velocity": 0.24 + 0.16 * intensity}
	if intensity > 0.28 and step == 3:
		return {"kind": "ka", "velocity": 0.18 + 0.1 * intensity}
	if intensity > 0.46 and step == 6:
		return {"kind": "don", "velocity": 0.2 + 0.1 * intensity}
	if intensity > 0.42 and step == 11:
		return {"kind": "ka", "velocity": 0.15}
	if intensity > 0.54 and step == 14:
		return {"kind": "ka", "velocity": 0.17}
	if intensity > 0.68 and step == 4:
		return {"kind": "shime", "velocity": 0.14}
	if intensity > 0.68 and step == 12:
		return {"kind": "shime", "velocity": 0.15}
	if intensity > 0.8 and step == 7:
		return {"kind": "tsu", "velocity": 0.14}
	return {}


# -------------------------------------------------------- layer targets ----

func koto_audible(index: int, step: int, intensity: float) -> bool:
	if _mode == "cinematic":
		return index == 0 or step == 0
	if intensity >= 0.42:
		return true
	if intensity >= 0.18:
		return index < 2
	return index == 0


func lead_audible(intensity: float) -> bool:
	if _mode == "menu":
		return intensity >= 0.2
	if _mode == "cinematic":
		return intensity >= 0.18
	return intensity >= 0.34


func flute_audible(bar: int, intensity: float) -> bool:
	if _mode == "menu":
		return bar == 0
	if _mode == "cinematic":
		return bar == 0 or bar == 2 or bar == 3
	if intensity >= 0.6:
		return true
	return bar == 0 or bar == 2


func _update_intensity(now: float) -> void:
	var dt := clampf(now - _last_intensity_at, 0.0, 0.1)
	_last_intensity_at = now
	var k := 1.0 - exp(-dt / 0.32)
	_intensity += (effective_intensity() - _intensity) * k


## Layer target curves (applyLayerTargets port). The engine smooths the actual
## gains with the same 0.35 s time constant as setTargetAtTime.
func _apply_layer_targets(now: float, immediate: bool) -> void:
	var i := clampf(_intensity, 0.0, 1.0)
	var lead_curve := _smoothstep((i - 0.3) / 0.38)
	var choir_curve := _smoothstep((i - 0.5) / 0.3)
	var horn_curve := _smoothstep((i - 0.45) / 0.35)
	_targets["drone"] = 0.95
	_targets["pad"] = 0.9
	_targets["bass"] = 0.6 + 0.4 * i
	_targets["perc"] = 0.55 + 0.45 * i
	_targets["koto"] = 0.62 + 0.38 * i
	_targets["bell"] = 1.0
	_targets["air"] = 0.85
	_targets["lead"] = (0.22 + 0.78 * lead_curve) if _mode == "menu" else lead_curve
	_targets["choir"] = (0.25 + 0.75 * choir_curve) if _mode == "menu" else choir_curve
	_targets["horn"] = horn_curve if _mode == "cinematic" else 0.0
	for idx in LAYER_NAMES.size():
		var layer_name: String = LAYER_NAMES[idx]
		var target := float(_targets[layer_name])
		if immediate:
			_engine.set_music_layer_target(idx, target)
			_last_targets[layer_name] = target
			continue
		if absf(target - float(_last_targets[layer_name])) < 0.004:
			continue
		_engine.set_music_layer_target(idx, target)
		_last_targets[layer_name] = target


static func _smoothstep(t: float) -> float:
	var x := clampf(t, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


func _ramp_fade(target: float, now: float, seconds: float) -> void:
	_fade_from = fade_value(now)
	_fade_to = maxf(0.0, target)
	_fade_t0 = now
	_fade_dur = maxf(0.01, seconds)


func _ramp_duck(target: float, now: float, seconds: float) -> void:
	_duck_from = duck_value(now)
	_duck_to = maxf(0.0, target)
	_duck_t0 = now
	_duck_dur = maxf(0.01, seconds)


# ------------------------------------------------------- note spawners ----
# Each spawner builds a cached-by-key instrument factory and hands it to the
# engine with an absolute stream time; velocity/peak become mix volume so the
# buffers stay cacheable while intensity changes continuously.

func _spawn_pad(midi: float, at: float, hold: float, volume: float) -> void:
	var key := "pad.%d.%.2f" % [int(midi), hold]
	var factory := func() -> PackedFloat32Array:
		var v := Synths.Voice.new(hold + 0.95 + 0.2, 1.0, Rng.hash_text(key) & 0x7fffffff)
		Synths.pad_note(v, midi, 0.0, hold, 0.85, 1.0)
		return Synths.finalize(v)
	_engine.spawn_music_note(key, factory, at, volume, LAYER_PAD, float(LAYER_PAN["pad"]))


func _spawn_choir(midi: float, at: float, hold: float, release: float, volume: float) -> void:
	var key := "choir.%d.%.2f.%.2f" % [int(midi), hold, release]
	var factory := func() -> PackedFloat32Array:
		var v := Synths.Voice.new(hold + release + 0.3, 1.0, Rng.hash_text(key) & 0x7fffffff)
		Synths.choir_note(v, midi, 0.0, hold, release, 1.0)
		return Synths.finalize(v)
	_engine.spawn_music_note(key, factory, at, volume, LAYER_CHOIR, float(LAYER_PAN["choir"]))


func _spawn_drone(midi: float, at: float, hold: float, release: float, volume: float) -> void:
	var key := "drone.%d.%.2f.%.2f" % [int(midi), hold, release]
	var factory := func() -> PackedFloat32Array:
		var v := Synths.Voice.new(hold + release + 0.3, 1.0, Rng.hash_text(key) & 0x7fffffff)
		Synths.drone_note(v, midi, 0.0, hold, release, 1.0)
		return Synths.finalize(v)
	_engine.spawn_music_note(key, factory, at, volume, LAYER_DRONE, float(LAYER_PAN["drone"]))


func _spawn_bowl(midi: float, at: float, volume: float) -> void:
	var key := "bowl.%d" % int(midi)
	var factory := func() -> PackedFloat32Array:
		var v := Synths.Voice.new(4.6, 1.0, Rng.hash_text(key) & 0x7fffffff)
		Synths.bowl(v, midi, 0.0, 1.0)
		return Synths.finalize(v)
	_engine.spawn_music_note(key, factory, at, volume, LAYER_BELL, float(LAYER_PAN["bell"]))


func _spawn_air(at: float, duration: float, volume: float) -> void:
	var key := "air.%.2f" % duration
	var factory := func() -> PackedFloat32Array:
		var v := Synths.Voice.new(duration + 0.4, 1.0, Rng.hash_text(key) & 0x7fffffff)
		Synths.air_swell(v, 0.0, duration, 1.0)
		return Synths.finalize(v)
	_engine.spawn_music_note(key, factory, at, volume, LAYER_AIR, float(LAYER_PAN["air"]))


func _spawn_koto(midi: float, at: float, decay: float, volume: float, shamisen := false) -> void:
	var timbre := "shamisen" if shamisen else "koto"
	var key := "%s.%d.%.2f" % [timbre, int(midi), decay]
	var factory := func() -> PackedFloat32Array:
		var v := Synths.Voice.new(decay + 0.3, 1.0, Rng.hash_text(key) & 0x7fffffff)
		Synths.pluck(v, midi, 0.0, decay, 1.0, timbre)
		return Synths.finalize(v)
	_engine.spawn_music_note(key, factory, at, volume, LAYER_KOTO, float(LAYER_PAN["koto"]))


func _spawn_flute(midi: float, at: float, duration: float, volume: float) -> void:
	var key := "flute.%d.%.3f" % [int(midi), duration]
	var factory := func() -> PackedFloat32Array:
		var v := Synths.Voice.new(duration + 0.7, 1.0, Rng.hash_text(key) & 0x7fffffff)
		Synths.shakuhachi(v, midi, 0.0, duration, 1.0, 1.0)
		return Synths.finalize(v)
	_engine.spawn_music_note(key, factory, at, volume, LAYER_LEAD, float(LAYER_PAN["lead"]))


func _spawn_bass(midi: float, at: float, volume: float) -> void:
	var key := "bass.%d" % int(midi)
	var factory := func() -> PackedFloat32Array:
		var v := Synths.Voice.new(0.9, 1.0, Rng.hash_text(key) & 0x7fffffff)
		Synths.bass_pulse(v, midi, 0.0, 1.0)
		return Synths.finalize(v)
	_engine.spawn_music_note(key, factory, at, volume, LAYER_BASS, float(LAYER_PAN["bass"]))


func _spawn_taiko(kind: String, at: float, volume: float) -> void:
	var key := "taiko.%s" % kind
	var factory := func() -> PackedFloat32Array:
		var v := Synths.Voice.new(0.7, 1.0, Rng.hash_text(key) & 0x7fffffff)
		Synths.taiko(v, kind, 0.0, 1.0)
		return Synths.finalize(v)
	_engine.spawn_music_note(key, factory, at, volume, LAYER_PERC, float(LAYER_PAN["perc"]))


func _spawn_shaker(at: float, volume: float) -> void:
	var key := "shaker"
	var factory := func() -> PackedFloat32Array:
		var v := Synths.Voice.new(0.2, 1.0, Rng.hash_text(key) & 0x7fffffff)
		Synths.shaker(v, 0.0, 1.0)
		return Synths.finalize(v)
	_engine.spawn_music_note(key, factory, at, volume, LAYER_PERC, float(LAYER_PAN["perc"]))


func _spawn_horn(midi: float, at: float, hold: float, release: float, volume: float) -> void:
	var key := "horn.%d.%.2f" % [int(midi), hold]
	var factory := func() -> PackedFloat32Array:
		var v := Synths.Voice.new(hold + release + 0.3, 1.0, Rng.hash_text(key) & 0x7fffffff)
		Synths.horn_note(v, midi, 0.0, hold, release, 1.0)
		return Synths.finalize(v)
	_engine.spawn_music_note(key, factory, at, volume, LAYER_HORN, float(LAYER_PAN["horn"]))
