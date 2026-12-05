class_name HandButtons
extends Control
## The buttons on the right edge while your hand is full:
##   holding an item:   USE  THROW  DROP  PACK
##   moving furniture:  PLACE  TURN  CANCEL
## They're the one on-screen control that isn't invisible: big riveted plates you can hit
## with a thumb without looking. `pressed(action)` says which.

signal pressed(action: String)

var mode := ""          # "", "item" or "furniture"
var _col: VBoxContainer
var _buttons := {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = WastelandTheme.get_theme()
	_col = VBoxContainer.new()
	_col.anchor_left = 1.0
	_col.anchor_right = 1.0
	_col.anchor_top = 0.5
	_col.anchor_bottom = 0.5
	_col.offset_left = -232
	_col.offset_right = -18
	_col.offset_top = -250
	_col.offset_bottom = 250
	_col.alignment = BoxContainer.ALIGNMENT_CENTER
	_col.add_theme_constant_override("separation", 12)
	add_child(_col)
	for a: String in ["use", "throw", "drop", "pack", "place", "turn", "cancel"]:
		var b := Button.new()
		b.text = a.to_upper()
		b.custom_minimum_size = Vector2(214, 92)
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 34)
		b.pressed.connect(func() -> void: pressed.emit(a))
		_col.add_child(b)
		_buttons[a] = b
	show_none()


func show_none() -> void:
	mode = ""
	visible = false


func show_item(can_pack: bool) -> void:
	for a: String in _buttons:
		_buttons[a].visible = a in ["use", "throw", "drop", "pack"]
	_buttons.pack.disabled = not can_pack
	mode = "item"
	visible = true


func show_furniture(spot_ok: bool) -> void:
	for a: String in _buttons:
		_buttons[a].visible = a in ["place", "turn", "cancel"]
	_buttons.place.disabled = not spot_ok
	mode = "furniture"
	visible = true


## The controls that should swallow touches (so a press isn't also a look or a tap).
func blockers() -> Array[Control]:
	var out: Array[Control] = []
	for b: Button in _buttons.values():
		out.append(b)
	return out
