class_name PauseMenu
extends Control
## Pause and settings: one of the only on-screen menus in the game (the other is the
## subtitles/hints line). Opened from the faint corner button or the back button.
## Left: settings. Right: the derelict seed, and a way to jump into any seed for testing.

signal closed
signal explore_requested(seed: int)

const INK := Color(0.86, 0.82, 0.66)
const DIM_INK := Color(0.6, 0.58, 0.5)

var _sens_label: Label
var _seed_label: Label
var _seed_edit: LineEdit
var _footer: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	theme = _make_theme()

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
	title.add_theme_font_size_override("font_size", 38)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outer.add_child(title)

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

	var resume := Button.new()
	resume.text = "RESUME"
	resume.custom_minimum_size.y = 72
	resume.pressed.connect(close)
	outer.add_child(resume)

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


func open() -> void:
	if visible:
		return
	if Game.location == "derelict":
		_seed_label.text = "This derelict: %d\nThe next one: %d" % [Game.current_seed, Game.upcoming_seed()]
	else:
		_seed_label.text = "Next derelict (through the exit on the landing): %d" % Game.upcoming_seed()
	_seed_edit.text = ""
	_footer.text = "v%s  ·  world seed %d  ·  runs %d" % [ProjectSettings.get_setting("application/config/version"), Rng.world_seed, Game.runs]
	visible = true
	get_tree().paused = true


func close() -> void:
	if not visible:
		return
	visible = false
	get_tree().paused = false
	closed.emit()


func _make_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 26
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color(0.065, 0.07, 0.065, 0.96)
	panel.border_color = Color(0.42, 0.4, 0.3)
	panel.set_border_width_all(2)
	panel.set_content_margin_all(26)
	t.set_stylebox("panel", "PanelContainer", panel)
	for state in ["normal", "hover", "pressed", "focus"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.16, 0.16, 0.13) if state != "pressed" else Color(0.32, 0.29, 0.18)
		sb.border_color = Color(0.5, 0.46, 0.3)
		sb.set_border_width_all(2 if state != "focus" else 0)
		if state == "focus":
			sb.draw_center = false
		sb.set_content_margin_all(10)
		t.set_stylebox(state, "Button", sb)
	var edit := StyleBoxFlat.new()
	edit.bg_color = Color(0.03, 0.035, 0.03)
	edit.border_color = Color(0.5, 0.46, 0.3)
	edit.set_border_width_all(2)
	edit.set_content_margin_all(10)
	t.set_stylebox("normal", "LineEdit", edit)
	t.set_stylebox("focus", "LineEdit", edit)
	for cls in ["Label", "Button", "CheckButton", "LineEdit"]:
		t.set_color("font_color", cls, INK)
	t.set_color("font_placeholder_color", "LineEdit", DIM_INK)
	t.set_color("font_hover_color", "Button", INK)
	t.set_color("font_pressed_color", "Button", Color(1, 0.95, 0.75))
	t.set_color("font_hover_color", "CheckButton", INK)
	t.set_color("font_pressed_color", "CheckButton", INK)
	t.set_color("font_hover_pressed_color", "CheckButton", INK)
	var grabber := StyleBoxFlat.new()
	grabber.bg_color = Color(0.3, 0.29, 0.22)
	grabber.content_margin_top = 4
	grabber.content_margin_bottom = 4
	t.set_stylebox("slider", "HSlider", grabber)
	return t
