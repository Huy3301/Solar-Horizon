class_name Controls
extends RefCounted
## What the player wants this frame, wherever it came from: touch, gamepad, keyboard or a test script.

var steer := Vector2.ZERO          ## x right, y up (flight: turn / climb; on foot: strafe / walk)
var look := Vector2.ZERO           ## radians dragged this frame
var throttle := -1.0               ## 0..1 held thrust, -1 lets scripted flight retain its setting
var boost := false                 ## boost in flight, sprint on foot
var jump := false                  ## held: jump, then jetpack
var use := false                   ## held: mining beam
var _taps: Dictionary = {}

func tap(action: String) -> void:
	_taps[action] = true

## True once per press.
func take(action: String) -> bool:
	return _taps.erase(action)

## The player does something.
func busy() -> bool:
	return steer.length() > 0.08 or look.length() > 0.0004 or throttle >= 0.0 or boost or jump or use or not _taps.is_empty()

func end_frame() -> void:
	look = Vector2.ZERO
	throttle = -1.0
	_taps.clear()

func clear() -> void:
	steer = Vector2.ZERO
	boost = false
	jump = false
	use = false
	end_frame()

## Keyboard and gamepad: on the desk, on Chromebooks, and next to a phone.
func poll_devices(flying: bool, dt: float) -> void:
	var s := Vector2(
		Input.get_axis("sh_left", "sh_right"), Input.get_axis("sh_down", "sh_up"))
	if s.length() > 0.05:
		steer = s.limit_length(1.0)
	var l := Vector2(Input.get_axis("sh_look_left", "sh_look_right"), Input.get_axis("sh_look_down", "sh_look_up"))
	if l.length() > 0.08:
		look += Vector2(l.x, l.y) * l.length() * 2.6 * dt
	boost = boost or Input.is_action_pressed("sh_boost")
	jump = jump or Input.is_action_pressed("sh_jump")
	use = use or Input.is_action_pressed("sh_use")
	if flying:
		var forward := maxf(Input.get_action_strength("sh_throttle_up"), float(boost))
		throttle = forward * (1.0 - Input.get_action_strength("sh_throttle_down"))
	for a: String in ["interact", "scan", "map", "menu", "land", "drive", "jump", "look_ahead"]:
		if Input.is_action_just_pressed("sh_" + a):
			tap(a)

static func register_actions() -> void:
	var keys := {
		"sh_left": [KEY_A, KEY_LEFT, [JOY_AXIS_LEFT_X, -1.0]], "sh_right": [KEY_D, KEY_RIGHT, [JOY_AXIS_LEFT_X, 1.0]],
		"sh_up": [KEY_W, KEY_UP, [JOY_AXIS_LEFT_Y, -1.0]], "sh_down": [KEY_S, KEY_DOWN, [JOY_AXIS_LEFT_Y, 1.0]],
		"sh_look_left": [KEY_J, [JOY_AXIS_RIGHT_X, -1.0]], "sh_look_right": [KEY_L, [JOY_AXIS_RIGHT_X, 1.0]],
		"sh_look_up": [KEY_I, [JOY_AXIS_RIGHT_Y, -1.0]], "sh_look_down": [KEY_K, [JOY_AXIS_RIGHT_Y, 1.0]],
		"sh_boost": [KEY_SHIFT, JOY_BUTTON_LEFT_STICK, JOY_BUTTON_LEFT_SHOULDER], "sh_jump": [KEY_SPACE, JOY_BUTTON_A],
		"sh_use": [KEY_F, [JOY_AXIS_TRIGGER_RIGHT, 1.0]], "sh_interact": [KEY_E, JOY_BUTTON_X], "sh_scan": [KEY_C, JOY_BUTTON_Y],
		"sh_map": [KEY_M, JOY_BUTTON_BACK], "sh_menu": [KEY_ESCAPE, JOY_BUTTON_START], "sh_land": [KEY_G, JOY_BUTTON_B], "sh_drive": [KEY_T, JOY_BUTTON_DPAD_UP],
		"sh_look_ahead": [KEY_H, JOY_BUTTON_RIGHT_STICK],
		"sh_throttle_up": [KEY_R, [JOY_AXIS_TRIGGER_RIGHT, 1.0]], "sh_throttle_down": [KEY_V, [JOY_AXIS_TRIGGER_LEFT, 1.0]]}
	for a: String in keys:
		if InputMap.has_action(a):
			continue
		InputMap.add_action(a, 0.2)
		for k: Variant in keys[a]:
			var e: InputEvent
			if k is Array:
				var m := InputEventJoypadMotion.new()
				m.axis = k[0]
				m.axis_value = k[1]
				e = m
			elif int(k) < 32 and int(k) >= 0:
				var b := InputEventJoypadButton.new()
				b.button_index = int(k)
				e = b
			else:
				var q := InputEventKey.new()
				q.physical_keycode = int(k)
				e = q
			InputMap.action_add_event(a, e)
