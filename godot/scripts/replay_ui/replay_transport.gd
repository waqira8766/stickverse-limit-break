class_name ReplayTransport
extends RefCounted
## Pure tick-cursor math for replay playback — W60 replay UI.
##
## The transport NEVER touches stored frames and never simulates anything. It
## answers one question only: "to display tick T, from which tick must the sim
## re-run?" Forward movement carries state; ANY backward movement must
## re-simulate from the last checkpoint at or before the target tick (falling
## back to tick 0 — the initial battle state — when no checkpoint precedes it).
## Stored replay frames are immutable input to that re-simulation.
##
## Speed (0.25x..2x) is presentation time-scale only and lives in the HUD, not
## here: it changes how many sim ticks wall-clock seconds map to, never the
## 60 Hz tick rate itself.

const SPEEDS: Array = [0.25, 0.5, 1.0, 2.0]

var duration_ticks := 0
var tick := 0  # last simulated tick; 0 == pre-match initial state
var checkpoints: Array = []  # [[tick, hash], ...] sorted by tick


func setup(duration: int, checkpoint_list: Array) -> void:
	duration_ticks = maxi(0, duration)
	checkpoints = []
	for cp in checkpoint_list:
		if cp is Array and (cp as Array).size() == 2:
			checkpoints.append([int(cp[0]), int(cp[1])])
	checkpoints.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) < int(b[0]))
	tick = 0


## Largest checkpoint tick <= t, or 0 (initial state) when none precedes t.
func checkpoint_before(t: int) -> int:
	var best := 0
	for cp in checkpoints:
		var cp_tick := int(cp[0])
		if cp_tick <= t and cp_tick > best:
			best = cp_tick
	return best


func clamp_tick(t: int) -> int:
	return clampi(t, 0, duration_ticks)


## Plan for reaching `target`. Returns
##   { "target": clamped tick,
##     "resim_from": tick to rewind the sim to (-1 == pure forward, no resim),
##     "advance_from": tick the sim state is valid from }
## When `force_checkpoint` is set (e.g. after a divergence), even forward
## seeks re-simulate from the last checkpoint so state is rebuilt cleanly.
func seek_plan(target: int, force_checkpoint := false) -> Dictionary:
	var t := clamp_tick(target)
	if t > tick and not force_checkpoint:
		return {"target": t, "resim_from": -1, "advance_from": tick}
	var from_tick := checkpoint_before(t)
	return {"target": t, "resim_from": from_tick, "advance_from": from_tick}


## One tick forward: pure advance, no re-simulation needed.
func step_forward() -> Dictionary:
	return seek_plan(tick + 1)


## One tick back. ALWAYS re-simulates from the preceding checkpoint — the
## previous state was never stored, only the inputs were. When the target
## lands before the first checkpoint the plan rewinds to tick 0 (initial
## state), which is the cheapest reachable point; this is the documented
## "back is limited to checkpoints" behavior.
func step_back() -> Dictionary:
	if tick <= 0:
		return {"target": 0, "resim_from": -1, "advance_from": 0}
	return seek_plan(tick - 1)


## Commit after the caller performed the planned simulation.
func commit(target: int) -> void:
	tick = clamp_tick(target)


## Hash recorded for the checkpoint at exactly `t`, or -1.
func checkpoint_hash_at(t: int) -> int:
	for cp in checkpoints:
		if int(cp[0]) == t:
			return int(cp[1])
	return -1
