class_name FocusRouter
extends RefCounted
## Deterministic keyboard/gamepad focus navigation for one screen.
##
## Godot's built-in focus-neighbour resolution is geometry-based and becomes
## ambiguous inside dynamically rebuilt grids. FocusRouter keeps an explicit
## ordered list of focusable controls per screen, derives neighbours from that
## order (list layout) or a row/column grid (grid layout), and supports
## per-node overrides so odd layouts stay predictable.

## Emitted whenever the routed focus lands on a new control.
signal focus_changed(node: Control)

## Layout used to derive neighbours when no explicit override exists.
enum Layout { LIST, GRID }

## Columns used in GRID layout. Must be >= 1; clamped in set_grid_columns().
var grid_columns := 1
## Layout mode used by _neighbour_index().
var layout: Layout = Layout.LIST
## When true, Up/Down in a single-row grid (or Left/Right in a single-column
## list) wrap to the opposite end. Left/Right in LIST always wraps.
var wrap := true

## Explicit neighbour overrides keyed by node instance ID:
## { id: { "left": Node, "right": Node, "up": Node, "down": Node } }
var _overrides: Dictionary = {}
## Ordered focusable nodes, maintained by rebuild().
var _order: Array[Control] = []
## Last focused node per screen name, for restore_focus().
var _last_focused: Dictionary = {}
## Screen name this router tracks for the last-focused restore.
var _screen_name := ""
## Re-entrancy guard while _focus_index() moves focus.
var _routing := false


func _init(screen_name: String = "") -> void:
	_screen_name = screen_name


## Re-scan `root` for focusable controls and rebuild the ordered list.
## Call after any dynamic add/remove of children (deferred-safe).
func rebuild(root: Node) -> void:
	_overrides.clear()
	_order.clear()
	if root == null or not root.is_inside_tree():
		focus_changed.emit(null)
		return
	for child in root.find_children("*", "Control", true, false):
		var control := child as Control
		if _is_routable(control):
			_order.append(control)


## Explicit neighbour override: `dir` is "left"/"right"/"up"/"down".
func set_neighbour(node: Control, dir: String, neighbour: Control) -> void:
	if node == null:
		return
	var id := node.get_instance_id()
	if not _overrides.has(id):
		_overrides[id] = {}
	_overrides[id][dir] = neighbour


func clear_neighbours(node: Control) -> void:
	if node != null:
		_overrides.erase(node.get_instance_id())


## Move focus in `dir` from the currently focused control. Wraps per `wrap`.
func move(dir: String) -> void:
	var current := _focused_in_order()
	if current < 0:
		focus_first()
		return
	var target := _neighbour_index(current, dir)
	if target >= 0:
		_focus_index(target)


func focus_first() -> void:
	if not _order.is_empty():
		_focus_index(0)


## Focus `node` if it is part of this router's order.
func focus_node(node: Control) -> void:
	var idx := _order.find(node)
	if idx >= 0:
		_focus_index(idx)


## Remember `node` (or the current focus) as this screen's last-focused control.
func remember(node: Control = null) -> void:
	var target := node
	if target == null:
		var idx := _focused_in_order()
		if idx >= 0:
			target = _order[idx]
	if target != null:
		_last_focused[_screen_name] = target


## Restore focus to the last remembered control for this screen, if still valid.
func restore_focus() -> bool:
	var node := _last_focused.get(_screen_name) as Control
	if node != null and _is_routable(node) and _order.has(node):
		_focus_index(_order.find(node))
		return true
	focus_first()
	return not _order.is_empty()


## Drop freed/hidden nodes from the order without a full rescan.
func prune() -> void:
	_order = _order.filter(_is_routable)


func get_order() -> Array[Control]:
	return _order.duplicate()


func set_grid_columns(cols: int) -> void:
	grid_columns = maxi(1, cols)


# -- internals -----------------------------------------------------------------


func _is_routable(control: Control) -> bool:
	return control != null \
		and is_instance_valid(control) \
		and control.is_visible_in_tree() \
		and not control.disabled \
		and control.focus_mode != Control.FOCUS_NONE


func _focused_in_order() -> int:
	var focused := _current_focus()
	if focused == null:
		return -1
	return _order.find(focused)


func _current_focus() -> Control:
	for control in _order:
		if control.has_focus():
			return control
	return null


func _focus_index(idx: int) -> void:
	if _routing or idx < 0 or idx >= _order.size():
		return
	_routing = true
	var node := _order[idx]
	node.grab_focus()
	_routing = false
	_last_focused[_screen_name] = node
	focus_changed.emit(node)


## Deterministic neighbour resolution: explicit override first, then layout.
func _neighbour_index(current: int, dir: String) -> int:
	var node := _order[current]
	var override: Dictionary = _overrides.get(node.get_instance_id(), {})
	var forced: Control = override.get(dir)
	if forced != null and _is_routable(forced):
		return _order.find(forced)
	var count := _order.size()
	match layout:
		Layout.GRID:
			var cols := grid_columns
			var row := current / cols
			var col := current % cols
			match dir:
				"left":
					if col > 0:
						return current - 1
					return current - cols if wrap and row > 0 else -1
				"right":
					if col < cols - 1 and current + 1 < count:
						return current + 1
					return current + cols if wrap and current + cols < count else -1
				"up":
					if row > 0:
						return current - cols
					return -1
				"down":
					if current + cols < count:
						return current + cols
					return -1
		Layout.LIST:
			match dir:
				"left", "up":
					if current > 0:
						return current - 1
					return count - 1 if wrap else -1
				"right", "down":
					if current + 1 < count:
						return current + 1
					return 0 if wrap else -1
	return -1
