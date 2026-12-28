class_name Liftoff
extends RefCounted
## Takes the ship up: the lift engines run up while it still stands, it rises off its legs, and once it is clear of the
## ground and of what stands around, the main engines throw it forward and up. Whoever flies can take over at any time
## from then on.

const SPOOL := 0.85                    ## seconds until the feet leave the ground
const CLEAR := 11.0                    ## as high as this the main engines light
const RISE := 13.0                     ## m/s, straight up
const AWAY := 82.0                     ## m/s at which the pilot has the ship

var ship: Ship
var world: World
var from: Footing.Stand                ## where it stood
var time := 0.0
var burning := false                   ## the main engines
var burn := 0.0                        ## for so long
var clear := CLEAR                     ## as high as here
var climb := 0.30                      ## radians

var _acc := Vector3.ZERO
var _way := Vector3.FORWARD

func _init(s: Ship, stand: Footing.Stand) -> void:
	ship = s
	world = s.world
	from = stand
	_way = stand.ahead
	_look_ahead()

func move(xf: Transform3D) -> void:
	from.move(xf)
	_acc = xf.basis * _acc
	_way = xf.basis * _way

## Whatever stands or rises in front decides how high it goes before it leaves, and how steeply.
func _look_ahead() -> void:
	if world.field == null:
		return
	var base := world.altitude(from.ground)
	for i in range(1, 15):
		var d := 14.0 * i
		var p := from.ground + _way * d
		var roof := ship.footing.roof(p, 9.0) - base
		if roof > 0.0:
			clear = maxf(clear, minf(roof + 6.0 - maxf(d - 40.0, 0.0) * 0.12, 60.0))
	for i in range(1, 13):
		var d := 60.0 * i
		var rise := world.surface_height(from.ground + _way * d) - base
		climb = maxf(climb, minf(atan2(rise + 25.0 - clear, d), 0.75))

## True when the pilot has the ship.
func step(dt: float, c: Controls) -> bool:
	time += dt
	var up := world.up_at(ship.position)
	var high := world.altitude(ship.position) - world.altitude(from.at)
	if time < SPOOL:
		ship.vel = Vector3.ZERO
		return false
	var flat := (_way - up * _way.dot(up)).normalized()
	if not burning and high > clear:
		burning = true
		ship.ignite()
	if burning:
		burn += dt
	var vz := ship.vel.dot(up)
	var k := smoothstep(0.0, 1.1, burn)
	# ---- the push
	var start := smoothstep(0.0, 1.1, time - SPOOL)
	var want := Vector3.ZERO
	if burning:
		var dir := flat * cos(climb) + up * sin(climb)
		var v := ship.vel.length()
		want = (dir * maxf(v, 4.0) - ship.vel) * 1.8 * k + dir * lerpf(8.0, 42.0, k)
	else:
		want = up * clampf((RISE - vz) * 2.0, -10.0, 9.0) * start
	_acc = _acc.lerp(want, 1.0 - exp(-dt * 6.0))
	ship.vel += _acc * dt
	ship.position += ship.vel * dt
	ship.carry(up)
	# ---- the nose: level, a little up while it rises, then to where it goes
	var pitch := lerpf(0.035 * start, climb, smoothstep(0.0, 1.5, burn))
	var ahead := flat * cos(pitch) + up * sin(pitch)
	var goal := Basis.looking_at(ahead, up)
	var free := smoothstep(0.15, 2.5, high)              # on uneven ground it stands askew, and rights itself in the air
	ship.basis = ship.basis.slerp(from.basis().slerp(goal, free), 1.0 - exp(-dt * 6.0)).orthonormalized()
	if c.throttle >= 0.0 and burning:
		ship.throttle = c.throttle
	if burning and burn > 0.35 and c.steer.length() > 0.25:
		return true
	return burning and ship.vel.length() > AWAY and burn > 1.2
