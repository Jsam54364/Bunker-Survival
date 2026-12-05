class_name MainMenu
extends Control
## The title screen, over a slow drift through the home bunker: the stencilled name,
## and riveted plates for CONTINUE, NEW GAME, LOAD GAME, SETTINGS and QUIT. New and Load
## open the three save slots (day, time, runs); starting over a used slot asks first.

signal new_game(slot: int)
signal load_game(slot: int)
signal settings_requested
signal quit_requested

var _main_col: VBoxContainer
var _slots_panel: PanelContainer
var _slots_col: VBoxContainer
var _slots_title: Label
var _continue: Button
var _mode := ""            # "new" | "load"
var _confirm := -1


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = WastelandTheme.get_theme()

	var shade := TextureRect.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.texture = _vignette()
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)

	var left := VBoxContainer.new()
	left.anchor_top = 0.0
	left.anchor_bottom = 1.0
	left.offset_left = 70
	left.offset_right = 640
	left.offset_top = 22
	left.offset_bottom = -14
	left.add_theme_constant_override("separation", 10)
	add_child(left)
	var title := TextureRect.new()
	title.texture = load("res://assets/ui/title.png")
	title.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	title.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT
	title.custom_minimum_size = Vector2(500, 128)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(title)
	var tag := Label.new()
	tag.text = "KEEP THE LIGHTS ON."
	tag.add_theme_font_size_override("font_size", 26)
	tag.add_theme_color_override("font_color", WastelandTheme.DIM)
	left.add_child(tag)
	left.add_child(WastelandTheme.hazard_bar(14))
	var gap := Control.new()
	gap.custom_minimum_size.y = 2
	left.add_child(gap)
	_main_col = VBoxContainer.new()
	_main_col.add_theme_constant_override("separation", 10)
	left.add_child(_main_col)
	_continue = _button(_main_col, "CONTINUE", func() -> void:
		var s := SaveGame.latest()
		if s >= 0:
			load_game.emit(s))
	_button(_main_col, "NEW GAME", func() -> void: _show_slots("new"))
	_button(_main_col, "LOAD GAME", func() -> void: _show_slots("load"))
	_button(_main_col, "SETTINGS", func() -> void: settings_requested.emit())
	_button(_main_col, "QUIT", func() -> void: quit_requested.emit())

	var foot := Label.new()
	foot.text = "v%s" % ProjectSettings.get_setting("application/config/version")
	foot.add_theme_font_size_override("font_size", 20)
	foot.add_theme_color_override("font_color", WastelandTheme.DIM)
	foot.anchor_top = 1.0
	foot.anchor_bottom = 1.0
	foot.anchor_left = 1.0
	foot.anchor_right = 1.0
	foot.offset_left = -200
	foot.offset_right = -24
	foot.offset_top = -44
	foot.offset_bottom = -12
	foot.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(foot)

	_slots_panel = PanelContainer.new()
	_slots_panel.anchor_left = 0.5
	_slots_panel.anchor_right = 0.5
	_slots_panel.anchor_top = 0.5
	_slots_panel.anchor_bottom = 0.5
	_slots_panel.offset_left = -60
	_slots_panel.offset_right = 560
	_slots_panel.offset_top = -280
	_slots_panel.offset_bottom = 280
	_slots_panel.visible = false
	add_child(_slots_panel)
	_slots_col = VBoxContainer.new()
	_slots_col.add_theme_constant_override("separation", 12)
	_slots_panel.add_child(_slots_col)
	_slots_title = Label.new()
	_slots_title.add_theme_font_size_override("font_size", 40)
	_slots_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func open() -> void:
	visible = true
	_slots_panel.visible = false
	_continue.disabled = SaveGame.latest() < 0


func close() -> void:
	visible = false


func _button(parent: Control, text: String, fn: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(420, 70)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 34)
	b.pressed.connect(fn)
	parent.add_child(b)
	return b


func _show_slots(mode: String) -> void:
	_mode = mode
	_confirm = -1
	for c in _slots_col.get_children():
		_slots_col.remove_child(c)
		if c != _slots_title:
			c.queue_free()
	_slots_title.text = "START IN WHICH SLOT?" if mode == "new" else "LOAD WHICH SAVE?"
	_slots_col.add_child(_slots_title)
	for s in SaveGame.SLOTS:
		var i := SaveGame.info(s)
		var text := "SLOT %d  —  EMPTY" % (s + 1)
		if not i.is_empty():
			var m: float = i.minute
			text = "SLOT %d  —  DAY %d, %02d:%02d  ·  %d RUN%s" % [s + 1, i.day, int(m / 60.0), int(fmod(m, 60.0)), i.runs,
				"" if i.runs == 1 else "S"]
		var b := _button(_slots_col, text, func() -> void: _pick(s))
		b.custom_minimum_size = Vector2(560, 76)
		b.add_theme_font_size_override("font_size", 28)
		b.disabled = mode == "load" and i.is_empty()
	_button(_slots_col, "BACK", func() -> void: _slots_panel.visible = false).custom_minimum_size = Vector2(560, 70)
	_slots_panel.visible = true


func _pick(s: int) -> void:
	if _mode == "load":
		load_game.emit(s)
		return
	if SaveGame.exists(s) and _confirm != s:
		_confirm = s
		_slots_title.text = "SLOT %d HAS A SAVE. TAP IT AGAIN TO START OVER." % (s + 1)
		return
	new_game.emit(s)


## Darken the edges and the left, where the buttons are, so they read over the bunker.
static func _vignette() -> Texture2D:
	var img := Image.create(64, 36, false, Image.FORMAT_RGBA8)
	for y in 36:
		for x in 64:
			var u := x / 63.0
			var v := y / 35.0
			var edge := clampf(Vector2((u - 0.5) * 1.6, (v - 0.5) * 1.8).length() - 0.35, 0.0, 1.0)
			var left := clampf(1.0 - u * 1.7, 0.0, 1.0)
			img.set_pixel(x, y, Color(0.01, 0.012, 0.01, clampf(0.25 + edge * 0.9 + left * 0.55, 0.0, 0.93)))
	return ImageTexture.create_from_image(img)
