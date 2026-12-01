extends CanvasLayer
## Subtitles and simple hints (autoload "Hints"): one short line at the bottom of the
## screen that fades out. Together with the pause menu this is the only on-screen text;
## it can be switched off in settings ("Subtitles & hints").

var _label: Label
var _tween: Tween


func _ready() -> void:
	layer = 5
	process_mode = Node.PROCESS_MODE_ALWAYS
	_label = Label.new()
	_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_label.offset_top = -120
	_label.offset_bottom = -60
	_label.offset_left = -560
	_label.offset_right = 560
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.add_theme_font_size_override("font_size", 26)
	_label.add_theme_color_override("font_color", Color(0.9, 0.87, 0.76))
	_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	_label.add_theme_constant_override("shadow_offset_x", 2)
	_label.add_theme_constant_override("shadow_offset_y", 2)
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.modulate.a = 0.0
	add_child(_label)


func say(text: String, seconds := 2.6) -> void:
	if not Settings.get_value("subtitles"):
		return
	_label.text = text
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(_label, "modulate:a", 1.0, 0.15)
	_tween.tween_interval(seconds)
	_tween.tween_property(_label, "modulate:a", 0.0, 0.6)


func last_text() -> String:
	return _label.text
