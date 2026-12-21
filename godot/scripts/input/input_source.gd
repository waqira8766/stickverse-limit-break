class_name InputSource
extends RefCounted
## Base class for every per-player input backend — port of the `InputSource`
## interface in src/input/InputFrame.ts.
##
## `sample()` returns a RawInput Dictionary:
##   { "held": int, "latch": int, "dirX": float, "dirY": float }
## Keys match the SimInput frame contract (CONTRACTS.md): dirX/dirY are
## -1..1 with positive Y pointing down. `latch` carries taps that began and
## ended between two fixed ticks; InputManager folds it into `pressed`.

## Action-name -> bit. Bits are contractual and mirror SimConst.BTN
## (src/input/InputFrame.ts BTN) byte-exactly; duplicated as literals so this
## module stays dependency-free for tests and replays.
const ACTION_BITS := {
	"Left": 1 << 0,
	"Right": 1 << 1,
	"Up": 1 << 2,
	"Down": 1 << 3,
	"Light": 1 << 4,
	"Heavy": 1 << 5,
	"Special1": 1 << 6,
	"Special2": 1 << 7,
	"Special3": 1 << 8,
	"Special4": 1 << 9,
	"Block": 1 << 10,
	"Dash": 1 << 11,
	"Charge": 1 << 12,
	"Ultimate": 1 << 13,
	"Transform": 1 << 14,
	"Pause": 1 << 15,
	"Start": 1 << 16,
}

## Bit -> action name, built from ACTION_BITS (used by debug overlays).
const BIT_ACTIONS := {
	1 << 0: "Left", 1 << 1: "Right", 1 << 2: "Up", 1 << 3: "Down",
	1 << 4: "Light", 1 << 5: "Heavy", 1 << 6: "Special1", 1 << 7: "Special2",
	1 << 8: "Special3", 1 << 9: "Special4", 1 << 10: "Block", 1 << 11: "Dash",
	1 << 12: "Charge", 1 << 13: "Ultimate", 1 << 14: "Transform",
	1 << 15: "Pause", 1 << 16: "Start",
}

const KIND_KEYBOARD := "keyboard"
const KIND_GAMEPAD := "gamepad"
const KIND_TOUCH := "touch"
const KIND_AI := "ai"
const KIND_REPLAY := "replay"
const KIND_COMBINED := "combined"

var kind: String = KIND_COMBINED
var label: String = ""


static func empty_raw() -> Dictionary:
	return {"held": 0, "latch": 0, "dirX": 0.0, "dirY": 0.0}


static func bit_for(action: String) -> int:
	return int(ACTION_BITS.get(action, 0))


## Merge two raw samples (same clamp rules as mergeRaw in InputFrame.ts).
## Analog directions sum then clamp; masks OR together.
static func merge_raw(a: Dictionary, b: Dictionary) -> Dictionary:
	return {
		"held": int(a.get("held", 0)) | int(b.get("held", 0)),
		"latch": int(a.get("latch", 0)) | int(b.get("latch", 0)),
		"dirX": clampf(float(a.get("dirX", 0.0)) + float(b.get("dirX", 0.0)), -1.0, 1.0),
		"dirY": clampf(float(a.get("dirY", 0.0)) + float(b.get("dirY", 0.0)), -1.0, 1.0),
	}


func sample() -> Dictionary:
	return empty_raw()


func connected() -> bool:
	return true


## Drop held/latched state (blur, disconnect, disable). Override in backends.
func reset_transient() -> void:
	pass


func dispose() -> void:
	reset_transient()
