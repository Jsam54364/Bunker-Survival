class_name PauseMenu
extends Control
## Pause and settings: one of the only on-screen menus in the game (the other is the
## accessibility options, later). Opened from the faint corner button or the back button.

signal closed

const INK := Color(0.86, 0.82, 0.66)
const DIM_INK := Color(0.6, 0.58, 0.5)

var _sens_label: Label
var _seed_label: Label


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
	panel.custom_minimum_size = Vector2(660, 0)
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)

	var title := Label.new()
	title.text = "PAUSED"
	title.add_theme_font_size_override("font_size", 40)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	box.add_child(_toggle("TV filter  (soft blur + scanlines)", "tv_filter"))
	box.add_child(_toggle("Invert look up/down", "invert_look"))

	var sens_row := HBoxContainer.new()
	sens_row.add_theme_constant_override("separation", 16)
	_sens_label = Label.new()
	_sens_label.custom_minimum_size.x = 270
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
	box.add_child(sens_row)
	_update_sens()

	box.add_child(_toggle("Show frame rate", "show_fps"))

	var resume := Button.new()
	resume.text = "RESUME"
	resume.custom_minimum_size.y = 76
	resume.pressed.connect(close)
	box.add_child(resume)

	_seed_label = Label.new()
	_seed_label.add_theme_font_size_override("font_size", 20)
	_seed_label.add_theme_color_override("font_color", DIM_INK)
	_seed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_seed_label)


func _toggle(text: String, key: String) -> CheckButton:
	var cb := CheckButton.new()
	cb.text = text
	cb.button_pressed = bool(Settings.get_value(key))
	cb.custom_minimum_size.y = 64
	cb.toggled.connect(func(on: bool) -> void: Settings.set_value(key, on))
	return cb


func _update_sens() -> void:
	_sens_label.text = "Look speed  %.2f" % float(Settings.get_value("look_sensitivity"))


func open() -> void:
	if visible:
		return
	_seed_label.text = "v%s  ·  world seed %d" % [ProjectSettings.get_setting("application/config/version"), Rng.world_seed]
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
	t.default_font_size = 28
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color(0.065, 0.07, 0.065, 0.96)
	panel.border_color = Color(0.42, 0.4, 0.3)
	panel.set_border_width_all(2)
	panel.set_content_margin_all(28)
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
	for cls in ["Label", "Button", "CheckButton"]:
		t.set_color("font_color", cls, INK)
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
