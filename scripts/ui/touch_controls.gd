class_name TouchControls
extends Control
## Invisible touch controls.
## Left half: a move stick that appears where your thumb lands and stays there until you
## lift it (only a faint ring while held). Right half: swipe to look; a short tap is a tap
## on the world; a finger held still is a hold (grab), and lifting it again ends the hold
## with the finger's speed at that moment (a flick throws).
## A right-half touch that starts on something worked by hand (a lever, valve wheel or bolt;
## `claim` decides) becomes a gesture instead: its drags move that thing, not your view.
## A quick tap on the left half (no drag) is a left_tap (the watch). A right-half swipe
## that starts at the very top of the screen and runs down is an edge_swipe (pulling the
## gas mask off your face).

signal look(delta: Vector2)
signal tap(pos: Vector2)
signal hold(pos: Vector2)
signal hold_released(flick: Vector2)   # finger velocity at release, canvas units per second
signal left_tap(pos: Vector2)
signal gesture_move(pos: Vector2)
signal gesture_end(pos: Vector2, moved: bool)
signal edge_swipe

const STICK_RADIUS := 86.0     # screen units (1280x720 canvas)
const DEAD_ZONE := 0.12
const TAP_MAX_MOVE := 16.0
const TAP_MAX_TIME := 0.3
const HOLD_TIME := 0.33
const FLICK_WINDOW_MSEC := 90      # a finger that stopped this long before lifting didn't flick
const EDGE_TOP := 70.0             # a swipe starting this close to the top edge...
const EDGE_RUN := 150.0            # ...and running down this far is an edge_swipe

var move_vector := Vector2.ZERO   # x right, y forward, length <= 1
var blockers: Array[Control] = [] # touches that start on these are ignored (e.g. pause button)
var last_touch_msec := 0
var claim := Callable()           # (pos) -> bool: does a touch here start a gesture?
var enabled := true               # off while a full-screen panel (the pack) is up

var _move_index := -1
var _move_origin := Vector2.ZERO
var _move_pos := Vector2.ZERO
var _move_msec := 0
var _move_travel := 0.0
var _looks := {}   # touch index -> {start, pos, msec, travel, held, vel, last}
var _ring_alpha := 0.0
var _clock := 0.0   # game-time seconds; gesture timing runs on this, not the wall clock


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _input(event: InputEvent) -> void:
	if not enabled:
		return
	if event is InputEventScreenTouch:
		_touch(event)
	elif event is InputEventScreenDrag:
		_drag(event)


func _touch(e: InputEventScreenTouch) -> void:
	last_touch_msec = Time.get_ticks_msec()
	if e.pressed:
		for b in blockers:
			if b.is_visible_in_tree() and b.get_global_rect().has_point(e.position):
				return
		# Split on the screen itself, not this control's size (which can lag behind).
		var half := get_viewport().get_visible_rect().size.x * 0.5
		if e.position.x < half and _move_index == -1:
			_move_index = e.index
			_move_origin = e.position
			_move_pos = e.position
			_move_msec = _ms()
			_move_travel = 0.0
			move_vector = Vector2.ZERO
		else:
			var now := _ms()
			var gesture := claim.is_valid() and bool(claim.call(e.position))
			_looks[e.index] = {"start": e.position, "pos": e.position, "msec": now, "travel": 0.0,
				"held": false, "vel": Vector2.ZERO, "last": now, "gesture": gesture,
				"edge": not gesture and e.position.y < EDGE_TOP}
	else:
		if e.index == _move_index:
			_move_index = -1
			move_vector = Vector2.ZERO
			if _move_travel < TAP_MAX_MOVE and _ms() - _move_msec < TAP_MAX_TIME * 1000.0:
				left_tap.emit(e.position)
		elif _looks.has(e.index):
			var t: Dictionary = _looks[e.index]
			_looks.erase(e.index)
			var now := _ms()
			if t.gesture:
				gesture_end.emit(e.position, t.travel >= TAP_MAX_MOVE or now - int(t.msec) >= TAP_MAX_TIME * 1000.0)
			elif t.held:
				hold_released.emit(t.vel if now - int(t.last) < FLICK_WINDOW_MSEC else Vector2.ZERO)
			elif t.travel < TAP_MAX_MOVE and now - int(t.msec) < TAP_MAX_TIME * 1000.0:
				tap.emit(e.position)
	queue_redraw()


func _drag(e: InputEventScreenDrag) -> void:
	last_touch_msec = Time.get_ticks_msec()
	if e.index == _move_index:
		_move_pos = e.position
		_move_travel += e.relative.length()
		var off := (_move_pos - _move_origin).limit_length(STICK_RADIUS)  # stick stays put
		var v := off / STICK_RADIUS
		var l := v.length()
		v = Vector2.ZERO if l < DEAD_ZONE else v.normalized() * ((l - DEAD_ZONE) / (1.0 - DEAD_ZONE))
		move_vector = Vector2(v.x, -v.y)
		queue_redraw()
	elif _looks.has(e.index):
		var t: Dictionary = _looks[e.index]
		t.travel += e.relative.length()
		t.pos = e.position
		var now := _ms()
		var dt := maxf((now - int(t.last)) / 1000.0, 0.008)
		t.vel = (t.vel as Vector2).lerp(e.relative / dt, 0.6)
		t.last = now
		if t.gesture:
			gesture_move.emit(e.position)
		else:
			if t.edge and not t.held:
				var run: Vector2 = e.position - t.start
				if run.y > EDGE_RUN and absf(run.x) < run.y * 0.6:
					t.edge = false
					edge_swipe.emit()
			look.emit(e.relative)


func release_all() -> void:
	_move_index = -1
	move_vector = Vector2.ZERO
	for t: Dictionary in _looks.values():
		if t.held:
			hold_released.emit(Vector2.ZERO)
		if t.gesture:
			gesture_end.emit(t.pos, true)
	_looks.clear()
	queue_redraw()


func _ms() -> int:
	return int(_clock * 1000.0)


func _process(delta: float) -> void:
	_clock += delta
	var now := _ms()
	for t: Dictionary in _looks.values():
		if not t.held and not t.gesture and t.travel < TAP_MAX_MOVE and now - int(t.msec) >= HOLD_TIME * 1000.0:
			t.held = true
			hold.emit(t.pos)
	var target := 1.0 if _move_index != -1 else 0.0
	var a := move_toward(_ring_alpha, target, delta * (6.0 if target > 0.0 else 3.0))
	if a != _ring_alpha:
		_ring_alpha = a
		queue_redraw()


func _draw() -> void:
	if _ring_alpha <= 0.0:
		return
	var c := Color(0.85, 0.82, 0.74, 0.16 * _ring_alpha)
	draw_arc(_move_origin, STICK_RADIUS, 0.0, TAU, 48, c, 2.0, true)
	var knob := _move_origin + (_move_pos - _move_origin).limit_length(STICK_RADIUS)
	draw_circle(knob if _move_index != -1 else _move_origin, 18.0, Color(c, 0.12 * _ring_alpha))
