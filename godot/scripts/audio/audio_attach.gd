class_name AudioAttach
extends RefCounted
## Gameplay event -> cue adapter — port of AudioEngine.attach(bus) from
## src/audio/AudioEngine.ts, wired to the Godot event bus (autoload SvcEvents
## in the shipped game; any node with subscribe/emit_event works, which keeps
## headless tests free of the autoload).
##
## Semantic families collapse cues that the battle layer also plays manually
## (e.g. a `hit` event plus an explicit `sfx: hit_light` in the same frame):
## the engine's dedupe windows do the collapsing — exact-id 12 ms, impact
## 14-20 ms, parry 60-80 ms, ko/fight call 400 ms, transform 400 ms,
## ultimate 500-600 ms, guardbreak 200 ms, combo 120 ms.

const HIT_BY_IMPACT := {
	"heavy": "hit_heavy",
	"slam": "hit_slam",
	"energy": "hit_energy",
	"void": "hit_void",
	"ultimate": "cinematic_hit",
	"parry": "parry",
	"fist": "hit_light",
	"kick": "hit_light",
	"slash": "hit_light",
}

var _engine: AudioEngine
var _detach := Callable()
var _charge_ticks := 0


## Subscribe to the bus. Idempotent per attach instance: calling attach again
## returns the existing detach. The detach is also registered on the engine so
## AudioEngine.dispose() unwires the adapter.
func attach(engine: AudioEngine, bus: Node) -> Callable:
	if _detach.is_valid():
		return _detach
	_engine = engine
	var offs: Array = []
	offs.append(bus.subscribe(&"sfx", _on_sfx))
	offs.append(bus.subscribe(&"hit", _on_hit))
	offs.append(bus.subscribe(&"block", _on_block))
	offs.append(bus.subscribe(&"parry", _on_parry))
	offs.append(bus.subscribe(&"announce", _on_announce))
	offs.append(bus.subscribe(&"ultimateStart", _on_ultimate_start))
	offs.append(bus.subscribe(&"ultimateEnd", _on_ultimate_end))
	offs.append(bus.subscribe(&"combo", _on_combo))
	offs.append(bus.subscribe(&"transform", _on_transform))
	offs.append(bus.subscribe(&"fighterEvent", _on_fighter_event))
	var offs_ref := offs
	_detach = func() -> void:
		for off: Callable in offs_ref:
			if off.is_valid():
				off.call()
		offs_ref.clear()
	engine.register_detach(_detach)
	return _detach


func detach() -> void:
	if _detach.is_valid():
		_detach.call()


# ------------------------------------------------------------- handlers ----

func _on_sfx(payload: Dictionary) -> void:
	_engine.play_sfx_ratio(
		str(payload.get("id", "")),
		float(payload.get("volume", 1.0)),
		float(payload.get("pitch", 1.0)),
		0.0,
	)


## impact -> hit family mapping; volume follows damage, pitch falls slightly
## with combo length, pan follows the contact point (arena x -> +/-0.78).
func _on_hit(payload: Dictionary) -> void:
	var id: String = HIT_BY_IMPACT.get(str(payload.get("impact", "")), "hit_light")
	var volume := clampf(0.65 + float(payload.get("damage", 0.0)) / 260.0, 0.55, 1.1)
	var pitch := 1.0 - minf(0.05, float(payload.get("combo", 0)) * 0.0025)
	_engine.play_sfx_ratio(id, volume, pitch, _pan_for_x(_point_x(payload)))


func _on_block(payload: Dictionary) -> void:
	_engine.play_sfx_ratio("block", 0.7, 1.0, _pan_for_x(_point_x(payload)))


## counter when rawDamage == 0 && critical (the counter/repulsion case),
## otherwise parry — same payload split as the TS adapter.
func _on_parry(payload: Dictionary) -> void:
	var is_counter := is_zero_approx(float(payload.get("rawDamage", 0.0))) and bool(payload.get("critical", false))
	_engine.play_sfx_ratio("counter" if is_counter else "parry", 1.0, 1.0, _pan_for_x(_point_x(payload)))


## Announcements stay silent except the ones with a dedicated cue, so they
## never fight the existing cues (FIGHT! / K.O. / DOUBLE K.O. / GUARD BREAK).
func _on_announce(payload: Dictionary) -> void:
	var text := str(payload.get("text", "")).strip_edges().to_upper()
	if text == "FIGHT!":
		_engine.play_sfx_ratio("fight_call", 1.0)
	elif text == "K.O." or text == "DOUBLE K.O.":
		_engine.play_sfx_ratio("ko_call", 1.1)
	elif text == "GUARD BREAK":
		_engine.play_sfx_ratio("guard_break", 0.9)


## ultimateStart pitches down slightly for Shiro, like the TS adapter.
func _on_ultimate_start(payload: Dictionary) -> void:
	var pitch := 0.92 if _is_shiro(payload) else 1.0
	_engine.play_sfx_ratio("ultimate_start", 1.0, pitch, _side_pan(payload, 0.2))


func _on_ultimate_end(payload: Dictionary) -> void:
	_engine.play_sfx_ratio("ultimate_finish", 1.1, 1.0, _side_pan(payload, 0.2))


## A very quiet combo_accent at 5, 10, 15... hits with rising pitch.
func _on_combo(payload: Dictionary) -> void:
	var hits := int(payload.get("hits", 0))
	if hits >= 5 and hits % 5 == 0:
		var pitch := 0.94 + minf(0.35, float(hits) * 0.012)
		_engine.play_sfx_ratio("combo_accent", 0.12, pitch)


## transform, gently pitched per fighter (Shiro reads darker).
func _on_transform(payload: Dictionary) -> void:
	var pitch := 0.93 if _is_shiro(payload) else 1.02
	_engine.play_sfx_ratio("transform", 1.0, pitch, _side_pan(payload, 0.22))


## Charge holds have no stop event: chargeStart opens the swell, every second
## chargeTick (~0.27 s) keeps a rising pulse alive until charging stops.
## transformEnd/formEnd get their release cues here too.
func _on_fighter_event(payload: Dictionary) -> void:
	var kind := str(payload.get("type", ""))
	if kind == "chargeStart":
		_charge_ticks = 0
		_engine.play_sfx_ratio("charge_start", 0.55, 1.0, _side_pan(payload, 0.18))
	elif kind == "chargeTick":
		_charge_ticks += 1
		if _charge_ticks % 2 == 0:
			var pitch := 0.9 + minf(0.5, float(_charge_ticks) * 0.018)
			_engine.play_sfx_ratio("charge_tick", 0.45, pitch, _side_pan(payload, 0.18))
	elif kind == "transformEnd":
		_engine.play_sfx_ratio("transform_end", 0.9, 1.0, _side_pan(payload, 0.22))
	elif kind == "formEnd":
		_engine.play_sfx_ratio("form_end", 0.85, 1.0, _side_pan(payload, 0.2))


# -------------------------------------------------------------- helpers ----

## Hit payloads arrive in both shapes (Events.ts keys + battle.gd mirror
## keys): point may be a Vector3, a Dictionary, or flattened into x/y/z.
func _point_x(payload: Dictionary) -> float:
	var point: Variant = payload.get("point", null)
	if point is Vector3:
		return (point as Vector3).x
	if point is Dictionary:
		return float((point as Dictionary).get("x", 0.0))
	return float(payload.get("x", 0.0))


## TS panForX: clamp(x / arena.maxX, -0.78, 0.78).
func _pan_for_x(x: float) -> float:
	return clampf(x / SimConst.Arena.MAX_X, -0.78, 0.78)


func _side_pan(payload: Dictionary, amount: float) -> float:
	return -amount if str(payload.get("side", "right")) == "left" else amount


func _is_shiro(payload: Dictionary) -> bool:
	var id := str(payload.get("fighterId", payload.get("fighter_id", "")))
	return id == "shiro"
