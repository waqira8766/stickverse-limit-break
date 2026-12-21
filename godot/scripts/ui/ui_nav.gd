class_name UiNav
extends RefCounted
## Keyboard / gamepad focus helpers for the menu stack.
##
## Godot resolves arrow-key neighbours from control geometry, which is fine for
## short forms but unreliable inside scrollable grids whose cells are rebuilt
## at runtime. Screens call these helpers after populating a dynamic list so the
## focus chain is explicit and deterministic on every device.

## Grab focus on the first usable control under `root` (deferred safe).
static func focus_first(root: Node) -> void:
	var target := first_focusable(root)
	if target != null:
		target.grab_focus()


static func first_focusable(root: Node) -> Control:
	if root == null:
		return null
	for child in root.find_children("*", "Control", true, false):
		var control := child as Control
		if is_focusable(control):
			return control
	return null


static func is_focusable(control: Control) -> bool:
	if control == null or not control.is_inside_tree():
		return false
	if not control.is_visible_in_tree():
		return false
	if control.focus_mode == Control.FOCUS_NONE:
		return false
	if control is BaseButton and (control as BaseButton).disabled:
		return false
	return true


static func focus_all(controls: Array) -> void:
	for entry in controls:
		var control := entry as Control
		if control != null:
			control.focus_mode = Control.FOCUS_ALL


## Link controls in visual order: `focus_next` / `focus_previous` follow the
## array, wrapping at both ends (Tab / Shift+Tab on keyboard, shoulder on pad).
static func chain(controls: Array) -> void:
	var usable: Array[Control] = []
	for entry in controls:
		var control := entry as Control
		if control != null:
			usable.append(control)
	if usable.is_empty():
		return
	var count := usable.size()
	for index in range(count):
		var current := usable[index]
		current.focus_next = current.get_path_to(usable[(index + 1) % count])
		current.focus_previous = current.get_path_to(usable[(index + count - 1) % count])


## Link a fixed-column grid (cards, roster tiles, stage cards). Horizontal
## neighbours wrap inside the row, vertical neighbours clamp to the first /
## last row when the grid is ragged.
static func grid(controls: Array, columns: int) -> void:
	var usable: Array[Control] = []
	for entry in controls:
		var control := entry as Control
		if control != null:
			usable.append(control)
	if usable.is_empty() or columns <= 0:
		return
	var count := usable.size()
	for index in range(count):
		var current := usable[index]
		var row := index / columns
		var column := index % columns
		var left := index - 1
		var right := index + 1
		if column == 0:
			left = index
		if column == columns - 1 or right >= count:
			right = index
		var up := index - columns
		if row == 0:
			up = index
		var down := index + columns
		if down >= count:
			down = index
		current.focus_neighbor_left = current.get_path_to(usable[maxi(0, left)])
		current.focus_neighbor_right = current.get_path_to(usable[mini(count - 1, right)])
		current.focus_neighbor_top = current.get_path_to(usable[up])
		current.focus_neighbor_bottom = current.get_path_to(usable[mini(count - 1, down)])


## Keep focus inside a modal overlay: Tab cycles the given controls only.
static func trap(controls: Array) -> void:
	chain(controls)
