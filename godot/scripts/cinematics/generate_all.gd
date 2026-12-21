extends SceneTree
## Headless timeline generator — writes godot/data/cinematics/<id>.json for
## every fighter and verifies the result. Never touches the editor/import.
##
## Run from the repo root:
##   godot --headless --path godot -s res://scripts/cinematics/generate_all.gd
##
## Ids come from godot/data/fighters/*.json (W5's export) when present;
## otherwise the generator falls back to the 25 browser-roster ids embedded
## in CineBuilder (confirmed against src/fighters/roster/universes/*.ts).
## Files whose envelope says "source": "hand" are NEVER overwritten — those
## are Astra's hand-authored upgrades (see docs/CINEMATICS.md).

const Builder := preload("res://scripts/cinematics/timeline_builder.gd")
const Schema := preload("res://scripts/cinematics/timeline_schema.gd")

const FIGHTERS_DIR := "res://data/fighters"
const OUT_DIR := "res://data/cinematics"


func _initialize() -> void:
	var ids := _discover_ids()
	print("cinematics: generating for %d fighter ids" % ids.size())

	DirAccess.make_dir_recursive_absolute(OUT_DIR)

	var written: Array[String] = []
	var skipped_hand: Array[String] = []
	for id in ids:
		var path := "%s/%s.json" % [OUT_DIR, id]
		if FileAccess.file_exists(path) and _is_hand_authored(path):
			skipped_hand.append(id)
			continue
		var timeline: Dictionary = Builder.build(id)
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file == null:
			push_error("cinematics: cannot write %s" % path)
			quit(1)
			return
		file.store_string(JSON.stringify(timeline, "\t"))
		file.close()
		written.append(id)

	if not skipped_hand.is_empty():
		print("cinematics: kept %d hand-authored files: %s" % [skipped_hand.size(), ", ".join(skipped_hand)])
	print("cinematics: wrote %d files to %s" % [written.size(), OUT_DIR])

	var ok := _verify(ids)
	quit(0 if ok else 1)


## Fighter ids from W5's exported data when it exists, else the known 25.
func _discover_ids() -> Array[String]:
	var ids: Array[String] = []
	var dir := DirAccess.open(FIGHTERS_DIR)
	if dir:
		dir.list_dir_begin()
		var name := dir.get_next()
		while not name.is_empty():
			if name.ends_with(".json"):
				var data: Variant = JSON.parse_string(
					FileAccess.get_file_as_string("%s/%s" % [FIGHTERS_DIR, name]))
				if data is Dictionary and str((data as Dictionary).get("id", "")) != "":
					ids.append(str((data as Dictionary)["id"]))
			name = dir.get_next()
		dir.list_dir_end()
	if ids.is_empty():
		print("cinematics: no fighter data in %s — using the 25 browser roster ids" % FIGHTERS_DIR)
		ids = Builder.known_ids()
	return ids


func _is_hand_authored(path: String) -> bool:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return data is Dictionary and str((data as Dictionary).get("source", "")) == Schema.SOURCE_HAND


## Re-parse every emitted file through the compiler and print the summary
## the contract asks for: totals, duration range, beats per timeline, and
## exactly-one-final-damage across the board.
func _verify(ids: Array[String]) -> bool:
	var valid_count := 0
	var final_damage_ok := 0
	var min_duration := 1 << 30
	var max_duration := -(1 << 30)
	var min_beats := 1 << 30
	var max_beats := -(1 << 30)
	var beat_total := 0
	var archetypes := {}
	var failures: Array[String] = []

	for id in ids:
		var path := "%s/%s.json" % [OUT_DIR, id]
		var timeline := Schema.from_file(path)
		if not timeline.is_valid():
			failures.append("%s: %s" % [id, ", ".join(timeline.errors)])
			continue
		valid_count += 1
		var damage_beats := 0
		for beat in timeline.beats:
			if beat.kind == Schema.KIND_DAMAGE:
				damage_beats += 1
		if damage_beats == 1 and timeline.beats.back().kind == Schema.KIND_DAMAGE:
			final_damage_ok += 1
		min_duration = mini(min_duration, timeline.duration_ticks)
		max_duration = maxi(max_duration, timeline.duration_ticks)
		min_beats = mini(min_beats, timeline.beat_count())
		max_beats = maxi(max_beats, timeline.beat_count())
		beat_total += timeline.beat_count()
		archetypes[timeline.archetype] = int(archetypes.get(timeline.archetype, 0)) + 1

	print("cinematics: verified %d/%d timelines valid" % [valid_count, ids.size()])
	print("cinematics: duration ticks min %d, max %d" % [min_duration, max_duration])
	print("cinematics: beats per timeline min %d, max %d (avg %.1f)" % [
		min_beats, max_beats, float(beat_total) / float(maxi(1, valid_count))])
	print("cinematics: exactly one final damage beat: %d/%d" % [final_damage_ok, ids.size()])
	print("cinematics: archetypes: %s" % str(_format_counts(archetypes)))

	if not failures.is_empty():
		for failure in failures:
			push_error("cinematics: " + failure)
		return false
	return valid_count == ids.size() and final_damage_ok == ids.size()


func _format_counts(counts: Dictionary) -> String:
	var parts: Array[String] = []
	for key in counts:
		parts.append("%s x%d" % [key, counts[key]])
	return ", ".join(parts)
