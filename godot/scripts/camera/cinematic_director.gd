class_name CinematicDirector
extends RefCounted
## Fixed-tick beat player for ultimates / domain cinematics. Port of the
## beat-advancing half of src/abilities/Cinematics.ts, restructured per the
## Godot contract: beats are a plain Array of
##   { "tick": int, "kind": String, "payload": Dictionary }
## and the clock advances exactly one tick per advance() call — no delta,
## no wall clock, fully deterministic and unit-testable.
##
## Beat kinds:
##   camera_cut   payload {shot?, position?, look_at?, fov?, roll?, cut?}
##                — shot names resolve through ShotRig; cut=true snaps,
##                  otherwise the camera layer smooths to current_shot.
##   shake        {strength, ticks?}            → SvcEvents SHAKE
##   letterbox    {amount, ticks?}              → SvcEvents LETTERBOX
##   flash        {color, opacity, ticks}       → SvcEvents FLASH
##   impact_frame {strength, invert?}           → SvcEvents IMPACT_FRAME
##   speedlines   {strength, ticks?}            → SvcEvents SPEEDLINES
##   domain_color {color, strength?, ticks?}    → SvcEvents "domainColor" (W8)
##   hold         {ticks}                       → freeze the clock N ticks
##   release      {}                            → clear any hold
## Any payload may carry "sfx": "id" (+ "volume") → SvcEvents SFX for W14.
##
## Screen FX / audio are emitted through SvcEvents; an injectable emit callable
## keeps the director testable headless (SvcEvents autoload may be absent).

const KIND_CAMERA_CUT := &"camera_cut"
const KIND_SHAKE := &"shake"
const KIND_LETTERBOX := &"letterbox"
const KIND_FLASH := &"flash"
const KIND_IMPACT_FRAME := &"impact_frame"
const KIND_SPEEDLINES := &"speedlines"
const KIND_DOMAIN_COLOR := &"domain_color"
const KIND_HOLD := &"hold"
const KIND_RELEASE := &"release"

var tick := 0
var active := true
var finished := false
var current_shot := {
	position = Vector3(0.0, 3.2, 11.0),
	look_at = Vector3(0.0, 1.1, 0.0),
	fov = 38.0,
	roll = 0.0,
	cut = true,
}

var _beats: Array = [] # sorted copies of the input beats
var _beat_index := 0
var _hold_ticks := 0
var _emit_fn := Callable()


## beats: Array[Dictionary] as above. emit_fn: optional Callable
## (event_name: StringName, payload: Dictionary); defaults to the SvcEvents
## autoload when available so main.gd can pass nothing.
func _init(beats: Array, emit_fn: Callable = Callable()) -> void:
	for beat_v: Variant in beats:
		var beat: Dictionary = beat_v
		_beats.append({
			tick = int(beat.get("tick", 0)),
			kind = StringName(beat.get("kind", "")),
			payload = beat.get("payload", {}),
		})
	# Sort by tick; stable within a tick (Array.sort_custom is stable in practice
	# for our sizes, and beats are authored in order anyway).
	_beats.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.tick) < int(b.tick))
	_emit_fn = emit_fn


## Advance the clock by exactly one tick and fire every beat due at it.
func advance() -> void:
	if not active:
		return
	if _hold_ticks > 0:
		# Held: the clock (and every fired effect) freezes for N ticks.
		_hold_ticks -= 1
		return
	# All beats consumed → hold at the end; the clock no longer advances.
	if _beat_index >= _beats.size():
		finished = true
		active = false
		return
	if tick == 0:
		while _beat_index < _beats.size() and int(_beats[_beat_index].tick) <= 0:
			_fire(_beats[_beat_index])
			_beat_index += 1
		if _hold_ticks > 0:
			return
		if _beat_index >= _beats.size():
			finished = true
			active = false
			return
	tick += 1
	while _beat_index < _beats.size() and int(_beats[_beat_index].tick) <= tick:
		_fire(_beats[_beat_index])
		_beat_index += 1
	if _beat_index >= _beats.size() and _hold_ticks <= 0:
		finished = true
		active = false


## Ticks remaining including any pending hold (0 when finished).
func ticks_left() -> int:
	if finished:
		return 0
	var last_tick := 0
	if not _beats.is_empty():
		last_tick = int(_beats[_beats.size() - 1].tick)
	return maxi(0, last_tick - tick) + _hold_ticks


func reset() -> void:
	tick = 0
	active = true
	finished = false
	_beat_index = 0
	_hold_ticks = 0


func _fire(beat: Dictionary) -> void:
	var kind: StringName = beat.kind
	var payload: Dictionary = beat.payload
	match kind:
		KIND_CAMERA_CUT:
			_fire_camera_cut(payload)
		KIND_SHAKE:
			_emit(SvcEventNames.SHAKE, {
				strength = float(payload.get("strength", 0.3)),
				ticks = int(payload.get("ticks", 16)),
			})
		KIND_LETTERBOX:
			_emit(SvcEventNames.LETTERBOX, {
				amount = float(payload.get("amount", 1.0)),
				ticks = int(payload.get("ticks", 30)),
			})
		KIND_FLASH:
			_emit(SvcEventNames.FLASH, {
				color = String(payload.get("color", "#ffffff")),
				opacity = float(payload.get("opacity", 0.5)),
				ticks = int(payload.get("ticks", 6)),
			})
		KIND_IMPACT_FRAME:
			_emit(SvcEventNames.IMPACT_FRAME, {
				strength = float(payload.get("strength", 0.5)),
				invert = bool(payload.get("invert", false)),
			})
		KIND_SPEEDLINES:
			_emit(SvcEventNames.SPEEDLINES, {
				strength = float(payload.get("strength", 0.6)),
				ticks = int(payload.get("ticks", 20)),
			})
		KIND_DOMAIN_COLOR:
			_emit(&"domainColor", {
				color = String(payload.get("color", "#ffffff")),
				strength = float(payload.get("strength", 1.0)),
				ticks = int(payload.get("ticks", 60)),
			})
		KIND_HOLD:
			_hold_ticks = maxi(0, int(payload.get("ticks", 0)))
		KIND_RELEASE:
			_hold_ticks = 0
		_:
			pass # Unknown kinds are ignored, never fatal mid-cinematic.
	# Audio attach: any beat may request a procedural SFX one-shot.
	if payload.has("sfx"):
		_emit(SvcEventNames.SFX, {
			id = String(payload.sfx),
			volume = float(payload.get("volume", 1.0)),
		})


func _fire_camera_cut(payload: Dictionary) -> void:
	var next_shot := current_shot.duplicate(true)
	next_shot.cut = bool(payload.get("cut", true))
	if payload.has("shot") and ShotRig.has_shot(String(payload.shot)):
		var rigged := ShotRig.shot(String(payload.shot), payload.get("ctx", {}))
		next_shot.position = rigged.position
		next_shot.look_at = rigged.look_at
		next_shot.fov = float(rigged.fov)
		next_shot.roll = float(rigged.roll)
	if payload.has("position"):
		next_shot.position = payload.position
	if payload.has("look_at"):
		next_shot.look_at = payload.look_at
	if payload.has("fov"):
		next_shot.fov = float(payload.fov)
	if payload.has("roll"):
		next_shot.roll = float(payload.roll)
	current_shot = next_shot


## Route through the injected callable when present, else the SvcEvents
## autoload (absent in headless `-s` test runs — then events are dropped).
func _emit(event_name: StringName, payload: Dictionary) -> void:
	if _emit_fn.is_valid():
		_emit_fn.call(event_name, payload)
		return
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		var bus := (loop as SceneTree).root.get_node_or_null(NodePath("SvcEvents"))
		if bus != null and bus.has_method(&"emit_event"):
			bus.call(&"emit_event", event_name, payload)


## Local mirror of SvcEvents.Names so this module compiles headless without
## depending on autoload presence; values must stay identical.
class SvcEventNames:
	const SHAKE := &"shake"
	const FLASH := &"flash"
	const SPEEDLINES := &"speedlines"
	const LETTERBOX := &"letterbox"
	const IMPACT_FRAME := &"impactFrame"
	const SFX := &"sfx"
