class_name DevOverlay
extends CanvasLayer
## Unified in-game developer overlay (F3) — the single read-side surface for
## diagnosing "why does the fight look wrong". Presentation ONLY: it reads
## Battle / FighterSim state Dictionaries and SvcEvents, and never writes sim
## state. Composes the existing training tools instead of duplicating them:
##   FrameDataOverlay — frame-data timeline bar
##   HitboxDebug      — hitbox/hurtbox/pushbox wireframes (independent F4 toggle)
##
## Keybinds: F3 toggle overlay, F4 toggle wireframes (when visible).
## Zero cost when hidden: update_frame() early-returns and wireframes are
## cleared once; nothing else ticks. Null/missing battle degrades to a
## "NO BATTLE (menu)" readout, so the overlay can live in every scene.
##
## Hosts pump `update_frame()` once per rendered frame (see dev_probe.gd).
## DebugApi.log_event stays the headless/tooling path; this node is the eyes.

const DevPanelScript := preload("res://scripts/dev/dev_panel.gd")

const LAYER := 90
const EVENT_RING_CAP := 12
const FRAME_W := 344.0

## Readable names for the BTN bits (order = bit order; keep in sync with
## SimConst.BTN, which mirrors src/input/InputFrame.ts).
const _BTN_NAMES: Array = [
	[SimConst.BTN.LEFT, "LEFT"], [SimConst.BTN.RIGHT, "RIGHT"],
	[SimConst.BTN.UP, "UP"], [SimConst.BTN.DOWN, "DOWN"],
	[SimConst.BTN.LIGHT, "LIGHT"], [SimConst.BTN.HEAVY, "HEAVY"],
	[SimConst.BTN.SPECIAL1, "S1"], [SimConst.BTN.SPECIAL2, "S2"],
	[SimConst.BTN.SPECIAL3, "S3"], [SimConst.BTN.SPECIAL4, "S4"],
	[SimConst.BTN.BLOCK, "BLOCK"], [SimConst.BTN.DASH, "DASH"],
	[SimConst.BTN.CHARGE, "CHARGE"], [SimConst.BTN.ULTIMATE, "ULT"],
	[SimConst.BTN.TRANSFORM, "TRANSFORM"], [SimConst.BTN.PAUSE, "PAUSE"],
	[SimConst.BTN.START, "START"],
]

var battle: Variant = null
## Sub-toggle for hitbox/hurtbox/pushbox wireframes (F4).
var boxes_on: bool = true

var _panel: DevPanel
var _frame_overlay: FrameDataOverlay
var _boxes: HitboxDebug
var _setup_done := false
var _boxes_dirty := false
var _event_ring: Array = []
var _event_seq := 0
var _frame_ms := 0.0
var _last_usec := -1
var _hash_tick := -1
var _hash_value := 0
var _bus: Object = null


func _ready() -> void:
	setup()


## Idempotent build (public so `-s` headless runs and tests can force it —
## SceneTree._initialize defers _ready until the main loop starts).
func setup() -> void:
	if _setup_done:
		return
	_setup_done = true
	layer = LAYER
	_panel = DevPanelScript.new()
	add_child(_panel)
	_frame_overlay = FrameDataOverlay.new()
	_frame_overlay.visible = false
	add_child(_frame_overlay)
	_boxes = HitboxDebug.new()
	add_child(_boxes)
	_subscribe_events()


func _exit_tree() -> void:
	if _bus != null and is_instance_valid(_bus) and _bus.is_connected("dispatched", _on_bus_event):
		_bus.disconnect("dispatched", _on_bus_event)
	_bus = null


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.physical_keycode == KEY_F3:
		toggle()
		get_viewport().set_input_as_handled()
	elif key.physical_keycode == KEY_F4:
		toggle_boxes()
		get_viewport().set_input_as_handled()


# --------------------------------------------------------------------------- #
# Wiring
# --------------------------------------------------------------------------- #

## Accepts a Battle (Object) or null. A freed object is treated like null.
func set_battle(value: Variant) -> void:
	battle = value if value is Object else null
	_hash_tick = -1


## Reparent the wireframe node into the 3D fight world so the ImmediateMesh
## shares the fight's world transform. Optional — without it the wireframes
## render from the overlay's own space (origin == world origin in the probe).
func set_box_parent(node: Variant) -> void:
	if node == null or not (node is Node) or _boxes == null:
		return
	var parent := _boxes.get_parent()
	if parent == node:
		return
	# HitboxDebug._enter_tree unconditionally re-adds its internal mesh, which
	# double-parents on tree re-entry; detach it first since we do not own that
	# script. It is re-attached by _enter_tree itself.
	for child in _boxes.get_children():
		if child is MeshInstance3D:
			_boxes.remove_child(child)
	if parent != null:
		parent.remove_child(_boxes)
	(node as Node).add_child(_boxes)


func toggle() -> void:
	visible = not visible
	if visible:
		_last_usec = Time.get_ticks_usec()
		update_frame()
	else:
		# Single teardown so hidden state costs nothing until re-shown.
		_frame_overlay.visible = false
		_boxes_dirty = false
		_boxes.clear_boxes()
		_boxes.visible = false


func toggle_boxes() -> void:
	boxes_on = not boxes_on
	if visible:
		update_frame()


## Ring-buffer one event. Wired to SvcEvents.dispatched automatically when the
## autoload exists; tests and tooling may also call this directly.
func record_event(event_name: StringName, payload: Dictionary = {}) -> void:
	_event_ring.append({
		"seq": _event_seq,
		"tick": _battle_tick(),
		"event": String(event_name),
		"summary": _payload_summary(payload),
	})
	_event_seq += 1
	while _event_ring.size() > EVENT_RING_CAP:
		_event_ring.pop_front()


# --------------------------------------------------------------------------- #
# Per-frame pump
# --------------------------------------------------------------------------- #

## Call once per rendered frame. Early-outs (zero cost) while hidden.
func update_frame() -> void:
	if not visible:
		return
	var now := Time.get_ticks_usec()
	if _last_usec >= 0:
		_frame_ms = _frame_ms * 0.9 + (float(now - _last_usec) * 0.001) * 0.1
	_last_usec = now

	var data := _collect()
	_panel.set_columns(_lines_left(data), _lines_right(data))

	# Frame-data timeline (reused FrameDataOverlay).
	var wide := bool(data.get("wide", false))
	_frame_overlay.visible = true
	if wide:
		_frame_overlay.position = Vector2(_panel.size.x - FRAME_W - 6.0, 6.0)
	else:
		_frame_overlay.position = Vector2.ZERO
	_frame_overlay.set_move(data.get("move", {}))
	_frame_overlay.set_live_state(data.get("attacker", {}), data.get("dummy", {}))

	_refresh_boxes()


# --------------------------------------------------------------------------- #
# Snapshot (test/tooling truth source)
# --------------------------------------------------------------------------- #

## Structured readout of everything the overlay shows; re-collects on demand so
## tests never depend on rendering. Also drives snapshot_text().
func snapshot() -> Dictionary:
	return _collect()


func snapshot_text() -> String:
	var data := _collect()
	var lines := _lines_left(data) + PackedStringArray([""]) + _lines_right(data)
	return "\n".join(lines)


# --------------------------------------------------------------------------- #
# Collection (tolerant reads; a missing key degrades, never errors)
# --------------------------------------------------------------------------- #

func _battle_ready() -> bool:
	if battle == null or not (battle is Object) or not is_instance_valid(battle):
		return false
	if not (battle as Object).has_method("tick"):
		return false
	var fighters: Variant = (battle as Object).get("fighters")
	return fighters is Array and (fighters as Array).size() == 2


func _battle_tick() -> int:
	return int((battle as Object).get("tick_count")) if _battle_ready() else -1


func _collect() -> Dictionary:
	var perf := {
		"fps": Engine.get_frames_per_second(),
		"ms": _frame_ms,
		"draw_calls": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		"objects": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
	}
	var data := {
		"ok": false, "tick": -1, "phase": "-", "round": 0, "hitstop": 0,
		"fighters": [], "events": _event_ring.duplicate(),
		"hash": 0, "hash_text": "-", "perf": perf, "inputs": ["-", "-"],
		"wide": _panel.is_wide(), "move": {}, "attacker": {}, "dummy": {},
	}
	if not _battle_ready():
		return data
	var b: Object = battle
	data["ok"] = true
	data["tick"] = int(b.get("tick_count"))
	data["phase"] = str(b.get("phase"))
	data["round"] = int(b.get("round_number"))
	data["hitstop"] = int(b.get("hitstop_ticks"))
	var fighters: Array = b.get("fighters")
	for i in 2:
		var st: Variant = fighters[i]
		if st is Dictionary:
			data["fighters"].append(_fighter_row(st, i))
	if (data["fighters"] as Array).size() == 2:
		data["move"] = (data["fighters"][0] as Dictionary).get("move", {})
		data["attacker"] = fighters[0]
		data["dummy"] = fighters[1]
	data["inputs"] = _input_rows(b)
	_update_hash(data, b)
	return data


## One fighter's sim-truth row. Move frame data comes from the state's `move`
## dict (mirrored by Battle from the bound FighterSim), tolerating absence.
func _fighter_row(st: Dictionary, index: int) -> Dictionary:
	var move := _move_of(st)
	return {
		"index": index,
		"name": str(st.get("name", "P%d" % (index + 1))),
		"state": str(st.get("state", "-")),
		"move_id": str(move.get("id", st.get("move_id", "-"))) if not move.is_empty() else str(st.get("move_id", "-")),
		"move_tick": int(st.get("move_tick", 0)),
		"startup": maxi(int(move.get("startup", 0)), 0),
		"active": maxi(int(move.get("active", 0)), 0),
		"recovery": maxi(int(move.get("recovery", 0)), 0),
		"health": float(st.get("health", 0.0)),
		"max_health": maxf(float(st.get("max_health", 1.0)), 1.0),
		"meter": float(st.get("meter", 0.0)),
		"form_index": int(st.get("form_index", 0)),
		"available_forms": int(st.get("available_forms", 0)),
		"transformed": bool(st.get("transformed", false)),
		"invuln": int(st.get("invuln_ticks", 0)),
		"hitstun": int(st.get("hitstun_ticks", 0)),
		"blockstun": int(st.get("blockstun_ticks", 0)),
		"knockdown": int(st.get("knockdown_ticks", 0)),
		"pos": Vector3(
			float(st.get("x", 0.0)), float(st.get("y", 0.0)), float(st.get("z", 0.0)),
		),
		"grounded": bool(st.get("grounded", true)),
		"airborne": bool(st.get("airborne", false)),
		"facing": int(st.get("facing", 1)),
		"combo_hits": int(st.get("combo_hits", 0)),
		"move": move,
	}


## State dict `move` first, then the bound sim's MoveDef (W4 keeps it outside
## the contract dict until Battle mirrors it).
func _move_of(st: Dictionary) -> Dictionary:
	var m: Variant = st.get("move", null)
	if m is Dictionary and not (m as Dictionary).is_empty():
		return m
	var sim: Variant = st.get("sim", null)
	if sim is Object and is_instance_valid(sim):
		var sm: Variant = (sim as Object).get("move")
		if sm is Dictionary and not (sm as Dictionary).is_empty():
			return sm
	return {}


func _input_rows(b: Object) -> Array:
	var rows: Array = []
	var last: Variant = b.get("last_inputs")
	for i in 2:
		var frame := {}
		if last is Array and (last as Array).size() > i and (last as Array)[i] is Dictionary:
			frame = (last as Array)[i]
		rows.append("P%d held %-16s press %s" % [
			i + 1, _bit_names(int(frame.get("held", 0))), _bit_names(int(frame.get("pressed", 0))),
		])
	return rows


func _bit_names(mask: int) -> String:
	if mask == 0:
		return "-"
	var names := PackedStringArray()
	for entry: Array in _BTN_NAMES:
		if (mask & int(entry[0])) != 0:
			names.append(str(entry[1]))
	return " ".join(names)


## Determinism readout: StateHash over a clean contract-key slice (Objects like
## `sim`/`definition` must not enter the hash — they are unhashable types).
## Cached per tick so repeated pumps within one tick are free.
func _update_hash(data: Dictionary, b: Object) -> void:
	var tick := int(data["tick"])
	if tick != _hash_tick:
		_hash_tick = tick
		_hash_value = StateHash.hash_battle(_clean_state(b, tick))
	data["hash"] = _hash_value
	data["hash_text"] = "%016X" % _hash_value


func _clean_state(b: Object, tick: int) -> Dictionary:
	var out := {
		"tick": tick,
		"phase": str(b.get("phase")),
		"round": int(b.get("round_number")),
	}
	var fighters: Array = b.get("fighters")
	for i in 2:
		var f := {}
		var st: Variant = fighters[i]
		if st is Dictionary:
			for key in FighterSim.STATE_KEYS:
				if (st as Dictionary).has(key):
					f[key] = (st as Dictionary)[key]
		out["f%d" % i] = f
	return out


# --------------------------------------------------------------------------- #
# Wireframes (reused HitboxDebug)
# --------------------------------------------------------------------------- #

func _refresh_boxes() -> void:
	var active := visible and boxes_on and _battle_ready()
	_boxes.visible = active
	if not active:
		if _boxes_dirty:
			_boxes.clear_boxes()
			_boxes_dirty = false
		return
	_boxes_dirty = true
	_boxes.update_boxes(_hit_shapes(), _hurt_shapes(), _push_shapes())


func _hit_shapes() -> Array:
	var out: Array = []
	if not _battle_ready():
		return out
	var fighters: Array = (battle as Object).get("fighters")
	for i in 2:
		var st: Variant = fighters[i]
		if not (st is Dictionary) or str((st as Dictionary).get("state", "")) != "attack":
			continue
		var s: Dictionary = st as Dictionary
		var move := _move_of(s)
		if move.is_empty():
			continue
		for hit in CombatArbiter.active_hits(move, int(s.get("move_tick", 0)), s.get("used_hits", [])):
			out.append(CombatArbiter.attack_sphere(
				hit, float(s.get("x", 0.0)), float(s.get("y", 0.0)),
				float(s.get("z", 0.0)), int(s.get("facing", 1)),
			))
	return out


func _hurt_shapes() -> Array:
	var out: Array = []
	if not _battle_ready():
		return out
	for st in (battle as Object).get("fighters"):
		if st is Dictionary:
			out.append_array(CombatArbiter.hurtboxes_for(st))
	return out


## Pushbox spheres: radius = Battle.PUSH_MIN_GAP / 2 (2.5D screen-axis resolver).
func _push_shapes() -> Array:
	var out: Array = []
	if not _battle_ready():
		return out
	for st in (battle as Object).get("fighters"):
		if st is Dictionary:
			out.append({
				"x": float(st.get("x", 0.0)), "y": float(st.get("y", 0.0)),
				"z": float(st.get("z", 0.0)), "radius": 0.56, "height": 1.6,
			})
	return out


# --------------------------------------------------------------------------- #
# Event feed
# --------------------------------------------------------------------------- #

func _subscribe_events() -> void:
	# Tree-safe autoload resolution (same pattern as Battle._default_bus):
	# absolute get_node() errors when the root is not yet an active tree, which
	# happens in `-s` headless runs. SvcEvents absent there — fine, the ring
	# still fills via record_event().
	var loop := Engine.get_main_loop()
	if not (loop is SceneTree):
		return
	var tree_root := (loop as SceneTree).root
	if tree_root == null:
		return
	var bus: Node = tree_root.get_node_or_null(^"SvcEvents")
	if bus == null or not bus.has_signal("dispatched"):
		return
	_bus = bus
	if not bus.is_connected("dispatched", _on_bus_event):
		bus.connect("dispatched", _on_bus_event)


func _on_bus_event(event_name: StringName, payload: Dictionary) -> void:
	record_event(event_name, payload)


static func _payload_summary(payload: Dictionary) -> String:
	if payload.is_empty():
		return ""
	var keys := payload.keys()
	keys.sort()
	var parts := PackedStringArray()
	for key in keys.slice(0, 3):
		parts.append("%s=%s" % [str(key), str(payload[key])])
	var extra := payload.size() - mini(3, payload.size())
	if extra > 0:
		parts.append("+%d" % extra)
	return " ".join(parts)


# --------------------------------------------------------------------------- #
# Panel text
# --------------------------------------------------------------------------- #

func _lines_left(data: Dictionary) -> PackedStringArray:
	var lines := PackedStringArray()
	lines.append("== DEV OVERLAY (F3 hide, F4 boxes) ==")
	if not bool(data.get("ok", false)):
		lines.append("NO BATTLE (menu)")
		return lines
	lines.append("tick %d  phase %s  round %d  hitstop %d" % [
		int(data["tick"]), str(data["phase"]), int(data["round"]), int(data["hitstop"]),
	])
	for row: Dictionary in data["fighters"]:
		lines.append("P%d %s" % [int(row["index"]) + 1, str(row["name"])])
		lines.append("  state %-10s move %-16s f%d" % [
			str(row["state"]), str(row["move_id"]), int(row["move_tick"]),
		])
		lines.append("  S/A/R %d/%d/%d  combo %d" % [
			int(row["startup"]), int(row["active"]), int(row["recovery"]), int(row["combo_hits"]),
		])
		lines.append("  hp %.0f/%.0f  meter %.0f  form %d/%d%s" % [
			float(row["health"]), float(row["max_health"]), float(row["meter"]),
			int(row["form_index"]), int(row["available_forms"]),
			" TRANS" if bool(row["transformed"]) else "",
		])
		lines.append("  inv %d  hitstun %d  blkstun %d  knockdown %d" % [
			int(row["invuln"]), int(row["hitstun"]), int(row["blockstun"]), int(row["knockdown"]),
		])
		var pos: Vector3 = row["pos"]
		lines.append("  xyz %.2f %.2f %.2f  %s  face %+d" % [
			pos.x, pos.y, pos.z,
			"GROUND" if bool(row["grounded"]) and not bool(row["airborne"]) else "AIR",
			int(row["facing"]),
		])
	lines.append("== DETERMINISM ==")
	lines.append("StateHash %s (t%d)" % [str(data["hash_text"]), int(data["tick"])])
	lines.append("== INPUT ==")
	for row: String in data["inputs"]:
		lines.append(row)
	return lines


func _lines_right(data: Dictionary) -> PackedStringArray:
	var lines := PackedStringArray()
	var perf: Dictionary = data.get("perf", {})
	lines.append("== PERF ==")
	lines.append("fps %d  frame %.2f ms" % [int(perf.get("fps", 0)), float(perf.get("ms", 0.0))])
	lines.append("draw calls %d  objects %d" % [
		int(perf.get("draw_calls", 0)), int(perf.get("objects", 0)),
	])
	lines.append("== EVENTS (last %d) ==" % EVENT_RING_CAP)
	var events: Array = data.get("events", [])
	if events.is_empty():
		lines.append("  (none)")
	for entry: Dictionary in events:
		lines.append("#%d t%d %s %s" % [
			int(entry.get("seq", 0)), int(entry.get("tick", -1)),
			str(entry.get("event", "")), str(entry.get("summary", "")),
		])
	return lines
