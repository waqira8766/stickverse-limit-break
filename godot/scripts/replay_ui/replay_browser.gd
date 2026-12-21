class_name ReplayBrowser
extends Control
## Replay browser screen — W60 replay UI.
##
## Lists `user://replays/*.json` through ReplayLibrary and offers play /
## verify / rename / delete (with confirm). Verify runs W38's
## `Replay.verify()` against a stepper supplied by the integrator:
## set `step_provider` to a Callable returning
## `step_fn(p1: Dictionary, p2: Dictionary) -> Dictionary` (the battle state
## after one 60 Hz tick). With no provider, verify reports "no sim wired".
##
## Presentation only: play/exit are intents via signals; verify/rename/delete
## go through the library, which owns the files.

signal play_requested(replay_path: String)
signal exit_requested

const INK := Color(0.050980, 0.047059, 0.078431, 1.0)
const INK_RAISED := Color(0.078431, 0.074510, 0.129412, 1.0)
const GOLD := Color(1.0, 0.811765, 0.360784, 1.0)
const EMBER := Color(0.909804, 0.329412, 0.117647, 1.0)
const CREAM := Color(0.968627, 0.941176, 0.874510, 1.0)
const MUTED := Color(0.552941, 0.541176, 0.600000, 1.0)
const LINE := Color(0.164706, 0.152941, 0.250980, 1.0)
const DANGER := Color(0.909804, 0.290196, 0.290196, 1.0)
const OK_GREEN := Color(0.42, 0.78, 0.48, 1.0)

## Callable() -> Callable (the sim's per-tick step function). Supplied by the
## integrator; see godot/docs/REPLAY_UI.md § verify flow.
var step_provider: Callable = Callable()
var library := ReplayLibrary.new()

var _list: ItemList = null
var _status: Label = null
var _detail: Label = null
var _sort_button: Button = null
var _delete_button: Button = null
var _rename_edit: LineEdit = null
var _renaming_path := ""
var _confirming_delete := false
var _corner_seed := 0.0  # presentation-only shimmer phase for _draw


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	library.library_changed.connect(_rebuild_list)
	_build()
	library.refresh()


func _process(_delta: float) -> void:
	# Presentation-only shimmer on the corner ticks; no sim reads.
	_corner_seed = fmod(_corner_seed + _delta * 0.6, TAU)
	if visible:
		queue_redraw()


# ---------------------------------------------------------------------- build

func _build() -> void:
	var backdrop := ColorRect.new()
	backdrop.name = "Backdrop"
	backdrop.color = Color(INK.r, INK.g, INK.b, 0.96)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(backdrop)

	var margin := MarginContainer.new()
	margin.name = "Frame"
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	add_child(margin)

	var column := VBoxContainer.new()
	column.name = "Column"
	column.add_theme_constant_override("separation", 10)
	margin.add_child(column)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	column.add_child(header)

	var title := Label.new()
	title.text = "REPLAY ARCHIVE"
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)

	_sort_button = _menu_button("SORT: DATE", _on_sort_pressed)
	header.add_child(_sort_button)

	var close := _menu_button("CLOSE", func() -> void: exit_requested.emit())
	header.add_child(close)

	column.add_child(_rule())

	_list = ItemList.new()
	_list.name = "ReplayList"
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.focus_mode = Control.FOCUS_ALL
	_list.add_theme_color_override("font_color", CREAM)
	_list.add_theme_color_override("font_selected_color", INK)
	_list.item_selected.connect(_on_item_selected)
	column.add_child(_list)

	var info := VBoxContainer.new()
	info.add_theme_constant_override("separation", 2)
	column.add_child(info)

	_detail = Label.new()
	_detail.add_theme_color_override("font_color", MUTED)
	info.add_child(_detail)

	_status = Label.new()
	_status.add_theme_color_override("font_color", MUTED)
	info.add_child(_status)

	column.add_child(_rule())

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 10)
	column.add_child(actions)

	actions.add_child(_menu_button("PLAY", _on_play_pressed))
	actions.add_child(_menu_button("VERIFY", _on_verify_pressed))
	actions.add_child(_menu_button("RENAME", _on_rename_pressed))
	_delete_button = _menu_button("DELETE", _on_delete_pressed)
	actions.add_child(_delete_button)

	_rename_edit = LineEdit.new()
	_rename_edit.placeholder_text = "new name…"
	_rename_edit.visible = false
	_rename_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rename_edit.text_submitted.connect(_on_rename_submitted)
	_rename_edit.text_changed.connect(_on_rename_changed)
	actions.add_child(_rename_edit)

	var hint := Label.new()
	hint.text = "VERIFY re-simulates every tick against the wired sim and compares state hashes at checkpoints."
	hint.add_theme_color_override("font_color", MUTED)
	hint.add_theme_font_size_override("font_size", 12)
	column.add_child(hint)


func _menu_button(label: String, pressed: Callable) -> Button:
	var b := Button.new()
	b.text = label
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_color_override("font_color", GOLD)
	b.add_theme_color_override("font_hover_color", CREAM)
	b.add_theme_color_override("font_pressed_color", EMBER)
	b.pressed.connect(pressed)
	return b


func _rule() -> Control:
	var rule := ColorRect.new()
	rule.color = LINE
	rule.custom_minimum_size = Vector2(0, 2)
	return rule


# ------------------------------------------------------------------- listing

func _rebuild_list() -> void:
	if _list == null:
		return
	var selected_path := _selected_path()
	_list.clear()
	for entry in library.entries:
		var row: String = "%s   [%s]" % [entry.title(), entry.status_label()]
		if not entry.valid:
			row = "%s   [%s]" % [entry.path.get_file(), entry.parse_error.to_upper()]
		_list.add_item(row)
		var idx := _list.item_count - 1
		_list.set_item_metadata(idx, entry.path)
		_list.set_item_tooltip(idx, "%s · %s · %d checkpoints" % [
			entry.date_label(), entry.detail(), entry.checkpoint_count])
		if entry.path == selected_path:
			_list.select(idx)
	_update_detail()


func _selected_index() -> int:
	var selected := _list.get_selected_items()
	return selected[0] if selected.size() > 0 else -1


func _selected_path() -> String:
	var idx := _selected_index()
	if idx < 0:
		return ""
	return str(_list.get_item_metadata(idx))


func _selected_entry() -> ReplayLibrary.Entry:
	return library.find(_selected_path())


func _update_detail() -> void:
	var entry := _selected_entry()
	if entry == null:
		_detail.text = "No replay selected."
		_status.text = ""
		return
	if not entry.valid:
		_detail.text = entry.path.get_file()
		_status.text = "INVALID: " + entry.parse_error
		_status.add_theme_color_override("font_color", DANGER)
		return
	_detail.text = "%s · %s · saved %s" % [entry.detail(), entry.date_label(), entry.title()]
	match entry.status:
		ReplayLibrary.STATUS_CLEAN:
			_status.text = "HASH OK — every checkpoint matched the sim."
			_status.add_theme_color_override("font_color", OK_GREEN)
		ReplayLibrary.STATUS_DIVERGED:
			_status.text = "DIVERGED at tick %d — inputs and sim disagree." % entry.first_divergence_tick
			_status.add_theme_color_override("font_color", DANGER)
		ReplayLibrary.STATUS_INVALID:
			_status.text = "INVALID: " + entry.parse_error
			_status.add_theme_color_override("font_color", DANGER)
		_:
			_status.text = "UNVERIFIED — run VERIFY to check determinism."
			_status.add_theme_color_override("font_color", MUTED)


# -------------------------------------------------------------------- actions

func _on_item_selected(_index: int) -> void:
	_cancel_rename()
	_confirming_delete = false
	_delete_button.text = "DELETE"
	_update_detail()


func _on_sort_pressed() -> void:
	library.sort_mode = "name" if library.sort_mode == "date" else "date"
	_sort_button.text = "SORT: " + ("NAME" if library.sort_mode == "name" else "DATE")
	library.apply_sort()


func _on_play_pressed() -> void:
	var path := _selected_path()
	if not path.is_empty():
		play_requested.emit(path)


func _on_verify_pressed() -> void:
	var entry := _selected_entry()
	if entry == null or not entry.valid:
		return
	if step_provider.is_null():
		_status.text = "No sim wired — set ReplayBrowser.step_provider to enable VERIFY."
		_status.add_theme_color_override("font_color", MUTED)
		return
	var step_fn: Callable = step_provider.call()
	var result: Dictionary = library.verify(entry.path, step_fn)
	if bool(result.get("ok", false)):
		_status.text = "HASH OK — deterministic across %d checkpoints." % entry.checkpoint_count
		_status.add_theme_color_override("font_color", OK_GREEN)
	else:
		_status.text = "DIVERGED at tick %s (expected %X, got %X)." % [
			str(result.get("first_divergence_tick", -1)),
			int(result.get("expected_hash", 0)),
			int(result.get("actual_hash", 0)),
		]
		_status.add_theme_color_override("font_color", DANGER)
	_rebuild_list()


func _on_rename_pressed() -> void:
	var entry := _selected_entry()
	if entry == null or not entry.valid:
		return
	_cancel_rename()
	_renaming_path = entry.path
	_rename_edit.visible = true
	_rename_edit.text = entry.path.get_file().trim_suffix(".json")
	_rename_edit.grab_focus()


func _on_rename_changed(_text: String) -> void:
	pass  # live validation could go here; kept minimal


func _on_rename_submitted(text: String) -> void:
	if _renaming_path.is_empty():
		return
	var new_path := library.rename_entry(_renaming_path, text)
	if new_path.is_empty():
		_status.text = "Rename failed — empty or already exists."
		_status.add_theme_color_override("font_color", DANGER)
		return
	_cancel_rename()
	_rebuild_list()


func _cancel_rename() -> void:
	_renaming_path = ""
	_rename_edit.visible = false


func _on_delete_pressed() -> void:
	var entry := _selected_entry()
	if entry == null:
		return
	# Two-stage confirm: first press arms, second press destroys.
	if not _confirming_delete:
		_confirming_delete = true
		_delete_button.text = "SURE?"
		_delete_button.add_theme_color_override("font_color", DANGER)
		return
	_confirming_delete = false
	_delete_button.text = "DELETE"
	_delete_button.add_theme_color_override("font_color", GOLD)
	library.delete_entry(entry.path)


# ----------------------------------------------------------------- ink frame

func _draw() -> void:
	# Procedural ink/gold frame: corner ticks and a header underline, echoing
	# the menu stack's dark-ink direction.
	var w := size.x
	var h := size.y
	var tick_len := 26.0
	var gold := GOLD
	if _corner_seed > 0.0:
		gold = GOLD.lerp(Color(1.0, 0.9, 0.62), 0.5 + 0.5 * sin(_corner_seed))
	var pts := [
		[Vector2(16, 16), Vector2.RIGHT, Vector2.DOWN],
		[Vector2(w - 16, 16), Vector2.LEFT, Vector2.DOWN],
		[Vector2(16, h - 16), Vector2.RIGHT, Vector2.UP],
		[Vector2(w - 16, h - 16), Vector2.LEFT, Vector2.UP],
	]
	for p in pts:
		var origin: Vector2 = p[0]
		var dx: Vector2 = p[1]
		var dy: Vector2 = p[2]
		draw_line(origin, origin + dx * tick_len, gold, 2.0)
		draw_line(origin, origin + dy * tick_len, gold, 2.0)
	draw_line(Vector2(16, 58), Vector2(w - 16, 58), LINE, 2.0)
