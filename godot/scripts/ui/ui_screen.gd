class_name UiScreen
extends Control
## Base class for every menu screen in `res://scenes/ui/`.
##
## A screen owns presentation only: it reads repositories/stores passed in
## through `ui` and emits intent signals. It never mutates match, profile or
## settings state except through `UiService` seams.
##
## Standard frame (built in code so every screen shares spacing and focus flow):
##   Backdrop → Frame(MarginContainer) → Body(VBox)
##     header   back · kicker/title · info
##     rule
##     scroll   content  (screens append here)
##     rule
##     footer   note · actions
##
## `build()` runs once; `on_enter()` runs every time the screen is pushed.
## Screens that need a different silhouette (title, pause) override
## `build_frame()` or skip it with `custom_frame() == false`.

signal back_requested
signal navigate_requested(screen_name: String, params: Dictionary)

var ui: UiService = null
var params: Dictionary = {}

var body: VBoxContainer = null
var content: VBoxContainer = null
var scroll: ScrollContainer = null
var header: HBoxContainer = null
var footer: HBoxContainer = null
var header_kicker: Label = null
var header_title: Label = null
var header_info: Label = null
var back_button: Button = null
var footer_note: Label = null
var footer_actions: HBoxContainer = null

var _built := false
var _frame: MarginContainer = null
var _local_repo: UiRosterRepository = null
var _local_settings: UiSettingsStore = null


func _ready() -> void:
	theme = UiKit.theme()
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	UiKit.full_rect(self)
	var tint := backdrop_color()
	if tint.a > 0.0:
		var backdrop := ColorRect.new()
		backdrop.name = "Backdrop"
		backdrop.color = tint
		backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
		UiKit.full_rect(backdrop)
		add_child(backdrop)
	if custom_frame():
		_build_frame()
	build()
	_built = true
	resized.connect(_on_screen_resized)
	_on_screen_resized()


## Override and return false to supply a completely custom layout.
func custom_frame() -> bool:
	return true


## Opaque ink by default; overlays (pause) override with a translucent tint.
func backdrop_color() -> Color:
	return UiKit.INK


func build() -> void:
	pass


func on_enter(_enter_params: Dictionary) -> void:
	pass


func on_exit() -> void:
	pass


func on_revealed() -> void:
	visible = true
	call_deferred("focus_default")

# --- lifecycle -------------------------------------------------------------

func enter(enter_params: Dictionary = {}) -> void:
	params = enter_params
	visible = true
	on_enter(enter_params)
	call_deferred("focus_default")


func exit() -> void:
	on_exit()
	visible = false


func focus_default() -> void:
	if scroll != null:
		scroll.scroll_vertical = 0
	var target: Control = null
	if content != null:
		target = UiNav.first_focusable(content)
	if target == null:
		target = UiNav.first_focusable(self)
	if target != null:
		target.grab_focus()
	if scroll != null:
		scroll.set_deferred("scroll_vertical", 0)


func request_back() -> void:
	back_requested.emit()


func toast(message: String) -> void:
	if ui != null:
		ui.toast(message)
	else:
		print("[ui] ", message)

# --- frame -----------------------------------------------------------------

func _build_frame() -> void:
	var frame := MarginContainer.new()
	frame.name = "Frame"
	UiKit.full_rect(frame)
	add_child(frame)
	_frame = frame

	var column := VBoxContainer.new()
	column.name = "Body"
	column.add_theme_constant_override("separation", 12)
	frame.add_child(column)
	body = column

	header = UiKit.hbox(16)
	column.add_child(header)

	back_button = UiKit.button("BACK")
	back_button.name = "Back"
	back_button.custom_minimum_size = Vector2(96, 38)
	back_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	back_button.pressed.connect(request_back)
	header.add_child(back_button)

	var title_column := UiKit.vbox(2)
	title_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_column.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header_kicker = UiKit.kicker("")
	header_title = UiKit.display("", 30)
	title_column.add_child(header_kicker)
	title_column.add_child(header_title)
	header.add_child(title_column)

	header_info = UiKit.mono("", 10, UiKit.MUTED)
	header_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	header_info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(header_info)

	column.add_child(UiKit.hsep())

	scroll = ScrollContainer.new()
	scroll.name = "Scroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	column.add_child(scroll)

	content = VBoxContainer.new()
	content.name = "Content"
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 18)
	scroll.add_child(content)

	column.add_child(UiKit.hsep())

	footer = UiKit.hbox(10)
	footer_note = UiKit.mono("", 9, UiKit.MUTED)
	footer_note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer_note.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	footer_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	footer.add_child(footer_note)
	footer_actions = UiKit.hbox(10)
	footer.add_child(footer_actions)
	column.add_child(footer)


func set_heading(kicker_text: String, title_text: String) -> void:
	if header_kicker != null:
		header_kicker.text = kicker_text.to_upper()
	if header_title != null:
		header_title.text = title_text.to_upper()


func set_header_info(text_value: String) -> void:
	if header_info != null:
		header_info.text = text_value


func set_footer_note(text_value: String) -> void:
	if footer_note != null:
		footer_note.text = text_value


func add_footer_button(text_value: String, primary: bool = false, handler: Callable = Callable()) -> Button:
	var button := UiKit.button(text_value, primary)
	if handler.is_valid():
		button.pressed.connect(handler)
	if footer_actions != null:
		footer_actions.add_child(button)
	return button


func clear_footer_buttons() -> void:
	if footer_actions != null:
		UiKit.clear(footer_actions)

# --- services --------------------------------------------------------------

func repo() -> UiRosterRepository:
	if ui != null:
		return ui.roster
	if _local_repo == null:
		_local_repo = UiRosterRepository.new()
		_local_repo.load_roster()
	return _local_repo


func settings_store() -> UiSettingsStore:
	if ui != null:
		return ui.settings
	if _local_settings == null:
		_local_settings = UiSettingsStore.new()
	return _local_settings


func match_config() -> Dictionary:
	if ui != null:
		return ui.match_config
	return { "p1": "goku", "p2": "naruto", "mode": "cpu", "difficulty": "standard", "stage": "celestial-torii" }


func progression() -> Dictionary:
	if ui != null:
		return ui.progression_provider
	return {}

# --- responsive ------------------------------------------------------------

func _apply_margins() -> void:
	if _frame == null:
		return
	var viewport_width := size.x if size.x > 0.0 else 1280.0
	var narrow := viewport_width < 780.0
	var horizontal := 16 if narrow else int(clampf(viewport_width * 0.045, 28.0, 64.0))
	var vertical := 14 if narrow else 22
	_frame.add_theme_constant_override("margin_left", horizontal)
	_frame.add_theme_constant_override("margin_right", horizontal)
	_frame.add_theme_constant_override("margin_top", vertical)
	_frame.add_theme_constant_override("margin_bottom", vertical)
	# Portrait phones cannot fit back + heading + info on one row.
	if header_title != null:
		header_title.add_theme_font_size_override("font_size", 21 if narrow else 30)
	if header_info != null:
		header_info.visible = not narrow
	if back_button != null:
		back_button.custom_minimum_size = Vector2(76, 34) if narrow else Vector2(96, 38)
		back_button.add_theme_font_size_override("font_size", 9 if narrow else 11)


func _on_screen_resized() -> void:
	_apply_margins()
	on_screen_resized()


## Override to reflow dynamic grids when the window changes size.
func on_screen_resized() -> void:
	pass

# --- input -----------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		request_back()
