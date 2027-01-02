class_name DustFront
extends RefCounted
## A train of fronts fixed to Mars, carried across the terrain by the saved solar clock.
## Positive distance is behind the leading edge. The shelter of a ridge is local.

const SPEED := 28.0
const SPACING := 5600.0
const TAIL := 1700.0
var active := false
var distance := 0.0
var wind := Vector3.FORWARD
var across := 0.0
var projection := 1.0
var strength := 0.0
var shelter := 0.0
var intensity := 0.0
var _origin := PackedFloat64Array()
var _side := PackedFloat64Array()
var _axis := PackedFloat64Array()

func offset(w: World, at: Vector3) -> float:
	return wrapf(w.sol.time * SPEED - D3.dot(_axis, w.to_body(at)), -SPACING * 0.5, SPACING * 0.5)

static func density(metres: float) -> float:
	return smoothstep(-70.0, 220.0, metres) * (1.0 - smoothstep(720.0, TAIL, metres))

## Sample the slope to the upwind horizon, discounting the first metre of relief.
func cover(w: World, at: Vector3, height: float) -> float:
	var slope := 0.0
	for reach: float in [16.0, 48.0, 112.0]:
		var rise := w.surface_height(at - wind * reach) - height
		slope = maxf(slope, (rise - 1.0) / reach)
	return smoothstep(0.045, 0.23, slope)

func update(w: World, eye: Vector3, over: float) -> void:
	active = false
	intensity = 0.0
	strength = 0.0
	shelter = 0.0
	if w.ref.id != "mars" or not w.field or over >= 2400.0:
		return
	if _axis.is_empty():
		var site := Db.site("mars")
		_origin = SolarSystem.dir_from_lonlat(w.ref, site.lon, site.lat)
		_axis = D3.xform(D3.tangent_frame(_origin), D3.v(-0.6, 0, -0.8))
		_side = D3.cross(_origin, _axis)
	var tangent := w.body_dir_to_render(w.ref, _axis).slide(w.up_at(eye))
	projection = tangent.length()
	if projection < 0.25:
		return
	active = true
	wind = tangent / projection
	distance = offset(w, eye)
	# Whole noise repeats around the wind axis keep the texture continuous at the date line.
	var bp := w.to_body(eye)
	var angle := atan2(D3.dot(bp, _side), D3.dot(bp, _origin))
	across = fposmod(angle / TAU * roundf(TAU * w.ref.radius / 1600.0), 1.0)
	strength = smoothstep(0.25, 0.55, projection)
	var local := density(distance) * strength * (1.0 - smoothstep(65.0, 380.0, over))
	if local > 0.0:
		shelter = cover(w, eye, w.camera_alt)
		intensity = local * (1.0 - 0.82 * shelter)

## A countdown assumes the observer stays here. Show distance during flight instead.
func report(speed := 0.0) -> String:
	if not active or strength < 0.5:
		return ""
	if distance >= -SPEED * 30.0 and distance < 0.0:
		if speed > 4.0:
			return "Dust front   ·   %s upwind" % Db.distance_text(-distance / projection)
		return "Dust front in %d s" % ceili(-distance / SPEED)
	if distance >= 0.0 and distance < TAIL:
		var where := "Sheltered" if shelter > 0.6 else "Dust front"
		if speed > 4.0:
			return where
		return "%s   ·   Clears in %d s" % [where, ceili((TAIL - distance) / SPEED)]
	return ""
