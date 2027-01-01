class_name MarkerLayer
extends Control
## What stands in the picture itself: the goal, arrows to what is out of sight, compass, flight path, and small notes.

const TAPE := 270.0                ## compass width
const TAPE_DEG := 110.0
const PLATE := Color(0.030, 0.045, 0.075, 0.62)
const PIN_RADIUS := 13.0
const PIN_TIP := Vector2(0, PIN_RADIUS + 6.0)
const GAZE := 190.0                ## so near to the middle of the picture, things say what they are

class Note:
	var pos: Vector3
	var text := ""
	var color := Color.WHITE
	var t := 0.0

## A mark and its place on the screen.
class Spot:
	var mark: Game.Mark
	var p := Vector2.ZERO
	var off := false                   ## the thing is out of sight, and the mark at the edge
	var d := Vector2.ZERO              ## the way to it from there
	var a := 1.0
	var room := Vector2(38, 37)        ## what it covers with its words, from the middle of it

var game: Game
var margins := Vector4(22, 16, 22, 16)
var opacity := 1.0
var covered: Array[Control] = []       ## panels that marks must not sit behind
var thumbs: Array[Rect2] = []          ## the same for arrows at the edge
var _t := 0.0
var _notes: Array[Note] = []
var _marks: Array[Game.Mark] = []
var _goal_at := Vector2.INF          # where the objective is drawn; lesser marks give way to it
var _spots: Array[Spot] = []          # of this picture
var _side := {}                       # which way round marks at the edge have moved aside
var _was := {}                        # the marks of the last picture
var _shift := {}                      # how far those that have leapt still are from their new place
var _seen := {}                       # how far they have come up, by key
var _gone: Array[Spot] = []           # those that are fading away, at their last place
var _route: Game.Mark
var _route_a := 0.0
var _estimate := ""
var _next_estimate := 0.0
var _compass_a := 0.0
var _sight_a := 0.0
var _name_a := 1.0                    # under way the read-out below says where to, and how far it is
var _word_a := 0.0                    # what the ship makes of the place below, as it was said last
var _word := ""
var _good := true
var drawn: Array[String] = []         ## kinds of marks in the last picture, and those at the edge with a >

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func note(pos: Vector3, text: String, color: Color) -> void:
	var n := Note.new()
	n.pos = pos
	n.text = text
	n.color = color
	_notes.append(n)

func on_rebased(xf: Transform3D) -> void:
	for n in _notes:
		n.pos = xf * n.pos
	for s: Spot in _was.values():
		s.mark.pos = xf * s.mark.pos

func tick(dt: float) -> void:
	_t += dt
	for n in _notes:
		n.t += dt
	_notes = _notes.filter(func(n: Note) -> bool: return n.t < 1.6)
	_marks = game.markers() if game.playing else ([] as Array[Game.Mark])
	_track_course(dt)
	_spots = spots() if opacity > 0.01 else ([] as Array[Spot])
	_come_and_go(dt)
	_glide(dt)
	var s := game.ship
	var pilot := game.playing and not game.on_foot
	var lands := pilot and s.phase == Ship.Phase.LANDING and s.landing
	_compass_a = move_toward(_compass_a, 1.0 if has_compass() else 0.0, dt * 4.0)
	_sight_a = move_toward(_sight_a, 1.0 if pilot and s.phase in [Ship.Phase.FLY, Ship.Phase.DRIVE] else 0.0, dt * 5.0)
	_name_a = move_toward(_name_a, 1.0 if s.phase != Ship.Phase.DRIVE else 0.0, dt * 8.0)
	if _word_a > 0.0 or _gone.is_empty():       # it stands where a mark may have been
		_word_a = move_toward(_word_a, smoothstep(3.0, 7.0, s.landing.height) if lands else 0.0, dt * 5.0)
	if lands:
		_word = s.landing.word()
		_good = s.landing.spot.good()
	queue_redraw()

func _fade(c: Color, a: float) -> Color:
	return Color(c.r, c.g, c.b, c.a * a)

func _text(p: Vector2, t: String, px: int, c: Color, f := "semi", centre := true) -> void:
	Look.write(self, p, t, px, c, f, 0.5 if centre else 0.0)

func _draw() -> void:
	if game == null or not game.playing or opacity <= 0.01:
		return
	if _compass_a > 0.0:
		_compass(opacity * _compass_a)
	if _route_a > 0.0 and _route:
		_guidance(opacity * _route_a)
	if _sight_a > 0.0:
		_sight(opacity * _sight_a)
	drawn.clear()
	for s in _gone:
		_mark(s, s.a)
	for i in range(_spots.size() - 1, -1, -1):
		_mark(_spots[i], _spots[i].a * _seen.get(_spots[i].mark.key, 1.0))
		drawn.append(_spots[i].mark.kind + (">" if _spots[i].off else ""))
	if _word_a > 0.01:
		_landing(opacity * _word_a)
	if game.on_foot and game.scanner.busy and game.scanner.target and game.site:
		_scan_box(game.site.transform * game.scanner.target.pos, game.scanner.target.radius)
	for n in _notes:
		if not game.cam.is_position_behind(n.pos):
			var p := game.cam.unproject_position(n.pos) - Vector2(0, 30.0 + 46.0 * (1.0 - pow(1.0 - minf(n.t / 1.6, 1.0), 2.0)))
			_text(p, n.text, 22, _fade(n.color.lerp(Look.INK, 0.35), clampf(1.6 - n.t, 0.0, 1.0) * opacity))

## Follow the course the pilot picked. On arrival, hand off to the next ring,
## mission objective or landing pad. Turning the camera never changes the steering cue.
func _destination() -> Game.Mark:
	if not game.playing or game.on_foot or game.ship.phase != Ship.Phase.FLY:
		return null
	var next: Game.Mark
	for m in _marks:
		if m.kind in ["body", "ring"]:
			return m
		if m.kind == "goal" and m.dist > 10.0:
			next = m
	if next:
		return next
	if game.near_site(Game.NEAR):
		var pad := game.course_mark(game.world.ref.id)
		if pad.dist > 30.0:
			return pad
	return null

func _track_course(dt: float) -> void:
	var next := _destination()
	if next == null:
		_route_a = move_toward(_route_a, 0.0, dt * 8.0)
		if _route_a <= 0.0:
			_route = null
		return
	if next.space and (_t >= _next_estimate or not _route or _route.key != next.key):
		# Use the Drive speed profile for distant worlds. Refresh at most once a second.
		_estimate = "Drive " + Db.eta_text(game.ship.drive_time(game.course))
		_next_estimate = _t + 1.0
	_route = next
	_route_a = move_toward(_route_a, 1.0, dt * 5.0)

func _approach(dist: float, direction: Vector3) -> String:
	var text := Db.distance_text(dist)
	var velocity := game.ship.flight_velocity()
	var closing := direction.dot(velocity)
	if closing > 5.0 and closing > 0.94 * velocity.length():
		var seconds := dist / closing
		text += "   ETA " + ("%.1f s" % maxf(0.1, seconds) if seconds < 10.0 else Db.eta_text(seconds))
	return text

func _guidance(a: float) -> void:
	var s := game.ship
	var target := _route.pos - (game.cam.position if _route.space else s.position)
	var direction := target.normalized()
	var local := s.basis.transposed() * direction
	var yaw := rad_to_deg(atan2(local.x, -local.z))
	var pitch := rad_to_deg(asin(clampf(local.y, -1.0, 1.0)))
	var turn := "On course"
	var arrow := Vector2.ZERO
	if absf(yaw) > maxf(5.0, absf(pitch)):
		turn = "%d° %s" % [roundi(absf(yaw)), "right" if yaw > 0.0 else "left"]
		arrow = Vector2.RIGHT if yaw > 0.0 else Vector2.LEFT
	elif absf(pitch) > 5.0:
		turn = "%d° %s" % [roundi(absf(pitch)), "up" if pitch > 0.0 else "down"]
		arrow = Vector2.UP if pitch > 0.0 else Vector2.DOWN
	var title := _route.text if _route.space else "Landing pad"
	if OrbitalDock.is_route(_route.key):
		title = _route.text
	elif _route.kind != "body":
		title = "Survey ring" if _route.kind == "ring" else "Objective"
	var readout := _estimate if _route.space else _approach(_route.dist, direction)
	var w := Look.width(title, 16) + 154.0 + Look.width(readout, 15, "num_s")
	var c := Vector2(size.x * 0.5, margins.y + 21.0 + 35.0 * _compass_a)
	var start := c - Vector2(w * 0.5, 0)
	draw_style_box(Look.box(_fade(PLATE, a), 16), Rect2(start - Vector2(0, 16), Vector2(w, 32)))
	var x := start + Vector2(15, 5)
	x.x += Look.write(self, x, title, 16, Color(Look.INK, a), "semi", 0.0, false) + 21.0
	if arrow == Vector2.ZERO:
		_diamond(x - Vector2(0, 5), 5.0, Color(Look.CYAN, a), true)
	else:
		var side := arrow.orthogonal()
		var tip := x - Vector2(0, 5) + arrow * 5.0
		draw_polyline(PackedVector2Array([tip - arrow * 7.0 + side * 5.0, tip, tip - arrow * 7.0 - side * 5.0]), Color(Look.ORANGE, a), 2.5, true)
	Look.write(self, x + Vector2(13, 0), turn, 15, Color(Look.INK, a), "medium", 0.0, false)
	Look.write(self, start + Vector2(w - 15.0, 5), readout, 15, Color(Look.CYAN, a), "num_s", 1.0, false)

# ---------------------------------------------------------------- compass

## Close to a world there is a compass. In space it would make no sense.
func has_compass() -> bool:
	return game.world.camera_alt <= game.world.ref.radius * 0.25

func _compass(all: float) -> void:
	var p := game.player_position()
	var w := game.world
	var up := w.up_at(p)
	var n := w.north_at(p)
	var e := n.cross(up)
	var f := game.cam.forward()
	f = (f - up * f.dot(up))
	if f.length() < 0.05:
		return
	var head := rad_to_deg(atan2(f.dot(e), f.dot(n)))
	var cx := size.x * 0.5
	var y := margins.y + 8.0
	var k := TAPE / TAPE_DEG
	for i in range(ceili((head - TAPE_DEG * 0.5) / 15.0), floori((head + TAPE_DEG * 0.5) / 15.0) + 1):
		var deg := i * 15
		var x := cx + (deg - head) * k
		var a := all * (1.0 - pow(absf(x - cx) / (TAPE * 0.5), 2.0))
		var m := posmod(deg, 360)
		if m % 90 == 0:
			_text(Vector2(x, y + 13.0), ["N", "E", "S", "W"][m / 90], 17, Color(Look.INK, a))
		elif m % 45 == 0:
			_text(Vector2(x, y + 12.0), ["NE", "SE", "SW", "NW"][m / 90], 13, Color(Look.INK, a * 0.7), "medium")
		else:
			draw_circle(Vector2(x, y + 7.0), 1.5, Color(Look.INK, a * 0.55), true, -1.0, true)
	for m in _marks:
		if m.kind not in ["goal", "ship", "ring", "offer", "body"] or (m.kind == "body" and _busy()):
			continue
		var d := m.pos - p
		var b := rad_to_deg(atan2(d.dot(e), d.dot(n)))
		var rel := wrapf(b - head, -180.0, 180.0)
		var x := cx + clampf(rel, -TAPE_DEG * 0.5, TAPE_DEG * 0.5) * k
		var a: float = all * (1.0 if absf(rel) < TAPE_DEG * 0.5 else 0.55) * _seen.get(m.key, 1.0)
		if m.kind in ["goal", "ring"]:
			_diamond(Vector2(x, y + 26.0), 5.5, _fade(m.color, a), true)
		else:
			draw_circle(Vector2(x, y + 26.0), 3.0, _fade(m.color, a * 0.85), true, -1.0, true)

func _diamond(c: Vector2, r: float, col: Color, fill: bool) -> void:
	var q := PackedVector2Array([c + Vector2(0, -r), c + Vector2(r, 0), c + Vector2(0, r), c + Vector2(-r, 0)])
	if fill:
		draw_colored_polygon(q, col)
	q.append(q[0])
	draw_polyline(q, col, 1.2 if fill else 2.0, true)          # with a soft edge

# ---------------------------------------------------------------- markers

## Moves a mark down from behind a panel.
func _clear(p: Vector2) -> Vector2:
	for c in covered:
		if c and c.visible and c.modulate.a > 0.3:
			var r := c.get_global_rect().grow(20.0)
			if r.has_point(p):
				p.y = r.end.y
	return p

## How clearly a mark at p is drawn. All others give way to the goal, with the figures that stand below them.
func strength(m: Game.Mark, p: Vector2) -> float:
	if m.kind == "goal":
		return 1.0
	var near := Vector2(p.x, clampf(_goal_at.y, p.y, p.y + 26.0)) if _goal_at.is_finite() else p
	return clampf(remap(near.distance_to(_goal_at), 24.0, 48.0, 0.0, 1.0), 0.0, 1.0)

## A mark for something out of sight that says its name.
func _named(m: Game.Mark) -> bool:
	return m.kind == "body" and game.ship.phase != Ship.Phase.DRIVE

## Taking off or landing the pilot has eyes for the ground only: the picture is free of marks, and the compass shows the way.
func _busy() -> bool:
	return not game.on_foot and game.ship.phase in [Ship.Phase.LANDING, Ship.Phase.TAKEOFF]

## Where everything goes, the most important first: the later ones make room.
func spots() -> Array[Spot]:
	var out: Array[Spot] = []
	_goal_at = Vector2.INF
	for m in _marks:
		var s := _spot(m)
		if s == null:
			continue
		if s.off:
			_make_room(s, out)
		if m.kind == "goal":
			_goal_at = s.p
		out.append(s)
	return out

func _spot(m: Game.Mark) -> Spot:
	var cam := game.cam
	var small := m.kind in ["item", "thing"]
	var offer := m.kind == "offer"             # nobody has to go there: never at the edge, never in the way
	if _busy():
		return null
	var s := Spot.new()
	s.mark = m
	s.a = opacity
	s.p = cam.unproject_position(m.pos)
	s.off = cam.is_position_behind(m.pos) or not _inner().has_point(s.p)
	if s.off:
		if small or offer or (_named(m) and (has_compass() or game.ship.phase != Ship.Phase.FLY)):
			return null                        # where a far world lies the compass says, and Drive finds it by itself
		var l := cam.to_local(m.pos)
		s.d = Vector2(l.x, maxf(l.z, 0.0) - l.y).normalized()        # what lies behind is found along the lower edge
		if s.d == Vector2.ZERO:
			s.d = Vector2.DOWN
		if _named(m):
			s.room = _pill_half(m) + Vector2(18, 10)
		s.p = _edge(s.d, s)
	elif small:
		var badge := s.p - PIN_TIP
		if _clear(badge) != badge:
			return null
	else:
		# The objective stays on the object, even as a radio message fades over it.
		if not (game.on_foot and m.kind == "goal"):
			s.p = _clear(s.p)
		s.a *= strength(m, s.p)
		if s.a < 0.02:
			return null
	return s

## The part of the screen where marks can stand on the thing itself.
func _inner() -> Rect2:
	var low := 56.0 if game.on_foot else 104.0
	return Rect2(Vector2(margins.x + 40.0, margins.y + 74.0), size - Vector2(margins.x + margins.z + 80.0, margins.y + margins.w + 74.0 + low))

## The place at the edge in this direction, clear of panels and thumbs.
func _edge(d: Vector2, s: Spot) -> Vector2:
	var inner := _inner()
	var h := inner.size * 0.5
	var k := 1.0 / maxf(sqrt(pow(d.x / h.x, 2.0) + pow(d.y / h.y, 2.0)), 1e-4)
	var p := _clear(inner.get_center() + d * k)
	for r in thumbs:
		if r.has_point(p):
			var right := r.position.x > size.x * 0.5
			var in_x := p.x - r.position.x if right else r.end.x - p.x
			if p.y - r.position.y < in_x:
				p.y = r.position.y
			else:
				p.x = r.position.x if right else r.end.x
	if _named(s.mark):
		p.x = clampf(p.x, margins.x + s.room.x, size.x - margins.z - s.room.x)
	return p

## Two things out of sight can lie the same way. Then the lesser mark moves along the edge until both can be read. It stays
## on its side of the other one unless the way to the opposite side is much shorter, or it would hop to and fro.
func _make_room(s: Spot, others: Array[Spot]) -> void:
	var key := s.mark.key
	if not _in_the_way(s.p, s, others):
		_side.erase(key)
		return
	var to := [_slip(s, others, 1.0), _slip(s, others, -1.0)]
	var far := [s.p.distance_to(to[0]), s.p.distance_to(to[1])]
	var side: int = _side.get(key, 0 if far[0] <= far[1] else 1)
	if far[side] > far[1 - side] * 2.0 + 40.0:
		side = 1 - side
	_side[key] = side
	if is_finite(far[side]):
		s.p = to[side]

## The first free place that way round; INF if there is none within a quarter of the edge.
func _slip(s: Spot, others: Array[Spot], way: float) -> Vector2:
	const STEP := 0.06
	for i in range(1, 28):
		if _in_the_way(_edge(s.d.rotated(way * i * STEP), s), s, others):
			continue
		var near := (i - 1) * STEP                 # still too close here, and far enough there
		var far := i * STEP
		for k in 5:
			var mid := (near + far) * 0.5
			if _in_the_way(_edge(s.d.rotated(way * mid), s), s, others):
				near = mid
			else:
				far = mid
		return _edge(s.d.rotated(way * far), s)
	return Vector2.INF

func _in_the_way(p: Vector2, s: Spot, others: Array[Spot]) -> bool:
	for o in others:
		if o.mark.key != "" and absf(p.x - o.p.x) < s.room.x + o.room.x and absf(p.y - o.p.y) < s.room.y + o.room.y:
			return true
	return false

## New marks come up softly, and those that are no longer needed fade where they were. One that belongs to something else
## all of a sudden fades here and comes up there.
func _come_and_go(dt: float) -> void:
	var eye := game.cam.position
	var now := {}
	for s in _spots:
		var key := s.mark.key
		if key == "":
			continue
		var old: Spot = _was.get(key)
		if old and (old.mark.pos - eye).angle_to(s.mark.pos - eye) > 0.07:
			_leave(old)
			_was.erase(key)
			old = null
		now[key] = move_toward(_seen.get(key, 0.0) if old else 0.0, 1.0, dt * 6.0)
	for key: String in _was:
		if not now.has(key):
			_leave(_was[key])
	_seen = now
	for s in _gone:
		s.a -= dt * 8.0
	_gone = _gone.filter(func(s: Spot) -> bool: return s.a > 0.0)

func _leave(s: Spot) -> void:
	s.a *= _seen.get(s.mark.key, 1.0)
	_gone.append(s)

## A mark that leaps, say to the other side of the thumb, slides there, so that the eye can follow.
func _glide(dt: float) -> void:
	var now := {}
	var shift := {}
	for s in _spots:
		if s.mark.key == "":
			continue
		var by: Vector2 = _shift.get(s.mark.key, Vector2.ZERO)
		var old: Spot = _was.get(s.mark.key)
		if not s.off and s.mark.kind == "goal" and game.on_foot:
			by = Vector2.ZERO
		elif old and (s.off != old.off or (s.off and s.p.distance_to(old.p) > 40.0)):
			by += old.p - s.p
		by *= exp(-dt * 14.0)
		if by.length() > 1.0:
			shift[s.mark.key] = by
		now[s.mark.key] = s
	_was = now
	_shift = shift

func _mark(s: Spot, a: float) -> void:
	var m := s.mark
	var p: Vector2 = s.p + _shift.get(m.key, Vector2.ZERO)
	var off := s.off
	if off:
		if _named(m):
			_pill(m, p, s.d, a)
			return
		var o := s.d.orthogonal()
		var tip := PackedVector2Array([p + s.d * 19.0 + o * 7.0, p + s.d * 26.0, p + s.d * 19.0 - o * 7.0])
		draw_polyline(tip, Color(0.0, 0.012, 0.03, 0.3 * a), 6.0, true)
		draw_polyline(tip, _fade(m.color, a), 2.6, true)
	var over := off and p.y > size.y * 0.6         # near the lower edge the words go above the mark
	var gaze := clampf(remap(p.distance_to(size * 0.5), GAZE, GAZE + 50.0, 1.0, 0.0), 0.0, 1.0)
	match m.kind:
		"goal", "ring":
			var pulse := fmod(_t * 0.6, 1.0)
			var near := smoothstep(6.0, 16.0, m.dist)
			draw_texture_rect(Look.shape("shade"), Rect2(p - Vector2(30, 30), Vector2(60, 60)), false, Color(1, 1, 1, a * 0.55))     # it can be read over lava
			if not off:
				_diamond(p, 11.0 + 15.0 * pulse, _fade(m.color, a * pow(1.0 - pulse, 1.5) * 0.7 * near), false)
			_diamond(p, 9.0, _fade(m.color, a * lerpf(0.55, 1.0, near)), true)
			if m.dist > 9.0 and (off or m.kind != "ring"):
				_text(p + Vector2(0, -21 if over else 31), Db.distance_text(m.dist), 16, Color(Look.INK, a), "num_s")
		"offer":
			_badge(p, 14.0, "compass" if m.key == "waystone" else ("radar-2" if m.text == "Signal" else "flag-3"), m.color, a)
			if gaze > 0.0:
				_text(p + Vector2(0, 33), m.text, 15, Color(Look.INK, a * gaze))
				_text(p + Vector2(0, 50), Db.distance_text(m.dist), 14, _fade(Look.DIM, a * gaze), "num")
		"ship":
			_badge(p, 14.0, "rocket", Look.INK, a)
			if m.dist > 40.0:
				_text(p + Vector2(0, -21 if over else 32), Db.distance_text(m.dist), 14, _fade(Look.DIM, a), "num_s")
		"item":
			var fade := a * clampf(remap(m.dist, 120.0, 400.0, 1.0, 0.5), 0.5, 1.0)
			var badge := p - PIN_TIP
			_pin(badge, fade)
			_text(badge + Vector2(0, 5), m.text, 14 if m.text.length() < 3 else 11, _fade(m.color, fade), "bold")
			if m.dist > 12.0 and gaze > 0.0:
				_text(badge + Vector2(0, -19), "%d m" % roundi(m.dist), 14, Color(Look.INK, fade * 0.9 * gaze), "num_s")
		"thing":
			if m.text == "":
				draw_circle(p, 3.5, _fade(m.color, a * 0.7), true, -1.0, true)
			else:
				var badge := p - PIN_TIP
				_pin(badge, a)
				_text(badge + Vector2(0, 6), "?", 17, _fade(m.color, a), "bold")
		"node":
			var r := 14.0 + 2.5 * sin(_t * 6.0)
			draw_arc(p, r, 0, TAU, 48, Color(0.0, 0.012, 0.03, 0.25 * a), 6.0, true)
			draw_arc(p, r, 0, TAU, 48, _fade(m.color, a), 2.6, true)
			_text(p + Vector2(0, -24 if over else 34), "%d m" % roundi(m.dist), 15, Color(Look.INK, a), "num_s")
		"body":
			var r := 24.0
			for q in 4:
				var at := PI * 0.25 + PI * 0.5 * q
				draw_arc(p, r, at - 0.36, at + 0.36, 14, Color(0.0, 0.012, 0.03, 0.22 * a), 5.0, true)
				draw_arc(p, r, at - 0.36, at + 0.36, 14, _fade(m.color, a), 2.2, true)
			if _name_a > 0.0:
				var ty := -r - 24.0 if over else r + 21.0
				_text(p + Vector2(0, ty), m.text, 17, Color(Look.INK, a * _name_a))
				_text(p + Vector2(0, ty + 17.0), Db.distance_text(m.dist, m.space), 14, _fade(Look.DIM, a * _name_a), "num")

func _pill_half(m: Game.Mark) -> Vector2:
	return Vector2((Look.width(m.text, 17) + Look.width(Db.distance_text(m.dist, m.space), 15, "num") + 9.0) * 0.5 + 17.0, 17.0)

## Something out of sight: name, distance and direction in one line, readable in front of the ship, too.
func _pill(m: Game.Mark, p: Vector2, d: Vector2, a: float) -> void:
	var half := _pill_half(m)
	Look.pill(self, "glass", Rect2(p - half, half * 2.0), Color(1, 1, 1, a))
	Look.write(self, p + Vector2(-half.x + 17.0, 6.0), m.text, 17, Color(Look.INK, a), "semi", 0.0, false)
	Look.write(self, p + Vector2(half.x - 17.0, 5.5), Db.distance_text(m.dist, m.space), 15, _fade(Look.DIM, a), "num", 1.0, false)
	var rim := p + d * minf(half.x / maxf(absf(d.x), 1e-3), half.y / maxf(absf(d.y), 1e-3))
	var s := d.orthogonal()
	draw_polyline(PackedVector2Array([rim + d * 6.0 + s * 7.0, rim + d * 13.0, rim + d * 6.0 - s * 7.0]), _fade(m.color, a), 2.6, true)

## A small round plate with a picture on it.
func _badge(p: Vector2, r: float, icon: String, col: Color, a: float) -> void:
	Look.disc(self, "glass", p, r, Color(1, 1, 1, a))
	Look.draw_icon(self, icon, p, r * 1.25, _fade(col, a))

## A round badge with a point below it, so that it stands above the thing instead of on it.
func _pin(p: Vector2, a: float) -> void:
	var r := PIN_RADIUS
	draw_colored_polygon(PackedVector2Array([p + Vector2(-5, r - 1.5), p + Vector2(5, r - 1.5), p + PIN_TIP]), _fade(PLATE, a))
	draw_circle(p, r, _fade(PLATE, a), true, -1.0, true)

func _scan_box(pos: Vector3, radius: float) -> void:
	var cam := game.cam
	if cam.is_position_behind(pos):
		return
	var p := cam.unproject_position(pos)
	var r := clampf(radius / maxf(pos.distance_to(cam.position), 0.5) * size.y / (2.0 * tan(deg_to_rad(cam.fov * 0.5))), 34.0, 150.0) * lerpf(1.35, 1.0, minf(game.scanner.progress * 3.0, 1.0))
	draw_arc(p, r, 0, TAU, 72, Color(0.0, 0.012, 0.03, 0.25 * opacity), 6.0, true)
	draw_arc(p, r, 0, TAU, 72, Color(Look.INK, 0.30 * opacity), 2.0, true)
	draw_arc(p, r, -PI * 0.5, -PI * 0.5 + TAU * game.scanner.progress, 72, Color(Look.CYAN, opacity), 3.6, true)
	_text(p + Vector2(0, r + 26.0), "Analysing", 15, Color(Look.INK, opacity))

# ---------------------------------------------------------------- coming down

## What the ship makes of the place below.
func _landing(a: float) -> void:
	var p := Vector2(size.x * 0.5, size.y - margins.w - (72.0 if _good else 92.0))
	var w := Look.width(_word, 16)
	Look.draw_icon(self, "circle-check" if _good else "alert-triangle", p + Vector2(-w * 0.5 - 4.0, -5.5), 19.0, Color(Look.CYAN if _good else Look.RED, a))
	_text(p + Vector2(10.0, 0), _word, 16, Color(Look.INK, a))
	if not _good:
		_text(p + Vector2(0, 21.0), "Move it with the left thumb", 14, _fade(Look.DIM, a), "medium")

# ---------------------------------------------------------------- flight

## Where the nose points.
func _sight(a: float) -> void:
	var s := game.ship
	var ahead := s.position + s.forward() * 700.0
	if game.cam.is_position_behind(ahead):
		return
	var p := game.cam.unproject_position(ahead)
	a *= 0.9
	for pass_: Array in [[Color(0.0, 0.012, 0.03, 0.25 * a), 5.0], [Color(Look.INK, a), 1.8]]:
		draw_arc(p, 9.0, 0, TAU, 36, pass_[0], pass_[1], true)
		draw_line(p + Vector2(-24, 0), p + Vector2(-14, 0), pass_[0], pass_[1], true)
		draw_line(p + Vector2(14, 0), p + Vector2(24, 0), pass_[0], pass_[1], true)
	if s.steer.length() > 0.05:
		var q := p + Vector2(s.steer.x, -s.steer.y) * 44.0
		draw_line(p + (q - p).normalized() * 11.0, q, Color(Look.CYAN, a * 0.8), 2.0, true)
		draw_circle(q, 3.5, Color(Look.CYAN, a), true, -1.0, true)
