class_name CameraRig
extends Camera3D
## One camera for walking, flying and the moments in between.

enum Mode { FOOT, SHIP, ORBIT }

const CLOSE := 1.25                    ## with less room than this behind the player, the view is from inside the helmet
const SHOULDER := 0.62                 ## the eye is so far to the side of the astronaut, in metres
const WIDE := 1.0                      ## and so far if what the player is after is close by
const TURN := 2.6                      ## radians a second: from one view to the next it never turns faster than this
const ASIDE := 0.62                    ## radians: a parked ship is looked at from beside its tail, not from straight behind
const CLEAR := 11.0                    ## no way from one view to the other leads closer past the middle of the ship, in metres
const COCKPIT_YAW := 112.0 * PI / 180.0
const COCKPIT_DOWN := -48.0 * PI / 180.0
const COCKPIT_UP := 50.0 * PI / 180.0
const LOOK_AHEAD_RATE := 2.0
const FINE_ON_FOOT := 18.7             ## so far from the camera reaches the finer half of the shadow map, in metres

## A value that follows its goal without a jerk. Even when the goal leaps, it gets going as gently as it arrives.
class Soft:
	var x: float
	var v := 0.0

	func _init(at: float) -> void:
		x = at

	## It is 2 / rate seconds behind.
	func follow(goal: float, rate: float, dt: float) -> void:
		var d := x - goal
		var c := (v + d * rate) * dt
		var e := exp(-rate * dt)
		v = (v - c * rate) * e
		x = goal + (d + c) * e

	func put(at: float) -> void:
		x = at
		v = 0.0

var world: World
var ship: Ship
var hero: Astronaut
var mode := Mode.FOOT
var in_cockpit := false
var aim := Vector3.FORWARD             ## where the player looks (render space)
var dist := 4.1
var trauma := 0.0
var solids: Array = []
var subject := Vector3.INF             ## what the player is on the way to, or works on: never behind the astronaut
var orbit_speed := 0.12                ## for menus and endings
var orbit_dist := 24.0
var orbit_pitch := 0.16
var orbit_target := Vector3.ZERO

var _free := Vector2.ZERO              # looking around the ship
var _free_speed := Vector2.ZERO        # and how fast the view swings back from there
var _free_idle := 0.0
var _centering := false
var _look_idle := 0.0
var _q := Quaternion.IDENTITY
var _sway := Vector3.ZERO
var _from := Transform3D.IDENTITY
var _anchor := Vector3.ZERO            # what the camera follows was here; the old view travels along with it
var _turn := Quaternion.IDENTITY       # from the new view back to the old one, when the blend began
var _arc := 0.0                        # so far around the parked ship the camera goes in the meantime, in radians
var _arc_change := 0.0                 # how far the destination has turned since the change of view began
var _blend := 1.0
var _blend_len := 1.0
var _turning := false
var _fov := Soft.new(62.0)
var _warp_fov := Soft.new(0.0)
var _t := 0.0
var _orbit := 0.0
var _pivot := Vector3.ZERO
var _pull := 1.0
var _haste := 0.0                      # a wall is in the way: the camera comes closer, in a moment as fast as it can
var _beside := 0.0                     # the eye is so far to the right of the head, or to the left (less than 0)
var _reach := 4.1                      # distance to the player before anything gets in the way
var _back := Soft.new(17.5)            # behind the ship, above it, and how far the gaze is on the ship itself
var _high := Soft.new(4.4)
var _down := Soft.new(0.0)
var _side := Soft.new(0.0)             # so far round to the side the ship is looked at, in radians
var _boarded := 0.0                    # -1, 1: the player climbed in from the left or right and goes on looking from there
var _calm := 0.0                       # the view stays level, whatever the ship does
var _glance := Vector3.ZERO
var _lift := 0.0
var _fresh := true                     # the next picture is a new one: nothing to ease from
var _shoulder := SHOULDER              # over which one the player looks: right or left (less than 0)
var _over := 1.0
var _hidden := 0.0                     # for how long the subject has been out of sight
var _sharp := FINE_ON_FOOT

func _ready() -> void:
	near = 0.12
	far = 9.0e5
	keep_aspect = Camera3D.KEEP_HEIGHT
	fov = _fov.x

func on_rebased(xf: Transform3D) -> void:
	transform = xf * transform
	aim = xf.basis * aim
	_q = (xf.basis * Basis(_q)).get_rotation_quaternion()
	_from = xf * _from
	_anchor = xf * _anchor
	_pivot = xf * _pivot
	_glance = xf.basis * _glance
	orbit_target = xf * orbit_target

## Eases from wherever the camera is now into another mode.
func switch(m: Mode, seconds := 1.1) -> void:
	_from = transform
	_blend = 0.0 if seconds > 0.0 else 1.0
	_blend_len = maxf(seconds, 0.01)
	_boarded = 0.0
	if m == Mode.SHIP and mode == Mode.FOOT and seconds > 0.0:
		_boarded = 1.0 if (hero.position - ship.position).dot(ship.basis.x) > 0.0 else -1.0
		_side.put(ASIDE * _boarded)
	mode = m
	_anchor = _followed()
	_turning = true
	_fresh = true
	_reset_free_look()
	if m == Mode.SHIP:
		_q = ship.basis.get_rotation_quaternion()
	elif m == Mode.FOOT:
		_pivot = hero.position

func _followed() -> Vector3:
	return ship.position if mode == Mode.SHIP else hero.position if mode == Mode.FOOT else orbit_target

func snap() -> void:
	_blend = 1.0
	_fresh = true
	if mode == Mode.SHIP:
		_q = ship.basis.get_rotation_quaternion()
	elif mode == Mode.FOOT:
		_pivot = hero.position

func shake(a: float) -> void:
	if Settings.shake:
		trauma = clampf(trauma + a, 0.0, 1.0)

func forward() -> Vector3:
	return -basis.z

## The offset belongs to the ship, so it holds through a turn and into or out of Drive.
func _in_flight() -> bool:
	return mode == Mode.SHIP and ship.phase in [Ship.Phase.FLY, Ship.Phase.DRIVE]

func can_look_ahead() -> bool:
	return _in_flight() and _free.length_squared() > 0.0025

func look_ahead() -> void:
	if can_look_ahead():
		_centering = true

func _reset_free_look() -> void:
	_free = Vector2.ZERO
	_free_speed = Vector2.ZERO
	_free_idle = 0.0
	_centering = false

func update(dt: float, look: Vector2) -> void:
	_t += dt
	var l := look * Settings.look
	if Settings.invert_look:
		l.y = -l.y
	# Keep the overhead landing view for the landing footprint and the boarding animation.
	var inside := Settings.cockpit and _in_flight() and _blend >= 1.0
	if inside != in_cockpit:
		in_cockpit = inside
		ship.console.visible = inside
		set_cull_mask_value(Ship.EXTERIOR_LAYER, not inside)
		_reset_free_look()
		_fresh = true
	var goal: Transform3D
	var want_fov := 62.0
	match mode:
		Mode.FOOT:
			goal = _foot(dt, l)
			want_fov = 62.0 + clampf(hero.speed - 6.5, 0.0, 6.0) * 1.2 + (4.0 if hero.jetting else 0.0)
		Mode.SHIP:
			goal = _chase(dt, l)
			var k := clampf(ship.speed / 450.0, 0.0, 1.0)
			want_fov = 58.0 + 10.0 * k + (9.0 if ship.boost else 0.0)
			if ship.phase == Ship.Phase.TAKEOFF:
				want_fov = 58.0 + 8.0 * smoothstep(0.0, 1.2, ship.leaving.burn)
			elif ship.phase == Ship.Phase.LANDED:
				want_fov = 58.0
			if in_cockpit:
				want_fov = 71.0 + 5.0 * k + (4.0 if ship.boost else 0.0)
		_:
			goal = _turntable(dt)
			want_fov = 50.0
	_blend = minf(_blend + dt / _blend_len, 1.0)
	_from.origin += _followed() - _anchor
	_anchor = _followed()
	if _blend < 1.0:
		var k2 := smoothstep(0.0, 1.0, _blend)
		var q := goal.basis.get_rotation_quaternion()
		if _turning:                       # one way round, chosen once: the shortest can change sides on the way
			_turning = false
			_arc = _around_ship(_from.origin, goal.origin)
			_arc_change = 0.0
			_turn = q.inverse() * _from.basis.get_rotation_quaternion()
			_blend_len = maxf(_blend_len, 2.0 * acos(minf(absf(_turn.w), 1.0)) * 1.5 / TURN)      # half way it turns 1.5 times as fast
			_blend_len = maxf(_blend_len, absf(_arc) * 0.85)         # and around a ship it moves no faster than 35 metres a second
		goal = Transform3D(Basis(q * _turn.slerp(Quaternion.IDENTITY, k2)), _between(_from.origin, goal.origin, k2))
		goal.origin = _above_ground(goal.origin, 0.4)
	var drive := mode == Mode.SHIP and ship.phase == Ship.Phase.DRIVE
	var drive_speed := Warp.drive_intensity(ship.speed) if drive else 0.0
	# A short surge as the Drive catches, then widening that follows actual speed.
	var entry := 0.0
	if drive:
		var t := ship.drive_elapsed
		entry = smoothstep(0.0, 0.35, t) * (1.0 - smoothstep(0.4, 1.45, t))
	var free := ship.free_warp() if mode == Mode.SHIP else 0.0
	var spread := 4.0 + 23.0 * drive_speed + 9.0 * entry if drive else 21.0 * free
	_warp_fov.follow(spread, 5.0, dt)
	_fov.follow(want_fov, 6.0, dt)
	# phones are wide: keep the vertical angle modest so the sides do not stretch
	fov = (_fov.x + _warp_fov.x) * 0.88
	if Settings.shake and mode == Mode.SHIP:
		var tremor := smoothstep(0.0, 25.0, _warp_fov.x) * 0.004 + entry * 0.004
		var shiver := Vector3(sin(_t * 42.0), sin(_t * 35.0 + 0.7) * 0.65, sin(_t * 28.0) * 0.42)
		goal.basis *= Basis.from_euler(shiver * tremor)
	trauma = maxf(trauma - dt * 1.5, 0.0)
	if trauma > 0.001:
		var a := trauma * trauma
		goal.basis = goal.basis * Basis.from_euler(Vector3(sin(_t * 61.0) + sin(_t * 37.0 + 1.0), sin(_t * 53.0 + 2.0) + sin(_t * 29.0), sin(_t * 47.0 + 4.0)) * a * 0.022)
	transform = goal
	hero.step_aside(position.distance_to(hero.position + world.up_at(hero.position) * 1.5) < 1.0)
	# Keep the panel in view and derive the far plane from the actual near plane.
	# A flight-length far plane paired with the short cockpit near plane breaks the frustum.
	near = clampf(world.camera_alt * 0.0002, 0.12, 4.0) if mode == Mode.SHIP and not in_cockpit else 0.12
	far = minf(near * 8.0e6, 4.0e6)
	_focus_shadows(dt)

## From one view to the other the camera goes around a parked ship, never over it. The answer is how far, in radians, and
## 0 if the ship is not in between.
func _around_ship(a: Vector3, b: Vector3) -> float:
	if ship.phase != Ship.Phase.LANDED:
		return 0.0
	var up := world.up_at(ship.position)
	a -= ship.position
	b -= ship.position
	a -= up * a.dot(up)
	b -= up * b.dot(up)
	if minf(a.length(), b.length()) < 0.5 or Geometry3D.get_closest_point_to_segment(Vector3.ZERO, a, b).length() > CLEAR:
		return 0.0
	return a.signed_angle_to(b, up)

## Where the camera is on that way: straight on, or on a bow. From beside the hull, perhaps from under a wing, it leads
## outwards first, then around the ship, and up last; the other way about when the player steps out.
func _between(a: Vector3, b: Vector3, k: float) -> Vector3:
	if _arc == 0.0:
		return a.lerp(b, k)
	var up := world.up_at(ship.position)
	a -= ship.position
	b -= ship.position
	var start := a - up * a.dot(up)
	var flat := b - up * b.dot(up)
	var ra := start.length()
	var rb := flat.length()
	var opens := rb > ra
	var s := k if opens else 1.0 - k
	var out := 1.0 - (1.0 - s) * (1.0 - s)
	var turned := s * (1.0 + s) * 0.5
	var risen := s * s
	if not opens:
		out = 1.0 - out
		turned = 1.0 - turned
		risen = 1.0 - risen
	# Turning while stepping out moves the end of the path. Apply that turn as
	# the radius closes, so it cannot swing the distant ship view sideways.
	# Follow the change through +/- PI without switching sides mid-flight.
	_arc_change += angle_difference(_arc + _arc_change, start.signed_angle_to(flat, up))
	var direction := start.normalized().rotated(up, _arc * turned + _arc_change * out)
	return ship.position + direction * lerpf(ra, rb, out) + up * lerpf(a.dot(up), b.dot(up), risen)

## The finer half of the shadow map is for what the eye is on: the ground around the player's feet, or the ship and the
## shadow it throws. From some height on, or with a low sun, that falls too far away, and the ship has the half for itself.
func _focus_shadows(dt: float) -> void:
	var want := FINE_ON_FOOT
	if mode == Mode.SHIP:
		want = position.distance_to(ship.position) + 10.0
		var high := world.up_at(ship.position).dot(world.sun_dir)
		if high > 0.05:
			var spot := ship.position - world.sun_dir * (ship.ground / high)
			var depth := (spot - position).dot(forward()) + 9.0 + 3.0 / high        # a low sun draws it out
			want = maxf(want, depth * (1.0 - smoothstep(75.0, 110.0, depth)))
	elif mode == Mode.ORBIT:
		want = position.distance_to(orbit_target) + 12.0
	_sharp = lerpf(_sharp, clampf(want, FINE_ON_FOOT, 90.0), 1.0 - exp(-dt * 4.0))
	world.sun_light.directional_shadow_split_1 = _sharp / world.sun_light.directional_shadow_max_distance

## How far the view from behind the ship must rise to clear the ground. The camera comes along where the ship
## has been, so a ridge between the two is met in a moment: it starts to rise before that, and sinks back gently.
func _clearance(p: Vector3, up: Vector3, dt: float) -> float:
	var here := 0.0                          # needed now, and soon
	var soon := 0.0
	if world.field and ship.ground < 300.0:
		var way := ship.position - p
		way -= up * way.dot(up)
		# what the ship stands on is a floor for the view, too, even where it would be far below: a deck is thin
		var on := Vector3.INF if ship.phase == Ship.Phase.FLY else ship.position
		for i in 5:
			var q := p + way * (i / 5.0)
			soon = maxf(soon, (2.2 + world.barrier(q, on) - world.altitude(q)) * (1.0 - i / 5.0))
			if i == 0:
				here = soon
	_lift = maxf(here, lerpf(_lift, soon, 1.0 - exp(-dt * (12.0 if soon > _lift else 4.0))))
	return _lift

func _above_ground(p: Vector3, m: float) -> Vector3:
	if world.field == null or world.altitude(p) > 9000.0:
		return p
	var gap := world.altitude(p) - world.barrier(p)
	return p + world.up_at(p) * (m - gap) if gap < m else p

func _foot(dt: float, l: Vector2) -> Transform3D:
	var up := world.up_at(hero.position)
	aim = aim.rotated(up, -l.x)
	var right := aim.cross(up).normalized()
	var el := asin(clampf(aim.dot(up), -1.0, 1.0))
	var ne := clampf(el + l.y, -1.2, 1.15)
	aim = aim.rotated(right, ne - el).normalized()
	_look_idle = 0.0 if l.length() > 0.0005 else _look_idle + dt
	# drift behind the player's back while walking, so one thumb is enough
	if _look_idle > 1.0 and hero.speed > 1.5 and hero.aim == Vector3.INF:
		var flat := (aim - up * aim.dot(up)).normalized()
		var a := flat.signed_angle_to(hero.face, up)
		if absf(a) < 2.4:
			aim = aim.rotated(up, a * dt * 0.75 * clampf(_look_idle - 1.0, 0.0, 1.0))
		aim = aim.rotated(right, (-0.10 - asin(clampf(aim.dot(up), -1.0, 1.0))) * dt * 0.5)
	var d := hero.position - _pivot
	var v := d.dot(up)
	_pivot += (d - up * v) * (1.0 - exp(-dt * 16.0)) + up * v * (1.0 - exp(-dt * 9.0))
	if d.length() > 6.0:
		_pivot = hero.position
	var head := _pivot + up * 1.62
	var b := Basis.looking_at(aim, up)
	_reach = lerpf(_reach, dist * (0.72 if hero.aim != Vector3.INF else 1.0), 1.0 if _fresh else 1.0 - exp(-dt * 5.0))
	var want := _reach * (1.0 + 0.25 * clampf(-aim.dot(up), 0.0, 1.0))
	var back := -aim
	# keep out of hills and walls
	_step_over(dt, head, b)
	var side := b.x * (1.0 if _shoulder > 0.0 else -1.0)
	var room := maxf(_room(head, side, absf(_shoulder) + 0.3) - 0.3, 0.0)
	var origin := head + side * room
	_beside = lerpf(_beside, room if _shoulder > 0.0 else -room, 1.0 if _fresh else 1.0 - exp(-dt * 16.0))
	var free := want
	if world.field:
		var was := world.altitude(origin) - world.barrier(origin)
		for i in 6:
			var p := origin + back * want * (i + 1) / 6.0
			var gap := world.altitude(p) - world.barrier(p)
			if gap < 0.25:
				free = want / 6.0 * (i + clampf((was - 0.25) / maxf(was - gap, 0.01), 0.0, 1.0))
				break
			was = gap
	# walls and hills at once; a post, or the edge of a stone, only if it stays there
	free = minf(free, maxf(_room(origin, back, free + 0.25, true) - 0.25, 0.0))
	var clear := minf(free, maxf(_room(origin, back, free + 0.25) - 0.25, 0.0))
	_haste = move_toward(_haste, 1.0 if free < _pull - 0.05 else 0.0, dt * 10.0)
	if free < _pull:
		_pull = lerpf(_pull, free, 1.0 - exp(-dt * lerpf(4.0, 24.0, _haste)))
	if clear < _pull:
		_pull = lerpf(_pull, clear, 1.0 - exp(-dt * 3.0))
	elif free > _pull:
		_pull = lerpf(_pull, clear, 1.0 - exp(-dt * 5.0))
	_fresh = false
	origin = head + b.x * _beside
	var d2 := minf(_pull, want)
	# with a wall at the back, the astronaut would fill the whole screen
	var eyes := head + up * 0.08 + (aim - up * aim.dot(up)).normalized() * 0.12
	return Transform3D(b, _above_ground((origin + back * d2).lerp(eyes, smoothstep(CLOSE, 0.75, d2)), 0.25))

## The astronaut stands to the left of the middle, or to the right of it, wherever the thing in question is not.
func _step_over(dt: float, head: Vector3, b: Basis) -> void:
	var gone := false
	var wide := SHOULDER
	if subject != Vector3.INF:
		var l := (subject - head) * b                      # to the right, up, and back
		var far_off := l.length()
		if l.z < -0.5 and far_off < 600.0:
			wide = lerpf(WIDE, SHOULDER, smoothstep(7.0, 26.0, far_off))         # the closer it is, the more is hidden
			var here := beside(l, _over * wide, _reach)
			gone = here < 0.03 and beside(l, -_over * wide, _reach) > here + 0.03
	_hidden = _hidden + dt if gone else maxf(_hidden - dt * 2.0, 0.0)
	if _hidden > 0.35:
		_over = -_over
		_hidden = 0.0
	_shoulder = lerpf(_shoulder, _over * wide, 1.0 - exp(-dt * 3.2))

## More than 0 while the astronaut stands to the left of the middle, less if to the right.
func over() -> float:
	return _over

## How far beside the astronaut something appears, in radians, less than 0 if behind. The eye is this far to the right of
## the head and this far back; the thing is at l: right, up, back from the head.
static func beside(l: Vector3, right: float, back: float) -> float:
	return absf(atan2(l.x - right, back - l.z) - atan2(-right, back)) - atan2(0.41, back)

## Nothing solid stands that way for so many metres. A post does not count: one looks past it.
func free_way(from: Vector3, way: Vector3, far_enough: float) -> bool:
	return _room(from, way, far_enough, true) >= far_enough - 0.01

## Way to the first solid thing, or as far as asked.
func _room(from: Vector3, way: Vector3, far_enough: float, core := false) -> float:
	var free := far_enough
	for s: Array in solids:
		var inv: Transform3D = (s[0] as Transform3D).affine_inverse()
		free = minf(free, (s[1] as Colliders).ray(inv * from, inv.basis * way, free, core))
	return free

func _ship_look(dt: float, input: Vector2) -> void:
	if input.length_squared() > 1.0e-10:
		_free_idle = 0.0
		_centering = false
		_free_speed = Vector2.ZERO
		_free.x -= input.x
		_free.y += input.y
		if in_cockpit:
			_free.x = clampf(_free.x, -COCKPIT_YAW, COCKPIT_YAW)
			_free.y = clampf(_free.y, COCKPIT_DOWN, COCKPIT_UP)
		else:
			_free.x = wrapf(_free.x, -PI, PI)
			_free.y = clampf(_free.y, -1.1, 1.2)
		return
	_free_idle += dt
	# Pausing a look in flight never starts a return. Outside flight, the landing or pad
	# camera can ease back to its usual view after an idle glance.
	if not _centering and (_in_flight() or _free_idle < (6.0 if ship.phase == Ship.Phase.LANDED else 1.4)):
		_free_speed = Vector2.ZERO
		return
	var c := (_free_speed + _free * LOOK_AHEAD_RATE) * dt
	var e := exp(-dt * LOOK_AHEAD_RATE)
	_free_speed = (_free_speed - c * LOOK_AHEAD_RATE) * e
	_free = (_free + c) * e
	if _free.length_squared() < 1.0e-6:
		_free = Vector2.ZERO
		_free_speed = Vector2.ZERO
		_centering = false

func _chase(dt: float, l: Vector2) -> Transform3D:
	_ship_look(dt, l)
	if in_cockpit:
		var turn := Basis.from_euler(Vector3(_free.y, _free.x, 0), EULER_ORDER_YXZ)
		return ship.transform * Transform3D(turn, Ship.PILOT)
	var landed := ship.phase == Ship.Phase.LANDED
	var up := world.up_at(ship.position)
	# near the ground the view stays level while the ship leans and brakes: that is how one sees that it does
	var steady := landed or ship.phase == Ship.Phase.LANDING or ship.phase == Ship.Phase.TAKEOFF
	_calm = move_toward(_calm, 1.0 if steady else 0.0, 1.0 if _fresh else dt * 1.4)
	var goal := ship.basis.get_rotation_quaternion()
	if _calm > 0.0:
		var f := ship.forward()
		f -= up * f.dot(up)
		if f.length() > 0.1:
			goal = goal.slerp(Basis.looking_at(f.normalized(), up).get_rotation_quaternion(), smoothstep(0.0, 1.0, _calm))
	_q = _q.slerp(goal, 1.0 if _fresh else 1.0 - exp(-dt * lerpf(5.2, 2.6, _calm)))
	var b := Basis(_q)
	# once it stands the view drifts round to the side with the door
	var door := signf((ship.stand.door - ship.position).dot(ship.basis.x)) if landed and ship.stand and ship.stand.door != Vector3.INF else -1.0
	if not landed:
		_boarded = 0.0
	elif _boarded != 0.0:
		door = _boarded
	if _fresh:
		_side.put(ASIDE * door if landed else 0.0)
	else:
		_side.follow(ASIDE * door if landed else 0.0, 2.0 if landed else 4.0, dt)
	var look := b * Basis.from_euler(Vector3(_free.y, _free.x + _side.x, 0.0), EULER_ORDER_YXZ)
	var k := clampf(ship.speed / 500.0, 0.0, 1.0)
	var ease := 1.0 if _fresh else 1.0 - exp(-dt * 3.0)
	var back := lerpf(17.5, 21.0, k) + (3.5 if ship.boost else 0.0)
	var high := 4.4
	if ship.station and ship.phase in [Ship.Phase.FLY, Ship.Phase.DRIVE]:
		var approach := 1.0 - smoothstep(550.0, 1400.0, ship.position.distance_to(ship.station.position))
		back = lerpf(back, 28.0, approach)
		high = lerpf(high, 10.0, approach)
	var down := 0.0
	match ship.phase:
		Ship.Phase.LANDED:                     # beside the wing, so that the place is in the picture as well
			back = 18.5
			high = 4.2
			down = 0.85
		Ship.Phase.TAKEOFF:                    # low behind it: dust, fire, and then it is gone
			var burn := ship.leaving.burn
			back = lerpf(17.0, 15.0, smoothstep(0.0, 1.0, ship.leaving.time)) + 6.5 * smoothstep(0.0, 1.0, burn) - 2.0 * smoothstep(1.0, 2.6, burn)
			high = lerpf(2.6, 4.4, smoothstep(0.8, 2.4, burn))
			down = 0.85 * (1.0 - smoothstep(0.3, 2.0, burn))
		Ship.Phase.LANDING:                    # from above while the spot is far below, from behind the wheels at the end
			var h := maxf(ship.landing.height, 0.0)
			var far_ := smoothstep(5.0, 75.0, h)
			back = lerpf(16.0, 23.0, far_)
			high = lerpf(3.4, 10.5, far_)
			down = lerpf(0.9, 0.55, far_)
	if _fresh:
		_lift = 0.0
		_back.put(back)
		_high.put(high)
		_down.put(down)
	else:
		_back.follow(back, 6.0, dt)
		_high.follow(high, 6.0, dt)
		_down.follow(down, 6.0, dt)
	_fresh = false
	_sway = _sway.lerp(Vector3(-ship.steer.x * 1.6, ship.steer.y * -0.9, 0.0), 1.0 - exp(-dt * 2.6))
	var p := ship.position + look * (Vector3(0, _high.x, _back.x) + _sway)
	p += up * _clearance(p, up, dt)
	var ahead := ship.position + b * Vector3(-_sway.x * 0.8, 1.6, 0) - look.z * 26.0
	var on := ship.position + up * 1.0
	if ship.landing:                           # a glance at the place where it will stand
		var to := ship.landing.spot.ground - on
		_glance = _glance.lerp(to.limit_length(60.0) * 0.30, ease)
	else:
		_glance = _glance.lerp(Vector3.ZERO, ease)
	var target := ahead.lerp(on + _glance, _down.x)
	var d := (target - p).normalized()
	var u := look.y if absf(d.dot(look.y)) < 0.98 else up
	return Transform3D(Basis.looking_at(d, u), p)

func _turntable(dt: float) -> Transform3D:
	_orbit += dt * orbit_speed
	var up := world.up_at(orbit_target)
	var n := world.north_at(orbit_target)
	var e := n.cross(up)
	var h := n * cos(_orbit) + e * sin(_orbit)
	var p := orbit_target + (h * cos(orbit_pitch) + up * sin(orbit_pitch)) * orbit_dist
	p = _above_ground(p, 0.8)
	return Transform3D(Basis.looking_at(orbit_target - p, up), p)

func set_orbit(angle: float) -> void:
	_orbit = angle
