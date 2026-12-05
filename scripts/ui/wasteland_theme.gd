class_name WastelandTheme
## The menus' look: riveted, chipped olive-drab steel plates for buttons (hot yellow when
## pressed), a dark steel panel, stencil-style condensed lettering (Anton, OFL), khaki
## ink. Art from tools/ui/make_ui.py.

const INK := Color(0.9, 0.85, 0.68)
const DIM := Color(0.62, 0.59, 0.49)
const HOT := Color(1.0, 0.84, 0.38)
const FONT := "res://assets/fonts/Anton-Regular.ttf"

static var _theme: Theme


static func font() -> Font:
	return load(FONT)


static func plate(path: String, margin := 26.0) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = load(path)
	sb.texture_margin_left = margin
	sb.texture_margin_right = margin
	sb.texture_margin_top = margin
	sb.texture_margin_bottom = margin
	sb.content_margin_left = 26
	sb.content_margin_right = 26
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	return sb


static func get_theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font = font()
	t.default_font_size = 30
	var normal := plate("res://assets/ui/plate.png")
	var hot := plate("res://assets/ui/plate_hot.png")
	var down := plate("res://assets/ui/plate_down.png")
	var off := plate("res://assets/ui/plate.png")
	off.modulate_color = Color(0.55, 0.55, 0.55, 0.8)
	var focus := StyleBoxEmpty.new()
	for cls in ["Button", "CheckButton"]:
		t.set_stylebox("normal", cls, normal)
		t.set_stylebox("hover", cls, normal)
		t.set_stylebox("pressed", cls, down)
		t.set_stylebox("hover_pressed", cls, down)
		t.set_stylebox("disabled", cls, off)
		t.set_stylebox("focus", cls, focus)
		t.set_color("font_color", cls, INK)
		t.set_color("font_hover_color", cls, INK)
		t.set_color("font_pressed_color", cls, HOT)
		t.set_color("font_hover_pressed_color", cls, HOT)
		t.set_color("font_disabled_color", cls, DIM)
		t.set_color("font_outline_color", cls, Color(0, 0, 0, 0.85))
		t.set_constant("outline_size", cls, 4)
	t.set_stylebox("pressed", "CheckButton", hot)
	t.set_stylebox("hover_pressed", "CheckButton", hot)
	var panel := plate("res://assets/ui/panel.png", 48.0)
	panel.content_margin_left = 40
	panel.content_margin_right = 40
	panel.content_margin_top = 34
	panel.content_margin_bottom = 34
	t.set_stylebox("panel", "PanelContainer", panel)
	t.set_stylebox("panel", "Panel", panel)
	t.set_color("font_color", "Label", INK)
	t.set_color("font_outline_color", "Label", Color(0, 0, 0, 0.85))
	t.set_constant("outline_size", "Label", 4)
	var edit := StyleBoxFlat.new()
	edit.bg_color = Color(0.03, 0.035, 0.03, 0.9)
	edit.border_color = Color(0.5, 0.46, 0.3)
	edit.set_border_width_all(2)
	edit.set_content_margin_all(10)
	t.set_stylebox("normal", "LineEdit", edit)
	t.set_stylebox("focus", "LineEdit", edit)
	t.set_color("font_color", "LineEdit", INK)
	t.set_color("font_placeholder_color", "LineEdit", DIM)
	var grabber := StyleBoxFlat.new()
	grabber.bg_color = Color(0.3, 0.29, 0.22)
	grabber.content_margin_top = 4
	grabber.content_margin_bottom = 4
	t.set_stylebox("slider", "HSlider", grabber)
	_theme = t
	return t


## A strip of worn hazard stripes (decoration).
static func hazard_bar(height := 14.0) -> TextureRect:
	var r := TextureRect.new()
	r.texture = load("res://assets/ui/hazard.png")
	r.stretch_mode = TextureRect.STRETCH_TILE
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.custom_minimum_size = Vector2(0, height)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r
