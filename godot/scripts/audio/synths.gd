class_name Synths
extends RefCounted
## Procedural SFX + instrument bank — port of src/audio/{SfxLibrary,instruments,dsp}.ts.
##
## Zero assets, zero network: every cue is rendered at runtime from oscillators,
## filtered noise, FM and envelopes into mono PCM float buffers at SYNTH_RATE.
## The engine resamples/pans/voices them at mix time, mirroring the WebAudio
## node graph of the browser build (band-passed noise sweeps, FM zaps, sub
## drops, taiko/bowl/gong clusters).
##
## Determinism: tables and cue buffers come from the seeded core Rng, so a cue
## rendered twice is bit-identical (presentation layer, never sim state).
##
## Parameter automation runs on BLOCK-sample control blocks (2.9 ms): frequency
## sweeps and envelopes are piecewise-exponential between block edges and
## linear inside, which matches the WebAudio automation within audibility.

const SYNTH_RATE := 22050
const INV_RATE := 1.0 / 22050.0
const BLOCK := 64
const LUT_SIZE := 2048
const LUT_MASK := LUT_SIZE - 1

## Oscillator shapes (SINE uses the sine LUT, tables use koto/shamisen LUTs).
const SINE := 0
const TRIANGLE := 1
const SAW := 2
const SQUARE := 3
const TABLE_KOTO := 4
const TABLE_SHAMISEN := 5

## Biquad filter kinds (RBJ cookbook; bandpass is the 0 dB-peak variant used
## by the WebAudio BiquadFilterNode so Q behaviour matches the TS engine).
const F_LOWPASS := 0
const F_HIGHPASS := 1
const F_BANDPASS := 2
const F_PEAKING := 3

static var _sin := PackedFloat32Array()
static var _noise := PackedFloat32Array()
static var _koto := PackedFloat32Array()
static var _shamisen := PackedFloat32Array()
static var _meta := {}
static var _alias := {}
static var _cue_cache := {}
static var _inst_cache := {}


# ---------------------------------------------------------------- tables ----

static func _ensure_tables() -> void:
	if not _sin.is_empty():
		return
	_sin.resize(LUT_SIZE)
	for i in LUT_SIZE:
		_sin[i] = sin(TAU * float(i) / float(LUT_SIZE))
	# 2 s of pink-tinted noise, mirroring dsp.ts createNoiseBuffer.
	var rng := Rng.new(0xa11ce5)
	var n := SYNTH_RATE * 2
	_noise.resize(n)
	var smoothed := 0.0
	for i in n:
		var white := rng.next() * 2.0 - 1.0
		smoothed = smoothed * 0.74 + white * 0.26
		_noise[i] = smoothed * 1.3 + white * 0.22
	_koto = _build_wave(18, 1.24, 0.55)
	_shamisen = _build_wave(24, 0.92, 0.72)


## Bright plucked-string spectra, mirroring dsp.ts createWaveBank: harmonic
## amplitudes tilt = parity/n^tilt, first harmonic full, others * 0.85.
static func _build_wave(harmonics: int, tilt: float, even_bias: float) -> PackedFloat32Array:
	var table := PackedFloat32Array()
	table.resize(LUT_SIZE)
	for i in LUT_SIZE:
		var p := float(i) / float(LUT_SIZE)
		var s := 0.0
		for k in range(1, harmonics + 1):
			var parity := even_bias if k % 2 == 0 else 1.0
			var amp := (parity / pow(float(k), tilt)) * (1.0 if k == 1 else 0.85)
			s += amp * sin(TAU * float(k) * p)
		table[i] = s
	var peak := 0.0
	for i in LUT_SIZE:
		peak = maxf(peak, absf(table[i]))
	if peak > 0.0:
		for i in LUT_SIZE:
			table[i] = table[i] / peak
	return table


static func _lut_table(lut: PackedFloat32Array, p: float) -> float:
	var x := p * float(lut.size())
	var i := int(x)
	var j := (i + 1) & LUT_MASK
	if i >= lut.size():
		i = LUT_MASK
	var fr := x - float(i)
	return lut[i] + (lut[j] - lut[i]) * fr


# ------------------------------------------------------------------- dsp ----

## Piecewise-exponential breakpoint envelope: points = [[t, value], ...],
## exponential between points, clamped outside. TS equivalent of
## setValueAtTime + exponentialRampToValueAtTime chains.
static func points_value(points: Array, t: float) -> float:
	if points.is_empty():
		return 0.0
	if points.size() == 1:
		return float(points[0][1])
	var last_t := float(points[0][0])
	var last_v := float(points[0][1])
	if t <= last_t:
		return last_v
	for k in range(1, points.size()):
		var tt := float(points[k][0])
		var vv := float(points[k][1])
		if t < tt:
			var span := tt - last_t
			var u := (t - last_t) / span if span > 0.000001 else 1.0
			return last_v * pow(vv / maxf(last_v, 0.0001), u)
		last_t = tt
		last_v = vv
	return last_v


## Percussive/sustained envelope (dsp.ts VoiceBuilder.env): linear attack,
## plateau, exponential decay to -80 dB. Times are relative to layer start.
static func env_gain(t: float, peak: float, attack: float, hold: float, decay: float) -> float:
	if t < 0.0:
		return 0.0
	var a := attack if attack > 0.0005 else 0.0005
	if t < a:
		return peak * (t / a)
	if t < a + hold:
		return peak
	var d := decay if decay > 0.005 else 0.005
	var u := (t - a - hold) / d
	if u >= 1.0:
		return 0.0
	return peak * pow(0.0001 / maxf(peak, 0.0002), u)


## Biquad pass over a scratch buffer with per-block coefficients from the
## filter's frequency breakpoints. Optional lfo = [hz, depth_hz] modulates the
## cutoff like the TS LFO-into-frequency connections (charge/transform loops).
static func _apply_filter(scratch: PackedFloat32Array, flt: Dictionary, pitch: float) -> void:
	var ftype := int(flt.get("type", F_LOWPASS))
	var pts: Array = flt.get("f", [[0.0, 1000.0]])
	var q := maxf(0.05, float(flt.get("q", 0.7)))
	var gdb := float(flt.get("db", 0.0))
	var lfo: Array = flt.get("lfo", [])
	var n := scratch.size()
	var s1 := 0.0
	var s2 := 0.0
	var pos := 0
	while pos < n:
		var blk := min(BLOCK, n - pos)
		var t0 := float(pos) * INV_RATE
		var f := clampf(points_value(pts, t0) * pitch, 10.0, SYNTH_RATE * 0.48)
		if not lfo.is_empty():
			f = clampf(f + float(lfo[1]) * sin(TAU * float(lfo[0]) * t0), 10.0, SYNTH_RATE * 0.48)
		var w0 := TAU * f * INV_RATE
		var cosw := cos(w0)
		var alpha := sin(w0) / (2.0 * q)
		var b0 := 0.0
		var b1 := 0.0
		var b2 := 0.0
		var a0 := 1.0 + alpha
		var a1 := -2.0 * cosw
		var a2 := 1.0 - alpha
		match ftype:
			F_LOWPASS:
				b0 = (1.0 - cosw) * 0.5
				b1 = 1.0 - cosw
				b2 = b0
			F_HIGHPASS:
				b0 = (1.0 + cosw) * 0.5
				b1 = -(1.0 + cosw)
				b2 = b0
			F_BANDPASS:
				b0 = alpha
				b1 = 0.0
				b2 = -alpha
			F_PEAKING:
				var a := pow(10.0, gdb / 40.0)
				b0 = 1.0 + alpha * a
				b1 = -2.0 * cosw
				b2 = 1.0 - alpha * a
				a0 = 1.0 + alpha / a
				a1 = -2.0 * cosw
				a2 = 1.0 - alpha / a
		b0 /= a0
		b1 /= a0
		b2 /= a0
		a1 /= a0
		a2 /= a0
		var k := 0
		while k < blk:
			var x := scratch[pos + k]
			var y := b0 * x + s1
			s1 = b1 * x - a1 * y + s2
			s2 = b2 * x - a2 * y
			scratch[pos + k] = y
			k += 1
		pos += blk


## Render one source additively into the layer scratch buffer. Sources:
##   {"noise": rate}                                   — shared noise table burst
##   {"shape": int, "f": points, "det": cents, "g": pre-gain, "vib": [hz, cents]}
##   {"fm": true, "f": carrier points, "mod_f": mod points, "d": depth points}
static func _render_source(scratch: PackedFloat32Array, src: Dictionary, pitch: float, rng: Rng) -> void:
	var n := scratch.size()
	if src.has("noise"):
		# dsp.ts does not pitch-scale playbackRate, so neither do we.
		var pr := clampf(float(src["noise"]), 0.25, 4.0)
		var wrap := float(_noise.size() - 2)
		var np: float = rng.next() * wrap
		var i := 0
		while i < n:
			scratch[i] += _noise[int(np)]
			np += pr
			if np >= wrap:
				np -= wrap
			i += 1
		return
	if src.has("fm"):
		_render_fm(scratch, src, pitch)
		return
	var shape := int(src.get("shape", SINE))
	var fpts: Array = src.get("f", [[0.0, 440.0]])
	var g := float(src.get("g", 1.0))
	var det := pow(2.0, float(src.get("det", 0.0)) / 1200.0)
	var vib: Array = src.get("vib", [])
	var lut := _sin
	if shape == TABLE_KOTO:
		lut = _koto
	elif shape == TABLE_SHAMISEN:
		lut = _shamisen
	var phase := 0.0
	var vib_phase := 0.0
	var pos := 0
	while pos < n:
		var blk := min(BLOCK, n - pos)
		var t0 := float(pos) * INV_RATE
		var tb := t0 + float(blk) * INV_RATE
		var fa := points_value(fpts, t0) * det * pitch
		var fb := points_value(fpts, tb) * det * pitch
		var fd := (fb - fa) / float(blk)
		var vib_hz := 0.0
		var vib_amt := 0.0
		if not vib.is_empty():
			vib_hz = float(vib[0]) * INV_RATE
			# cents -> ratio via 2^(cents/1200) ~ 1 + cents*ln2/1200 (|cents| < 10).
			vib_amt = float(vib[1]) * 0.0005775
		var k := 0
		while k < blk:
			var f := fa + fd * float(k)
			if vib_amt != 0.0:
				f *= 1.0 + vib_amt * _sin_l(vib_phase)
				vib_phase += vib_hz
				if vib_phase >= 1.0:
					vib_phase -= 1.0
			var s := 0.0
			if shape == SAW:
				s = 2.0 * phase - 1.0
			elif shape == SQUARE:
				s = 1.0 if phase < 0.5 else -1.0
			elif shape == TRIANGLE:
				s = 1.0 - absf(4.0 * phase - 2.0)
			else:
				s = _lut_table(lut, phase)
			scratch[pos + k] += s * g
			phase += f * INV_RATE
			if phase >= 1.0:
				phase -= 1.0
			k += 1
		pos += blk


static func _sin_l(p: float) -> float:
	var x := p * float(LUT_SIZE)
	var i := int(x) & LUT_MASK
	var j := (i + 1) & LUT_MASK
	var fr := x - floorf(x)
	return _sin[i] + (_sin[j] - _sin[i]) * fr


## FM voice: carrier frequency sweep + fixed-ratio modulator whose depth also
## sweeps (true frequency modulation, like the TS modulator->carrier.frequency
## connections in hit_energy/parry/beam_fire/void_release/barrier).
static func _render_fm(scratch: PackedFloat32Array, src: Dictionary, pitch: float) -> void:
	var n := scratch.size()
	var fpts: Array = src.get("f", [[0.0, 220.0]])
	var mpts: Array = src.get("mod_f", [[0.0, 200.0]])
	var dpts: Array = src.get("d", [[0.0, 200.0]])
	var cphase := 0.0
	var mphase := 0.0
	var pos := 0
	while pos < n:
		var blk := min(BLOCK, n - pos)
		var t0 := float(pos) * INV_RATE
		var tb := t0 + float(blk) * INV_RATE
		var fa := maxf(1.0, points_value(fpts, t0) * pitch)
		var fb := maxf(1.0, points_value(fpts, tb) * pitch)
		var fd := (fb - fa) / float(blk)
		var ma := points_value(mpts, t0) * pitch
		var mb := points_value(mpts, tb) * pitch
		var md := (mb - ma) / float(blk)
		var da := points_value(dpts, t0) * pitch
		var db := points_value(dpts, tb) * pitch
		var dd := (db - da) / float(blk)
		var k := 0
		while k < blk:
			var m := _sin_l(mphase)
			var f := fa + fd * float(k) + (da + dd * float(k)) * m
			scratch[pos + k] += _sin_l(cphase)
			cphase += f * INV_RATE
			if cphase >= 1.0:
				cphase -= 1.0
			mphase += (ma + md * float(k)) * INV_RATE
			if mphase >= 1.0:
				mphase -= 1.0
			k += 1
		pos += blk


## Trim trailing silence past -68 dB and apply a short declick ramp so the
## trimmed buffer always ends at zero (the TS graph faded nodes out via the
## audio-clock cleanup; trimming gives the same click-free tail for PCM).
static func finalize(v: Voice) -> PackedFloat32Array:
	var buf := v.buf
	var n := buf.size()
	var last := 0
	var i := n - 1
	while i >= 0:
		if absf(buf[i]) > 0.0004:
			last = i
			break
		i -= 1
	var keep := mini(n, last + int(0.012 * SYNTH_RATE) + 1)
	if keep <= 1:
		keep = maxi(2, int(0.005 * SYNTH_RATE))
	var fade_n := mini(keep - 1, int(0.008 * SYNTH_RATE))
	for k in fade_n:
		buf[keep - 1 - k] *= 1.0 - float(k) / float(fade_n)
	buf.resize(keep)
	return buf


# --------------------------------------------------------------- catalog ----

static func _build_meta() -> void:
	if not _meta.is_empty():
		return
	# family, dedupe window (ms), nominal source tail (s), reverb send 0..1,
	# buffer tail margin (s). Mirrors SfxLibrary.ts SFX_LIBRARY exactly.
	_meta = {
		"swing": {"family": "swing", "dedupe_ms": 0.0, "duration": 0.32, "reverb": 0.12, "tail": 0.2},
		"swing_heavy": {"family": "swing", "dedupe_ms": 0.0, "duration": 0.46, "reverb": 0.18, "tail": 0.2},
		"hit_light": {"family": "impact", "dedupe_ms": 14.0, "duration": 0.24, "reverb": 0.16, "tail": 0.1},
		"hit_heavy": {"family": "impact", "dedupe_ms": 14.0, "duration": 0.5, "reverb": 0.24, "tail": 0.1},
		"hit_slam": {"family": "impact", "dedupe_ms": 20.0, "duration": 0.95, "reverb": 0.3, "tail": 0.3},
		"hit_energy": {"family": "impact", "dedupe_ms": 14.0, "duration": 0.4, "reverb": 0.3, "tail": 0.1},
		"hit_void": {"family": "impact", "dedupe_ms": 18.0, "duration": 0.62, "reverb": 0.5, "tail": 0.1},
		"block": {"family": "block", "dedupe_ms": 14.0, "duration": 0.24, "reverb": 0.18, "tail": 0.1},
		"parry": {"family": "parry", "dedupe_ms": 60.0, "duration": 1.0, "reverb": 0.62, "tail": 0.3},
		"counter": {"family": "parry", "dedupe_ms": 80.0, "duration": 1.15, "reverb": 0.6, "tail": 0.2},
		"dash": {"family": "dash", "dedupe_ms": 0.0, "duration": 0.36, "reverb": 0.1, "tail": 0.1},
		"dash_air": {"family": "dash", "dedupe_ms": 0.0, "duration": 0.3, "reverb": 0.22, "tail": 0.1},
		"jump": {"family": "jump", "dedupe_ms": 0.0, "duration": 0.24, "reverb": 0.1, "tail": 0.1},
		"jump_double": {"family": "jump", "dedupe_ms": 0.0, "duration": 0.4, "reverb": 0.4, "tail": 0.1},
		"jump_heavy": {"family": "jump", "dedupe_ms": 0.0, "duration": 0.65, "reverb": 0.25, "tail": 0.1},
		"land": {"family": "land", "dedupe_ms": 0.0, "duration": 0.28, "reverb": 0.12, "tail": 0.1},
		"body_fall": {"family": "bodyfall", "dedupe_ms": 0.0, "duration": 0.55, "reverb": 0.2, "tail": 0.1},
		"ko_call": {"family": "ko_call", "dedupe_ms": 400.0, "duration": 3.4, "reverb": 0.72, "tail": 1.0},
		"fight_call": {"family": "fight_call", "dedupe_ms": 400.0, "duration": 2.0, "reverb": 0.55, "tail": 2.3},
		"transform": {"family": "transform", "dedupe_ms": 400.0, "duration": 2.4, "reverb": 0.58, "tail": 2.8},
		"transform_loop": {"family": "transform", "dedupe_ms": 0.0, "duration": 1.2, "reverb": 0.5, "tail": 0.1},
		"transform_end": {"family": "transform", "dedupe_ms": 300.0, "duration": 2.2, "reverb": 0.62, "tail": 2.4},
		"charge_start": {"family": "charge", "dedupe_ms": 0.0, "duration": 1.9, "reverb": 0.35, "tail": 0.2},
		"charge_tick": {"family": "charge_tick", "dedupe_ms": 0.0, "duration": 0.14, "reverb": 0.2, "tail": 0.05},
		"charge_stop": {"family": "charge", "dedupe_ms": 0.0, "duration": 0.22, "reverb": 0.2, "tail": 0.1},
		"beam_fire": {"family": "beam", "dedupe_ms": 0.0, "duration": 1.3, "reverb": 0.34, "tail": 0.1},
		"void_release": {"family": "void", "dedupe_ms": 0.0, "duration": 1.1, "reverb": 0.55, "tail": 0.1},
		"void_zone": {"family": "void", "dedupe_ms": 0.0, "duration": 2.0, "reverb": 0.6, "tail": 0.1},
		"void_burst": {"family": "void", "dedupe_ms": 0.0, "duration": 1.6, "reverb": 0.65, "tail": 0.1},
		"teleport": {"family": "teleport", "dedupe_ms": 0.0, "duration": 0.5, "reverb": 0.48, "tail": 0.1},
		"slam": {"family": "impact", "dedupe_ms": 60.0, "duration": 1.2, "reverb": 0.42, "tail": 0.3},
		"rush_start": {"family": "rush", "dedupe_ms": 0.0, "duration": 0.9, "reverb": 0.25, "tail": 0.1},
		"barrier": {"family": "barrier", "dedupe_ms": 0.0, "duration": 1.5, "reverb": 0.6, "tail": 0.1},
		"clash": {"family": "clash", "dedupe_ms": 0.0, "duration": 0.8, "reverb": 0.5, "tail": 0.2},
		"denied": {"family": "denied", "dedupe_ms": 0.0, "duration": 0.22, "reverb": 0.06, "tail": 0.05},
		"guard_break": {"family": "guardbreak", "dedupe_ms": 200.0, "duration": 1.2, "reverb": 0.4, "tail": 0.1},
		"guard_up": {"family": "guardup", "dedupe_ms": 0.0, "duration": 0.2, "reverb": 0.1, "tail": 0.05},
		"ultimate_start": {"family": "ultimate", "dedupe_ms": 500.0, "duration": 3.5, "reverb": 0.66, "tail": 2.8},
		"ultimate_finish": {"family": "ultimate", "dedupe_ms": 600.0, "duration": 3.8, "reverb": 0.74, "tail": 1.0},
		"ultimate_charge": {"family": "ultimate", "dedupe_ms": 0.0, "duration": 2.0, "reverb": 0.4, "tail": 0.2},
		"cinematic_hit": {"family": "cinematic_hit", "dedupe_ms": 200.0, "duration": 0.8, "reverb": 0.45, "tail": 0.2},
		"menu_hover": {"family": "ui_hover", "dedupe_ms": 28.0, "duration": 0.3, "reverb": 0.3, "tail": 0.1},
		"menu_select": {"family": "ui_select", "dedupe_ms": 90.0, "duration": 0.75, "reverb": 0.45, "tail": 3.6},
		"menu_back": {"family": "ui_back", "dedupe_ms": 90.0, "duration": 0.55, "reverb": 0.36, "tail": 0.1},
		"pause": {"family": "ui_pause", "dedupe_ms": 150.0, "duration": 1.0, "reverb": 0.58, "tail": 3.4},
		"combo_accent": {"family": "combo", "dedupe_ms": 120.0, "duration": 0.3, "reverb": 0.35, "tail": 0.1},
		"form_loop": {"family": "form", "dedupe_ms": 0.0, "duration": 0.8, "reverb": 0.45, "tail": 0.1},
		"form_end": {"family": "form", "dedupe_ms": 200.0, "duration": 1.8, "reverb": 0.55, "tail": 0.6},
		"fallback": {"family": "fallback", "dedupe_ms": 45.0, "duration": 0.3, "reverb": 0.14, "tail": 0.05},
	}
	# Mirrors SfxLibrary.ts ALIASES exactly.
	_alias = {
		"hit": "hit_light", "light_hit": "hit_light", "heavy_hit": "hit_heavy",
		"energy_hit": "hit_energy", "void_hit": "hit_void", "slam_hit": "hit_slam",
		"guard": "block", "guard_hit": "block", "blocked": "denied", "block_light": "block",
		"parry_success": "parry", "counter_attack": "counter", "counter_hit": "counter",
		"dash_ground": "dash", "air_dash": "dash_air", "double_jump": "jump_double",
		"jump_land": "land", "fall": "body_fall", "ko": "ko_call", "fight": "fight_call",
		"round_start": "fight_call", "transform_start": "transform",
		"transform_loop": "transform_loop", "transform_end": "transform_end",
		"charge": "charge_start", "charge_loop": "charge_start", "charge_end": "charge_stop",
		"beam": "beam_fire", "void_orb": "void_release", "zone": "void_zone",
		"burst": "void_burst", "tp": "teleport", "ground_slam": "slam",
		"rush": "rush_start", "shield": "barrier", "spark": "clash",
		"guardbreak": "guard_break", "ultimate": "ultimate_start",
		"ultimate_end": "ultimate_finish", "ultimate_charge": "ultimate_charge",
		"cinematic": "cinematic_hit", "hover": "menu_hover", "select": "menu_select",
		"confirm": "menu_select", "menu_confirm": "menu_select", "menu_ok": "menu_select",
		"ui_select": "menu_select", "back": "menu_back", "cancel": "menu_back",
		"menu_cancel": "menu_back", "ui_back": "menu_back", "ui_hover": "menu_hover",
		"pause_menu": "pause", "pause_in": "pause", "pause_out": "pause",
		"swing_light": "swing", "hit_air": "hit_light", "void_release_burst": "void_burst",
		"void_zone_open": "void_zone", "energy_beam": "beam_fire",
		"solar_beam": "beam_fire", "solar_lance": "beam_fire", "repulsion": "barrier",
		"form_loop": "transform_loop", "form_end": "transform_end",
	}


static func sfx_ids() -> Array:
	_build_meta()
	var ids := _meta.keys()
	ids.sort()
	return ids


static func meta(id: String) -> Dictionary:
	_build_meta()
	return _meta.get(id, {})


static func is_known(raw: String) -> bool:
	_build_meta()
	var id := raw.strip_edges().to_lower()
	return _meta.has(id) or _alias.has(id)


## resolveSfx port: canonical ids first, then aliases, then token guessing so
## a missing id never breaks the game (falls back to the quiet generic cue).
static func resolve(raw: String) -> Dictionary:
	_build_meta()
	var id := raw.strip_edges().to_lower()
	if _meta.has(id):
		return {"id": id, "unknown": false, "meta": _meta[id]}
	if _alias.has(id):
		var target: String = _alias[id]
		if _meta.has(target):
			return {"id": target, "unknown": false, "meta": _meta[target]}
	var guess := _guess(id)
	return {"id": guess, "unknown": true, "meta": _meta.get(guess, _meta["fallback"])}


## Token-level fallback, mirroring SfxLibrary.ts guessFamily.
static func _guess(id: String) -> String:
	if id.contains("menu") or id == "hover" or id == "select" or id == "back":
		return "menu_hover"
	if id.contains("ult"):
		return "ultimate_start"
	if id.contains("guard"):
		return "guard_up"
	if id.contains("parry"):
		return "parry"
	if id.contains("block"):
		return "block"
	if id.contains("void"):
		return "void_release"
	if id.contains("teleport") or id.contains("rift"):
		return "teleport"
	if id.contains("beam") or id.contains("solar"):
		return "beam_fire"
	if id.contains("swing") or id.contains("slash"):
		return "swing"
	if id.contains("jump"):
		return "jump"
	if id.contains("dash"):
		return "dash"
	if id.contains("land") or id.contains("fall"):
		return "land"
	if id.contains("hit"):
		return "hit_light"
	if id.contains("charge"):
		return "charge_start"
	if id.contains("transform") or id.contains("awaken"):
		return "transform"
	return "fallback"


# ------------------------------------------------------------- rendering ----

## Render a canonical cue at pitch 1.0 (the engine applies pitch at mix time).
## Buffers are cached per id: one synthesis pass per cue per session.
static func render(id: String) -> PackedFloat32Array:
	_build_meta()
	if _cue_cache.has(id):
		return _cue_cache[id]
	var m: Dictionary = _meta.get(id, _meta["fallback"])
	var seconds: float = float(m["duration"]) + float(m["tail"])
	var v := Voice.new(seconds, 1.0, Rng.hash_text(id) & 0x7fffffff)
	_render_cue(id, v)
	var buffer := finalize(v)
	_cue_cache[id] = buffer
	return buffer


## Cached instrument note for the adaptive score. `factory` must render a
## fresh buffer; the key must capture every audible parameter.
static func render_instrument(key: String, factory: Callable) -> PackedFloat32Array:
	if _inst_cache.has(key):
		return _inst_cache[key]
	var buffer: PackedFloat32Array = factory.call()
	_inst_cache[key] = buffer
	return buffer


static func clear_caches() -> void:
	_cue_cache.clear()
	_inst_cache.clear()


# ---------------------------------------------------------------- cues ------

## Every canonical cue, layer by layer from SfxLibrary.ts. Layer spec keys:
##   at/dur, env [peak, attack, hold, decay], src (see _render_source),
##   flt [{type, f, q, db, lfo}], trem [hz, depth], all times layer-relative.
static func _render_cue(id: String, v: Voice) -> void:
	match id:
		"swing":
			v.layer({"at": 0.0, "dur": 0.27, "src": {"noise": 1.05},
				"flt": [{"type": F_BANDPASS, "f": [[0.0, 380.0], [0.075, 2450.0], [0.25, 640.0]], "q": 1.35}],
				"env": [0.44, 0.018, 0.03, 0.21]})
			v.layer({"at": 0.015, "dur": 0.16, "src": {"noise": 1.4},
				"flt": [{"type": F_HIGHPASS, "f": [[0.0, 2900.0]], "q": 0.7}],
				"env": [0.065, 0.012, 0.0, 0.12]})
		"swing_heavy":
			v.layer({"at": 0.0, "dur": 0.4, "src": {"noise": 0.95},
				"flt": [{"type": F_BANDPASS, "f": [[0.0, 230.0], [0.11, 1550.0], [0.38, 220.0]], "q": 1.1}],
				"env": [0.48, 0.025, 0.04, 0.33]})
			v.layer({"at": 0.0, "dur": 0.24, "src": {"shape": SINE, "f": [[0.0, 104.0], [0.2, 46.0]]},
				"env": [0.3, 0.004, 0.0, 0.2]})
			v.layer({"at": 0.02, "dur": 0.2, "src": {"noise": 1.3},
				"flt": [{"type": F_HIGHPASS, "f": [[0.0, 2600.0]], "q": 0.8}],
				"env": [0.06, 0.02, 0.0, 0.16]})
		"hit_light":
			v.layer({"at": 0.0, "dur": 0.028, "src": {"noise": 1.2},
				"flt": [{"type": F_HIGHPASS, "f": [[0.0, 2400.0]], "q": 0.7}],
				"env": [0.36, 0.001, 0.0, 0.022]})
			v.layer({"at": 0.0, "dur": 0.18, "src": {"shape": SINE, "f": [[0.0, 198.0], [0.13, 64.0]]},
				"env": [0.4, 0.002, 0.0, 0.16]})
			v.layer({"at": 0.0, "dur": 0.035, "src": {"shape": TRIANGLE, "f": [[0.0, 1180.0], [0.03, 620.0]]},
				"env": [0.07, 0.001, 0.0, 0.03]})
		"hit_heavy":
			v.layer({"at": 0.0, "dur": 0.08, "src": {"noise": 1.0},
				"flt": [{"type": F_LOWPASS, "f": [[0.0, 1750.0]], "q": 0.8}],
				"env": [0.32, 0.001, 0.0, 0.075]})
			v.layer({"at": 0.0, "dur": 0.34, "src": {"shape": SINE, "f": [[0.0, 126.0], [0.28, 43.0]]},
				"env": [0.52, 0.002, 0.0, 0.31]})
			v.layer({"at": 0.0, "dur": 0.4, "src": {"shape": SINE, "f": [[0.0, 64.0], [0.34, 36.0]]},
				"env": [0.34, 0.003, 0.0, 0.37]})
			v.layer({"at": 0.0, "dur": 0.06, "src": {"noise": 1.4},
				"flt": [{"type": F_BANDPASS, "f": [[0.0, 3200.0]], "q": 1.6}],
				"env": [0.06, 0.001, 0.0, 0.055]})
		"hit_slam":
			v.layer({"at": 0.0, "dur": 0.6, "src": {"shape": SINE, "f": [[0.0, 70.0], [0.52, 27.0]]},
				"env": [0.5, 0.002, 0.0, 0.55]})
			v.layer({"at": 0.0, "dur": 0.1, "src": {"noise": 0.9},
				"flt": [{"type": F_LOWPASS, "f": [[0.0, 2100.0]], "q": 0.7}],
				"env": [0.3, 0.001, 0.0, 0.09]})
			v.layer({"at": 0.0, "dur": 0.85, "src": {"noise": 0.45},
				"flt": [{"type": F_LOWPASS, "f": [[0.0, 150.0]], "q": 0.9}],
				"env": [0.2, 0.01, 0.0, 0.8]})
			for i in 3:
				v.layer({"at": 0.07 + float(i) * 0.06, "dur": 0.04, "src": {"noise": 1.4},
					"flt": [{"type": F_BANDPASS, "f": [[0.0, 2600.0 + float(i) * 500.0]], "q": 1.8}],
					"env": [0.05 / float(i + 1), 0.001, 0.0, 0.04]})
		"hit_energy":
			v.layer({"at": 0.0, "dur": 0.3,
				"src": {"fm": true, "f": [[0.0, 360.0], [0.24, 110.0]], "mod_f": [[0.0, 710.0]], "d": [[0.0, 1200.0], [0.2, 80.0]]},
				"env": [0.24, 0.002, 0.0, 0.26]})
			v.layer({"at": 0.0, "dur": 0.2, "src": {"noise": 1.4},
				"flt": [{"type": F_HIGHPASS, "f": [[0.0, 2300.0]], "q": 0.8}],
				"env": [0.13, 0.002, 0.0, 0.18]})
			v.layer({"at": 0.0, "dur": 0.14, "src": {"shape": SINE, "f": [[0.0, 1040.0], [0.12, 280.0]]},
				"env": [0.08, 0.001, 0.0, 0.12]})
		"hit_void":
			v.layer({"at": 0.0, "dur": 0.48, "src": {"shape": SINE, "f": [[0.0, 235.0], [0.38, 34.0]]},
				"env": [0.38, 0.004, 0.0, 0.43]})
			v.layer({"at": 0.0, "dur": 0.44, "src": {"noise": 0.8},
				"flt": [{"type": F_BANDPASS, "f": [[0.0, 1500.0], [0.4, 170.0]], "q": 5.5}],
				"env": [0.19, 0.035, 0.0, 0.38]})
			v.layer({"at": 0.0, "dur": 0.55, "src": {"shape": SINE, "f": [[0.0, 58.0], [0.45, 27.0]]},
				"env": [0.3, 0.01, 0.0, 0.5]})
		"block":
			v.layer({"at": 0.0, "dur": 0.055, "src": {"noise": 1.25},
				"flt": [{"type": F_BANDPASS, "f": [[0.0, 2150.0]], "q": 3.2}],
				"env": [0.34, 0.001, 0.0, 0.05]})
			v.layer({"at": 0.0, "dur": 0.1, "src": {"shape": TRIANGLE, "f": [[0.0, 440.0], [0.08, 300.0]]},
				"env": [0.2, 0.001, 0.0, 0.09]})
			v.layer({"at": 0.0, "dur": 0.11, "src": {"shape": SINE, "f": [[0.0, 1380.0]], "det": 3.0},
				"env": [0.05, 0.002, 0.0, 0.1]})
		"parry":
			v.layer({"at": 0.0, "dur": 0.9,
				"src": {"fm": true, "f": [[0.0, 1620.0]], "mod_f": [[0.0, 2450.0]], "d": [[0.0, 620.0]]},
				"env": [0.18, 0.002, 0.0, 0.85]})
			metal(v, 2400.0, 0.001, [1.0, 1.51, 2.24], [0.7, 0.55, 0.4], 0.07, [1.0, 0.5, 0.28])
			v.layer({"at": 0.0, "dur": 0.13, "src": {"noise": 1.5},
				"flt": [{"type": F_HIGHPASS, "f": [[0.0, 3400.0]], "q": 0.8}],
				"env": [0.09, 0.001, 0.0, 0.12]})
			v.layer({"at": 0.0, "dur": 0.16, "src": {"shape": SINE, "f": [[0.0, 120.0], [0.12, 190.0]]},
				"env": [0.16, 0.002, 0.0, 0.14]})
		"counter":
			metal(v, 1180.0, 0.0, [1.0, 1.47, 2.09, 2.83], [0.8, 0.65, 0.5, 0.34], 0.1, [1.0, 0.6, 0.35, 0.18])
			v.layer({"at": 0.0, "dur": 0.55, "src": {"shape": SINE, "f": [[0.0, 102.0], [0.46, 36.0]]},
				"env": [0.44, 0.002, 0.0, 0.5]})
			v.layer({"at": 0.0, "dur": 0.4, "src": {"noise": 0.9},
				"flt": [{"type": F_BANDPASS, "f": [[0.0, 240.0], [0.1, 2900.0], [0.36, 320.0]], "q": 1.2}],
				"env": [0.19, 0.005, 0.0, 0.34]})
			v.layer({"at": 0.0, "dur": 0.45, "src": {"shape": SINE, "f": [[0.0, 3100.0]], "det": 2.0},
				"env": [0.05, 0.002, 0.0, 0.42]})
		"dash":
			v.layer({"at": 0.0, "dur": 0.3, "src": {"noise": 1.1},
				"flt": [{"type": F_BANDPASS, "f": [[0.0, 380.0], [0.08, 1850.0], [0.28, 360.0]], "q": 1.1}],
				"env": [0.36, 0.03, 0.02, 0.24]})
			v.layer({"at": 0.04, "dur": 0.2, "src": {"noise": 1.35},
				"flt": [{"type": F_HIGHPASS, "f": [[0.0, 2400.0]], "q": 0.7}],
				"env": [0.07, 0.025, 0.0, 0.16]})
		"dash_air":
			v.layer({"at": 0.0, "dur": 0.24, "src": {"noise": 1.25},
				"flt": [{"type": F_BANDPASS, "f": [[0.0, 780.0], [0.065, 3300.0], [0.22, 720.0]], "q": 1.4}],
				"env": [0.3, 0.024, 0.02, 0.2]})
			v.layer({"at": 0.02, "dur": 0.14, "src": {"noise": 1.6},
				"flt": [{"type": F_HIGHPASS, "f": [[0.0, 3600.0]], "q": 0.8}],
				"env": [0.045, 0.015, 0.0, 0.12]})
		"jump":
			v.layer({"at": 0.0, "dur": 0.15, "src": {"noise": 0.9},
				"flt": [{"type": F_LOWPASS, "f": [[0.0, 1100.0], [0.12, 360.0]], "q": 0.7}],
				"env": [0.17, 0.008, 0.0, 0.12]})
			v.layer({"at": 0.0, "dur": 0.1, "src": {"shape": SINE, "f": [[0.0, 190.0], [0.08, 125.0]]},
				"env": [0.1, 0.003, 0.0, 0.09]})
		"jump_double":
			v.layer({"at": 0.0, "dur": 0.24, "src": {"noise": 1.3},
				"flt": [{"type": F_BANDPASS, "f": [[0.0, 1000.0], [0.08, 3400.0], [0.22, 900.0]], "q": 1.2}],
				"env": [0.23, 0.015, 0.0, 0.2]})
			v.layer({"at": 0.0, "dur": 0.24, "src": {"shape": SINE, "f": [[0.0, 760.0], [0.14, 1010.0]]},
				"env": [0.06, 0.002, 0.0, 0.22]})
		"jump_heavy":
			v.layer({"at": 0.0, "dur": 0.4, "src": {"noise": 1.1},
				"flt": [{"type": F_BANDPASS, "f": [[0.0, 240.0], [0.3, 2900.0]], "q": 1.1}],
				"env": [0.24, 0.04, 0.0, 0.24]})
			v.layer({"at": 0.0, "dur": 0.45, "src": {"shape": SINE, "f": [[0.0, 82.0], [0.38, 40.0]]},
				"env": [0.3, 0.004, 0.0, 0.4]})
			v.layer({"at": 0.1, "dur": 0.2, "src": {"noise": 1.5},
				"flt": [{"type": F_HIGHPASS, "f": [[0.0, 3600.0]], "q": 0.8}],
				"env": [0.035, 0.03, 0.0, 0.16]})
		"land":
			v.layer({"at": 0.0, "dur": 0.2, "src": {"shape": SINE, "f": [[0.0, 108.0], [0.15, 46.0]]},
				"env": [0.3, 0.002, 0.0, 0.17]})
			v.layer({"at": 0.0, "dur": 0.12, "src": {"noise": 0.8},
				"flt": [{"type": F_LOWPASS, "f": [[0.0, 520.0]], "q": 0.7}],
				"env": [0.13, 0.002, 0.0, 0.1]})
		"body_fall":
			v.layer({"at": 0.0, "dur": 0.34, "src": {"shape": SINE, "f": [[0.0, 86.0], [0.28, 36.0]]},
				"env": [0.38, 0.002, 0.0, 0.3]})
			v.layer({"at": 0.0, "dur": 0.14, "src": {"noise": 0.75},
				"flt": [{"type": F_LOWPASS, "f": [[0.0, 680.0]], "q": 0.7}],
				"env": [0.2, 0.001, 0.0, 0.12]})
			for i in 3:
				v.layer({"at": 0.05 + float(i) * 0.055, "dur": 0.03, "src": {"noise": 1.3},
					"flt": [{"type": F_HIGHPASS, "f": [[0.0, 2500.0]], "q": 0.8}],
					"env": [0.035 / float(i + 1), 0.001, 0.0, 0.03]})
		"ko_call":
			taiko(v, "don", 0.0, 0.95)
			taiko(v, "don", 0.17, 0.7)
			bowl(v, 50.0, 0.0, 0.8)
			metal(v, 98.0, 0.0, [1.0, 1.49, 2.12, 2.76, 3.42], [3.0, 2.6, 2.2, 1.9, 1.6], 0.055, [1.0, 0.7, 0.5, 0.35, 0.22])
			v.layer({"at": 0.0, "dur": 1.0, "src": {"shape": SINE, "f": [[0.0, 76.0], [0.88, 25.0]]},
				"env": [0.46, 0.004, 0.0, 0.95]})
			v.layer({"at": 0.0, "dur": 1.1, "src": {"noise": 0.7},
				"flt": [{"type": F_BANDPASS, "f": [[0.0, 200.0], [0.55, 900.0]], "q": 0.8}],
				"env": [0.11, 0.35, 0.0, 0.7]})
		"fight_call":
			taiko(v, "don", 0.0, 0.9)
			taiko(v, "don", 0.13, 0.72)
			bowl(v, 62.0, 0.0, 0.55)
			pluck(v, 74.0, 0.04, 1.2, 0.065, "shamisen")
			pluck(v, 81.0, 0.18, 1.0, 0.045, "shamisen")
			horn_note(v, 38.0, 0.0, 0.5, 0.8, 0.055)
			v.layer({"at": 0.0, "dur": 0.7, "src": {"noise": 0.8},
				"flt": [{"type": F_HIGHPASS, "f": [[0.0, 3200.0]], "q": 0.7}],
				"env": [0.03, 0.1, 0.0, 0.5]})
		"transform":
			v.layer({"at": 0.0, "dur": 1.1, "src": {"noise": 1.0},
				"flt": [{"type": F_BANDPASS, "f": [[0.0, 170.0], [0.95, 4400.0]], "q": 1.4}],
				"env": [0.25, 0.12, 0.0, 0.5]})
			v.layer({"at": 0.0, "dur": 1.2, "src": {"shape": SINE, "f": [[0.0, 46.0], [1.0, 168.0]]},
				"env": [0.3, 0.12, 0.0, 0.8]})
			choir_note(v, 50.0, 0.1, 0.9, 0.55, 0.055)
			choir_note(v, 57.0, 0.16, 0.85, 0.55, 0.045)
			bowl(v, 57.0, 0.95, 0.5)
			v.layer({"at": 0.9, "dur": 0.9, "src": {"shape": SINE, "f": [[0.0, 90.0], [0.7, 34.0]]},
				"env": [0.4, 0.003, 0.0, 0.8]})
		"transform_loop":
			v.layer({"at": 0.0, "dur": 1.6,
				"src": [{"shape": SAW, "f": [[0.0, 82.0]]}, {"shape": SAW, "f": [[0.0, 164.0]], "det": 5.0}],
				"flt": [{"type": F_LOWPASS, "f": [[0.0, 320.0], [0.6, 880.0]], "q": 1.4, "lfo": [6.8, 0.28]}],
				"env": [0.22, 0.06, 0.8, 0.5]})
			v.layer({"at": 0.0, "dur": 0.7, "src": {"noise": 1.5},
				"flt": [{"type": F_HIGHPASS, "f": [[0.0, 4200.0]], "q": 0.9}],
				"env": [0.045, 0.1, 0.0, 0.6]})
		"transform_end":
			v.layer({"at": 0.0, "dur": 1.4, "src": {"noise": 0.9},
				"flt": [{"type": F_BANDPASS, "f": [[0.0, 200.0], [1.2, 4800.0]], "q": 1.1}],
				"env": [0.22, 0.18, 0.0, 0.55]})
			v.layer({"at": 0.0, "dur": 2.0, "src": {"shape": SINE, "f": [[0.0, 66.0], [1.4, 20.0]]},
				"env": [0.3, 0.006, 0.0, 0.95]})
			v.layer({"at": 0.3, "dur": 1.2, "src": {"shape": SINE, "f": [[0.0, 92.0], [0.8, 34.0]]},
				"env": [0.36, 0.004, 0.0, 0.85]})
			choir_note(v, 55.0, 0.4, 1.0, 0.65, 0.045)
			bowl(v, 62.0, 0.8, 0.4)
		"charge_start":
			v.layer({"at": 0.0, "dur": 1.6,
				"src": [{"shape": SAW, "f": [[0.0, 55.0]]}, {"shape": SAW, "f": [[0.0, 82.5]], "det": 4.0}],
				"flt": [{"type": F_LOWPASS, "f": [[0.0, 220.0], [1.05, 1650.0]], "q": 2.2}],
				"trem": [7.4, 0.34], "env": [0.22, 0.08, 0.9, 0.4]})
			v.layer({"at": 0.0, "dur": 1.4, "src": {"shape": SINE, "f": [[0.0, 110.0], [1.1, 220.0]]},
				"env": [0.1, 0.12, 0.8, 0.35]})
			v.layer({"at": 0.0, "dur": 1.0, "src": {"noise": 1.2},
				"flt": [{"type": F_HIGHPASS, "f": [[0.0, 1200.0]], "q": 0.7}],
				"env": [0.035, 0.3, 0.0, 0.5]})
		"charge_tick":
			v.layer({"at": 0.0, "dur": 0.1, "src": {"shape": SINE, "f": [[0.0, 1180.0], [0.06, 1660.0]]},
				"env": [0.07, 0.001, 0.0, 0.09]})
			v.layer({"at": 0.0, "dur": 0.12, "src": {"shape": SINE, "f": [[0.0, 200.0], [0.1, 118.0]]},
				"env": [0.075, 0.002, 0.0, 0.1]})
			v.layer({"at": 0.0, "dur": 0.03, "src": {"noise": 1.6},
				"flt": [{"type": F_BANDPASS, "f": [[0.0, 3200.0]], "q": 2.0}],
				"env": [0.03, 0.001, 0.0, 0.026]})
		"charge_stop":
			v.layer({"at": 0.0, "dur": 0.18, "src": {"shape": SINE, "f": [[0.0, 220.0], [0.12, 88.0]]},
				"env": [0.12, 0.002, 0.0, 0.16]})
			v.layer({"at": 0.0, "dur": 0.04, "src": {"noise": 1.4},
				"flt": [{"type": F_BANDPASS, "f": [[0.0, 1800.0]], "q": 2.2}],
				"env": [0.06, 0.001, 0.0, 0.04]})
			v.layer({"at": 0.0, "dur": 0.14, "src": {"shape": SINE, "f": [[0.0, 110.0], [0.18, 44.0]]},
				"env": [0.08, 0.003, 0.0, 0.14]})
		"beam_fire":
			v.layer({"at": 0.0, "dur": 1.0, "src": {"noise": 0.9},
				"flt": [{"type": F_BANDPASS, "f": [[0.0, 2400.0], [0.85, 420.0]], "q": 0.7}],
				"env": [0.23, 0.012, 0.3, 0.5]})
			v.layer({"at": 0.0, "dur": 1.0,
				"src": {"fm": true, "f": [[0.0, 180.0], [0.8, 82.0]], "mod_f": [[0.0, 224.0]], "d": [[0.0, 420.0]]},
				"flt": [{"type": F_LOWPASS, "f": [[0.0, 1700.0]], "q": 1.1}],
				"env": [0.17, 0.01, 0.32, 0.45]})
			v.layer({"at": 0.0, "dur": 0.9, "src": {"shape": SINE, "f": [[0.0, 68.0], [0.8, 30.0]]},
				"env": [0.3, 0.006, 0.0, 0.8]})
			v.layer({"at": 0.0, "dur": 0.7, "src": {"noise": 1.5},
				"flt": [{"type": F_HIGHPASS, "f": [[0.0, 4200.0]], "q": 0.8}],
				"env": [0.06, 0.008, 0.0, 0.6]})
		"void_release":
			v.layer({"at": 0.0, "dur": 0.85,
				"src": {"fm": true, "f": [[0.0, 320.0], [0.72, 40.0]], "mod_f": [[0.0, 148.0]], "d": [[0.0, 620.0], [0.65, 40.0]]},
				"env": [0.24, 0.008, 0.0, 0.7]})
			v.layer({"at": 0.0, "dur": 0.9, "src": {"noise": 0.75},
				"flt": [{"type": F_BANDPASS, "f": [[0.0, 1600.0], [0.75, 170.0]], "q": 2.2}],
				"env": [0.16, 0.1, 0.0, 0.65]})
			v.layer({"at": 0.0, "dur": 0.9, "src": {"shape": SINE, "f": [[0.0, 58.0], [0.8, 26.0]]},
				"env": [0.3, 0.01, 0.0, 0.8]})
		"void_zone":
			v.layer({"at": 0.0, "dur": 1.7, "src": {"noise": 0.4},
				"flt": [{"type": F_LOWPASS, "f": [[0.0, 190.0]], "q": 1.0}],
				"env": [0.2, 0.28, 0.55, 0.8]})
			for i in 4:
				v.layer({"at": 0.0, "dur": 1.6,
					"src": {"shape": SINE, "f": [[0.0, [66.0, 88.0, 123.0, 165.0][i]]], "det": float(i) * 3.0 - 4.0},
					"env": [0.05 / float(i + 1), 0.22, 0.5, 0.9]})
			v.layer({"at": 0.0, "dur": 1.2, "src": {"noise": 1.6},
				"flt": [{"type": F_HIGHPASS, "f": [[0.0, 5200.0]], "q": 0.9}],
				"env": [0.025, 0.35, 0.0, 0.7]})
		"void_burst":
			v.layer({"at": 0.0, "dur": 0.38, "src": {"noise": 0.9},
				"flt": [{"type": F_BANDPASS, "f": [[0.0, 320.0], [0.3, 2100.0]], "q": 1.6}],
				"env": [0.14, 0.22, 0.0, 0.1]})
			v.layer({"at": 0.21, "dur": 0.7, "src": {"shape": SINE, "f": [[0.0, 78.0], [0.6, 27.0]]},
				"env": [0.46, 0.002, 0.0, 0.65]})
			v.layer({"at": 0.21, "dur": 0.6, "src": {"noise": 0.8},
				"flt": [{"type": F_LOWPASS, "f": [[0.0, 420.0]], "q": 0.8}],
				"env": [0.25, 0.002, 0.0, 0.55]})
			metal(v, 118.0, 0.21, [1.0, 1.47, 2.11, 2.9], [0.9, 0.7, 0.5, 0.35], 0.055, [1.0, 0.6, 0.35, 0.2])
			v.layer({"at": 0.26, "dur": 1.0, "src": {"noise": 0.6},
				"flt": [{"type": F_LOWPASS, "f": [[0.0, 560.0]], "q": 0.7}],
				"env": [0.08, 0.08, 0.0, 0.85]})
		"teleport":
			v.layer({"at": 0.0, "dur": 0.15, "src": {"noise": 1.3},
				"flt": [{"type": F_BANDPASS, "f": [[0.0, 300.0], [0.12, 5200.0]], "q": 1.8}],
				"env": [0.2, 0.01, 0.0, 0.13]})
			v.layer({"at": 0.1, "dur": 0.24, "src": {"shape": SINE, "f": [[0.0, 1220.0], [0.2, 620.0]]},
				"env": [0.08, 0.002, 0.0, 0.22]})
			v.layer({"at": 0.04, "dur": 0.3, "src": {"shape": SINE, "f": [[0.0, 130.0], [0.25, 45.0]]},
				"env": [0.14, 0.003, 0.0, 0.24]})
		"slam":
			v.layer({"at": 0.0, "dur": 0.62, "src": {"shape": SINE, "f": [[0.0, 72.0], [0.55, 25.0]]},
				"env": [0.52, 0.002, 0.0, 0.58]})
			v.layer({"at": 0.0, "dur": 0.1, "src": {"noise": 0.9},
				"flt": [{"type": F_LOWPASS, "f": [[0.0, 2200.0]], "q": 0.7}],
				"env": [0.32, 0.001, 0.0, 0.09]})
			v.layer({"at": 0.02, "dur": 0.9, "src": {"noise": 0.4},
				"flt": [{"type": F_LOWPASS, "f": [[0.0, 140.0]], "q": 0.9}],
				"env": [0.18, 0.02, 0.0, 0.85]})
			v.layer({"at": 0.13, "dur": 0.08, "src": {"noise": 1.4},
				"flt": [{"type": F_BANDPASS, "f": [[0.0, 3100.0]], "q": 1.8}],
				"env": [0.05, 0.001, 0.0, 0.08]})
		"rush_start":
			var kinds := ["ka", "tsu", "ka", "tsu", "ka", "don"]
			for i in kinds.size():
				taiko(v, kinds[i], float(i) * 0.055, 0.2 + float(i) * 0.045)
			v.layer({"at": 0.0, "dur": 0.55, "src": {"noise": 1.1},
				"flt": [{"type": F_BANDPASS, "f": [[0.0, 360.0], [0.45, 3200.0]], "q": 1.1}],
				"env": [0.16, 0.05, 0.0, 0.3]})
			v.layer({"at": 0.0, "dur": 0.45, "src": {"shape": SINE, "f": [[0.0, 64.0], [0.4, 32.0]]},
				"env": [0.22, 0.004, 0.0, 0.4]})
		"barrier":
			for i in 3:
				var carrier: float = [660.0, 990.0, 1320.0][i]
				v.layer({"at": 0.0, "dur": 1.2,
					"src": {"fm": true, "f": [[0.0, carrier]], "mod_f": [[0.0, carrier * 1.71]], "d": [[0.0, 60.0 + float(i) * 30.0]]},
					"env": [0.06 / float(i + 1), 0.12, 0.4, 0.65]})
			v.layer({"at": 0.0, "dur": 1.2, "src": {"shape": SINE, "f": [[0.0, 110.0]]},
				"env": [0.08, 0.2, 0.3, 0.7]})
			v.layer({"at": 0.0, "dur": 0.9, "src": {"noise": 1.5},
				"flt": [{"type": F_HIGHPASS, "f": [[0.0, 4600.0]], "q": 0.8}],
				"env": [0.03, 0.15, 0.0, 0.65]})
		"clash":
			metal(v, 740.0, 0.0, [1.0, 1.33, 1.87, 2.62, 3.41], [0.5, 0.42, 0.35, 0.28, 0.22], 0.09, [1.0, 0.7, 0.45, 0.28, 0.16])
			v.layer({"at": 0.0, "dur": 0.14, "src": {"noise": 1.5},
				"flt": [{"type": F_HIGHPASS, "f": [[0.0, 2600.0]], "q": 0.8}],
				"env": [0.18, 0.001, 0.0, 0.12]})
			v.layer({"at": 0.0, "dur": 0.28, "src": {"shape": SINE, "f": [[0.0, 96.0], [0.24, 48.0]]},
				"env": [0.2, 0.002, 0.0, 0.24]})
			v.layer({"at": 0.0, "dur": 0.4, "src": {"shape": SINE, "f": [[0.0, 2860.0]], "det": 2.0},
				"env": [0.045, 0.001, 0.0, 0.36]})
		"denied":
			v.layer({"at": 0.0, "dur": 0.14, "src": {"shape": SQUARE, "f": [[0.0, 172.0], [0.11, 106.0]]},
				"flt": [{"type": F_LOWPASS, "f": [[0.0, 620.0]], "q": 0.9}],
				"env": [0.075, 0.002, 0.0, 0.12]})
			v.layer({"at": 0.0, "dur": 0.022, "src": {"noise": 1.2},
				"flt": [{"type": F_BANDPASS, "f": [[0.0, 950.0]], "q": 2.0}],
				"env": [0.035, 0.001, 0.0, 0.02]})
		"guard_break":
			v.layer({"at": 0.0, "dur": 0.08, "src": {"noise": 1.0},
				"flt": [{"type": F_LOWPASS, "f": [[0.0, 2700.0]], "q": 0.7}],
				"env": [0.3, 0.001, 0.0, 0.075]})
			metal(v, 520.0, 0.0, [1.0, 1.48, 2.15, 3.1], [0.65, 0.52, 0.38, 0.26], 0.12, [1.0, 0.65, 0.4, 0.2])
			v.layer({"at": 0.0, "dur": 0.4, "src": {"shape": SINE, "f": [[0.0, 114.0], [0.34, 44.0]]},
				"env": [0.3, 0.002, 0.0, 0.37]})
			for i in 4:
				v.layer({"at": 0.05 + float(i) * 0.045, "dur": 0.035, "src": {"noise": 1.6},
					"flt": [{"type": F_HIGHPASS, "f": [[0.0, 3500.0 + float(i) * 400.0]], "q": 0.9}],
					"env": [0.055 / float(i + 1), 0.001, 0.0, 0.035]})
		"guard_up":
			v.layer({"at": 0.0, "dur": 0.04, "src": {"noise": 1.3},
				"flt": [{"type": F_BANDPASS, "f": [[0.0, 1900.0]], "q": 3.4}],
				"env": [0.17, 0.001, 0.0, 0.035]})
			v.layer({"at": 0.0, "dur": 0.09, "src": {"shape": TRIANGLE, "f": [[0.0, 390.0], [0.07, 290.0]]},
				"env": [0.12, 0.001, 0.0, 0.08]})
		"ultimate_start":
			v.layer({"at": 0.0, "dur": 2.2, "src": {"noise": 0.9},
				"flt": [{"type": F_BANDPASS, "f": [[0.0, 150.0], [2.0, 5800.0]], "q": 1.1}],
				"env": [0.18, 0.5, 0.0, 0.4]})
			v.layer({"at": 0.0, "dur": 2.4, "src": {"shape": SINE, "f": [[0.0, 38.0], [2.2, 57.0]]},
				"env": [0.22, 0.5, 1.2, 0.4]})
			choir_note(v, 50.0, 0.2, 1.5, 0.7, 0.05)
			choir_note(v, 57.0, 0.28, 1.4, 0.7, 0.04)
			taiko(v, "don", 0.0, 0.75)
			taiko(v, "don", 1.55, 0.7)
			bowl(v, 62.0, 2.05, 0.55)
			v.layer({"at": 2.1, "dur": 0.9, "src": {"shape": SINE, "f": [[0.0, 88.0], [0.75, 30.0]]},
				"env": [0.42, 0.004, 0.0, 0.85]})
			v.layer({"at": 2.1, "dur": 0.9, "src": {"noise": 0.7},
				"flt": [{"type": F_HIGHPASS, "f": [[0.0, 2800.0]], "q": 0.7}],
				"env": [0.05, 0.05, 0.0, 0.8]})
		"ultimate_finish":
			taiko(v, "don", 0.0, 0.95)
			taiko(v, "don", 0.12, 0.72)
			bowl(v, 50.0, 0.0, 0.85)
			v.layer({"at": 0.0, "dur": 1.2, "src": {"shape": SINE, "f": [[0.0, 72.0], [1.05, 23.0]]},
				"env": [0.55, 0.003, 0.0, 1.15]})
			metal(v, 98.0, 0.0, [1.0, 1.49, 2.12, 2.76, 3.42, 4.1], [3.2, 2.8, 2.4, 2.0, 1.7, 1.4], 0.06, [1.0, 0.7, 0.5, 0.34, 0.22, 0.14])
			choir_note(v, 50.0, 0.0, 1.4, 1.1, 0.06)
			choir_note(v, 57.0, 0.0, 1.3, 1.1, 0.05)
			choir_note(v, 62.0, 0.1, 1.2, 1.1, 0.04)
			v.layer({"at": 0.0, "dur": 1.4, "src": {"noise": 0.7},
				"flt": [{"type": F_LOWPASS, "f": [[0.0, 800.0]], "q": 0.7}],
				"env": [0.14, 0.01, 0.0, 1.3]})
		"ultimate_charge":
			v.layer({"at": 0.0, "dur": 2.4,
				"src": [{"shape": SAW, "f": [[0.0, 41.0]]}, {"shape": SAW, "f": [[0.0, 61.5]], "det": 7.0}],
				"flt": [{"type": F_LOWPASS, "f": [[0.0, 180.0], [1.4, 1200.0]], "q": 1.8, "lfo": [4.2, 0.42]}],
				"env": [0.24, 0.08, 1.0, 0.6]})
			v.layer({"at": 0.0, "dur": 1.6, "src": {"shape": SINE, "f": [[0.0, 132.0], [1.2, 264.0]]},
				"env": [0.14, 0.12, 0.9, 0.45]})
			v.layer({"at": 0.0, "dur": 1.0, "src": {"noise": 1.3},
				"flt": [{"type": F_HIGHPASS, "f": [[0.0, 2400.0]], "q": 0.8}],
				"env": [0.05, 0.2, 0.0, 0.6]})
		"cinematic_hit":
			v.layer({"at": 0.0, "dur": 0.07, "src": {"noise": 1.0},
				"flt": [{"type": F_LOWPASS, "f": [[0.0, 1900.0]], "q": 0.7}],
				"env": [0.34, 0.001, 0.0, 0.065]})
			v.layer({"at": 0.0, "dur": 0.4, "src": {"shape": SINE, "f": [[0.0, 136.0], [0.34, 42.0]]},
				"env": [0.48, 0.002, 0.0, 0.38]})
			metal(v, 1750.0, 0.0, [1.0, 1.52, 2.31], [0.55, 0.44, 0.32], 0.055, [1.0, 0.55, 0.3])
			v.layer({"at": 0.0, "dur": 0.5, "src": {"shape": SINE, "f": [[0.0, 60.0], [0.45, 30.0]]},
				"env": [0.3, 0.004, 0.0, 0.46]})
		"menu_hover":
			pluck(v, 81.0, 0.0, 0.22, 0.045, "koto")
			v.layer({"at": 0.0, "dur": 0.09, "src": {"noise": 1.4},
				"flt": [{"type": F_HIGHPASS, "f": [[0.0, 4200.0]], "q": 0.8}],
				"env": [0.016, 0.004, 0.0, 0.07]})
		"menu_select":
			pluck(v, 69.0, 0.0, 0.5, 0.05, "koto")
			pluck(v, 74.0, 0.06, 0.6, 0.048, "koto")
			bowl(v, 74.0, 0.02, 0.16)
		"menu_back":
			pluck(v, 69.0, 0.0, 0.34, 0.05, "koto")
			pluck(v, 65.0, 0.07, 0.4, 0.046, "koto")
			v.layer({"at": 0.03, "dur": 0.18, "src": {"noise": 0.9},
				"flt": [{"type": F_LOWPASS, "f": [[0.0, 900.0]], "q": 0.8}],
				"env": [0.024, 0.01, 0.0, 0.16]})
		"pause":
			bowl(v, 45.0, 0.0, 0.24)
			v.layer({"at": 0.0, "dur": 0.7, "src": {"shape": SINE, "f": [[0.0, 220.0], [0.6, 196.0]]},
				"flt": [{"type": F_LOWPASS, "f": [[0.0, 420.0]], "q": 0.7}],
				"env": [0.1, 0.01, 0.0, 0.65]})
			v.layer({"at": 0.0, "dur": 0.5, "src": {"noise": 0.7},
				"flt": [{"type": F_LOWPASS, "f": [[0.0, 700.0]], "q": 0.7}],
				"env": [0.035, 0.04, 0.0, 0.4]})
		"combo_accent":
			v.layer({"at": 0.0, "dur": 0.035, "src": {"noise": 1.5},
				"flt": [{"type": F_BANDPASS, "f": [[0.0, 2800.0]], "q": 3.2}],
				"env": [0.05, 0.001, 0.0, 0.032]})
			v.layer({"at": 0.0, "dur": 0.18, "src": {"shape": SINE, "f": [[0.0, 1420.0], [0.08, 1760.0]]},
				"env": [0.035, 0.002, 0.0, 0.16]})
		"form_loop":
			v.layer({"at": 0.0, "dur": 1.8,
				"src": [{"shape": SINE, "f": [[0.0, 110.0]]}, {"shape": SINE, "f": [[0.0, 165.0]], "det": 7.0}],
				"flt": [{"type": F_LOWPASS, "f": [[0.0, 480.0]], "q": 1.2}],
				"env": [0.18, 0.08, 0.7, 0.6]})
			v.layer({"at": 0.0, "dur": 0.8, "src": {"noise": 1.4},
				"flt": [{"type": F_HIGHPASS, "f": [[0.0, 3200.0]], "q": 0.8}],
				"env": [0.04, 0.12, 0.0, 0.5]})
			v.layer({"at": 0.0, "dur": 0.4, "src": {"shape": SINE, "f": [[0.0, 440.0], [0.4, 660.0]], "det": 3.0},
				"env": [0.06, 0.002, 0.0, 0.3]})
		"form_end":
			v.layer({"at": 0.0, "dur": 2.2, "src": {"shape": SINE, "f": [[0.0, 110.0], [0.9, 36.0]]},
				"env": [0.28, 0.004, 0.0, 0.8]})
			v.layer({"at": 0.0, "dur": 2.0, "src": {"shape": SINE, "f": [[0.0, 58.0], [1.1, 22.0]]},
				"env": [0.32, 0.006, 0.0, 0.9]})
			v.layer({"at": 0.0, "dur": 1.1, "src": {"noise": 0.9},
				"flt": [{"type": F_BANDPASS, "f": [[0.0, 1200.0], [0.7, 240.0]], "q": 1.1}],
				"env": [0.16, 0.08, 0.0, 0.65]})
			metal(v, 175.0, 0.1, [1.0, 1.52, 2.31, 3.14], [0.6, 0.48, 0.36, 0.24], 0.06, [1.0, 0.6, 0.35, 0.2])
		"fallback":
			v.layer({"at": 0.0, "dur": 0.14, "src": {"noise": 1.0},
				"flt": [{"type": F_LOWPASS, "f": [[0.0, 820.0]], "q": 0.8}],
				"env": [0.09, 0.003, 0.0, 0.11]})
			v.layer({"at": 0.0, "dur": 0.12, "src": {"shape": SINE, "f": [[0.0, 230.0], [0.1, 120.0]]},
				"env": [0.055, 0.002, 0.0, 0.1]})
		_:
			# Unknown id at render level: quiet generic cue (resolve normally
			# prevents this, but the render dispatch stays total).
			v.layer({"at": 0.0, "dur": 0.14, "src": {"noise": 1.0},
				"flt": [{"type": F_LOWPASS, "f": [[0.0, 820.0]], "q": 0.8}],
				"env": [0.09, 0.003, 0.0, 0.11]})
			v.layer({"at": 0.0, "dur": 0.12, "src": {"shape": SINE, "f": [[0.0, 230.0], [0.1, 120.0]]},
				"env": [0.055, 0.002, 0.0, 0.1]})


## Inharmonic metal cluster used by bells, parries and clangs.
static func metal(v: Voice, base: float, at: float, ratios: Array, decays: Array, peak: float, scales: Array = []) -> void:
	for i in ratios.size():
		var d := float(decays[min(i, decays.size() - 1)])
		var scale := float(scales[i]) if i < scales.size() else 1.0 / sqrt(float(i + 1))
		var cents := (1.0 if i % 2 == 0 else -1.0) * (1.0 + float(i) * 0.7)
		v.layer({"at": at, "dur": d,
			"src": {"shape": SINE, "f": [[0.0, base * float(ratios[i])]], "det": cents},
			"env": [peak * scale, 0.002, 0.0, d]})


# ----------------------------------------------------------- instruments ----

## Taiko family port (instruments.ts): don = big low drum, ka = rim,
## tsu = mid tom, shime = tight high drum. Velocity scales all peaks linearly.
static func taiko(v: Voice, kind: String, at: float, velocity: float) -> void:
	var vel := clampf(velocity, 0.02, 1.2)
	match kind:
		"don":
			v.layer({"at": at, "dur": 0.5, "src": {"shape": SINE, "f": [[0.0, 140.0], [0.24, 51.0]]},
				"env": [0.34 * vel, 0.002, 0.0, 0.44]})
			v.layer({"at": at, "dur": 0.42, "src": {"shape": SINE, "f": [[0.0, 69.0], [0.3, 43.0]]},
				"env": [0.16 * vel, 0.003, 0.0, 0.34]})
			v.layer({"at": at, "dur": 0.09, "src": {"noise": 1.0},
				"flt": [{"type": F_LOWPASS, "f": [[0.0, 760.0]], "q": 0.9}],
				"env": [0.11 * vel, 0.001, 0.0, 0.085]})
		"ka":
			v.layer({"at": at, "dur": 0.05, "src": {"noise": 1.35},
				"flt": [{"type": F_BANDPASS, "f": [[0.0, 2650.0]], "q": 2.1}],
				"env": [0.13 * vel, 0.001, 0.0, 0.055]})
			v.layer({"at": at, "dur": 0.06, "src": {"shape": SINE, "f": [[0.0, 880.0], [0.05, 660.0]]},
				"env": [0.07 * vel, 0.001, 0.0, 0.05]})
		"tsu":
			v.layer({"at": at, "dur": 0.24, "src": {"shape": SINE, "f": [[0.0, 238.0], [0.18, 118.0]]},
				"env": [0.18 * vel, 0.002, 0.0, 0.2]})
			v.layer({"at": at, "dur": 0.06, "src": {"noise": 1.1},
				"flt": [{"type": F_BANDPASS, "f": [[0.0, 1400.0]], "q": 1.4}],
				"env": [0.07 * vel, 0.001, 0.0, 0.06]})
		"shime":
			v.layer({"at": at, "dur": 0.035, "src": {"noise": 1.6},
				"flt": [{"type": F_HIGHPASS, "f": [[0.0, 3800.0]], "q": 1.0}],
				"env": [0.09 * vel, 0.001, 0.0, 0.04]})
			v.layer({"at": at, "dur": 0.05, "src": {"shape": SINE, "f": [[0.0, 1250.0], [0.04, 940.0]]},
				"env": [0.06 * vel, 0.001, 0.0, 0.04]})


## Soft woven shaker, used sparingly at high intensity.
static func shaker(v: Voice, at: float, velocity: float) -> void:
	var vel := clampf(velocity, 0.05, 1.0)
	v.layer({"at": at, "dur": 0.055, "src": {"noise": 1.5},
		"flt": [{"type": F_BANDPASS, "f": [[0.0, 6800.0]], "q": 0.9}],
		"env": [0.06 * vel, 0.001, 0.0, 0.05]})


## Temple singing bowl: inharmonic partials with long independent decays.
static func bowl(v: Voice, midi: float, at: float, velocity: float) -> void:
	var base := v.midi(midi)
	var ratios := [1.0, 2.01, 2.98, 4.13, 5.43]
	var decays := [4.2, 3.4, 2.8, 2.2, 1.7]
	var levels := [1.0, 0.38, 0.24, 0.12, 0.07]
	var vel := clampf(velocity, 0.02, 1.0)
	for i in 5:
		var cents := (1.0 if i % 2 == 0 else -1.0) * (1.0 + float(i))
		v.layer({"at": at, "dur": float(decays[i]),
			"src": {"shape": SINE, "f": [[0.0, base * ratios[i]]], "det": cents},
			"env": [0.055 * vel * levels[i], 0.004, 0.0, float(decays[i])]})
	v.layer({"at": at, "dur": 0.03, "src": {"noise": 1.4},
		"flt": [{"type": F_BANDPASS, "f": [[0.0, base * 4.0]], "q": 2.2}],
		"env": [0.05 * vel, 0.001, 0.0, 0.04]})


## Koto/shamisen pluck with pick transient and small downward pitch bend.
static func pluck(v: Voice, midi: float, at: float, decay: float, peak: float, timbre: String = "koto") -> void:
	var f := v.midi(midi)
	var shape := TABLE_KOTO
	var tone_hz := 4400.0
	var pick_hz := 2700.0
	var pick_rate := 1.1
	if timbre != "koto":
		shape = TABLE_SHAMISEN
		tone_hz = 6600.0
		pick_hz = 3600.0
		pick_rate = 1.5
	var cents := (v.rng.next() * 2.0 - 1.0) * 2.5
	v.layer({"at": at, "dur": decay,
		"src": {"shape": shape, "f": [[0.0, f * 1.007], [0.07, f * 0.997]], "det": cents},
		"flt": [{"type": F_LOWPASS, "f": [[0.0, tone_hz]], "q": 0.8}],
		"env": [peak, 0.002, 0.0, decay]})
	v.layer({"at": at, "dur": 0.022, "src": {"noise": pick_rate},
		"flt": [{"type": F_BANDPASS, "f": [[0.0, pick_hz]], "q": 1.7}],
		"env": [peak * 0.16, 0.001, 0.0, 0.028]})


## Low breathy shakuhachi-like lead: grace slide, slow vibrato, breath band.
static func shakuhachi(v: Voice, midi: float, at: float, duration: float, peak: float, brightness: float = 1.0) -> void:
	var f := v.midi(midi)
	v.layer({"at": at, "dur": duration,
		"src": [
			{"shape": SINE, "f": [[0.0, f * 0.955], [0.15, f], [maxf(0.2, duration - 0.42), f], [duration, f * 0.935]], "vib": [5.1, 7.0]},
			{"shape": TRIANGLE, "f": [[0.0, f * 2.0]], "g": 0.15, "det": 4.0},
		],
		"flt": [{"type": F_LOWPASS, "f": [[0.0, 1900.0 * brightness]], "q": 0.55}],
		"env": [peak, 0.1, maxf(0.08, duration - 0.65), 0.55]})
	v.layer({"at": at, "dur": duration, "src": {"noise": 1.0},
		"flt": [{"type": F_BANDPASS, "f": [[0.0, 2350.0 * brightness]], "q": 1.15}],
		"env": [peak * 0.1, 0.14, maxf(0.08, duration - 0.68), 0.5]})


## Warm choir-like pad note with a slow swell.
static func choir_note(v: Voice, midi: float, at: float, hold: float, release: float, peak: float) -> void:
	var f := v.midi(midi)
	v.layer({"at": at, "dur": hold + release + 0.1,
		"src": [
			{"shape": SAW, "f": [[0.0, f]], "det": -7.0},
			{"shape": SAW, "f": [[0.0, f]], "det": 8.0},
			{"shape": SINE, "f": [[0.0, f * 2.0]], "g": 0.12, "det": 3.0},
		],
		"flt": [
			{"type": F_LOWPASS, "f": [[0.0, 1150.0]], "q": 0.65},
			{"type": F_BANDPASS, "f": [[0.0, 820.0]], "q": 2.4},
		],
		"env": [peak, maxf(0.4, hold * 0.35), hold * 0.5, release]})


## Round analogue-style pad voice (root/fifth/colour tones).
static func pad_note(v: Voice, midi: float, at: float, hold: float, release: float, peak: float) -> void:
	var f := v.midi(midi)
	v.layer({"at": at, "dur": hold + release + 0.1,
		"src": [
			{"shape": SAW, "f": [[0.0, f]], "det": -6.0},
			{"shape": SAW, "f": [[0.0, f]], "det": 7.0},
		],
		"flt": [
			{"type": F_LOWPASS, "f": [[0.0, 520.0], [minf(1.2, hold), 980.0]], "q": 0.8},
			{"type": F_PEAKING, "f": [[0.0, 780.0]], "q": 1.1, "db": 5.0},
		],
		"env": [peak, minf(1.1, hold * 0.4), hold * 0.4, release]})


## Sub drone with a slow beat between two detuned voices.
static func drone_note(v: Voice, midi: float, at: float, hold: float, release: float, peak: float) -> void:
	var f := v.midi(midi)
	v.layer({"at": at, "dur": hold + release + 0.1,
		"src": [
			{"shape": SINE, "f": [[0.0, f]]},
			{"shape": SINE, "f": [[0.0, f]], "det": 4.5},
		],
		"env": [peak, minf(1.6, hold * 0.35), hold * 0.35, release]})


## Low plucked bass pulse; the pitch dip makes it read as a struck skin.
static func bass_pulse(v: Voice, midi: float, at: float, velocity: float) -> void:
	var f := v.midi(midi)
	var vel := clampf(velocity, 0.02, 1.0)
	v.layer({"at": at, "dur": 0.5, "src": {"shape": SINE, "f": [[0.0, f * 1.02], [0.12, f * 0.985]]},
		"env": [0.24 * vel, 0.004, 0.0, 0.3]})
	v.layer({"at": at, "dur": 0.26, "src": {"shape": TRIANGLE, "f": [[0.0, f * 2.0]]},
		"flt": [{"type": F_LOWPASS, "f": [[0.0, 480.0]], "q": 1.0}],
		"env": [0.06 * vel, 0.003, 0.0, 0.18]})
	v.layer({"at": at, "dur": 0.014, "src": {"noise": 1.0},
		"flt": [{"type": F_BANDPASS, "f": [[0.0, 1100.0]], "q": 1.8}],
		"env": [0.025 * vel, 0.001, 0.0, 0.018]})


## Low shrine horn for cinematic mode.
static func horn_note(v: Voice, midi: float, at: float, hold: float, release: float, peak: float) -> void:
	var f := v.midi(midi)
	v.layer({"at": at, "dur": hold + release + 0.1,
		"src": [
			{"shape": SAW, "f": [[0.0, f]], "det": -4.0},
			{"shape": SAW, "f": [[0.0, f]], "det": 5.0},
		],
		"flt": [{"type": F_LOWPASS, "f": [[0.0, 230.0]], "q": 0.7}],
		"env": [peak, minf(1.6, hold * 0.5), hold * 0.35, release]})


## Very quiet moving-air bed, scheduled per phrase so it stops with the music.
static func air_swell(v: Voice, at: float, duration: float, peak: float) -> void:
	v.layer({"at": at, "dur": duration, "src": {"noise": 0.65},
		"flt": [{"type": F_BANDPASS, "f": [[0.0, 520.0], [duration * 0.6, 1050.0]], "q": 0.55}],
		"env": [peak, duration * 0.35, duration * 0.2, duration * 0.35]})


# ----------------------------------------------------------------- voice ----

## A render target for one cue/note. Layers add into `buf`; every layer is
## sources -> filter chain -> envelope -> additive write, mirroring the TS
## VoiceBuilder chain (osc/noise -> biquad -> env gain -> out).
class Voice:
	extends RefCounted
	var buf := PackedFloat32Array()
	var pitch := 1.0
	var rng: Rng

	func _init(seconds: float = 1.0, p: float = 1.0, seed: int = 1) -> void:
		pitch = maxf(0.25, p)
		rng = Rng.new(seed if seed != 0 else 1)
		buf.resize(int(seconds * Synths.SYNTH_RATE) + Synths.BLOCK + 16)

	## VoiceBuilder.hz: scale a frequency by the voice pitch multiplier.
	func hz(f: float) -> float:
		return maxf(1.0, f * pitch)

	## VoiceBuilder.midi: midi note number -> pitch-scaled Hz.
	func midi(note: float) -> float:
		return hz(440.0 * pow(2.0, (note - 69.0) / 12.0))

	func layer(spec: Dictionary) -> void:
		Synths._ensure_tables()
		var at := float(spec.get("at", 0.0))
		var dur := float(spec.get("dur", 0.1))
		var env: Array = spec.get("env", [1.0, 0.005, 0.0, 0.1])
		var peak := float(env[0])
		var attack := float(env[1])
		var hold := float(env[2])
		var decay := float(env[3])
		var trem: Array = spec.get("trem", [])
		var rate := Synths.SYNTH_RATE
		var start := int(at * rate)
		var n := int(dur * rate) + 1
		var scratch := PackedFloat32Array()
		scratch.resize(n)
		var src: Variant = spec.get("src", {})
		var sources: Array = src if src is Array else [src]
		for s: Dictionary in sources:
			Synths._render_source(scratch, s, pitch, rng)
		for flt: Dictionary in spec.get("flt", []):
			Synths._apply_filter(scratch, flt, pitch)
		var pos := 0
		while pos < n:
			var blk := min(Synths.BLOCK, n - pos)
			var t0 := float(pos) * Synths.INV_RATE
			var tb := t0 + float(blk) * Synths.INV_RATE
			var g0 := Synths.env_gain(t0, peak, attack, hold, decay)
			var g1 := Synths.env_gain(tb, peak, attack, hold, decay)
			if not trem.is_empty():
				g0 *= 1.0 + float(trem[1]) * sin(TAU * float(trem[0]) * t0)
				g1 *= 1.0 + float(trem[1]) * sin(TAU * float(trem[0]) * tb)
			var gd := (g1 - g0) / float(blk)
			var lim := buf.size() - start - pos
			if lim > blk:
				lim = blk
			var k := 0
			while k < lim:
				buf[start + pos + k] += scratch[pos + k] * (g0 + gd * float(k))
				k += 1
			pos += blk
