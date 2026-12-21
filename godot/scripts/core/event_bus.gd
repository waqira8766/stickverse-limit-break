extends Node
## Autoload: SvcEvents. Typed global event bus — port of src/core/Events.ts.
## Payloads are plain Dictionaries; event names mirror the TS bus so the
## combat arbiter, VFX, audio, HUD and camera stay decoupled.

var _subs: Dictionary = {}
## Fires for every emitted event (debug/echo tooling). Payload is shared.
signal dispatched(event_name: StringName, payload: Dictionary)


## Emit an event to all current subscribers. Handlers may subscribe/unsubscribe
## during dispatch (the listener array is snapshotted first).
func emit_event(event_name: StringName, payload: Dictionary = {}) -> void:
	if _subs.has(event_name):
		for handler: Callable in (_subs[event_name] as Array).duplicate():
			if handler.is_valid():
				handler.call(payload)
	dispatched.emit(event_name, payload)


## Subscribe and get an unsubscribe callable back:
##   var off := SvcEvents.subscribe(&"hit", on_hit)  ...  off.call()
func subscribe(event_name: StringName, handler: Callable) -> Callable:
	if not _subs.has(event_name):
		_subs[event_name] = []
	(_subs[event_name] as Array).append(handler)
	var bus := self
	return func() -> void: bus.unsubscribe(event_name, handler)


func unsubscribe(event_name: StringName, handler: Callable) -> void:
	if _subs.has(event_name):
		(_subs[event_name] as Array).erase(handler)


func clear() -> void:
	_subs.clear()


## Names mirrored from the TS EventBus — keep in sync with src/core/Events.ts.
class Names:
	const HIT := &"hit"
	const BLOCK := &"block"
	const PARRY := &"parry"
	const COMBO := &"combo"
	const TRANSFORM := &"transform"
	const ULTIMATE_START := &"ultimateStart"
	const ULTIMATE_END := &"ultimateEnd"
	const IMPACT_FRAME := &"impactFrame"
	const SHAKE := &"shake"
	const FLASH := &"flash"
	const SPEEDLINES := &"speedlines"
	const LETTERBOX := &"letterbox"
	const ANNOUNCE := &"announce"
	const ROUND_START := &"roundStart"
	const ROUND_END := &"roundEnd"
	const MATCH_END := &"matchEnd"
	const SFX := &"sfx"
	const VFX := &"vfx"
	const KO := &"ko"
