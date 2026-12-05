extends Node
## Root scene. Renders the 3D world into a low-res SubViewport (448 lines tall, like PS2
## games) and upscales it to the screen through the post filter. Routes touch input to the
## player and the world, owns the pause menu, and swaps levels (home <-> derelict) behind a
## fade to black.
##
## The viewport is 448 lines tall and as wide as your screen's shape needs (about 990 on a
## 20:9 phone), so nothing is squashed or letterboxed. Your arms (Viewmodel) ride on the
## camera and are drawn in the same pass, always in front of the world.
##
## Touch: taps use things (your hand reaches for them), a touch that starts on a lever,
## wheel or bolt works it by hand (a gesture), holding a finger on a loose item picks it
## up, and a tap on the left half raises your watch.

const SOURCE_HEIGHT := 448
const INTERACT_RANGE := 2.6
const TAP_SLOP := 10.0   # extra rays this many viewport pixels around a tap
const HAND := Vector3(0.05, -0.2, -0.75)   # where a held item floats, in camera space
const FLICK_MIN := 650.0   # finger speed (canvas units/s) at release that counts as a throw
const SOLID_SLACK := 0.22  # a usable part this far inside something solid can still be tapped
const MOUTH := Vector3(0.0, -0.09, -0.17)   # where food and drink go, camera space
const FOREARM := Vector3(-0.12, -0.24, -0.32)   # where a bandage goes
const USE_TEXT := {"eat": "You eat the %s.", "drink": "You drink the %s.", "bandage": "You bind the cut: the %s stops the bleeding.",
	"treat": "You clean yourself up with the %s.", "pills": "You swallow some %s.", "mask": "You pull the %s on.",
	"filter": "You screw a fresh filter onto the mask."}

var world_vp: SubViewport
var screen: TextureRect
var post: ShaderMaterial
var controls: TouchControls
var menu: PauseMenu
var pause_button: Button
var fps_label: Label
var level: Node3D        # HomeBunker or DerelictBunker
var player: Player
var viewmodel: Viewmodel
var culler: RoomCuller
var fade: ColorRect

var _pending_taps: Array[Vector2] = []
var _pending_holds: Array[Vector2] = []
var _release_pending := false
var _pending_release := Vector2.ZERO
var held: Pickup = null   # the item in your hand, if any
var texel_density := 80.0 # texels per metre on every surface (the pixel-size setting)
var gesture: Object = null   # what your finger is working right now (lever, wheel, bolt)
var _aim_tick := 0
var _light_t := 0.0
var _travelling := false
var _out := false        # blacked out / asleep / passed out: no input
var _blink_in := 5.0
var _blink_t := -1.0
var _blink_len := 0.2
var _mask_w := 0.0
var geiger: AudioStreamPlayer
var clicks := 0          # Geiger clicks so far (tests)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

	world_vp = SubViewport.new()
	world_vp.name = "World"
	world_vp.process_mode = Node.PROCESS_MODE_PAUSABLE
	world_vp.msaa_3d = Viewport.MSAA_DISABLED
	world_vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	world_vp.positional_shadow_atlas_size = 0
	world_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	world_vp.audio_listener_enable_3d = true
	world_vp.size = Vector2i(640, SOURCE_HEIGHT)
	add_child(world_vp)

	var base := CanvasLayer.new()
	base.layer = 0
	add_child(base)
	screen = TextureRect.new()
	screen.name = "Screen"
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	screen.stretch_mode = TextureRect.STRETCH_SCALE
	screen.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.texture = world_vp.get_texture()
	post = ShaderMaterial.new()
	post.shader = preload("res://shaders/ps2_post.gdshader")
	screen.material = post
	base.add_child(screen)

	var ui := CanvasLayer.new()
	ui.layer = 1
	add_child(ui)
	controls = TouchControls.new()
	controls.process_mode = Node.PROCESS_MODE_PAUSABLE
	controls.look.connect(func(d: Vector2) -> void:
		player.look(d)
		viewmodel.look_kick(d))
	controls.claim = _claim_gesture
	controls.gesture_move.connect(_on_gesture_move)
	controls.gesture_end.connect(_on_gesture_end)
	controls.left_tap.connect(func(_pos: Vector2) -> void:
		if not get_tree().paused and not _travelling and not _out:
			viewmodel.set_watch(not viewmodel.watch_up))
	controls.tap.connect(_on_tap)
	controls.edge_swipe.connect(_mask_off)
	Vitals.blackout.connect(_black_out)
	Vitals.collapsed.connect(_pass_out)
	Vitals.cue.connect(func(kind: String) -> void:
		if not _out and not _travelling:
			viewmodel.cue(kind)
			player.flinch(kind))
	Vitals.hurt.connect(func(kind: String) -> void:
		player.flinch(kind)
		Input.vibrate_handheld(60))
	controls.hold.connect(func(pos: Vector2) -> void: _pending_holds.append(to_viewport(pos)))
	controls.hold_released.connect(_on_hold_released)
	ui.add_child(controls)

	pause_button = Button.new()
	pause_button.text = "II"
	pause_button.flat = true
	pause_button.focus_mode = Control.FOCUS_NONE
	pause_button.add_theme_font_size_override("font_size", 30)
	pause_button.add_theme_color_override("font_color", Color(0.85, 0.82, 0.72))
	pause_button.anchor_left = 1.0
	pause_button.anchor_right = 1.0
	pause_button.offset_left = -104.0
	pause_button.offset_right = -20.0
	pause_button.offset_top = 16.0
	pause_button.offset_bottom = 100.0
	pause_button.pressed.connect(func() -> void: menu.open())
	ui.add_child(pause_button)
	controls.blockers.append(pause_button)

	fps_label = Label.new()
	fps_label.position = Vector2(18, 12)
	fps_label.add_theme_font_size_override("font_size", 22)
	fps_label.add_theme_color_override("font_color", Color(0.7, 0.9, 0.6, 0.8))
	ui.add_child(fps_label)

	menu = PauseMenu.new()
	menu.closed.connect(func() -> void: controls.release_all())
	menu.explore_requested.connect(func(seed_value: int) -> void:
		menu.close()
		Game.set_next_seed(seed_value)
		travel("derelict"))
	ui.add_child(menu)

	var top := CanvasLayer.new()
	top.layer = 4
	add_child(top)
	fade = ColorRect.new()
	fade.color = Color(0, 0, 0, 0)
	fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(fade)

	player = Player.new()
	player.name = "Player"
	world_vp.add_child(player)
	viewmodel = Viewmodel.new()
	viewmodel.name = "Hands"
	viewmodel.setup(player)
	_load_level("home")

	geiger = AudioStreamPlayer.new()
	geiger.stream = _click_sound()
	geiger.max_polyphony = 6
	geiger.volume_db = -8.0
	add_child(geiger)

	Settings.changed.connect(_apply_settings)
	_apply_settings("")
	get_tree().create_timer(2.5, false).timeout.connect(func() -> void:
		Hints.say("Tap the left side of the screen to check your watch.\nLevers, wheels and bolts: put your finger on them and drag.", 6.0)
		get_tree().create_timer(7.0, false).timeout.connect(func() -> void:
			Hints.say("The battery's running down: start the generator (west of here) with its pull-start.\nPick things up and flick down to use them: eat, drink, refuel.", 7.0)))
	get_viewport().size_changed.connect(_on_resize)
	_on_resize()


## Swap the level now (no fade). "home" or "derelict" (uses Game.current_seed).
func _load_level(kind: String) -> void:
	if level:
		world_vp.remove_child(level)
		level.free()
	if kind == "home":
		level = HomeBunker.new()
		level.name = "HomeBunker"
	else:
		level = DerelictBunker.new(Game.current_seed)
		level.name = "Derelict"
	level.travel.connect(travel)
	if level.has_signal("sleep_requested"):
		level.sleep_requested.connect(sleep)
	world_vp.add_child(level)
	world_vp.move_child(level, 0)
	player.velocity = Vector3.ZERO
	player.speed_scale = 1.0
	player.global_position = level.spawn_position
	player.face(level.spawn_yaw)
	_pending_taps.clear()
	# Nothing past the fog can show: the far plane goes there. Rooms out of sight behind
	# walls and shut doors aren't drawn at all.
	player.camera.far = PS2.fog_end + 1.0
	culler = RoomCuller.new()
	culler.name = "RoomCuller"
	level.add_child(culler)
	culler.setup(level, level.layout, player.camera)


## Leave for "home" or "derelict": fade out, build the new level, fade back in.
func travel(destination: String) -> void:
	if _travelling:
		return
	_travelling = true
	controls.release_all()
	held = null
	gesture = null
	viewmodel.unfollow()
	viewmodel.set_watch(false)
	var tw := create_tween()
	tw.tween_property(fade, "color:a", 1.0, 0.45)
	await tw.finished
	await get_tree().process_frame
	var brought := {}
	if destination == "derelict":
		Game.start_run()
	else:
		brought = Game.end_run()
	_load_level(destination)
	await get_tree().process_frame
	tw = create_tween()
	tw.tween_property(fade, "color:a", 0.0, 0.6)
	_travelling = false
	if destination == "derelict":
		Hints.say("A derelict bunker (seed %d). Find its logbook and get out.\nTap loose items to take them; hold a finger on one to pick it up, flick to throw." % Game.current_seed, 5.0)
	else:
		var what := Items.describe(brought)
		Hints.say("Home. You brought back: %s." % what if what != "" else "Home, empty-handed.", 4.0)


func _on_resize() -> void:
	var s := get_viewport().get_visible_rect().size
	var aspect := s.x / maxf(s.y, 1.0)
	var w := clampi(int(round(SOURCE_HEIGHT * aspect * 0.5)) * 2, SOURCE_HEIGHT, 1280)
	world_vp.size = Vector2i(w, SOURCE_HEIGHT)
	post.set_shader_parameter(&"source_size", Vector2(w, SOURCE_HEIGHT))
	post.set_shader_parameter(&"screen_size", Vector2(get_window().size))


func _apply_settings(_key: String) -> void:
	post.set_shader_parameter(&"composite", 1.0 if Settings.get_value("tv_filter") else 0.0)
	fps_label.visible = bool(Settings.get_value("show_fps"))
	var px: int = clampi(int(Settings.get_value("pixel_size")), 0, Settings.PIXEL_SIZES.size() - 1)
	texel_density = Settings.PIXEL_SIZES[px][1]
	RenderingServer.global_shader_parameter_set(&"g_texel_density", texel_density)


func _process(delta: float) -> void:
	if not get_tree().paused:
		_body_fx(delta)
		player.move_input = Vector2.ZERO if _out else controls.move_vector
	if fps_label.visible:
		fps_label.text = "%d fps  ·  %d tris  ·  %d draws  ·  %d rooms in view" % [Engine.get_frames_per_second(),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			culler.visible_rooms.size() if is_instance_valid(culler) else 0]
	_light_t -= delta
	if _light_t <= 0.0 and level and level.has_method("light_at"):
		_light_t = 0.12
		var l: Color = level.light_at(player.camera.global_position)
		viewmodel.light = viewmodel.light.lerp(l, 0.5)
	var idle := (Time.get_ticks_msec() - controls.last_touch_msec) / 1000.0
	var target_alpha := 0.55 if idle < 3.0 else 0.18
	pause_button.modulate.a = move_toward(pause_button.modulate.a, target_alpha, delta * 1.5)


## How you're doing, shown the only way it is: through your eyes, and a Geiger counter
## clicking faster near radiation.
func _body_fx(delta: float) -> void:
	post.set_shader_parameter(&"desat", Vitals.desaturation())
	post.set_shader_parameter(&"blur", Vitals.blur())
	post.set_shader_parameter(&"dark", Vitals.darkness())
	post.set_shader_parameter(&"wobble", Vitals.sickness())
	_mask_w = move_toward(_mask_w, 1.0 if Vitals.mask_on else 0.0, delta * 2.5)
	post.set_shader_parameter(&"mask", _mask_w)
	var exhale := maxf(sin(player.breath_phase), 0.0)
	var fog := (1.0 - Vitals.mask_filter) * 0.85 + exhale * (0.06 + 0.12 * Vitals.breathing())
	post.set_shader_parameter(&"mask_fog", clampf(fog, 0.0, 1.0))
	post.set_shader_parameter(&"mask_crack", Vitals.mask_cracked)
	# Heavy blinks when you're worn out: slower and longer the more tired you are.
	var drowsy := Vitals.drowsy()
	var lids := 0.0
	if _blink_t >= 0.0:
		_blink_t += delta / _blink_len
		lids = sin(clampf(_blink_t, 0.0, 1.0) * PI)
		if _blink_t >= 1.0:
			_blink_t = -1.0
	elif drowsy > 0.0:
		_blink_in -= delta
		if _blink_in <= 0.0:
			_blink_t = 0.0
			_blink_len = lerpf(0.25, 1.6, drowsy)
			_blink_in = lerpf(9.0, 2.5, drowsy) * randf_range(0.6, 1.4)
	post.set_shader_parameter(&"lids", lids * lerpf(0.55, 1.0, drowsy))
	# Geiger: a click now and then anywhere, a rattle in a hot spot.
	var rate := 0.04 + Vitals.env_dose * 0.35
	var n := rate * delta
	while n > 0.0:
		if randf() < minf(n, 1.0):
			geiger.play()
			clicks += 1
		n -= 1.0


static func _click_sound() -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 0.008)
	var data := PackedByteArray()
	data.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i in n:
		var t := float(i) / rate
		var v := (rng.randf_range(-1.0, 1.0) * 0.65 + sin(t * TAU * 3300.0) * 0.35) * exp(-t * 700.0)
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 24000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = data
	return w


## Screen position (canvas units) -> world viewport pixel.
func to_viewport(pos: Vector2) -> Vector2:
	var s := get_viewport().get_visible_rect().size
	return pos / s * Vector2(world_vp.size)


func _on_tap(pos: Vector2) -> void:
	_pending_taps.append(to_viewport(pos))


func _on_hold_released(flick: Vector2) -> void:
	_pending_release = flick
	_release_pending = true


func _physics_process(_delta: float) -> void:
	_feel_world()
	if get_tree().paused or _travelling or _out:
		_pending_taps.clear()
		_pending_holds.clear()
		return
	if not is_instance_valid(held) or not held.held:
		held = null
	for p in _pending_holds:
		var target := pick(p)
		if target is Pickup and held == null:
			held = target
			held.grab()
			Input.vibrate_handheld(12)
	_pending_holds.clear()
	if _release_pending:
		_release_pending = false
		if held:
			_throw_or_drop(_pending_release)
	if held and not held.carry(player.camera.global_transform * HAND):
		held.release()
		held = null
	if held:
		var c := held.world_center()
		var local := player.camera.global_transform.affine_inverse() * c
		viewmodel.follow(player.camera.unproject_position(c), held.hand_pose(), maxf(-local.z, 0.25))
	elif gesture == null:
		viewmodel.unfollow()
	_aim_tick += 1
	if _aim_tick % 4 == 0:
		viewmodel.aim(pose_of(pick(Vector2(world_vp.size) * 0.5)))
	var taps := _pending_taps.duplicate()
	_pending_taps.clear()
	for p in taps:
		var target := pick(p)
		if target:
			viewmodel.reach(p, pose_of(target))
			target.interact(player)
			Input.vibrate_handheld(18)


## What your body gets from where you stand (air, radiation), and what it can do.
func _feel_world() -> void:
	if not level:
		return
	var at := player.camera.global_position
	Vitals.env_air = level.air_at(at) if level.has_method("air_at") else 1.0
	Vitals.env_dose = level.dose_rate_at(at) if level.has_method("dose_rate_at") else 0.0
	player.body_scale = Vitals.speed_factor()
	player.move_input = Vector2.ZERO if _out else player.move_input


## The hand shape for something usable ("" for nothing).
func pose_of(target: Object) -> String:
	if target == null:
		return ""
	return target.hand_pose() if target.has_method("hand_pose") else "point"


# ---------------------------------------------------------------------------- gestures

## A right-half touch is starting: if it lands on something worked by hand, it's a gesture.
func _claim_gesture(pos: Vector2) -> bool:
	if get_tree().paused or _travelling or held or _out:
		return false
	var vp := to_viewport(pos)
	var target := pick(vp)
	if target == null or not target.has_method("gesture_begin"):
		return false
	if not target.gesture_begin(player.camera, vp):
		return false
	gesture = target
	viewmodel.set_watch(false)
	_grip(vp)
	return true


func _on_gesture_move(pos: Vector2) -> void:
	if gesture == null or not is_instance_valid(gesture):
		return
	var vp := to_viewport(pos)
	gesture.gesture_move(player.camera, vp)
	_grip(vp)


func _on_gesture_end(pos: Vector2, moved: bool) -> void:
	if gesture != null and is_instance_valid(gesture):
		gesture.gesture_end(player.camera, to_viewport(pos), moved)
		if not moved:
			gesture.interact(player)   # just a tap: it budges and the hint says how it works
	gesture = null
	viewmodel.unfollow()


## Keep the hand on whatever the finger is working.
func _grip(vp: Vector2) -> void:
	var at := vp
	if gesture.has_method("grip_point"):
		at = gesture.grip_point(player.camera)
	viewmodel.follow(at, "grip")


## Let go of the held item: a fast flick throws it where you're looking, harder the faster
## the flick; otherwise it just drops.
func _throw_or_drop(flick: Vector2) -> void:
	if flick.y > FLICK_MIN * 0.8 and flick.y > absf(flick.x) * 1.2:
		_use_held()
		return
	var throw := Vector3.ZERO
	if flick.length() > FLICK_MIN:
		var speed := clampf(remap(flick.length(), FLICK_MIN, 3200.0, 3.5, 8.5), 3.5, 8.5) / sqrt(maxf(held.mass, 1.0))
		throw = -player.camera.global_transform.basis.z * speed + Vector3.UP * 0.9
	held.release(throw)
	held = null


## The held item flicked down: into the machine you're looking at if it takes it,
## otherwise on yourself (eat, drink, bandage, pills, the gas mask and its filters).
func _use_held() -> void:
	var p := held
	held = null
	var id := p.item_id
	var centre := Vector2(world_vp.size) * 0.5
	var target := pick(centre, p)
	if target and target.has_method("accepts") and target.accepts(id):
		viewmodel.reach(centre, "grip")
		if not target.use_item(id, p):
			p.release()
		return
	var had_filter := Vitals.mask_filter
	var what := Vitals.use(id)
	if what == "":
		p.release()
		var machine := Items.machine_of(id)
		if id == "gas_mask":
			Hints.say("You're already wearing a gas mask.")
		elif id == "filter_cartridge":
			Hints.say("Put the gas mask on first, then flick the filter down to screw it on.")
		elif machine != "":
			Hints.say("That goes in the %s: look at it and flick it down there." % {"generator": "generator", "scrubber": "air scrubber", "purifier": "water purifier"}[machine])
		else:
			Hints.say("You can't use that on its own.")
		return
	if what == "mask" and p.has_meta("filter"):
		Vitals.mask_filter = float(p.get_meta("filter"))
	elif what == "mask":
		Vitals.mask_filter = maxf(had_filter if Game.location == "home" and had_filter > 0.0 else 0.0, 0.6)
	var to := player.camera.global_transform * Transform3D(Basis(), FOREARM if what in ["bandage", "treat"] else MOUTH)
	p.consume(to, 0.35)
	viewmodel.cue(what)
	Hints.say(USE_TEXT[what] % Items.display_name(id).to_lower())
	Input.vibrate_handheld(20)


## Pull the gas mask off (swipe down from the top edge): it drops in front of you.
func _mask_off() -> void:
	if not Vitals.mask_on or _out or _travelling or not level.has_method("spawn_item"):
		return
	Vitals.mask_on = false
	if Game.location == "home":
		Game.stash["gas_mask"] = Game.stash.get("gas_mask", 0) + 1
	var pk: Pickup = level.spawn_item("gas_mask", player.camera.global_transform * Transform3D(Basis(), HAND))
	pk.set_meta("filter", Vitals.mask_filter)
	pk.linear_velocity = -player.camera.global_transform.basis.z * 0.6
	Hints.say("You pull the gas mask off.")


# ---------------------------------------------------------------------------- sleep and blacking out

func _fade_to(a: float, seconds: float) -> void:
	var tw := create_tween()
	tw.tween_property(fade, "color:a", a, seconds)
	await tw.finished


func _stop_hands() -> void:
	controls.release_all()
	if held:
		held.release()
	held = null
	gesture = null
	viewmodel.unfollow()
	viewmodel.set_watch(false)


## Sleep in your bunk: until you're rested (at least an hour, at most nine), unless your
## body wakes you (bleeding out, choking).
func sleep() -> void:
	if _out or _travelling:
		return
	_out = true
	_stop_hands()
	await _fade_to(1.0, 0.9)
	Vitals.asleep = true
	var slept := 0.0
	while slept < 540.0 and (Vitals.energy < 0.98 or slept < 60.0):
		Game.pass_time(10.0)
		slept += 10.0
		if Vitals.health < 0.12 or Vitals.choke > 0.25:
			break
	Vitals.asleep = false
	await get_tree().process_frame
	await _fade_to(0.0, 1.2)
	_out = false
	var woke := "You wake, gasping: the air's gone bad." if Vitals.choke > 0.25 else "You slept %d hours." % roundi(slept / 60.0)
	Hints.say("%s It's %s." % [woke, Game.clock_text()], 4.0)


## Too tired to stand: you drop where you are and sleep until you can go on.
func _pass_out() -> void:
	if _out or _travelling:
		return
	_out = true
	_stop_hands()
	await _fade_to(1.0, 2.0)
	Vitals.asleep = true
	var slept := 0.0
	while Vitals.energy < 0.35 and slept < 600.0 and Vitals.health > 0.0:
		Game.pass_time(10.0)
		slept += 10.0
	Vitals.asleep = false
	await _fade_to(0.0, 1.5)
	_out = false
	Hints.say("You passed out from exhaustion. %d hours gone; it's %s." % [roundi(slept / 60.0), Game.clock_text()], 4.0)


## Health gone: you black out and come to in your bunk at home, hours later. Anything you
## were carrying on a run is lost.
func _black_out() -> void:
	while _travelling:
		await get_tree().process_frame
	_out = true
	_stop_hands()
	await _fade_to(1.0, 1.6)
	var lost := {}
	if Game.location != "home":
		lost = Game.lose_run()
	_load_level("home")
	Vitals.asleep = true
	Game.pass_time(8.0 * 60.0)
	Vitals.asleep = false
	Vitals.revive()
	if level.has_method("bed_position"):
		player.global_position = level.bed_position()
	await get_tree().process_frame
	await _fade_to(0.0, 2.0)
	_out = false
	var gone := Items.describe(lost)
	Hints.say("You came to in your bunk, hours later. It's %s.%s" % [Game.clock_text(),
		"\nWhat you were carrying is gone: %s." % gone if gone != "" else ""], 5.0)


## The usable thing under a viewport pixel, if any is in reach. Tries a few rays around
## the point so small switches are easy to hit with a thumb. Usable things (tap layer) may
## sit a little inside solid ones (a machine's handle in its collision box), so a solid
## only hides them if it's clearly in front.
func pick(vp_pos: Vector2, ignore: Pickup = null) -> Object:
	var cam := player.camera
	var skip: Array[RID] = [player.get_rid()]
	if ignore:
		skip.append(ignore.get_rid())
		var tap := ignore.get_node_or_null("Tap") as Area3D
		if tap:
			skip.append(tap.get_rid())
	var space := player.get_world_3d().direct_space_state
	for off in [Vector2.ZERO, Vector2(TAP_SLOP, 0), Vector2(-TAP_SLOP, 0), Vector2(0, TAP_SLOP), Vector2(0, -TAP_SLOP)]:
		var from := cam.project_ray_origin(vp_pos + off)
		var to := from + cam.project_ray_normal(vp_pos + off) * INTERACT_RANGE
		var q := PhysicsRayQueryParameters3D.create(from, to, 2, skip)
		q.collide_with_areas = true   # loose items are tapped through a slightly bigger area
		var hit := space.intersect_ray(q)
		if not hit:
			continue
		var solid := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, 1, skip))
		if solid and from.distance_to(solid.position) < from.distance_to(hit.position) - SOLID_SLACK:
			continue
		var c: Object = hit.collider
		if c is Area3D:
			c = _nearest_item(space, q, hit, from, to)
		if c.has_method("interact"):
			return c
	return null


## Loose items' tap volumes overlap where they stand close (a stocked shelf): of the items
## the ray passes within a few centimetres of each other, take the one it passes closest
## to the middle of.
func _nearest_item(space: PhysicsDirectSpaceState3D, q: PhysicsRayQueryParameters3D, first: Dictionary,
		from: Vector3, to: Vector3) -> Object:
	var dir := (to - from).normalized()
	var best: Object = (first.collider as Node).get_parent()
	var best_d := INF
	var depth: float = from.distance_to(first.position)
	var hit := first
	for i in 6:
		var owner_node := (hit.collider as Node).get_parent()
		if owner_node is Pickup:
			var c: Vector3 = (owner_node as Pickup).world_center()
			var d := (c - from - dir * (c - from).dot(dir)).length()
			if d < best_d:
				best_d = d
				best = owner_node
		var ex := q.exclude
		ex.append((hit.collider as CollisionObject3D).get_rid())
		q.exclude = ex
		hit = space.intersect_ray(q)
		if not hit or not (hit.collider is Area3D) or from.distance_to(hit.position) > depth + 0.5:
			break
	return best


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if menu.visible:
			menu.close()
		else:
			menu.open()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_GO_BACK_REQUEST:
			if menu and menu.visible:
				menu.close()
			elif menu:
				menu.open()
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED:
			if menu:
				controls.release_all()
				menu.open()
