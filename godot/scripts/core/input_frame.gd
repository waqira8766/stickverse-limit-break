class_name SimInput
extends RefCounted
## Immutable per-tick input frame helpers — port of src/input/InputFrame.ts.
## A frame is a plain Dictionary so it can cross call boundaries cheaply:
##   { "held": int, "pressed": int, "dirX": float, "dirY": float }
## dirX: -1..1 (positive = right). dirY: -1..1 (positive = down).

const EMPTY := {"held": 0, "pressed": 0, "dirX": 0.0, "dirY": 0.0}


static func make(held: int, pressed: int, dir_x: float, dir_y: float) -> Dictionary:
	return {"held": held, "pressed": pressed, "dirX": clampf(dir_x, -1.0, 1.0), "dirY": clampf(dir_y, -1.0, 1.0)}


static func is_held(frame: Dictionary, btn: int) -> bool:
	return (int(frame.get("held", 0)) & btn) != 0


static func is_pressed(frame: Dictionary, btn: int) -> bool:
	return (int(frame.get("pressed", 0)) & btn) != 0


static func dir_x(frame: Dictionary) -> float:
	return float(frame.get("dirX", 0.0))


static func dir_y(frame: Dictionary) -> float:
	return float(frame.get("dirY", 0.0))


## Facing-relative helpers the chain resolver uses. `facing` is +1/-1.
static func forward_held(frame: Dictionary, facing: int) -> bool:
	return is_held(frame, SimConst.BTN.RIGHT if facing > 0 else SimConst.BTN.LEFT)


static func down_held(frame: Dictionary) -> bool:
	return is_held(frame, SimConst.BTN.DOWN)
