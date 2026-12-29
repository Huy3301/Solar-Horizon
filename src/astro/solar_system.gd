class_name SolarSystem
extends RefCounted
## The real solar system at 1:50 scale, sizes and distances alike.
##
## Planets follow JPL's approximate Keplerian elements, the Moon a short lunar theory, the big
## satellites their published mean motions, and every world spins about its IAU pole. All
## positions are doubles in metres of game space, in an inertial ecliptic frame:
## +X vernal equinox, +Y ecliptic north, -Z ecliptic y.

const SCALE := 50.0
const KM := 1000.0 / SCALE            ## game metres per real kilometre
const AU_KM := 149597870.7
const EPOCH_JD := 2469305.056          ## 16 August 2048: the day the Signal is heard
const OBLIQUITY := 23.4392911
## Free-spinning worlds turn faster than life so that dawn and dusk happen while you play.
const SPIN_SPEEDUP := 40.0
const SPIN_SPEEDUP_GAS := 8.0          ## the giants are quick enough: their days last ten to seventeen hours

class Body:
	var id: String
	var name: String
	var radius: float            ## game metres
	var gravity: float
	var lon0: float              ## longitude that lies on the body frame's +Z axis
	var relief: float
	var parent: String
	var gas: bool
	var oblate: float
	var locked: bool
	var ring: Vector2
	var pos: PackedFloat64Array  ## inertial, sun-centred
	var pole: PackedFloat64Array
	var frame: PackedFloat64Array ## body-fixed axes in inertial coordinates
	var spin_rate: float         ## rad/s of game time
	var spin0: float             ## rotation angle of longitude 0 at session start (radians)
	var spin: float

var bodies: Dictionary = {}
var order: PackedStringArray = []
var time := 0.0

func _init() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/bodies.json"))
	for id: String in data:
		var d: Dictionary = data[id]
		var b := Body.new()
		b.id = id
		b.name = d["name"]
		b.radius = float(d["radius_km"]) * KM
		b.gravity = d["gravity"]
		b.lon0 = d.get("lon0", 0.0)
		b.relief = d.get("relief", 1.0)
		b.parent = d.get("parent", "")
		b.gas = d.get("gas", false)
		b.oblate = d.get("oblate", 0.0)
		b.locked = d.get("locked", false) or d.has("locked_to")
		var r: Array = d.get("ring_km", [0, 0])
		b.ring = Vector2(r[0], r[1]) * KM
		var pole: Array = d.get("pole", [270.0, 66.56])
		b.pole = equatorial_to_game(_radec(pole[0], pole[1]))
		bodies[id] = b
		order.append(id)
	_place(data, EPOCH_JD)
	advance(0.0)

func get_body(id: String) -> Body:
	return bodies[id]

static func _radec(ra: float, de: float) -> PackedFloat64Array:
	var a := deg_to_rad(ra)
	var d := deg_to_rad(de)
	return D3.v(cos(d) * cos(a), cos(d) * sin(a), sin(d))

static func equatorial_to_game(q: PackedFloat64Array) -> PackedFloat64Array:
	var e := deg_to_rad(OBLIQUITY)
	var ye := cos(e) * q[1] + sin(e) * q[2]
	var ze := -sin(e) * q[1] + cos(e) * q[2]
	return D3.v(q[0], ze, -ye)

static func _heliocentric(el: Array, rates: Array, jd: float) -> PackedFloat64Array:
	var t := (jd - 2451545.0) / 36525.0
	var a: float = el[0] + rates[0] * t
	var ec: float = el[1] + rates[1] * t
	var inc := deg_to_rad(el[2] + rates[2] * t)
	var l: float = el[3] + rates[3] * t
	var wp: float = el[4] + rates[4] * t
	var om: float = el[5] + rates[5] * t
	var w := deg_to_rad(wp - om)
	var m := deg_to_rad(fposmod(l - wp + 180.0, 360.0) - 180.0)
	om = deg_to_rad(om)
	var e := m + ec * sin(m)
	for i in 8:
		e -= (e - ec * sin(e) - m) / (1.0 - ec * cos(e))
	var x := a * (cos(e) - ec)
	var y := a * sqrt(1.0 - ec * ec) * sin(e)
	var cw := cos(w); var sw := sin(w)
	var co := cos(om); var so := sin(om)
	var ci := cos(inc); var si := sin(inc)
	var px := (cw * co - sw * so * ci) * x + (-sw * co - cw * so * ci) * y
	var py := (cw * so + sw * co * ci) * x + (-sw * so + cw * co * ci) * y
	var pz := (sw * si) * x + (cw * si) * y
	return D3.mul(D3.v(px, pz, -py), AU_KM * KM)

static func _moon(jd: float) -> PackedFloat64Array:
	var d := jd - 2451545.0
	var l := 218.316 + 13.176396 * d
	var m := deg_to_rad(134.963 + 13.064993 * d)
	var f := deg_to_rad(93.272 + 13.229350 * d)
	var lo := deg_to_rad(l + 6.289 * sin(m))
	var la := deg_to_rad(5.128 * sin(f))
	var r := (385001.0 - 20905.0 * cos(m)) * KM
	return D3.v(r * cos(la) * cos(lo), r * sin(la), -r * cos(la) * sin(lo))

func _place(data: Dictionary, jd: float) -> void:
	bodies["sun"].pos = D3.v(0, 0, 0)
	for id in order:
		var d: Dictionary = data[id]
		var b: Body = bodies[id]
		if d.has("elements"):
			b.pos = _heliocentric(d["elements"], d["rates"], jd)
		elif d.has("lunar_theory"):
			b.pos = D3.add(bodies[b.parent].pos, _moon(jd))
		elif d.has("moon_orbit"):
			var o: Dictionary = d["moon_orbit"]
			var ref := D3.v(1, 0, 0)
			ref = D3.normalized(D3.sub(ref, D3.mul(b.pole, D3.dot(ref, b.pole))))
			var side := D3.cross(b.pole, ref)
			var l := deg_to_rad(fposmod(float(o["l0"]) + float(o["n"]) * (jd - float(o["epoch_jd"])), 360.0))
			var a := float(o["a_km"]) * KM
			b.pos = D3.add(bodies[b.parent].pos, D3.add(D3.mul(ref, a * cos(l)), D3.mul(side, a * sin(l))))
	for id in order:
		var d: Dictionary = data[id]
		var b: Body = bodies[id]
		var node := D3.normalized(equatorial_to_game(_radec(float(d.get("pole", [270.0, 0.0])[0]) + 90.0, 0.0)))
		if b.locked:
			# longitude 0 faces the partner body, as for every tidally locked moon
			var partner: Body = bodies[d.get("locked_to", b.parent)]
			var to := D3.normalized(D3.sub(partner.pos, b.pos))
			to = D3.normalized(D3.sub(to, D3.mul(b.pole, D3.dot(to, b.pole))))
			b.spin0 = atan2(D3.dot(to, D3.cross(b.pole, node)), D3.dot(to, node))
			b.spin_rate = 0.0
		elif d.has("w"):
			b.spin0 = deg_to_rad(fposmod(float(d["w"][0]) + float(d["w"][1]) * (jd - 2451545.0), 360.0))
			b.spin_rate = deg_to_rad(float(d["w"][1])) / 86400.0 * (SPIN_SPEEDUP_GAS if b.gas else SPIN_SPEEDUP)
		b.spin = b.spin0
	bodies["sun"].spin0 = 0.0

func _node(b: Body) -> PackedFloat64Array:
	# ascending node of the body's equator on Earth's equator
	var north := equatorial_to_game(D3.v(0, 0, 1))
	var n := D3.cross(north, b.pole)
	if D3.length(n) < 1e-6:
		n = equatorial_to_game(D3.v(0, 1, 0))
	return D3.normalized(n)

func advance(dt: float) -> void:
	time += dt
	for id in order:
		var b: Body = bodies[id]
		if b.spin_rate == 0.0 and b.frame.size() == 9:
			continue
		b.spin = fposmod(b.spin0 + b.spin_rate * time, TAU)
		b.frame = frame_at(b, b.spin)

func frame_at(b: Body, spin: float) -> PackedFloat64Array:
	var node := _node(b)
	var y := D3.cross(b.pole, node)
	var a := spin + deg_to_rad(b.lon0)
	var z := D3.add(D3.mul(node, cos(a)), D3.mul(y, sin(a)))
	return D3.frame(D3.cross(b.pole, z), b.pole, z)

## Unit vector in body-fixed coordinates.
static func dir_from_lonlat(b: Body, lon: float, lat: float) -> PackedFloat64Array:
	var lo := deg_to_rad(lon - b.lon0)
	var la := deg_to_rad(lat)
	return D3.v(cos(la) * sin(lo), sin(la), cos(la) * cos(lo))

## (longitude east, latitude) in degrees.
static func lonlat_from_dir(b: Body, d: PackedFloat64Array) -> Vector2:
	var lon := rad_to_deg(atan2(d[0], d[2])) + b.lon0
	return Vector2(fposmod(lon + 180.0, 360.0) - 180.0, rad_to_deg(asin(clampf(d[1], -1.0, 1.0))))

## Direction to the sun in the body's own frame.
func sun_dir_body(b: Body) -> PackedFloat64Array:
	return D3.xform_inv(b.frame, D3.normalized(D3.mul(b.pos, -1.0)))

func sun_elevation(b: Body, lon: float, lat: float) -> float:
	return rad_to_deg(asin(clampf(D3.dot(sun_dir_body(b), dir_from_lonlat(b, lon, lat)), -1.0, 1.0)))

## Turns a free-spinning world so the sun stands at hour_angle degrees at a longitude
## (-90 = sunrise, 0 = noon, +90 = sunset).
func set_local_time(b: Body, lon: float, hour_angle: float) -> void:
	if b.spin_rate == 0.0:
		return
	var s := sun_dir_body(b)
	var sun_lon := rad_to_deg(atan2(s[0], s[2])) + b.lon0
	# the sun must sit at longitude lon - hour_angle
	var delta := deg_to_rad(sun_lon - (lon - hour_angle))
	b.spin0 = fposmod(b.spin0 + delta, TAU)
	b.spin = fposmod(b.spin0 + b.spin_rate * time, TAU)
	b.frame = frame_at(b, b.spin)

func distance(a: String, b: String) -> float:
	return D3.length(D3.sub(bodies[a].pos, bodies[b].pos))
