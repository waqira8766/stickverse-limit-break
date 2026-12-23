class_name AudioEngine
extends Node
## Zero-asset procedural audio engine — port of src/audio/AudioEngine.ts to
## Godot's AudioStreamGenerator/PCM architecture.
##
## Bus graph (created at runtime, idempotent):
##   generator(SFX dry)  -> SFX  ----------------------> Master [Compressor, HardLimiter] -> out
##   generator(Music dry)-> Music --------------------> Master
##   generator(wet send) -> ShrineReverb [AudioEffectReverb] -> Master
##   file-cue players    -> SVPan0..5 [AudioEffectPanner] -> SFX
## The TS convolver + per-voice sends become one wet generator: each synth
## voice is copied into it scaled by its reverb send (def.reverb * 0.9), and
## music adds 0.36 like the duckGain send in the browser graph.
##
## Everything mixes in GDScript at Synths.SYNTH_RATE (22.05 kHz) into three
## AudioStreamGenerators running at MIX_RATE_CUSTOM — the audio server
## resamples them to the device rate, so SFX/music never fight the project
## mix rate. The stream clock (frames consumed by AudioServer) drives the
## MusicDirector scheduler; it is never tick-based.
##
## `init()` is idempotent (call once from a user gesture equivalent, e.g. the
## first button press); `dispose()` is terminal and safe to call twice.

const SYNTH_RATE := Synths.SYNTH_RATE
const MAX_VOICES := 30
const MIX_BLOCK := 256
const MUSIC_SEND := 0.36
const MASTER_RAMP_SECONDS := 0.06
const SFX_BUFFER_SECONDS := 0.25
const MUSIC_BUFFER_SECONDS := 0.5
const WET_BUFFER_SECONDS := 0.35
const FILE_VOICES := 6
## Exact-id dedupe window (README: collapses a manual play + the same event).
const EXACT_WINDOW := 0.012

const BUS_SFX := "SFX"
const BUS_MUSIC := "Music"
const BUS_REVERB := "ShrineReverb"
const BUS_PAN_PREFIX := "SVPan"
const SFX_FILE_DIR := "res://assets/audio/sfx/"

var debug_plays := 0
var _playback_count := 0
var debug_drops := 0
var debug_suppressed := 0
var debug_last_id := ""

var _initialized := false
var _disposed := false
var _rng := Rng.new(0x5eed04)
var _master_volume := 0.8
var _sfx_volume := 0.85
var _music_volume := 0.55
var _master_db := -80.0
var _sfx_db := -80.0
var _music_db := -80.0
var _intensity := 0.4
var _paused := false
var _pending_music := ""

var _bus_master := -1
var _bus_sfx := -1
var _bus_music := -1
var _bus_reverb := -1

var _sfx_player: AudioStreamPlayer
var _music_player: AudioStreamPlayer
var _wet_player: AudioStreamPlayer
var _sfx_pb: AudioStreamGeneratorPlayback
var _music_pb: AudioStreamGeneratorPlayback
var _wet_pb: AudioStreamGeneratorPlayback
var _sfx_buffer_frames := 0

var _voices: Array = []
var _voice_pool: Array = []
var _music_voices: Array = []
var _jobs: Array = []
var _last_id_at := {}
var _last_family_at := {}
var _warned_ids := {}
var _dedupe_bias := 0.0
var _charge_voice: VoiceSlot = null
var _charge_ticks := 0
var _attach_detach := Callable()

var _file_streams := {}
var _file_players: Array = []

# Stream clock: frames pushed vs frames still buffered in the generator.
var _pushed_frames := 0
var _played_frames := 0
var _music_director: MusicDirector
var _layer_targets := PackedFloat32Array()
var _layer_gains := PackedFloat32Array()

var _mix_dl := PackedFloat32Array()
var _mix_dr := PackedFloat32Array()
var _mix_ml := PackedFloat32Array()
var _mix_mr := PackedFloat32Array()
var _mix_wl := PackedFloat32Array()
var _mix_wr := PackedFloat32Array()
var _push_scratch := PackedVector2Array()


# ------------------------------------------------------------- lifecycle ----

## Create the bus graph and generator players. Idempotent; a second call is a
## no-op, matching the TS init() contract.
func init() -> void:
	if _disposed or _initialized:
		return
	_initialized = true
	_setup_buses()
	_setup_players()
	_layer_targets.resize(MusicDirector.LAYER_NAMES.size())
	_layer_gains.resize(MusicDirector.LAYER_NAMES.size())
	for i in _layer_gains.size():
		_layer_gains[i] = 0.0
		_layer_targets[i] = 0.0
	_apply_volumes(true)
	_music_director = MusicDirector.new(self, _intensity)
	_music_director.set_paused(_paused)
	if _pending_music != "":
		var mode := _pending_music
		_pending_music = ""
		start_music(mode)


func _setup_buses() -> void:
	_bus_master = AudioServer.get_bus_index("Master")
	if _bus_master < 0:
		_bus_master = 0
	# Master chain: gentle compressor + safety limiter (a busy ultimate must
	# never clip the output). TS: threshold -16, ratio 2.4, attack 7 ms
	# (Godot caps attack_us at 2000), release 280 ms; limiter ceiling -3 dB.
	if _find_effect_index(_bus_master, "sv_compressor") < 0:
		var comp := AudioEffectCompressor.new()
		comp.resource_name = "sv_compressor"
		comp.threshold = -16.0
		comp.ratio = 2.4
		comp.attack_us = 2000.0
		comp.release_ms = 280.0
		AudioServer.add_bus_effect(_bus_master, comp)
	if _find_effect_index(_bus_master, "sv_limiter") < 0:
		var limiter := AudioEffectHardLimiter.new()
		limiter.resource_name = "sv_limiter"
		limiter.ceiling_db = -3.0
		limiter.release = 0.1
		AudioServer.add_bus_effect(_bus_master, limiter)

	_bus_sfx = _ensure_bus(BUS_SFX)
	_bus_music = _ensure_bus(BUS_MUSIC)
	_bus_reverb = _ensure_bus(BUS_REVERB)
	# Shrine reverb: the TS convolver impulse (3.2 s dark stone hall) becomes
	# a wide algorithmic reverb bus fed only by the wet generator.
	if _find_effect_index(_bus_reverb, "sv_reverb") < 0:
		var reverb := AudioEffectReverb.new()
		reverb.resource_name = "sv_reverb"
		reverb.room_size = 0.86
		reverb.damping = 0.55
		reverb.wet = 1.0
		reverb.dry = 0.0
		reverb.predelay_msec = 19.0
		reverb.predelay_feedback = 0.35
		reverb.spread = 1.0
		reverb.hipass = 0.1
		AudioServer.add_bus_effect(_bus_reverb, reverb)
		AudioServer.set_bus_volume_db(_bus_reverb, linear_to_db(0.85))
	# Per-cue pan buses for licensed file cues (AudioStreamPlayer has no pan).
	for i in FILE_VOICES:
		var bus := _ensure_bus("%s%d" % [BUS_PAN_PREFIX, i])
		if _find_effect_index(bus, "sv_panner") < 0:
			var panner := AudioEffectPanner.new()
			panner.resource_name = "sv_panner"
			AudioServer.add_bus_effect(bus, panner)


func _ensure_bus(bus_name: String) -> int:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx >= 0:
		return idx
	AudioServer.add_bus()
	idx = AudioServer.bus_count - 1
	AudioServer.set_bus_name(idx, bus_name)
	AudioServer.set_bus_send(idx, "Master")
	return idx


func _find_effect_index(bus_idx: int, effect_name: String) -> int:
	var count := AudioServer.get_bus_effect_count(bus_idx)
	for i in count:
		var effect := AudioServer.get_bus_effect(bus_idx, i)
		if effect != null and effect.resource_name == effect_name:
			return i
	return -1


func _setup_players() -> void:
	_sfx_player = _make_generator_player(BUS_SFX, SFX_BUFFER_SECONDS)
	_music_player = _make_generator_player(BUS_MUSIC, MUSIC_BUFFER_SECONDS)
	_wet_player = _make_generator_player(BUS_REVERB, WET_BUFFER_SECONDS)
	_ensure_playbacks()
	var generator := _sfx_player.stream as AudioStreamGenerator
	_sfx_buffer_frames = int(generator.mix_rate * generator.buffer_length)
	_mix_dl.resize(MIX_BLOCK)
	_mix_dr.resize(MIX_BLOCK)
	_mix_ml.resize(MIX_BLOCK)
	_mix_mr.resize(MIX_BLOCK)
	_mix_wl.resize(MIX_BLOCK)
	_mix_wr.resize(MIX_BLOCK)
	_push_scratch.resize(MIX_BLOCK)
	for i in FILE_VOICES:
		var player := AudioStreamPlayer.new()
		player.bus = "%s%d" % [BUS_PAN_PREFIX, i]
		add_child(player)
		_file_players.append(player)


func _make_generator_player(bus_name: String, buffer_seconds: float) -> AudioStreamPlayer:
	var generator := AudioStreamGenerator.new()
	generator.mix_rate_mode = AudioStreamGenerator.MIX_RATE_CUSTOM
	generator.mix_rate = SYNTH_RATE
	generator.buffer_length = buffer_seconds
	var player := AudioStreamPlayer.new()
	player.stream = generator
	player.bus = bus_name
	player.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
	add_child(player)
	# play() is deferred to the first pump: the engine may be constructed
	# before entering the scene tree (headless tests, deferred wiring).
	if player.is_inside_tree():
		player.play()
	return player


## Terminal teardown, safe to call twice. Detaches the event adapter, stops
## music and the charge bed, stops and frees the players. Runtime buses stay
## (they are process-global and rebuilt idempotently by a future init).
func dispose() -> void:
	if _disposed:
		return
	_disposed = true
	if _attach_detach.is_valid():
		_attach_detach.call()
	_attach_detach = Callable()
	_stop_charge(0.03)
	if _music_director != null:
		_music_director.dispose()
		_music_director = null
	_pending_music = ""
	for player in [_sfx_player, _music_player, _wet_player]:
		if player is AudioStreamPlayer:
			(player as AudioStreamPlayer).stop()
			(player as AudioStreamPlayer).queue_free()
	_sfx_player = null
	_music_player = null
	_wet_player = null
	_sfx_pb = null
	_music_pb = null
	_wet_pb = null
	for player in _file_players:
		if player is AudioStreamPlayer:
			(player as AudioStreamPlayer).stop()
			(player as AudioStreamPlayer).queue_free()
	_file_players.clear()
	_voices.clear()
	_voice_pool.clear()
	_music_voices.clear()
	_jobs.clear()
	_last_id_at.clear()
	_last_family_at.clear()
	_charge_voice = null
	_charge_ticks = 0


## AudioAttach registers its detach here so dispose() unwires the bus adapter,
## mirroring the TS engine owning attach()/detach bookkeeping.
func register_detach(detach: Callable) -> void:
	_attach_detach = detach


func is_initialized() -> bool:
	return _initialized


# ------------------------------------------------------------- settings ----

## 0..1 each, applied through the perceptual curve with a 60 ms ramp.
func set_volumes(master: float, sfx: float, music: float) -> void:
	_master_volume = clampf(master, 0.0, 1.0)
	_sfx_volume = clampf(sfx, 0.0, 1.0)
	_music_volume = clampf(music, 0.0, 1.0)


## 0 = sparse shrine atmosphere, 1 = full taiko/lead/choir battle.
func set_intensity(value: float) -> void:
	_intensity = clampf(value, 0.0, 1.0)
	if _music_director != null:
		_music_director.set_intensity(_intensity)


func set_paused(paused: bool) -> void:
	if _disposed:
		return
	_paused = paused
	if _music_director != null:
		_music_director.set_paused(paused)
	if paused:
		_stop_charge(0.12)


# ---------------------------------------------------------------- music ----

func start_music(mode: String) -> void:
	if _disposed:
		return
	if not _initialized or _music_director == null:
		_pending_music = mode
		return
	_music_director.start(mode)


func stop_music(fade_seconds: float = 0.8) -> void:
	if _disposed:
		return
	_pending_music = ""
	if _music_director != null:
		_music_director.stop(clampf(fade_seconds, 0.0, 10.0))


func get_music_director() -> MusicDirector:
	return _music_director


## Engine-side layer gain targets (MusicDirector pushes these; we smooth the
## actual gains with the 0.35 s setTargetAtTime time constant).
func set_music_layer_target(layer: int, target: float) -> void:
	if layer >= 0 and layer < _layer_targets.size():
		_layer_targets[layer] = target


## Music note spawn from the director: enqueued with an absolute stream time
## and rendered under the per-frame synthesis budget (kept sorted by due).
func spawn_music_note(key: String, factory: Callable, at_time: float, volume: float, layer: int, pan: float) -> void:
	if _disposed:
		return
	var due := int(at_time * SYNTH_RATE)
	if due < _played_frames - 220:
		return
	var job := {"key": key, "factory": factory, "due": due, "volume": volume, "layer": layer, "pan": pan}
	var i := 0
	while i < _jobs.size() and int(_jobs[i]["due"]) <= due:
		i += 1
	_jobs.insert(i, job)


# ------------------------------------------------------------------ sfx ----

## One-shot cue. pitch_db: pitch in decibels on the octave scale (+12 dB =
## one octave up, 0 = neutral); clamped to the TS 0.5..2 ratio range.
func play_sfx(id: String, volume: float = 1.0, pitch_db: float = 0.0, pan: float = 0.0) -> bool:
	return play_sfx_ratio(id, volume, pow(2.0, pitch_db / 12.0), pan)


## TS playSfx parity: pitch is a 0.5..2 playback ratio (attach uses this).
## Returns true when the cue landed as a audible voice (synth or file),
## false when it was dropped, suppressed by a dedupe window or inert.
func play_sfx_ratio(id: String, volume: float = 1.0, pitch: float = 1.0, pan: float = 0.0) -> bool:
	if _disposed or not _initialized:
		return false
	var resolved: Dictionary = Synths.resolve(id)
	var rid: String = resolved["id"]
	# charge_stop is a control cue: it fades the charge bed, plays nothing.
	if rid == "charge_stop":
		_charge_ticks = 0
		_stop_charge(0.14)
		return false
	var m: Dictionary = resolved["meta"]
	var vol := clampf(volume, 0.0, 1.5)
	if vol <= 0.0:
		return false
	if rid == "charge_start":
		_stop_charge(0.05)
	# Voice cap first (TS order): excess cues are dropped, never stolen.
	if _voices.size() + _file_active_count() >= MAX_VOICES:
		debug_drops += 1
		return false
	# Exact-id window catches a manual play + the same event in one frame;
	# the family window catches semantic duplicates (hit + explicit hit_light).
	var now := _dedupe_now()
	if now - float(_last_id_at.get(rid, -1.0e9)) < EXACT_WINDOW:
		debug_suppressed += 1
		return false
	var family: String = m["family"]
	if now - float(_last_family_at.get(family, -1.0e9)) < float(m["dedupe_ms"]) / 1000.0:
		debug_suppressed += 1
		return false
	_last_id_at[rid] = now
	_last_family_at[family] = now
	if bool(resolved["unknown"]) and not _warned_ids.has(id):
		_warned_ids[id] = true
		push_warning("[AudioEngine] Unknown sfx id \"%s\" — using \"%s\"." % [id, rid])
	# Licensed replacement preferred when present, synthesis otherwise.
	# The charge bed needs a tracked synth voice to fade, so it never uses a file.
	if rid != "charge_start" and _play_file(rid, vol, pitch, pan):
		debug_plays += 1
		_playback_count += 1
		debug_last_id = rid
		if rid == "charge_start":
			_charge_ticks = 0
		return true
	var buffer := Synths.render(rid)
	var voice := _acquire_voice()
	voice.id = rid
	voice.buffer = buffer
	# Up to ~1.8 ms of read-offset jitter keeps repeated hits from
	# phase-locking to each other (the TS graph got this from Math.random).
	voice.pos = float(_rng.int_in(0, 40)) * 0.5
	voice.step = clampf(pitch, 0.5, 2.0)
	voice.vol = vol
	var theta := (clampf(pan, -1.0, 1.0) + 1.0) * 0.25 * PI
	voice.gl = cos(theta)
	voice.gr = sin(theta)
	voice.wet = clampf(float(m["reverb"]), 0.0, 1.0) * 0.9
	voice.fade = 1.0
	voice.fade_speed = 0.0
	_voices.append(voice)
	if rid == "charge_start":
		_charge_voice = voice
		_charge_ticks = 0
	debug_plays += 1
	_playback_count += 1
	debug_last_id = rid
	return true


## Lifetime count of cues that actually landed as audible voices (synth or
## file). Dropping/suppressed/control cues never increment it.
func playback_count() -> int:
	return _playback_count


## A stale/failed import leaves <id>.ogg.import with valid=false (and no
## path remap) while ResourceLoader.exists() keeps returning true; load()
## would spam "Failed loading resource" for those, so gate on it.
func _file_cue_importable(path: String) -> bool:
	var import_path := path + ".import"
	if not FileAccess.file_exists(import_path):
		return true
	var text := FileAccess.get_file_as_string(import_path)
	return not text.contains("valid=false") and text.contains("path=")


## Licensed file cue: res://assets/audio/sfx/<id>.ogg wins over synthesis when
## the import pass has it. Uses a small panned player pool; pan rides a
## dedicated AudioEffectPanner bus per file voice.
func _play_file(rid: String, vol: float, pitch: float, pan: float) -> bool:
	var path := SFX_FILE_DIR + rid + ".ogg"
	if not _file_streams.has(rid):
		# exists() is true even for a broken/empty import, so also require a
		# non-empty source file before handing the cue to the loader.
		var ok := false
		if ResourceLoader.exists(path) and _file_cue_importable(path):
			if FileAccess.file_exists(path):
				var handle := FileAccess.open(path, FileAccess.READ)
				# The magic check guards against .import remaps whose source file
				# vanished (ResourceLoader.exists is true, load() would spam errors).
				var magic := PackedByteArray()
				if handle != null:
					magic = handle.get_buffer(4)
					handle.seek(0)
				ok = handle != null and handle.get_length() > 0 and magic.get_string_from_ascii() == "OggS"
				if handle != null:
					handle.close()
				_file_streams[rid] = load(path) if ok else null
			else:
				# Exported .pck builds pack imported streams without raw .ogg files.
				var loaded: Variant = load(path)
				_file_streams[rid] = loaded if loaded is AudioStream else null
		else:
			_file_streams[rid] = null
	var stream: AudioStream = _file_streams[rid]
	if stream == null:
		return false
	var player := _acquire_file_player()
	if player == null:
		debug_drops += 1
		return true
	if not player.is_inside_tree():
		# Deferred wiring / headless: cannot start playback yet. Treat the cue
		# as handled so the synth path does not double it.
		return true
	var bus_idx := AudioServer.get_bus_index(player.bus)
	if bus_idx >= 0:
		var panner := AudioServer.get_bus_effect(bus_idx, 0) as AudioEffectPanner
		if panner != null:
			panner.pan = clampf(pan, -1.0, 1.0)
	player.stream = stream
	player.volume_db = linear_to_db(maxf(vol, 0.0001))
	player.pitch_scale = clampf(pitch, 0.5, 2.0)
	player.play()
	return true


func _acquire_file_player() -> AudioStreamPlayer:
	for player in _file_players:
		if not (player as AudioStreamPlayer).playing:
			return player
	return null


func _file_active_count() -> int:
	var count := 0
	for player in _file_players:
		if (player as AudioStreamPlayer).playing:
			count += 1
	return count


## Charge bed bookkeeping (README "Charge bed"): charge_start opens the swell,
## charge_stop / pause / a new charge / dispose fade it out immediately.
func _stop_charge(fade: float = 0.15) -> void:
	var voice := _charge_voice
	_charge_voice = null
	if voice != null:
		voice.fade_speed = 1.0 / maxf(0.01, fade)


func charge_tick_count() -> int:
	return _charge_ticks


func set_charge_ticks(count: int) -> void:
	_charge_ticks = count


# ----------------------------------------------------------------- pump ----

func _process(delta: float) -> void:
	_pump(delta)


## Per-frame presentation pump: bus volume ramps, music synthesis jobs, the
## stream-clock scheduler wake-up, and PCM mixing into the generators.
func _pump(delta: float) -> void:
	if _disposed or not _initialized:
		return
	_update_volume_ramp(delta)
	_ensure_playbacks()
	if _music_director != null:
		_drain_jobs()
		_music_director.pump(stream_now(), delta)
	_mix_and_push()


## Start the generator players once they are inside the scene tree and grab
## their playbacks. Safe to call every pump; no-op once running.
func _ensure_playbacks() -> void:
	if _sfx_pb == null and _sfx_player != null and _sfx_player.is_inside_tree():
		_sfx_player.play()
		_sfx_pb = _sfx_player.get_stream_playback() as AudioStreamGeneratorPlayback
	if _music_pb == null and _music_player != null and _music_player.is_inside_tree():
		_music_player.play()
		_music_pb = _music_player.get_stream_playback() as AudioStreamGeneratorPlayback
	if _wet_pb == null and _wet_player != null and _wet_player.is_inside_tree():
		_wet_player.play()
		_wet_pb = _wet_player.get_stream_playback() as AudioStreamGeneratorPlayback


func stream_now() -> float:
	return float(_played_frames) / float(SYNTH_RATE)


func _dedupe_now() -> float:
	# Presentation clock only (never read inside simulation code).
	return float(Time.get_ticks_msec()) * 0.001 + _dedupe_bias


## Test/presentation seam: pretend this much audio was consumed. Headless
## drivers never pull frames, so tests drive the stream clock manually.
func debug_advance_stream(seconds: float) -> void:
	_played_frames += int(seconds * SYNTH_RATE)


## Test seam for dedupe windows without sleeping.
func shift_dedupe_clock(seconds: float) -> void:
	_dedupe_bias += seconds


## Test seam: retire every active SFX voice as if it finished playing. The
## headless Dummy driver never consumes generator frames, so the mix loop
## cannot age voices out; tests flush them explicitly between cues.
func debug_flush_voices() -> void:
	while not _voices.is_empty():
		_retire_voice(_voices.size() - 1)


func _update_volume_ramp(delta: float) -> void:
	var t := clampf(delta / MASTER_RAMP_SECONDS, 0.0, 1.0)
	var master_target := _target_db(_master_volume)
	var sfx_target := _target_db(_sfx_volume)
	var music_target := _target_db(_music_volume)
	_master_db += (master_target - _master_db) * t
	_sfx_db += (sfx_target - _sfx_db) * t
	_music_db += (music_target - _music_db) * t
	AudioServer.set_bus_volume_db(_bus_master, _master_db)
	AudioServer.set_bus_volume_db(_bus_sfx, _sfx_db)
	AudioServer.set_bus_volume_db(_bus_music, _music_db)


func _target_db(volume: float) -> float:
	if volume <= 0.0001:
		return -80.0
	# Perceptual curve from the TS graph: pow(v, 1.3) into the bus gain.
	return linear_to_db(pow(clampf(volume, 0.0, 1.0), 1.3))


func _apply_volumes(immediate: bool) -> void:
	_master_db = _target_db(_master_volume)
	_sfx_db = _target_db(_sfx_volume)
	_music_db = _target_db(_music_volume)
	if immediate:
		AudioServer.set_bus_volume_db(_bus_master, _master_db)
		AudioServer.set_bus_volume_db(_bus_sfx, _sfx_db)
		AudioServer.set_bus_volume_db(_bus_music, _music_db)


## Render queued music notes under a wall-clock budget so a cold cue spreads
## synthesis across frames instead of hitching the game.
func _drain_jobs() -> void:
	if _jobs.is_empty():
		return
	var started := Time.get_ticks_usec()
	while not _jobs.is_empty():
		var job: Dictionary = _jobs[0]
		_jobs.remove_at(0)
		# A note that missed its window is dropped rather than played late.
		if int(job["due"]) < _played_frames - 220:
			continue
		var buffer: PackedFloat32Array = Synths.render_instrument(str(job["key"]), job["factory"])
		if buffer.size() > 1 and _music_voices.size() < 48:
			var slot := MusicVoiceSlot.new()
			slot.buffer = buffer
			slot.start = int(job["due"])
			slot.volume = float(job["volume"])
			slot.layer = int(job["layer"])
			var theta := (float(job["pan"]) + 1.0) * 0.25 * PI
			slot.gl = cos(theta)
			slot.gr = sin(theta)
			_music_voices.append(slot)
		var budget_us := 4000 if OS.has_feature("web") else 20000
		if Time.get_ticks_usec() - started > budget_us:
			break


func _mix_and_push() -> void:
	if _sfx_pb == null or _music_pb == null or _wet_pb == null:
		return
	var now := stream_now()
	var blocks := 0
	# Gate all three generators together: they share one push cadence and
	# rate, so the fullest buffer throttles the group and they stay in sync.
	while blocks < 8 and _sfx_pb.get_frames_available() >= MIX_BLOCK \
			and _music_pb.get_frames_available() >= MIX_BLOCK \
			and _wet_pb.get_frames_available() >= MIX_BLOCK:
		_mix_dl.fill(0.0)
		_mix_dr.fill(0.0)
		_mix_ml.fill(0.0)
		_mix_mr.fill(0.0)
		_mix_wl.fill(0.0)
		_mix_wr.fill(0.0)
		_mix_sfx_voices()
		_mix_music_voices(now)
		_push_block(_sfx_pb, _mix_dl, _mix_dr)
		_push_block(_music_pb, _mix_ml, _mix_mr)
		_push_block(_wet_pb, _mix_wl, _mix_wr)
		_pushed_frames += MIX_BLOCK
		blocks += 1
		_advance_clock()


func _advance_clock() -> void:
	var buffered: int = _sfx_buffer_frames - _sfx_pb.get_frames_available()
	var consumed := _pushed_frames - buffered
	if consumed > _played_frames:
		_played_frames = consumed


func _mix_sfx_voices() -> void:
	var block_dt := float(MIX_BLOCK) / float(SYNTH_RATE)
	var i := 0
	while i < _voices.size():
		var v: VoiceSlot = _voices[i]
		if v.fade_speed > 0.0:
			v.fade = maxf(0.0, v.fade - v.fade_speed * block_dt)
		if v.fade <= 0.0 or v.pos >= float(v.buffer.size() - 2):
			_retire_voice(i)
			continue
		var buf := v.buffer
		var blen := buf.size() - 2
		var pos := v.pos
		var step := v.step
		var gain := v.vol * v.fade
		var gl := v.gl * gain
		var gr := v.gr * gain
		var wgl := gl * v.wet
		var wgr := gr * v.wet
		var k := 0
		while k < MIX_BLOCK:
			var ip := int(pos)
			if ip > blen:
				break
			var frac := pos - float(ip)
			var s := buf[ip] + (buf[ip + 1] - buf[ip]) * frac
			_mix_dl[k] += s * gl
			_mix_dr[k] += s * gr
			_mix_wl[k] += s * wgl
			_mix_wr[k] += s * wgr
			pos += step
			k += 1
		v.pos = pos
		i += 1


func _mix_music_voices(now: float) -> void:
	if _music_director == null:
		return
	var fade := _music_director.fade_value(now)
	var duck := _music_director.duck_value(now)
	if fade <= 0.0 and not _music_director.is_playing():
		# Stopped score: drop the scheduled notes instead of leaking slots.
		_music_voices.clear()
		return
	var block_start := _pushed_frames
	var block_end := block_start + MIX_BLOCK
	var i := 0
	while i < _music_voices.size():
		var v: MusicVoiceSlot = _music_voices[i]
		if v.start >= block_end:
			i += 1
			continue
		if v.pos >= float(v.buffer.size() - 2):
			_music_voices.remove_at(i)
			continue
		var k := maxi(0, v.start - block_start)
		var buf := v.buffer
		var blen := buf.size() - 2
		var pos := v.pos
		var step := v.step
		var gain := v.volume * fade * duck
		if v.layer >= 0 and v.layer < _layer_gains.size():
			gain *= _layer_gains[v.layer]
		var gl := v.gl * gain
		var gr := v.gr * gain
		var wgl := gl * MUSIC_SEND
		var wgr := gr * MUSIC_SEND
		while k < MIX_BLOCK:
			var ip := int(pos)
			if ip > blen:
				break
			var frac := pos - float(ip)
			var s := buf[ip] + (buf[ip + 1] - buf[ip]) * frac
			_mix_ml[k] += s * gl
			_mix_mr[k] += s * gr
			_mix_wl[k] += s * wgl
			_mix_wr[k] += s * wgr
			pos += step
			k += 1
		v.pos = pos
		i += 1
	# Smooth layer gains toward targets (setTargetAtTime(0.35) equivalent).
	var dt_block := float(MIX_BLOCK) / float(SYNTH_RATE)
	var smooth := 1.0 - exp(-dt_block / 0.35)
	for layer in _layer_gains.size():
		var current := _layer_gains[layer]
		_layer_gains[layer] = current + (_layer_targets[layer] - current) * smooth


func _retire_voice(index: int) -> void:
	var v: VoiceSlot = _voices[index]
	if _charge_voice == v:
		_charge_voice = null
	_voices.remove_at(index)
	if _voice_pool.size() < MAX_VOICES:
		v.buffer = PackedFloat32Array()
		_voice_pool.append(v)


func _push_block(pb: AudioStreamGeneratorPlayback, l: PackedFloat32Array, r: PackedFloat32Array) -> void:
	var frames := _push_scratch
	for i in MIX_BLOCK:
		frames[i] = Vector2(l[i], r[i])
	pb.push_buffer(frames)


func _acquire_voice() -> VoiceSlot:
	if not _voice_pool.is_empty():
		var pooled: VoiceSlot = _voice_pool.pop_back()
		return pooled
	return VoiceSlot.new()


func debug_active_voices() -> int:
	return _voices.size()


func debug_charge_active() -> bool:
	return _charge_voice != null


# ---------------------------------------------------------------- slots ----

## One pooled SFX voice: a rendered cue buffer plus mix-time pitch/pan/gain.
## Pitch resampling and constant-power panning happen in the mix loop, so one
## buffer serves every volume/pitch/pan combination.
class VoiceSlot:
	extends RefCounted
	var id := ""
	var buffer := PackedFloat32Array()
	var pos := 0.0
	var step := 1.0
	var vol := 1.0
	var gl := 0.7071
	var gr := 0.7071
	var wet := 0.0
	var fade := 1.0
	var fade_speed := 0.0


## One scheduled music note (instrument buffer + absolute stream start frame).
class MusicVoiceSlot:
	extends RefCounted
	var buffer := PackedFloat32Array()
	var start := 0
	var pos := 0.0
	var step := 1.0
	var volume := 1.0
	var layer := 0
	var gl := 0.7071
	var gr := 0.7071
