extends Node
class_name OrientationManager
## Watches viewport size changes, debounces them, and re-broadcasts a single
## `orientation_changed` per settled geometry so touch overlay + HUD relayout
## exactly once per real rotation (never per resize spam frame).

signal orientation_changed(is_portrait: bool)

const DEBOUNCE_FRAMES := 8

var is_portrait := true
var _pending_size := Vector2i.ZERO
var _frames_pending := 0
var _listeners: Array[Callable] = []


func _ready() -> void:
	get_viewport().size_changed.connect(_on_size_changed)
	_pending_size = Vector2i(get_viewport().size)
	is_portrait = OrientationProfile.orientation_from_size(_pending_size) == "portrait"


func add_listener(listener: Callable) -> void:
	_listeners.append(listener)


func _on_size_changed() -> void:
	_pending_size = Vector2i(get_viewport().size)
	_frames_pending = DEBOUNCE_FRAMES


func _process(_delta: float) -> void:
	if _frames_pending <= 0:
		return
	_frames_pending -= 1
	if _frames_pending == 0 and _pending_size != Vector2i.ZERO:
		var portrait := _pending_size.y >= _pending_size.x
		if portrait != is_portrait:
			is_portrait = portrait
			orientation_changed.emit(portrait)
			for listener in _listeners:
				listener.call(portrait)


## Test hook: force a settled size without a live viewport resize.
func force_orientation(size: Vector2i) -> void:
	_pending_size = size
	_frames_pending = 1
	force_pending()


func force_pending() -> void:
	_frames_pending = mini(_frames_pending, 1)


## Orientation profile helper shared with MobileProfile (static, testable).
class OrientationProfile:
	static func orientation_from_size(size: Vector2i) -> String:
		return "portrait" if size.y >= size.x else "landscape"
