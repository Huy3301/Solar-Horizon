class_name Footing
extends RefCounted
## Where the ship may come to rest. One set of rules for every way it gets there: landing, being called, loading a save,
## being brought home. The ground must be dry and cold, level enough under the three legs, with room for the hull and
## the wings, and with a place beside the door where somebody can stand.

## Feet of the landing gear, seen from the middle of the ship (tools/models/ship.py).
const LEGS: Array[Vector3] = [Vector3(0, 0, -4.2), Vector3(-2.97, 0, 3.6), Vector3(2.97, 0, 3.6)]
## Points under the hull and the wings: x, z, and how far the ground may stand up there over the plane of the feet.
const BELLY: Array[Vector3] = [Vector3(0, 0, 0.75), Vector3(0, -7.6, 0.8), Vector3(0, 6.4, 0.8),
		Vector3(-6.4, 5.0, 1.2), Vector3(6.4, 5.0, 1.2), Vector3(-2.6, -1.0, 0.8), Vector3(2.6, -1.0, 0.8)]
## Room it needs between rocks and buildings: x, z, radius.
const ROOM: Array[Vector3] = [Vector3(0, 0.5, 4.2), Vector3(0, -6.4, 1.9), Vector3(0, 4.4, 5.6),
		Vector3(-6.0, 5.1, 2.85), Vector3(6.0, 5.1, 2.85)]
const STEEP := 0.055                       ## no landing where 1 - cos(slope) is more than this: 19 degrees
const FLAT := 0.09                         ## radians: a place that leans less than this is taken without looking further
const LOOKS := 26                          ## so many places are looked at closely, at most
const SHORE := 0.6                         ## height over the sea that counts as dry
const HEAT := 9.0                          ## metres to keep away from lava
const DOOR := Vector2(5.4, 4.6)            ## where one stands after stepping out: to the side, and ahead
const LEDGE := 0.6                         ## stones and edges lower than this do not matter

class Stand:
	var at := Vector3.ZERO                 ## the middle of the ship when it stands there
	var up := Vector3.UP
	var ahead := Vector3.FORWARD
	var ground := Vector3.ZERO             ## the spot below
	var door := Vector3.INF                ## where to step out
	var lean := 0.0                        ## radians the ship will stand askew
	var why := ""                          ## what speaks against it, or nothing
	var pad := false
	var orbital := false
	var berth := ""

	func good() -> bool:
		return why == ""

	func basis() -> Basis:
		return Basis.looking_at(ahead, up)

	func move(xf: Transform3D) -> void:
		at = xf * at
		ground = xf * ground
		if door != Vector3.INF:
			door = xf * door
		up = xf.basis * up
		ahead = xf.basis * ahead

var world: World
var site: Site
var scatter: Scatter
var toward := Vector3.ZERO                 ## where one will want to look, or go, after stepping out

# ---------------------------------------------------------------- one place

## Looks closely at one place. The answer says where the ship would stand, and what is wrong with it.
## sure: rocks that are not known yet are looked up first. That takes a moment, so only where nobody is flying.
func look(p: Vector3, heading: Vector3, sure := false) -> Stand:
	var s := Stand.new()
	var up := world.up_at(p)
	var ahead := heading - up * heading.dot(up)
	ahead = ahead.normalized() if ahead.length() > 0.01 else world.north_at(p)
	var right := ahead.cross(up)
	s.ground = world.surface_point(p)
	s.ahead = ahead
	s.up = up
	s.at = s.ground + up * Ship.GEAR_HEIGHT
	if world.field == null:
		s.why = "No ground here"
		return s
	if p == Vector3.INF or absf(world.altitude(p)) > world.ref.radius:
		s.why = "No ground here"
		return s
	s.pad = on_pad(p)
	if world.field.gas and not _firm(p):
		s.why = "Nothing but clouds below"
		return s
	if sure and scatter:
		scatter.survey(p, 14.0, true)
	# ---- the legs carry it: their three feet decide how it stands
	var feet: Array[Vector3] = []
	for l in LEGS:
		var q := p + right * l.x - ahead * l.z
		var h := floor_height(q)
		if world.field.sea and h < SHORE:
			s.why = "No landing on water"
		feet.append(q + world.up_at(q) * (h - world.altitude(q)))
	var n := (feet[2] - feet[0]).cross(feet[1] - feet[0]).normalized()
	if n.dot(up) < 0.0:
		n = -n
	s.up = n
	s.ahead = (ahead - n * ahead.dot(n)).normalized()
	var line := p + up * (feet[0] - p).dot(n) / maxf(n.dot(up), 0.1)      # straight below, on the plane of the feet
	s.ground = line
	s.at = line + n * Ship.GEAR_HEIGHT
	s.lean = acos(clampf(n.dot(up), -1.0, 1.0))
	if s.why != "":
		return s
	if near_lava(p) < HEAT:
		s.why = "Too close to the lava"
		return s
	if 1.0 - n.dot(up) > STEEP:
		s.why = "Too steep"
		return s
	for b in BELLY:
		var q := p + right * b.x - ahead * b.y
		if (q + world.up_at(q) * (floor_height(q) - world.altitude(q)) - line).dot(n) > b.z:
			s.why = "Too uneven"
			return s
	# ---- and nothing may stand in the way
	var things := solids_near(p, 30.0)
	for r in ROOM:
		if _blocked(things, line + right * r.x - ahead * r.y, r.z, 4.6):
			s.why = "Something is in the way"
			return s
	s.door = way_out(line, right, ahead, things)
	if s.door == Vector3.INF:
		s.why = "No room to step out"
	return s

## Where somebody stands who has just left the ship: on its left, or on its right if that is the better side or the only
## one that is a place to be.
func way_out(line: Vector3, right: Vector3, ahead: Vector3, things: Array) -> Vector3:
	var first := right if toward.dot(right) > 0.2 else -right
	for side: Vector3 in [first, -first]:
		var q := line + side * DOOR.x + ahead * DOOR.y
		if _can_stand(q, things) and absf(world.altitude(q) - floor_height(q)) < 1.7:
			return world.surface_point(q)
	return Vector3.INF

## A place for a person: dry, cold, not too steep, nothing on it.
func can_stand(p: Vector3) -> bool:
	return world.field != null and _can_stand(p, solids_near(p, 12.0))

func _can_stand(p: Vector3, things: Array) -> bool:
	if world.field.sea and world.ground_height(p) < 0.2:
		return false
	if near_lava(p) < 1.5 or not _firm(p):
		return false
	return world.surface_normal(p, 1.0).dot(world.up_at(p)) > 0.74 and not _blocked(things, world.surface_point(p), 0.5, 1.9)

func _firm(p: Vector3) -> bool:
	if not world.field.gas:
		return true
	var d := world.dir_at(p)
	return world.field.firm(d[0], d[1], d[2])

## Over the datum: the ground, the sea, or the landing pad.
func floor_height(p: Vector3) -> float:
	var h := world.surface_height(p)
	if site and site.pad_height > 0.0:
		var l := site.transform.affine_inverse() * p - site.pad
		if Vector2(l.x, l.z).length() < 15.9:
			h = maxf(h, world.altitude(site.point("pad")) + site.pad_height)
	return h

## So near the middle of the pad that all of the ship stands on it.
func on_pad(p: Vector3) -> bool:
	return site != null and p.distance_to(site.point("pad")) < 9.0

## Metres to the edge of the lava, or a lot where there is none.
func near_lava(p: Vector3) -> float:
	if site == null or site.lava_radius <= 0.0:
		return 1e6
	var l := site.transform.affine_inverse() * p - site.lava
	return Vector2(l.x, l.z).length() - site.lava_radius

func solids_near(p: Vector3, r: float) -> Array:
	var out: Array = scatter.around(p, r) if scatter else []
	if site:
		out.append([site.transform, site.solids])
	return out

func _blocked(things: Array, p: Vector3, r: float, h: float) -> bool:
	for t: Array in things:
		var q := (t[0] as Transform3D).affine_inverse() * p
		if (t[1] as Colliders).resolve(q, r, h, LEDGE)["hit"]:
			return true
	return false

## The highest roof or rock around p, over the datum: whoever flies past must be above it.
func roof(p: Vector3, margin: float) -> float:
	var rock := scatter.roof(p, margin) if scatter else -INF
	if site == null:
		return rock
	var q := site.transform.affine_inverse() * p
	var top := -INF
	for s in site.solids.shapes:
		var d := s.xf.origin - q
		var r := margin + Vector2(s.half.x, s.half.z).length()
		if d.x * d.x + d.z * d.z < r * r and s.half.y > 0.6:
			top = maxf(top, s.xf.origin.y + s.half.y)
	return maxf(top + world.altitude(site.position), rock) if top > -INF else rock

# ---------------------------------------------------------------- the best place around

## The nearest good place, level if there is one, or null. keep_off: somebody stands there and wants that much room.
func find(from: Vector3, heading: Vector3, most := 520.0, keep_off := Vector3.INF, room := 0.0, sure := false) -> Stand:
	if world.field == null:
		return null
	var up := world.up_at(from)
	var f := heading - up * heading.dot(up)
	f = f.normalized() if f.length() > 0.01 else world.north_at(from)
	var side := f.cross(up)
	var later: Array = []
	var best: Stand
	var least := INF
	var looks := 0
	var i := 0
	while true:
		var r := 6.5 * sqrt(float(i)) if i < 30 else 35.6 * pow(1.055, i - 29)
		if r > most:
			break
		var a := i * 2.399963
		i += 1
		var p := from + (f * cos(a) + side * sin(a)) * r
		if keep_off != Vector3.INF and p.distance_to(keep_off) < room:
			continue
		var bad := _glance(p, f, side)
		if bad == INF:
			continue
		if bad < 0.012 and looks < LOOKS:
			looks += 1
			var s := look(p, f, sure)
			if s.good() and s.lean + r * 0.0005 < least:
				least = s.lean + r * 0.0005
				best = s
			if best and best.lean < FLAT:
				return best
		else:
			later.append([bad * 6.0 + r * 0.001, p])
		if best and r * 0.0005 > least:        # nothing further out can be better than what there is
			return best
	if best:
		return best
	later.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
	for k in mini(later.size(), LOOKS):
		var s := look(later[k][1], f, sure)
		if s.good():
			return s
	return null

## How uneven a place is, from four heights. INF: not worth a closer look.
func _glance(p: Vector3, f: Vector3, side: Vector3) -> float:
	var h := floor_height(p)
	if (world.field.sea and h < SHORE) or not _firm(p) or near_lava(p) < HEAT:
		return INF
	var a := (floor_height(p + f * 5.0) - floor_height(p - f * 5.0)) / 10.0
	var b := (floor_height(p + side * 5.0) - h) / 5.0
	var slope := 1.0 - 1.0 / sqrt(1.0 + a * a + b * b)
	return slope * 2.6 if slope < STEEP else INF
