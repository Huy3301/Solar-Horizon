class_name StatusLayer
extends Control
## Bottom centre: two numbers in flight, air and suit on foot. What is well stays quiet.

const NEAR := 20000.0                  ## metres from a world at which the drive begins to grow, about
const HIGH := 0.06                     ## so far up, in radii of the world, it is space, and the numbers are in km/s

var game: Game
var margins := Vector4(24, 18, 24, 18)
var opacity := 1.0
var what := ""                         ## what stands there: lungs, down, low, high, drive or nothing
var seen := 0.0                        ## how much of it can be seen
var words: Array[String] = []          ## and what it says
var name_seen := 1.0                   ## from far away the way leads to Mars, and from close by to Jezero Crater
var _suit_a := 0.0
var _hull_a := 0.0
var _heat_a := 0.0
var _way := 0.0                        ## how much of the trip is done, in time
var _from := ""
var _far := 0.0
var _t := 0.0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func tick(dt: float) -> void:
	_t += dt
	if not game.playing:
		return
	var s := game.ship
	var pilot := not game.on_foot and s.phase != Ship.Phase.DRIVE
	_suit_a = move_toward(_suit_a, 1.0 if game.on_foot and game.hero.health < 0.995 else 0.0, dt * 3.0)
	_hull_a = move_toward(_hull_a, 1.0 if pilot and (s.hull < 0.995 or s.shield < 0.995) else 0.0, dt * 3.0)
	_heat_a = move_toward(_heat_a, clampf(s.heat * 1.6, 0.0, 1.0) if pilot and s.heat > 0.1 else 0.0, dt * 3.0)
	if game.on_foot or s.phase != Ship.Phase.DRIVE:
		_from = ""
	# first the old goes, then the new comes, so there are never two things in one place. What goes keeps its words
	var want := _wanted()
	if want != what and seen > 0.0:
		seen = move_toward(seen, 0.0, dt * 8.0)
	else:
		what = want
		seen = move_toward(seen, 1.0 if want != "" else 0.0, dt * 5.0)
		_read(dt)
	queue_redraw()

func _wanted() -> String:
	var s := game.ship
	if game.on_foot:
		return "" if game.hero.breathing else "lungs"
	match s.phase:
		Ship.Phase.LANDED: return ""
		Ship.Phase.DRIVE: return "drive" if s.auto_target != "" else what
		Ship.Phase.LANDING: return "down" if s.landing else what
	return "high" if game.world.camera_alt > game.world.ref.radius * (HIGH - (0.01 if what == "high" else 0.0)) else "low"

func _read(dt: float) -> void:
	var s := game.ship
	match what:
		"down":                                    # how far down it still is, and how fast it goes
			var sink := maxf(-s.vel.dot(game.world.up_at(s.position)), 0.0)
			words = ["%.1f" % sink if sink < 9.95 else str(roundi(sink)), "m/s down", Db.distance_text(maxf(s.landing.height, 0.0)), "to go"]
		"low":
			var h := height()
			words = [Db.group_digits(roundi(s.speed * 3.6)), "km/h", Db.distance_text(absf(h)), "deep" if h < 0.0 else "high"]
		"high":
			words = [Db.group_digits(roundi(s.speed / SolarSystem.KM)), "km/s", Db.distance_text(maxf(s.altitude, 0.0), true), "high"]
		"drive":
			_follow(s.auto_target, dt)
		_:
			words = []

## From the ground to the feet of the ship, so it is 0 while the ship stands. Less than 0 in the clouds of a giant.
func height() -> float:
	var s := game.ship
	if s.ground < 0.0 and game.world.field and game.world.field.gas:
		return s.ground
	return maxf(s.ground - Ship.GEAR_HEIGHT, 0.0)

func _follow(id: String, dt: float) -> void:
	var d := game.course_mark(id).dist
	if id != _from:                                # a new trip
		_from = id
		_far = maxf(d, 1.0)
	_far = maxf(_far, d)
	# the ship doubles its speed again and again, and halves it again on the other side: so do the distances
	var all := log(1.0 + _far / NEAR)
	_way = clampf(0.5 + 0.5 * (log(1.0 + (_far - d) / NEAR) - log(1.0 + d / NEAR)) / all, 0.0, 1.0)
	var to := game.course_name(id)
	if seen > 0.1 and words.size() == 3 and words[0] != to and name_seen > 0.0:
		name_seen = move_toward(name_seen, 0.0, dt * 8.0)
		to = words[0]
	else:
		name_seen = move_toward(name_seen, 1.0, dt * 5.0)
	words = [to, Db.distance_text(d, true), _pace(game.ship.speed)]

func _draw() -> void:
	if game == null or not game.playing or opacity <= 0.01:
		return
	var cx := size.x * 0.5
	var y := size.y - margins.w
	var h := game.hero
	var s := game.ship
	var a := opacity * seen
	if a > 0.01:
		match what:
			"lungs":
				var low := h.oxygen < 0.25
				var left := h.oxygen * h.oxygen_seconds
				_bar(Vector2(cx, y - 10.0), h.oxygen, Look.RED if low else Look.CYAN, a * (0.65 + 0.35 * sin(_t * 7.0) if low else 1.0), "lungs", "%d:%02d" % [int(left) / 60, int(left) % 60])
			"drive":
				_drive(cx, y, a)
			"down", "low", "high":
				_pair(cx, y, a)
	if _suit_a > 0.01:
		_bar(Vector2(cx, y - 34.0), h.health, Look.GREEN if h.health > 0.35 else Look.RED, opacity * _suit_a, "heart")
	if _hull_a > 0.01:
		_bar(Vector2(cx, y - 70.0), s.shield, Look.CYAN, opacity * _hull_a, "shield")
		_bar(Vector2(cx, y - 92.0), s.hull, Look.GREEN if s.hull > 0.35 else Look.RED, opacity * _hull_a, "rocket")
	if _heat_a > 0.01:
		Look.write(self, Vector2(cx, y - 108.0), "The hull is heating up", 16, Color(Look.ORANGE, opacity * _heat_a))

## Two numbers side by side and what they are numbers of, further apart if they are long.
func _pair(cx: float, y: float, a: float) -> void:
	var off := maxf(66.0, (Look.width(words[0], 30, "num") + Look.width(words[2], 30, "num")) * 0.25 + 18.0)
	for i in 2:
		var x := cx + (off if i else -off)
		Look.write(self, Vector2(x, y - 21.0), words[i * 2], 30, Color(Look.INK, a), "num")
		Look.write(self, Vector2(x, y - 3.0), words[i * 2 + 1], 14, Look.fade(Look.DIM, a), "medium")

func _bar(c: Vector2, v: float, col: Color, a: float, icon: String, said := "") -> void:
	const W := 150.0
	var r := Rect2(c.x - W * 0.5, c.y - 2.5, W, 5.0)
	draw_style_box(Look.box(Color(0.0, 0.012, 0.03, 0.22 * a), 4), r.grow(2.0))
	draw_style_box(Look.box(Color(Look.INK, 0.24 * a), 3), r)
	if v > 0.01:
		draw_style_box(Look.box(Color(col, a), 3), Rect2(r.position, Vector2(maxf(W * v, 5.0), 5.0)))
	Look.draw_icon(self, icon, Vector2(r.position.x - 18.0, c.y), 20.0, Color(Look.INK, 0.92 * a))
	if said != "":
		Look.write(self, Vector2(r.end.x + 11.0, c.y + 6.0), said, 16, Color(Look.INK, a), "num_s", 0.0)

func _drive(cx: float, y: float, a: float) -> void:
	const W := 250.0
	Look.write(self, Vector2(cx, y - 32.0), words[0], 24, Color(Look.INK, a * name_seen))
	Look.write(self, Vector2(cx - W * 0.5, y + 2.0), words[1], 15, Look.fade(Look.DIM, a), "num", 0.0)
	Look.write(self, Vector2(cx + W * 0.5, y + 2.0), words[2], 15, Look.fade(Look.DIM, a), "num", 1.0)
	var r := Rect2(cx - W * 0.5, y - 21.0, W, 3.0)
	draw_style_box(Look.box(Color(0.0, 0.012, 0.03, 0.22 * a), 3), r.grow(2.0))
	draw_style_box(Look.box(Color(Look.INK, 0.26 * a), 2), r)
	draw_style_box(Look.box(Color(Look.CYAN, a), 2), Rect2(r.position, Vector2(maxf(W * _way, 3.0), 3.0)))
	Look.disc(self, "disc", Vector2(r.position.x + W * _way, r.get_center().y), 5.5, Color(Look.INK, a))

## Speed on the way between worlds: parts of the speed of light, or km/s once that says nothing.
func _pace(v: float) -> String:
	var kms := v / SolarSystem.KM
	var c := kms / 299792.458
	if c < 0.01:
		return Db.group_digits(roundi(kms)) + " km/s"
	return ("%.0f c" if c >= 10.0 else ("%.1f c" if c >= 0.1 else "%.2f c")) % c
