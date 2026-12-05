class_name PauseMenu
extends Control
## Pause and settings: one of the only on-screen menus in the game (the other is the
## subtitles/hints line). Opened from the faint corner button or the back button.
## Left: settings. Right: the derelict seed, and a way to jump into any seed for testing.

signal closed
signal explore_requested(seed: int)
signal save_requested
signal main_menu_requested

const INK := Color(0.86, 0.82, 0.66)
const DIM_INK := Color(0.6, 0.58, 0.5)

var _sens_label: Label
var _seed_label: Label
var _seed_edit: LineEdit
var _footer: Label
var _right: VBoxContainer
var _title: Label
var _resume: Button
var _save: Button
var _to_menu: Button
var settings_only := false   # opened from the title screen: just the settings


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	theme = WastelandTheme.get_theme()

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.62)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(1060, 0)
	center.add_child(panel)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 14)
	panel.add_child(outer)

	var title := Label.new()
	title.text = "PAUSED"
	title.add_theme_font_size_override("font_size", 46)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outer.add_child(title)
	_title = title
	outer.add_child(WastelandTheme.hazard_bar(10))

	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 36)
	outer.add_child(cols)

	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 10)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(left)
	left.add_child(_toggle("TV filter  (blur + scanlines)", "tv_filter"))
	var px := Button.new()
	px.custom_minimum_size.y = 60
	px.alignment = HORIZONTAL_ALIGNMENT_LEFT
	var px_text := func() -> String:
		return "Texture pixels:  %s" % Settings.PIXEL_SIZES[int(Settings.get_value("pixel_size"))][0]
	px.text = px_text.call()
	px.pressed.connect(func() -> void:
		Settings.set_value("pixel_size", (int(Settings.get_value("pixel_size")) + 1) % Settings.PIXEL_SIZES.size())
		px.text = px_text.call())
	left.add_child(px)
	left.add_child(_toggle("Invert look up/down", "invert_look"))
	var sens_row := HBoxContainer.new()
	sens_row.add_theme_constant_override("separation", 12)
	_sens_label = Label.new()
	_sens_label.custom_minimum_size.x = 210
	sens_row.add_child(_sens_label)
	var slider := HSlider.new()
	slider.min_value = 0.3
	slider.max_value = 2.5
	slider.step = 0.05
	slider.value = float(Settings.get_value("look_sensitivity"))
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.custom_minimum_size.y = 56
	slider.value_changed.connect(func(v: float) -> void:
		Settings.set_value("look_sensitivity", v)
		_update_sens())
	sens_row.add_child(slider)
	left.add_child(sens_row)
	_update_sens()
	left.add_child(_toggle("Subtitles & hints", "subtitles"))
	left.add_child(_toggle("Show frame rate", "show_fps"))

	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 10)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(right)
	_right = right
	var head := Label.new()
	head.text = "DERELICT SEED"
	head.add_theme_color_override("font_color", DIM_INK)
	right.add_child(head)
	_seed_label = Label.new()
	_seed_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(_seed_label)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_seed_edit = LineEdit.new()
	_seed_edit.placeholder_text = "type a seed"
	_seed_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	_seed_edit.max_length = 6
	_seed_edit.custom_minimum_size = Vector2(200, 60)
	_seed_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_seed_edit)
	var go := Button.new()
	go.text = "EXPLORE"
	go.custom_minimum_size = Vector2(160, 60)
	go.pressed.connect(func() -> void:
		var t := _seed_edit.text.strip_edges()
		if t.is_valid_int():
			explore_requested.emit(int(t)))
	row.add_child(go)
	right.add_child(row)
	var fresh := Button.new()
	fresh.text = "NEW RANDOM DERELICT"
	fresh.custom_minimum_size.y = 60
	fresh.pressed.connect(func() -> void:
		Game.random_next_seed()
		explore_requested.emit(Game.next_seed))
	right.add_child(fresh)

	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 14)
	outer.add_child(row2)
	var resume := Button.new()
	resume.text = "RESUME"
	resume.custom_minimum_size.y = 76
	resume.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	resume.pressed.connect(close)
	row2.add_child(resume)
	_resume = resume
	_save = Button.new()
	_save.text = "SAVE GAME"
	_save.custom_minimum_size.y = 76
	_save.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_save.pressed.connect(func() -> void: save_requested.emit())
	row2.add_child(_save)
	_to_menu = Button.new()
	_to_menu.text = "MAIN MENU"
	_to_menu.custom_minimum_size.y = 76
	_to_menu.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_to_menu.pressed.connect(func() -> void: main_menu_requested.emit())
	row2.add_child(_to_menu)

	_footer = Label.new()
	_footer.add_theme_font_size_override("font_size", 20)
	_footer.add_theme_color_override("font_color", DIM_INK)
	_footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outer.add_child(_footer)


func _toggle(text: String, key: String) -> CheckButton:
	var cb := CheckButton.new()
	cb.text = text
	cb.button_pressed = bool(Settings.get_value(key))
	cb.custom_minimum_size.y = 60
	cb.toggled.connect(func(on: bool) -> void: Settings.set_value(key, on))
	return cb


func _update_sens() -> void:
	_sens_label.text = "Look speed  %.2f" % float(Settings.get_value("look_sensitivity"))


## Say how saving went (or why you can't).
func saved(text: String) -> void:
	_footer.text = text


func open() -> void:
	if visible:
		return
	_title.text = "SETTINGS" if settings_only else "PAUSED"
	_right.visible = not settings_only
	_save.visible = not settings_only
	_to_menu.visible = not settings_only
	_resume.text = "BACK" if settings_only else "RESUME"
	_save.disabled = Game.location != "home"
	_save.text = "SAVE GAME" if Game.location == "home" else "SAVE AT HOME"
	if Game.location == "derelict":
		_seed_label.text = "This derelict: %d\nThe next one: %d" % [Game.current_seed, Game.upcoming_seed()]
	else:
		_seed_label.text = "Next derelict (through the exit on the landing): %d" % Game.upcoming_seed()
	_seed_edit.text = ""
	_footer.text = "v%s  ·  world seed %d  ·  runs %d  ·  slot %d" % [ProjectSettings.get_setting("application/config/version"),
		Rng.world_seed, Game.runs, Game.slot + 1]
	visible = true
	get_tree().paused = true


func close() -> void:
	if not visible:
		return
	visible = false
	if not settings_only:
		get_tree().paused = false
	settings_only = false
	closed.emit()
