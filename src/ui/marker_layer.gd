class_name MarkerLayer
extends Control
## Objective markers, off-screen arrows, compass, flight reticle and small world-space notes.

const TAPE := 300.0                ## compass width
const TAPE_DEG := 110.0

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
var _plate := StyleBoxFlat.new()
var drawn: Array[String] = []         ## kinds of marks in the last picture, and those at the edge with a >

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_plate.set_corner_radius_all(16)
	_plate.set_border_width_all(2)

func note(pos: Vector3, text: String, color: Color) -> void:
	var n := Note.new()
	n.pos = pos
	n.text = text
	n.color = color
	_notes.append(n)

func on_rebased(xf: Transform3D) -> void:
	for n in _notes:
		n.pos = xf * n.pos

func tick(dt: float) -> void:
	_t += dt
	for n in _notes:
		n.t += dt
	_notes = _notes.filter(func(n: Note) -> bool: return n.t < 1.6)
	_marks = game.markers() if game.playing else ([] as Array[Game.Mark])
	_spots = spots() if opacity > 0.01 else ([] as Array[Spot])
	_glide(dt)
	queue_redraw()

func _fade(c: Color, a: float) -> Color:
	return Color(c.r, c.g, c.b, c.a * a)

func _text(p: Vector2, t: String, px: int, c: Color, f := "semi", centre := true) -> void:
	var fo := Look.font(f)
	var w := fo.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x if centre else 0.0
	var at := p - Vector2(w * 0.5, 0)
	draw_string_outline(fo, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 5, Color(0.0, 0.02, 0.05, 0.50 * c.a))
	draw_string(fo, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, px, c)

func _draw() -> void:
	if game == null or not game.playing or opacity <= 0.01:
		return
	_compass()
	if not game.on_foot:
		_reticle()
	drawn.clear()
	for i in range(_spots.size() - 1, -1, -1):
		_mark(_spots[i])
	if game.on_foot and game.scanner.busy and game.scanner.target and game.site:
		_scan_box(game.site.transform * game.scanner.target.pos, game.scanner.target.radius)
	for n in _notes:
		if not game.cam.is_position_behind(n.pos):
			var p := game.cam.unproject_position(n.pos) - Vector2(0, 30.0 + 46.0 * (1.0 - pow(1.0 - minf(n.t / 1.6, 1.0), 2.0)))
			_text(p, n.text, 24, _fade(n.color, clampf(1.6 - n.t, 0.0, 1.0) * opacity), "bold")

# ---------------------------------------------------------------- compass

func _compass() -> void:
	var p := game.player_position()
	var w := game.world
	if w.camera_alt > w.ref.radius * 0.25:
		return
	var up := w.up_at(p)
	var n := w.north_at(p)
	var e := n.cross(up)
	var f := game.cam.forward()
	f = (f - up * f.dot(up))
	if f.length() < 0.05:
		return
	var head := rad_to_deg(atan2(f.dot(e), f.dot(n)))
	var cx := size.x * 0.5
	var y := margins.y + 10.0
	var k := TAPE / TAPE_DEG
	var a0 := opacity
	for i in range(ceili((head - TAPE_DEG * 0.5) / 15.0), floori((head + TAPE_DEG * 0.5) / 15.0) + 1):
		var deg := i * 15
		var x := cx + (deg - head) * k
		var a := a0 * (1.0 - pow(absf(x - cx) / (TAPE * 0.5), 3.0))
		var m := posmod(deg, 360)
		if m % 45 == 0:
			_text(Vector2(x, y + 15.0), ["N", "NE", "E", "SE", "S", "SW", "W", "NW"][m / 45], 17 if m % 90 == 0 else 14, _fade(Look.INK if m % 90 == 0 else Look.DIM, a))
		else:
			draw_line(Vector2(x, y + 5.0), Vector2(x, y + 13.0), _fade(Look.INK, a * 0.5), 1.4)
	draw_colored_polygon(PackedVector2Array([Vector2(cx - 5, y - 6), Vector2(cx + 5, y - 6), Vector2(cx, y + 1)]), _fade(Look.INK, a0 * 0.9))
	for m in _marks:
		if m.kind not in ["goal", "ship", "ring"]:
			continue
		var d := m.pos - p
		var b := rad_to_deg(atan2(d.dot(e), d.dot(n)))
		var rel := wrapf(b - head, -180.0, 180.0)
		var x := cx + clampf(rel, -TAPE_DEG * 0.5, TAPE_DEG * 0.5) * k
		var a := a0 * (1.0 if absf(rel) < TAPE_DEG * 0.5 else 0.55)
		_diamond(Vector2(x, y + 27.0), 5.0, _fade(m.color, a), true)

func _diamond(c: Vector2, r: float, col: Color, fill: bool) -> void:
	var q := PackedVector2Array([c + Vector2(0, -r), c + Vector2(r, 0), c + Vector2(0, r), c + Vector2(-r, 0)])
	if fill:
		draw_colored_polygon(q, col)
	else:
		q.append(q[0])
		draw_polyline(q, col, 2.2, true)

# ---------------------------------------------------------------- markers

## Moves a mark down from behind a panel.
func _clear(p: Vector2) -> Vector2:
	for c in covered:
		if c and c.visible and c.modulate.a > 0.3:
			var r := c.get_global_rect().grow(20.0)
			if r.has_point(p):
				p.y = r.end.y
	return p

## How clearly a mark at p is drawn. All others give way to the goal.
func strength(m: Game.Mark, p: Vector2) -> float:
	if m.kind == "goal":
		return 1.0
	return clampf(remap(p.distance_to(_goal_at), 24.0, 48.0, 0.0, 1.0), 0.0, 1.0)

## A mark for something out of sight that says its name.
func _named(m: Game.Mark) -> bool:
	return m.kind == "offer" or (m.kind == "body" and game.ship.phase != Ship.Phase.DRIVE)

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
	var s := Spot.new()
	s.mark = m
	s.a = opacity
	s.p = cam.unproject_position(m.pos + game.world.up_at(m.pos) * 1.1 if small else m.pos)
	s.off = cam.is_position_behind(m.pos) or not _inner().has_point(s.p)
	if s.off:
		if small:
			return null
		var l := cam.to_local(m.pos)
		s.d = Vector2(l.x, maxf(l.z, 0.0) - l.y).normalized()        # what lies behind is found along the lower edge
		if s.d == Vector2.ZERO:
			s.d = Vector2.DOWN
		if _named(m):
			s.room = _pill_half(m) + Vector2(18, 10)
		s.p = _edge(s.d, s)
	elif small:
		s.p.y -= 24.0
		if _clear(s.p) != s.p:
			return null
	else:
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

## A mark that leaps, say to the other side of the thumb, slides there, so that the eye can follow.
func _glide(dt: float) -> void:
	var now := {}
	var shift := {}
	for s in _spots:
		if s.mark.key == "":
			continue
		var by: Vector2 = _shift.get(s.mark.key, Vector2.ZERO)
		var old: Spot = _was.get(s.mark.key)
		if old and (s.off != old.off or (s.off and s.p.distance_to(old.p) > 40.0)):
			by += old.p - s.p
		by *= exp(-dt * 14.0)
		if by.length() > 1.0:
			shift[s.mark.key] = by
		now[s.mark.key] = s
	_was = now
	_shift = shift

func _mark(s: Spot) -> void:
	var m := s.mark
	var p: Vector2 = s.p + _shift.get(m.key, Vector2.ZERO)
	var a := s.a
	var off := s.off
	if off:
		if _named(m):
			_pill(m, p, s.d, a)
			drawn.append(m.kind + ">")
			return
		var tip := p + s.d * 17.0
		var o := s.d.orthogonal()
		draw_colored_polygon(PackedVector2Array([tip, p + s.d * 6.0 + o * 8.0, p + s.d * 6.0 - o * 8.0]), _fade(m.color, a))
	drawn.append(m.kind + (">" if off else ""))
	var over := off and p.y > size.y * 0.6         # near the lower edge the words go above the mark
	match m.kind:
		"goal", "ring":
			var pulse := fmod(_t * 0.8, 1.0)
			var near := smoothstep(6.0, 16.0, m.dist)
			if not off:
				_diamond(p, 10.0 + 16.0 * pulse, _fade(m.color, a * (1.0 - pulse) * 0.7), false)
			_diamond(p, 9.0, _fade(m.color, a * lerpf(0.55, 1.0, near)), true)
			_diamond(p, 13.0, _fade(m.color, a * 0.8 * near), false)
			if m.dist > 9.0:
				_text(p + Vector2(0, -23 if over else 34), Db.distance_text(m.dist), 17, _fade(Look.INK, a))
		"offer":
			draw_arc(p, 10.0, 0, TAU, 32, _fade(m.color, a), 3.0, true)
			_text(p + Vector2(0, 29), m.text, 14, _fade(Look.INK, a))
			_text(p + Vector2(0, 45), Db.distance_text(m.dist), 14, _fade(Look.DIM, a), "medium")
		"ship":
			var tex := Look.icon("rocket")
			draw_circle(p, 13.0, _fade(Look.GLASS, a))
			draw_texture_rect(tex, Rect2(p - Vector2(9, 9), Vector2(18, 18)), false, _fade(m.color, a))
			if m.dist > 40.0:
				_text(p + Vector2(0, -19 if over else 30), Db.distance_text(m.dist), 14, _fade(Look.DIM, a))
		"item":
			var fade := a * clampf(remap(m.dist, 120.0, 400.0, 1.0, 0.45), 0.45, 1.0)
			_pin(p, 14.0, _fade(m.color, fade), fade)
			_text(p + Vector2(0, 5), m.text, 14 if m.text.length() < 3 else 11, _fade(m.color, fade), "bold")
			if m.dist > 12.0:
				_text(p + Vector2(0, -20), "%d m" % roundi(m.dist), 14, _fade(Look.INK, fade * 0.9))
		"thing":
			if m.text == "":
				draw_circle(p + Vector2(0, 14), 4.0, _fade(m.color, a * 0.7))
			else:
				_pin(p, 13.0, _fade(m.color, a), a)
				_text(p + Vector2(0, 6), "?", 17, _fade(m.color, a), "bold")
		"node":
			var r := 15.0 + 3.0 * sin(_t * 6.0)
			draw_arc(p, r, 0, TAU, 36, _fade(m.color, a), 2.6, true)
			_text(p + Vector2(0, -25 if over else 34), "%d m" % roundi(m.dist), 15, _fade(Look.INK, a))
		"body":
			var r := 20.0
			for q in 4:
				var sx := -1.0 if q % 2 == 0 else 1.0
				var sy := -1.0 if q < 2 else 1.0
				var k := p + Vector2(sx, sy) * r
				draw_polyline(PackedVector2Array([k - Vector2(sx * 9.0, 0), k, k - Vector2(0, sy * 9.0)]), _fade(m.color, a), 2.2, true)
			if game.ship.phase != Ship.Phase.DRIVE:        # under way the read-out below says the same
				var ty := -r - 25.0 if over else r + 20.0
				_text(p + Vector2(0, ty), m.text, 18, _fade(Look.INK, a))
				_text(p + Vector2(0, ty + 17.0), Db.distance_text(m.dist, true), 14, _fade(Look.DIM, a), "medium")

func _pill_half(m: Game.Mark) -> Vector2:
	var w := Look.font("semi").get_string_size(m.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
	var w2 := Look.font("medium").get_string_size(Db.distance_text(m.dist, m.kind == "body"), HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	return Vector2((w + w2 + 9.0) * 0.5 + 15.0, 16.0)

## Something out of sight: name, distance and direction in one line, readable in front of the ship, too.
func _pill(m: Game.Mark, p: Vector2, d: Vector2, a: float) -> void:
	var far := Db.distance_text(m.dist, m.kind == "body")
	var w2 := Look.font("medium").get_string_size(far, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	var half := _pill_half(m)
	_plate.bg_color = _fade(Color(0.03, 0.05, 0.08, 0.72), a)
	_plate.border_color = _fade(m.color, a * 0.8)
	draw_style_box(_plate, Rect2(p - half, half * 2.0))
	_text(p + Vector2(-half.x + 15.0, 6.0), m.text, 18, _fade(Look.INK, a), "semi", false)
	_text(p + Vector2(half.x - 15.0 - w2, 5.0), far, 15, _fade(Look.DIM, a), "medium", false)
	var rim := p + d * minf(half.x / maxf(absf(d.x), 1e-3), half.y / maxf(absf(d.y), 1e-3))
	var s := d.orthogonal()
	draw_colored_polygon(PackedVector2Array([rim + d * 15.0, rim + d * 4.0 + s * 8.0, rim + d * 4.0 - s * 8.0]), _fade(m.color, a))

## A round badge with a point below it, so that it stands above the thing instead of on it.
func _pin(p: Vector2, r: float, col: Color, a: float) -> void:
	draw_circle(p, r, _fade(Color(0.03, 0.05, 0.08, 0.72), a))
	draw_arc(p, r, 0, TAU, 32, col, 2.0, true)
	draw_colored_polygon(PackedVector2Array([p + Vector2(-5, r + 1.5), p + Vector2(5, r + 1.5), p + Vector2(0, r + 8.5)]), col)

func _scan_box(pos: Vector3, radius: float) -> void:
	var cam := game.cam
	if cam.is_position_behind(pos):
		return
	var p := cam.unproject_position(pos)
	var r := clampf(radius / maxf(pos.distance_to(cam.position), 0.5) * size.y / (2.0 * tan(deg_to_rad(cam.fov * 0.5))), 34.0, 150.0) * lerpf(1.35, 1.0, minf(game.scanner.progress * 3.0, 1.0))
	draw_arc(p, r, _t * 1.4, _t * 1.4 + PI * 0.7, 32, _fade(Look.CYAN, opacity * 0.8), 2.2, true)
	draw_arc(p, r, _t * 1.4 + PI, _t * 1.4 + PI * 1.7, 32, _fade(Look.CYAN, opacity * 0.8), 2.2, true)
	draw_arc(p, r + 8.0, -PI * 0.5, -PI * 0.5 + TAU * game.scanner.progress, 48, _fade(Look.INK, opacity), 4.0, true)
	_text(p + Vector2(0, r + 34.0), "ANALYSING", 15, _fade(Look.CYAN, opacity))

# ---------------------------------------------------------------- flight

func _reticle() -> void:
	var s := game.ship
	if s.phase != Ship.Phase.FLY and s.phase != Ship.Phase.DRIVE:
		return
	var ahead := s.position + s.forward() * 700.0
	if game.cam.is_position_behind(ahead):
		return
	var p := game.cam.unproject_position(ahead)
	var a := opacity * 0.85
	draw_circle(p, 2.2, _fade(Look.INK, a))
	draw_arc(p, 13.0, PI * 0.15, PI * 0.85, 18, _fade(Look.INK, a), 2.0, true)
	draw_line(p + Vector2(-30, 0), p + Vector2(-17, 0), _fade(Look.INK, a), 2.0)
	draw_line(p + Vector2(17, 0), p + Vector2(30, 0), _fade(Look.INK, a), 2.0)
	if s.steer.length() > 0.05:
		var q := p + Vector2(s.steer.x, -s.steer.y) * 46.0
		draw_line(p + (q - p).normalized() * 14.0, q, _fade(Look.CYAN, a * 0.8), 2.0, true)
		draw_circle(q, 3.5, _fade(Look.CYAN, a))
