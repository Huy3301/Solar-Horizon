class_name Touchdown
extends RefCounted
## Brings the ship down the way a lander does. At every moment there is one speed that is right for the distance that is
## left, and the ship is pushed towards it with a force it could really have. So nothing ever jumps: it brakes with its
## nose up, leans into the turn, sinks through the last metres ever slower, and meets the ground at walking pace.
## The spot is not fixed: the stick moves it. Over ground that will not do the ship waits.

const SINK := 1.25                     ## m/s at which the feet meet the ground
const GATE := 14.0                     ## as high as this over the spot it waits if the spot is not good
const NEAR := 1.15                     ## the last metres: this share of the distance is flown in a second
const FALL := 0.92                     ## the same for the height
const FALL_BRAKE := 25.0               ## m/s2 that catch the fall
const CLIMB := 75.0                    ## m/s, over a ridge
const FLARE := 1.5                     ## seconds before a ridge the fall has to be nearly over
const AHEAD := 5.5                     ## seconds: as far as that the ground is looked at
const LOOKS := 3                       ## places in every frame
const KEEP := 10                       ## so many of them are remembered
const ROUND := 12.0                    ## closer to the spot than that nothing stands or rises, or it would not be the spot
const TILT := 90.0                     ## a push of that many m/s2 to one side would lay the ship over by one radian
const COMMIT := 3.6                    ## lower than this nothing stops it any more

var ship: Ship
var world: World
var spot: Footing.Stand                ## where it goes
var height := 0.0                      ## of the feet over that spot
var away := 0.0                        ## distance to it, along the ground
var brake := 30.0                      ## m/s2
var sink := 0.0                        ## m/s, down
var allow := 0.0                       ## 0: waits at the gate, 1: comes down
var time := 0.0
var shifting := false                  ## the pilot is moving the spot

var _acc := Vector3.ZERO
var _spin := Vector3.ZERO
var _ridges: Array = []                # [place, the lowest height there that is safe, how fast to climb for it]
var _turn := 0
var _still := 0.0
var _look_in := 0.0
var _wish := Vector3.ZERO              # where the pilot has pushed the spot to
var _hands_off := false                # the controls have been let go of since the landing began
var _sure := false                     # every rock around the spot is known
var _start := 0.0

func _init(s: Ship, to: Footing.Stand) -> void:
	ship = s
	world = s.world
	spot = to
	_wish = to.ground
	var v := s.vel.length()
	brake = clampf(26.0 + v * 0.06, 26.0, 75.0)
	_start = v
	_measure()

func move(xf: Transform3D) -> void:
	spot.move(xf)
	_wish = xf * _wish
	_acc = xf.basis * _acc
	_spin = xf.basis * _spin
	for r: Array in _ridges:
		r[0] = xf * (r[0] as Vector3)

## How far from here a ship at this speed comes to rest without hurry.
static func reach(speed: float) -> float:
	return speed * speed / (2.0 * clampf(26.0 + speed * 0.06, 26.0, 75.0)) + 13.0

func _measure() -> void:
	height = world.altitude(ship.position) - world.altitude(spot.at)
	var a := world.up_at(ship.position).angle_to(world.up_at(spot.at))
	if a > 0.004:
		away = a * world.ref.radius
	else:                              # angles this small are lost in 32 bits
		var to := spot.at - ship.position
		var up := world.up_at(spot.at)
		away = (to - up * to.dot(up)).length()

## The speed that is right this far from where it must be zero, and how hard it falls off there.
static func pace(d: float, a: float, k: float, most: float) -> Vector2:
	var bend := a / (k * k)
	if d < bend:
		return Vector2(k * d, k * k * d) if k * d < most else Vector2(most, 0.0)
	var v := sqrt(2.0 * a * (d - bend * 0.5))
	return Vector2(v, a) if v < most else Vector2(most, 0.0)

## True when it stands.
func step(dt: float, c: Controls) -> bool:
	time += dt
	_pilot(dt, c)
	_measure()
	var up := world.up_at(ship.position)
	var to := spot.at - ship.position
	var n := to - up * to.dot(up)
	n = n.normalized() if n.length() > 0.02 else Vector3.ZERO
	# ---- along the ground
	var vz := ship.vel.dot(up)
	var vh := ship.vel - up * vz
	var climb := _climb(up, vh, n)
	var fear := clampf((climb - vz - 25.0) / 50.0, 0.0, 1.0) if climb > 0.0 else 0.0       # right in front of a slope
	# begun in the middle of a dive: what it takes to stop falling before the ground is there
	var room := world.altitude(ship.position) - world.barrier(ship.position) - Ship.GEAR_HEIGHT - 8.0
	var need := vz * vz / (2.0 * maxf(room, 3.0)) if vz < 0.0 and away > ROUND else 0.0
	var haste := maxf(fear, clampf((need - 32.0) / 40.0, 0.0, 1.0))
	var p := pace(away, brake, NEAR, maxf(165.0, _start))
	if climb > CLIMB * 0.8:                # a wall: slower, or it will not get over it
		p.x = minf(p.x, maxf(vh.length() * CLIMB * 0.8 / climb, 12.0))
	var gap := n * p.x - vh
	var push := gap * 2.2
	var closing := vh.dot(n)
	if closing > p.x * 0.5:
		push -= n * p.y * clampf(closing / maxf(p.x, 0.1), 0.0, 1.3)
	var faster := closing > vh.length() * 0.7 and closing < p.x        # speeding up is done gently
	push = push.limit_length(34.0 if faster and away > 60.0 else lerpf(brake * 1.35 + 8.0, 110.0, fear))
	# ---- up and down
	var level_ := rad_to_deg((-ship.basis.z - up * -ship.basis.z.dot(up)).angle_to(spot.ahead)) < 25.0 or away > 30.0
	var ready := spot.good() and _still > 0.3 and vh.length() < 7.0 and away < 16.0 and level_
	if height > COMMIT:
		allow = move_toward(allow, 1.0 if ready else 0.0, dt * (2.5 if ready else 3.0))
	else:
		allow = move_toward(allow, 1.0, dt * 4.0)
	var glide := GATE * smoothstep(0.6, 13.0, away) + 0.24 * maxf(away - 45.0, 0.0)
	var stay := minf(GATE, maxf(height, 6.0)) * (1.0 - allow)       # waits, but does not climb for that
	var goal := maxf(minf(glide, maxf(height, GATE)), stay)
	var e := height - goal
	var f := pace(absf(e), FALL_BRAKE, FALL, 175.0 if e > 0.0 else 30.0)
	var want := -signf(e) * f.x
	var lift := 0.0
	if e > 0.0 and vz < want * 0.5:        # what it takes to slow down on time
		lift += f.y * clampf(vz / minf(want, -0.1), 0.0, 1.3)
	want -= SINK * allow * (1.0 - smoothstep(0.8, 5.0, away))
	if climb > want:
		want = minf(climb, CLIMB)
		lift = 0.0
	lift = clampf(lift + (want - vz) * lerpf(2.8, 6.0, fear), -32.0, lerpf(40.0 if climb < 10.0 else 80.0, 170.0, fear))
	if need > 30.0:
		lift = maxf(lift, minf(need * 1.15, 170.0))
	_acc = _acc.lerp(push + up * lift, 1.0 - exp(-dt * lerpf(6.5, 20.0, haste)))
	ship.vel += _acc * dt
	ship.position += ship.vel * dt
	ship.carry(up)
	sink = -ship.vel.dot(up)
	_lean(dt, up, n)
	_measure()
	# never into the ground, whatever happens
	if (height > 0.05 or away > 1.5) and world.firm(ship.position):
		var under := world.altitude(ship.position) - ship.footing.floor_height(ship.position) - Ship.GEAR_HEIGHT - 0.02
		if under < 0.0 and not (away < 1.5 and spot.good()):
			ship.position -= up * under
			if ship.vel.dot(up) < 0.0:
				ship.vel -= up * ship.vel.dot(up)
	return allow > 0.6 and height < 0.03 and away < 1.5 and spot.good()

## The stick moves the spot over the ground.
func _pilot(dt: float, c: Controls) -> void:
	if spot.orbital:
		_still += dt
		_hands_off = true
		return
	_still += dt
	_look_in -= dt
	if c.steer.length() < 0.3 and c.throttle <= 0.5:
		_hands_off = true
	shifting = _hands_off and c.steer.length() > 0.2 and height > COMMIT + 1.0 and away < 260.0
	var up := world.up_at(spot.ground)
	if shifting:
		var f := -ship.basis.z
		f = (f - up * f.dot(up)).normalized()
		var push := (f * c.steer.y + f.cross(up) * c.steer.x) * (9.0 + clampf(height, 0.0, 160.0) * 0.32)
		_wish += push * dt
		_still = 0.0
		if _look_in <= 0.0:
			_look_in = 0.1
			spot = ship.footing.look(_wish, spot.ahead)
			_sure = false
	elif not spot.good() and _still > 0.35 and _look_in <= 0.0:
		_look_in = 1.0
		var other := ship.footing.find(spot.ground, spot.ahead, 160.0)
		if other:
			take(other)
	elif not _sure and _look_in <= 0.0 and height > COMMIT:
		_look_in = 0.25                 # by now it may be known what lies there
		_sure = ship.footing.scatter == null or ship.footing.scatter.survey(spot.ground, 14.0)
		var again := ship.footing.look(spot.ground, spot.ahead)
		if again.good():
			spot = again
		elif _sure or not spot.good():
			var other := ship.footing.find(spot.ground, spot.ahead, 120.0)
			if other:
				take(other)
			else:
				spot = again

func take(s: Footing.Stand) -> void:
	spot = s
	_wish = s.ground
	_sure = false

## How fast the ship must climb, or how slowly sink, to pass over everything that lies on its way. A few places are
## measured in every frame, never the same ones, and the worst of them are remembered until they are behind.
func _climb(up: Vector3, vh: Vector3, n: Vector3) -> float:
	if spot.orbital:
		return -1e9
	if away < ROUND or n == Vector3.ZERO:          # the place itself has been looked at more closely than that
		_ridges.clear()
		return -1e9
	var v := maxf(vh.length(), 6.0)
	var way := vh.normalized() if vh.length() > 6.0 else n
	for i in LOOKS:
		_turn += 1
		var u := fposmod(_turn * 0.618034, 1.0)
		var s := minf((0.15 + AHEAD * u * u) * v, away)
		var q := ship.position + way * s
		var left := maxf(away - s, 0.0)
		if left <= ROUND:
			continue
		var solid := world.firm(q) or left > 420.0                  # near a station there is nothing but mist below
		var h := maxf(world.surface_height(q) if solid else -1e9, ship.footing.roof(q, 9.0))
		if h > -1e8:
			_ridges.append([q, h + Ship.GEAR_HEIGHT + 3.0 + 13.0 * smoothstep(ROUND, 80.0, left), 0.0])
	var here := world.altitude(ship.position)
	var fast := -1e9
	var k := 0
	while k < _ridges.size():
		var r: Array = _ridges[k]
		var to: Vector3 = r[0] - ship.position
		var s := to.dot(way)
		if s < -3.0 or (to - up * to.dot(up) - way * s).length() > 25.0:       # behind, or no longer on the way
			_ridges.remove_at(k)
			continue
		var lack: float = r[1] - here                                             # what is still missing to that height
		r[2] = lack / maxf(s / v, 0.25 if lack > 0.0 else FLARE)                   # no dive at it that would end in a jolt
		fast = maxf(fast, r[2])
		k += 1
	if _ridges.size() > KEEP:
		_ridges.sort_custom(func(a: Array, b: Array) -> bool: return a[2] > b[2])
		_ridges.resize(KEEP)
	return fast

## Nose up when it brakes, into the curve when it turns, and level when the feet come near the ground.
func _lean(dt: float, up: Vector3, n: Vector3) -> void:
	var side := _acc - up * _acc.dot(up)
	var tilt := side / TILT
	var f := -ship.basis.z
	var flat := f - up * f.dot(up)
	flat = flat.normalized() if flat.length() > 0.02 else ship.basis.y
	var along := clampf(tilt.dot(flat), -0.30, 0.10)
	var across := tilt - flat * tilt.dot(flat)
	across = across.limit_length(0.55)
	var soft := smoothstep(0.8, 8.0, height)
	var top := (up + (flat * along + across) * soft).normalized()
	top = top.slerp(spot.up, 1.0 - smoothstep(0.0, 5.0, height)) if allow > 0.5 else top
	# from high up it dives, and the pilot sees where to
	var going := (ship.vel - up * ship.vel.dot(up)).length()
	var dive := clampf(-ship.vel.dot(up) / maxf(ship.vel.length(), 40.0), 0.0, 1.0) * smoothstep(60.0, 260.0, height)
	top = (top + flat * dive * lerpf(0.25, 0.7, smoothstep(10.0, 90.0, going))).normalized()
	# far away the nose shows the way, near the spot it turns to where it will point
	var way := n if n != Vector3.ZERO else flat
	var ahead := flat.slerp(way, 1.0) if flat.dot(way) > -0.98 else ship.basis.x
	var near := 1.0 - smoothstep(18.0, 90.0, away)
	if near > 0.0:
		ahead = ahead.slerp(spot.ahead, near).normalized() if ahead.dot(spot.ahead) > -0.98 else spot.ahead
	ahead = (ahead - top * ahead.dot(top)).normalized()
	var goal := Basis.looking_at(ahead, top)
	var q := (goal * ship.basis.inverse()).get_rotation_quaternion()
	var angle := q.get_angle()
	if angle > PI:
		angle -= TAU
	var want := q.get_axis() * angle * 3.0 if absf(angle) > 1e-4 else Vector3.ZERO
	_spin = _spin.lerp(want.limit_length(1.15), 1.0 - exp(-dt * 5.0))
	if _spin.length() > 1e-5:
		ship.rotate_basis(_spin.normalized(), _spin.length() * dt)

## What the pilot should know about the place.
func word() -> String:
	if spot.orbital:
		return OrbitalDock.title(spot.berth) + "  ·  Docking"
	if spot.why != "":
		return spot.why
	return "Landing pad" if spot.pad else "Clear ground"
