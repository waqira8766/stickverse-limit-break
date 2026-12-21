class_name CineTimeline
extends RefCounted
## Ultimate cinematic timeline compiler — the Godot port of the ultimate half
## of src/abilities/Cinematics.ts, rebuilt as DATA: one JSON timeline per
## fighter (godot/data/cinematics/<id>.json) plus this small parser and
## validator. This module owns NO runtime behavior:
##   - W16 (abilities) owns the tick clock, dispatches beats, applies damage.
##   - W17 (camera director) resolves shot names into framing.
## See godot/docs/CINEMATICS.md for the full consumption contract.
##
## Determinism: everything is integer-tick; no clock reads, no Rng here.
## A beat is { "tick": int, "kind": String, "payload": Dictionary }; ticks are
## STRICTLY increasing (one beat per tick — adjacent ticks are the authored
## way to land simultaneous-looking effects), and the timeline must end with
## exactly one `damage` beat, which is W16's cue that the ultimate resolved.

const SCHEMA_VERSION := 1
const SOURCE_GENERATED := "generated"
const SOURCE_HAND := "hand"

## The seven shots W17 knows how to frame (contract: godot/docs/CINEMATICS.md).
const SHOTS: Array[String] = [
	"wide_establish", "low_hero", "close_face", "over_shoulder",
	"spin_orbit", "impact_push", "slam_down",
]

const KIND_CAMERA_CUT := "camera_cut"
const KIND_HOLD := "hold"
const KIND_LETTERBOX := "letterbox"
const KIND_FLASH := "flash"
const KIND_IMPACT_FRAME := "impact_frame"
const KIND_SPEEDLINES := "speedlines"
const KIND_DOMAIN_COLOR := "domain_color"
const KIND_SHAKE := "shake"
const KIND_SFX := "sfx"
const KIND_VFX := "vfx"
const KIND_DAMAGE := "damage"
const KIND_ANIMATION := "animation"
const KIND_ANNOUNCE := "announce"

## Payload grammar. Tags: "s" string, "num" int-or-float, "int" whole number,
## "bool" boolean, "hex" #rrggbb string. Unknown payload keys are PRESERVED but
## ignored — that is the extension point for hand-authored timelines.
## Ranges are inclusive. shake trauma goes to 2.0 because the TS build shook
## up to 1.5 on finishers (src/abilities/Cinematics.ts hits table).
const _KIND_SPECS := {
	"camera_cut": {
		"req": {"shot": "s", "fov": "num", "roll": "num"},
		"range": {"fov": [10.0, 100.0], "roll": [-180.0, 180.0]},
		"member": {"shot": SHOTS},
	},
	"hold": {"req": {"ticks": "int"}, "range": {"ticks": [1, 600]}},
	"letterbox": {"req": {"amount": "num"}, "range": {"amount": [0.0, 1.0]}},
	"flash": {"req": {"color": "hex", "opacity": "num"}, "range": {"opacity": [0.0, 1.0]}},
	"impact_frame": {
		"req": {"strength": "num", "invert": "bool"},
		"range": {"strength": [0.0, 1.0]},
	},
	"speedlines": {"req": {"strength": "num"}, "range": {"strength": [0.0, 1.0]}},
	"domain_color": {
		"req": {"color": "hex", "strength": "num"},
		"range": {"strength": [0.0, 1.0]},
	},
	"shake": {"req": {"trauma": "num"}, "range": {"trauma": [0.0, 2.0]}},
	"sfx": {
		"req": {"id": "s", "volume": "num", "pitch": "num"},
		"range": {"volume": [0.0, 2.0], "pitch": [0.25, 4.0]},
	},
	"vfx": {
		"req": {"kind": "s", "x": "num", "y": "num", "z": "num", "scale": "num"},
		"range": {"scale": [0.1, 12.0]},
	},
	"damage": {
		"req": {"amount": "int", "unblockable": "bool"},
		"range": {"amount": [1, 9999]},
	},
	"animation": {"req": {"clip": "s", "layer": "int"}, "range": {"layer": [0, 3]}},
	"announce": {"req": {"text": "s", "sub": "s", "tone": "s"}},
}


## One parsed beat. Payload stays a Dictionary (validated by CineTimeline);
## the getters below give W16/W17 typed access with safe defaults.
class Beat:
	extends RefCounted
	var tick: int = 0
	var kind: String = ""
	var payload: Dictionary = {}

	func _init(p_tick: int = 0, p_kind: String = "", p_payload: Dictionary = {}) -> void:
		tick = p_tick
		kind = p_kind
		payload = p_payload

	func _to_string() -> String:
		return "Beat(%d %s %s)" % [tick, kind, payload]

	func shot() -> String:
		return str(payload.get("shot", "wide_establish"))

	func fov() -> float:
		return _num("fov", 40.0)

	func roll() -> float:
		return _num("roll", 0.0)

	func hold_ticks() -> int:
		return _int("ticks", 0)

	func amount() -> float:
		return _num("amount", 0.0)

	func color_hex() -> String:
		return str(payload.get("color", "#ffffff"))

	func opacity() -> float:
		return _num("opacity", 0.0)

	func strength() -> float:
		return _num("strength", 0.0)

	func invert() -> bool:
		return bool(payload.get("invert", false))

	func trauma() -> float:
		return _num("trauma", 0.0)

	func sfx_id() -> String:
		return str(payload.get("id", ""))

	func volume() -> float:
		return _num("volume", 1.0)

	func pitch() -> float:
		return _num("pitch", 1.0)

	func vfx_kind() -> String:
		return str(payload.get("kind", ""))

	func vx() -> float:
		return _num("x", 0.0)

	func vy() -> float:
		return _num("y", 0.0)

	func vz() -> float:
		return _num("z", 0.0)

	func scale() -> float:
		return _num("scale", 1.0)

	func damage_amount() -> int:
		return _int("amount", 0)

	func unblockable() -> bool:
		return bool(payload.get("unblockable", false))

	func clip() -> String:
		return str(payload.get("clip", ""))

	func layer() -> int:
		return _int("layer", 0)

	func announce_text() -> String:
		return str(payload.get("text", ""))

	func announce_sub() -> String:
		return str(payload.get("sub", ""))

	func tone() -> String:
		return str(payload.get("tone", "hero"))

	func _num(key: String, fallback: float) -> float:
		var value: Variant = payload.get(key, fallback)
		return float(value) if value is int or value is float else fallback

	func _int(key: String, fallback: int) -> int:
		var value: Variant = payload.get(key, fallback)
		if value is int:
			return value
		if value is float and is_equal_approx(value, roundf(value)):
			return int(value)
		return fallback


## Deterministic beat cursor: W16 calls advance_to(match_tick) once per sim
## tick and dispatches whatever came due, in authored order, exactly once.
class Cursor:
	extends RefCounted
	var _beats: Array[Beat] = []
	var _index: int = 0

	func _init(p_beats: Array[Beat]) -> void:
		_beats = p_beats

	## All not-yet-delivered beats with beat.tick <= tick, in order.
	func advance_to(tick: int) -> Array[Beat]:
		var due: Array[Beat] = []
		while _index < _beats.size() and _beats[_index].tick <= tick:
			due.append(_beats[_index])
			_index += 1
		return due

	func is_done() -> bool:
		return _index >= _beats.size()

	func reset() -> void:
		_index = 0


var fighter_id: String = ""
var archetype: String = ""
var source: String = SOURCE_GENERATED
var version: int = 0
var title: String = ""
var subtitle: String = ""
var tone: String = ""
var color: String = ""
var accent: String = ""
var duration_ticks: int = 0
var beats: Array[Beat] = []
var errors: Array[String] = []


## Parse + validate a timeline dictionary (the shape written to JSON).
static func from_dictionary(data: Dictionary) -> CineTimeline:
	var tl := CineTimeline.new()
	tl.fighter_id = str(data.get("id", ""))
	tl.archetype = str(data.get("archetype", ""))
	tl.source = str(data.get("source", SOURCE_GENERATED))
	tl.version = int(data.get("version", 0))
	tl.title = str(data.get("title", ""))
	tl.subtitle = str(data.get("subtitle", ""))
	tl.tone = str(data.get("tone", ""))
	tl.color = str(data.get("color", ""))
	tl.accent = str(data.get("accent", ""))
	tl.duration_ticks = int(data.get("duration_ticks", 0))

	if tl.fighter_id.is_empty():
		tl.errors.append("envelope: missing id")
	if tl.archetype.is_empty():
		tl.errors.append("envelope: missing archetype")
	if not (tl.source == SOURCE_GENERATED or tl.source == SOURCE_HAND):
		tl.errors.append("envelope: source must be '%s' or '%s'" % [SOURCE_GENERATED, SOURCE_HAND])
	if tl.version < 1:
		tl.errors.append("envelope: version must be an integer >= 1 (current %d)" % SCHEMA_VERSION)
	if tl.duration_ticks < 1:
		tl.errors.append("envelope: duration_ticks must be an integer >= 1")
	for hex_key in ["color", "accent"]:
		var hex_value: String = str(data.get(hex_key, ""))
		if not hex_value.is_empty() and not _is_hex(hex_value):
			tl.errors.append("envelope: %s '%s' is not #rrggbb" % [hex_key, hex_value])

	var raw_beats: Variant = data.get("beats", [])
	if raw_beats is not Array:
		tl.errors.append("beats: missing or not an array")
		return tl
	if (raw_beats as Array).is_empty():
		tl.errors.append("beats: timeline has no beats")

	var last_tick := -1
	var damage_count := 0
	for i in (raw_beats as Array).size():
		var entry: Variant = (raw_beats as Array)[i]
		if entry is not Dictionary:
			tl.errors.append("beats[%d]: not an object" % i)
			continue
		var row: Dictionary = entry
		var beat_errors := _validate_beat(i, row)
		tl.errors.append_array(beat_errors)
		if not beat_errors.is_empty():
			continue
		var beat := Beat.new(int(row["tick"]), str(row["kind"]), row["payload"])
		if beat.tick <= last_tick:
			tl.errors.append(
				"beats[%d]: tick %d not strictly increasing (previous %d)"
				% [i, beat.tick, last_tick])
		last_tick = beat.tick
		if beat.kind == KIND_DAMAGE:
			damage_count += 1
			if i < (raw_beats as Array).size() - 1:
				tl.errors.append("beats[%d]: damage must be the final beat" % i)
		tl.beats.append(beat)

	if damage_count != 1:
		tl.errors.append("beats: exactly one damage beat required, found %d" % damage_count)
	if not tl.beats.is_empty() and tl.beats.back().kind != KIND_DAMAGE:
		tl.errors.append("beats: final beat must be damage, found '%s'" % tl.beats.back().kind)
	if tl.duration_ticks >= 1 and not tl.beats.is_empty() and tl.beats.back().tick > tl.duration_ticks:
		tl.errors.append(
			"envelope: duration_ticks %d is before the final beat tick %d"
			% [tl.duration_ticks, tl.beats.back().tick])
	return tl


## Load + validate res://data/cinematics/<id>.json (or any path).
static func from_file(path: String) -> CineTimeline:
	var tl := CineTimeline.new()
	if not FileAccess.file_exists(path):
		tl.errors.append("file: missing %s" % path)
		return tl
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if data is not Dictionary:
		tl.errors.append("file: %s is not a JSON object" % path)
		return tl
	return from_dictionary(data)


func is_valid() -> bool:
	return errors.is_empty()


func beat_count() -> int:
	return beats.size()


## The terminating damage beat, or null when the timeline is malformed.
func final_damage() -> Beat:
	if not beats.is_empty() and beats.back().kind == KIND_DAMAGE:
		return beats.back()
	return null


func cursor() -> Cursor:
	return Cursor.new(beats)


func to_brief() -> String:
	return "%s [%s] %d ticks, %d beats%s" % [
		fighter_id, archetype, duration_ticks, beats.size(),
		"" if is_valid() else " INVALID: " + str(errors)]


static func _validate_beat(index: int, row: Dictionary) -> Array[String]:
	var problems: Array[String] = []
	var tick: Variant = row.get("tick", null)
	var kind: Variant = row.get("kind", null)
	if not _tag_ok(tick, "int") or int(tick) < 0:
		problems.append("beats[%d]: tick must be an integer >= 0" % index)
	if kind is not String or not _KIND_SPECS.has(kind):
		problems.append("beats[%d]: unknown kind '%s'" % [index, kind])
		return problems
	var spec: Dictionary = _KIND_SPECS[kind]
	var payload: Variant = row.get("payload", null)
	if payload is not Dictionary:
		problems.append("beats[%d]: payload must be an object" % index)
		return problems
	var pdict: Dictionary = payload
	for field in spec["req"]:
		if not pdict.has(field):
			problems.append("beats[%d] %s: missing required '%s'" % [index, kind, field])
		elif not _tag_ok(pdict[field], spec["req"][field]):
			problems.append(
				"beats[%d] %s: '%s' has wrong type (expected %s)"
				% [index, kind, field, spec["req"][field]])
	for field in spec.get("range", {}):
		if not pdict.has(field) or not _tag_ok(pdict[field], "num"):
			continue
		var bounds: Array = spec["range"][field]
		var value := float(pdict[field])
		if value < float(bounds[0]) or value > float(bounds[1]):
			problems.append(
				"beats[%d] %s: %s %s outside [%s, %s]"
				% [index, kind, field, str(pdict[field]), str(bounds[0]), str(bounds[1])])
	for field in spec.get("member", {}):
		if pdict.has(field) and not (spec["member"][field] as Array).has(pdict[field]):
			problems.append(
				"beats[%d] %s: %s '%s' is not one of %s"
				% [index, kind, field, str(pdict[field]), str(spec["member"][field])])
	if kind == KIND_SFX and pdict.has("id") and str(pdict["id"]).is_empty():
		problems.append("beats[%d] sfx: id must not be empty" % index)
	if kind == KIND_ANNOUNCE and pdict.has("text") and str(pdict["text"]).is_empty():
		problems.append("beats[%d] announce: text must not be empty" % index)
	return problems


static func _tag_ok(value: Variant, tag: String) -> bool:
	match tag:
		"s":
			return value is String
		"num":
			return value is int or value is float
		"int":
			return value is int or (value is float and is_equal_approx(value, roundf(value)))
		"bool":
			return value is bool
		"hex":
			return value is String and _is_hex(value)
	return true


static func _is_hex(text: String) -> bool:
	if text.length() != 7 or not text.begins_with("#"):
		return false
	for i in range(1, 7):
		var c := text.unicode_at(i)
		var digit := (c >= 48 and c <= 57)
		var lower := (c >= 97 and c <= 102)
		var upper := (c >= 65 and c <= 70)
		if not (digit or lower or upper):
			return false
	return true
