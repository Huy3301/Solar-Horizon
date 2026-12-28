class_name StatusLayer
extends Control
## Bottom centre: speed and height in flight, air and suit on foot. Quiet while all is well.

var game: Game
var margins := Vector4(22, 16, 22, 16)
var opacity := 1.0
var _foot_a := 0.0
var _suit_a := 0.0
var _hull_a := 0.0
var _speed := 0.0
var _t := 0.0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func tick(dt: float) -> void:
	_t += dt
	if not game.playing:
		return
	var h := game.hero
	_foot_a = move_toward(_foot_a, 1.0 if game.on_foot and not h.breathing else 0.0, dt * 3.0)
	_suit_a = move_toward(_suit_a, 1.0 if game.on_foot and h.health < 0.995 else 0.0, dt * 3.0)
	_hull_a = move_toward(_hull_a, 1.0 if not game.on_foot and (game.ship.hull < 0.995 or game.ship.shield < 0.995) else 0.0, dt * 3.0)
	_speed = game.ship.speed
	queue_redraw()

func _fade(c: Color, a: float) -> Color:
	return Color(c.r, c.g, c.b, c.a * a)

func _text(p: Vector2, t: String, px: int, c: Color, f := "semi", align := 0.5) -> float:
	var fo := Look.font(f)
	var w := fo.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var at := p - Vector2(w * align, 0)
	draw_string_outline(fo, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 5, Color(0.0, 0.02, 0.05, 0.45 * c.a))
	draw_string(fo, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, px, c)
	return w

func _bar(c: Vector2, w: float, v: float, col: Color, a: float, icon := "") -> void:
	var r := Rect2(c.x - w * 0.5, c.y - 4.0, w, 8.0)
	draw_style_box(Look.box(_fade(Look.GLASS, a * 1.2), 4), r.grow(2.0))
	if v > 0.01:
		draw_style_box(Look.box(_fade(col, a), 4), Rect2(r.position, Vector2(maxf(w * v, 8.0), 8.0)))
	if icon != "":
		draw_texture_rect(Look.icon(icon), Rect2(r.position.x - 27.0, c.y - 10.0, 20, 20), false, _fade(col.lerp(Look.INK, 0.6), a))

func _draw() -> void:
	if game == null or not game.playing or opacity <= 0.01:
		return
	var cx := size.x * 0.5
	var y := size.y - margins.w
	if game.on_foot:
		var h := game.hero
		if _foot_a > 0.01:
			var low := h.oxygen < 0.25
			var col := Look.RED if low else Look.CYAN
			var a := opacity * _foot_a * (0.65 + 0.35 * sin(_t * 7.0) if low else 1.0)
			_bar(Vector2(cx, y - 12.0), 190.0, h.oxygen, col, a, "lungs")
			var left := h.oxygen * h.oxygen_seconds
			_text(Vector2(cx + 106.0, y - 6.0), "%d:%02d" % [int(left) / 60, int(left) % 60], 17, _fade(Look.INK, a), "semi", 0.0)
		if _suit_a > 0.01:
			_bar(Vector2(cx, y - 34.0), 190.0, h.health, Look.GREEN if h.health > 0.35 else Look.RED, opacity * _suit_a, "heart")
		return
	var s := game.ship
	if s.phase == Ship.Phase.DRIVE:
		_drive(cx, y)
		return
	if s.phase == Ship.Phase.LANDED:
		return
	var a := opacity
	var high := game.world.camera_alt > game.world.ref.radius * 0.06
	var sp := _speed * 3.6
	var st := Db.group_digits(roundi(sp)) if not high else Db.group_digits(roundi(_speed / SolarSystem.KM))
	_text(Vector2(cx - 18.0, y - 8.0), st, 34, _fade(Look.INK, a), "semi", 1.0)
	_text(Vector2(cx - 18.0, y - 40.0), "KM/H" if not high else "KM/S", 13, _fade(Look.DIM, a), "semi", 1.0)
	draw_line(Vector2(cx, y - 44.0), Vector2(cx, y - 6.0), _fade(Look.INK, a * 0.3), 1.4)
	var alt := s.ground if s.ground >= 0.0 and not high else s.altitude
	_text(Vector2(cx + 18.0, y - 8.0), Db.distance_text(maxf(alt, 0.0), high), 34, _fade(Look.INK, a), "semi", 0.0)
	_text(Vector2(cx + 18.0, y - 40.0), "HEIGHT", 13, _fade(Look.DIM, a), "semi", 0.0)
	if _hull_a > 0.01:
		_bar(Vector2(cx, y - 66.0), 180.0, s.shield, Look.CYAN, a * _hull_a, "shield")
		_bar(Vector2(cx, y - 84.0), 180.0, s.hull, Look.GREEN if s.hull > 0.35 else Look.RED, a * _hull_a, "rocket")
	if s.heat > 0.1:
		_text(Vector2(cx, y - 104.0), "HULL HEATING", 16, _fade(Look.ORANGE, a * clampf(s.heat * 1.6, 0.0, 1.0)))

func _drive(cx: float, y: float) -> void:
	var id := game.ship.auto_target if game.ship.auto_target != "" else game.course
	if id == "":
		return
	var m := game.course_mark(id)
	_text(Vector2(cx, y - 34.0), (Db.codex(id)["name"] as String).to_upper(), 24, _fade(Look.INK, opacity), "bold")
	_text(Vector2(cx, y - 12.0), "%s     %s" % [Db.distance_text(m.dist, true), _pace(game.ship.speed)], 17, _fade(Look.CYAN, opacity))

## Speed on the way between worlds: parts of the speed of light, or km/s once that says nothing.
func _pace(v: float) -> String:
	var kms := v / SolarSystem.KM
	var c := kms / 299792.458
	if c < 0.01:
		return Db.group_digits(roundi(kms)) + " km/s"
	return ("%.0f c" if c >= 10.0 else ("%.1f c" if c >= 0.1 else "%.2f c")) % c
