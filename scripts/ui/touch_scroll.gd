class_name TouchScroll
extends Node
## Phone-friendly scrolling for a ScrollContainer: swipe up or down anywhere on
## it, even on cards, photos and buttons, and the list follows the finger and
## keeps gliding after you let go. A short tap still presses buttons, but a
## swipe never does. Works with the mouse too (drag with the left button).

## How far (pixels) a finger must move before it counts as a swipe, not a tap.
const SWIPE_START := 14.0
## How quickly a fling slows down (higher = stops sooner).
const FRICTION := 5.0
const MIN_SPEED := 30.0

var scroll: ScrollContainer
var _down := false
var _dragging := false
var _start := Vector2.ZERO
var _last := Vector2.ZERO
var _start_scroll := 0.0
var _pos := 0.0          # scroll position as a float, so slow glides stay smooth
var _velocity := 0.0     # pixels per second, for the glide after letting go
var _last_time := 0


static func attach(sc: ScrollContainer) -> TouchScroll:
	var t := TouchScroll.new()
	t.name = "TouchScroll"
	t.scroll = sc
	# Godot's own touch drag only works when the swipe starts in a gap; this
	# node handles every swipe instead, so switch the built-in one off.
	sc.scroll_deadzone = 100000
	sc.add_child(t, false, Node.INTERNAL_MODE_FRONT)
	return t


func _ready() -> void:
	set_process(false)


func _input(event: InputEvent) -> void:
	if not is_instance_valid(scroll) or not scroll.is_visible_in_tree():
		return
	var pos: Vector2
	var pressed: bool
	if event is InputEventScreenTouch:
		if event.index != 0:
			return
		pos = event.position
		pressed = event.pressed
		_press_or_release(pressed, pos)
	elif event is InputEventScreenDrag:
		if event.index != 0:
			return
		_move(event.position)
	elif event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION:
		if event.button_index != MOUSE_BUTTON_LEFT:
			if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
				_stop_glide()
			return
		_press_or_release(event.pressed, event.position)
	elif event is InputEventMouseMotion and event.device != InputEvent.DEVICE_ID_EMULATION:
		if event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_move(event.position)


func _press_or_release(pressed: bool, pos: Vector2) -> void:
	if pressed:
		if not _over_scroll(pos):
			return
		_stop_glide()
		_down = true
		_dragging = false
		_start = pos
		_last = pos
		_start_scroll = scroll.scroll_vertical
		_pos = _start_scroll
		_last_time = Time.get_ticks_usec()
		_velocity = 0.0
	elif _down:
		_down = false
		if _dragging:
			_dragging = false
			# The finger was swiping: this release must not press a button.
			get_viewport().set_input_as_handled()
			if absf(_velocity) > MIN_SPEED:
				set_process(true)


func _move(pos: Vector2) -> void:
	if not _down:
		return
	if not _dragging:
		if absf(pos.y - _start.y) < SWIPE_START:
			return
		_dragging = true
		_cancel_button_press()
	var now := Time.get_ticks_usec()
	var dt := maxf((now - _last_time) / 1000000.0, 0.001)
	var dy := pos.y - _last.y
	# Smooth the speed a little so a shaky finger still flings nicely.
	_velocity = lerpf(_velocity, -dy / dt, 0.6)
	_last = pos
	_last_time = now
	_set_scroll(_start_scroll - (pos.y - _start.y))
	get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	_velocity = lerpf(_velocity, 0.0, clampf(FRICTION * delta, 0.0, 1.0))
	if absf(_velocity) < MIN_SPEED or _down:
		_stop_glide()
		return
	var before := scroll.scroll_vertical
	_set_scroll(_pos + _velocity * delta)
	if scroll.scroll_vertical == before and absf(_velocity * delta) >= 1.0:
		_stop_glide()  # reached the top or the bottom


## Stops a glide in progress (used by the ▲ / ▼ buttons).
func stop() -> void:
	_stop_glide()
	_down = false
	_dragging = false


func _set_scroll(value: float) -> void:
	var bar := scroll.get_v_scroll_bar()
	var max_scroll := maxf(0.0, bar.max_value - bar.page)
	_pos = clampf(value, 0.0, max_scroll)
	scroll.scroll_vertical = int(round(_pos))


func _stop_glide() -> void:
	_velocity = 0.0
	set_process(false)


func _over_scroll(pos: Vector2) -> bool:
	if not scroll.get_global_rect().has_point(pos):
		return false
	# Ignore touches while a pop-up covers the list (unless the list is in it).
	for o in Game.overlays:
		if is_instance_valid(o) and o.is_inside_tree() and not o.is_ancestor_of(scroll):
			return false
	return true


## A button under the finger saw the touch begin; let it go without pressing it.
func _cancel_button_press() -> void:
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = Vector2(-10000, -10000)
	release.global_position = release.position
	release.device = InputEvent.DEVICE_ID_EMULATION
	get_viewport().push_input(release)
