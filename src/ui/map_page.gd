class_name MapPage
extends Control
## The solar system on one screen. Tap a world, set a course.

var game: Game
var tablet: Tablet
var picked := ""

# id: x (0..1), row, radius in px
const PLACES := {
	"mercury": [0.158, 0, 13], "venus": [0.236, 0, 22], "earth": [0.328, 0, 24], "moon": [0.328, 1, 10], "mars": [0.418, 0, 17],
	"jupiter": [0.545, 0, 52], "io": [0.494, 1, 10], "europa": [0.596, 1, 9], "ganymede": [0.494, 2, 12], "callisto": [0.596, 2, 11],
	"saturn": [0.70, 0, 40], "titan": [0.70, 1, 13], "enceladus": [0.70, 2, 8], "uranus": [0.808, 0, 28], "neptune": [0.888, 0, 27], "triton": [0.888, 1, 9],
	"pluto": [0.962, 0, 11], "charon": [0.962, 1, 8]}
const ROWS := [0.33, 0.64, 0.87]
const INFO_W := 344.0

var _icons: Dictionary = {}
var _signals: Dictionary = {}
var _sun: GlobeIcon
var _info: PanelContainer
var _top: Control                      ## names, locks and rings, above the globes
var _t := 0.0

func _ready() -> void:
	_sun = GlobeIcon.new("sun", 0)
	add_child(_sun)
	for id: String in PLACES:
		var g := GlobeIcon.new(id, 0)
		add_child(g)
		_icons[id] = g
	for id: String in Db.expeditions():
		if not game.state.missing_signals(id).is_empty():
			_signals[id] = true
	_top = Control.new()
	_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top.draw.connect(_draw_top)
	add_child(_top)
	_info = Look.panel(Look.CARD, 24, Vector2(24, 20))
	add_child(_info)
	if picked == "":
		var st := game.story.current()
		picked = game.course if game.course != "" else (st["body"] if st["kind"] == "travel" else game.world.ref.id)
	picked = OrbitalDock.body(picked)
	_fill()

func _where(id: String) -> Vector2:
	if id == "sun":
		return Vector2(36.0, size.y * ROWS[0])
	var w := size.x - INFO_W - 24.0
	var p: Array = PLACES[id]
	return Vector2(p[0] * w, size.y * ROWS[p[1]])

func _radius(id: String) -> float:
	if id == "sun":
		return 38.0
	return PLACES[id][2] * clampf((size.x - INFO_W) / 880.0, 0.8, 1.3)

func tick(dt: float) -> void:
	_t += dt
	_info.position = Vector2(size.x - INFO_W, 0)
	_info.size = Vector2(INFO_W, size.y)
	for id: String in _icons:
		_put(_icons[id], id)
		(_icons[id] as GlobeIcon).set_dim(0.0 if game.state.can_reach(id) else 0.6)
		var p := _where(id) - _where("sun")
		(_icons[id] as GlobeIcon).set_light(Vector3(-p.x, p.y, p.length() * 0.75))
	_put(_sun, "sun")
	queue_redraw()
	_top.queue_redraw()

func _put(g: GlobeIcon, id: String) -> void:
	var r := _radius(id) * 1.35
	g.size = Vector2(r, r) * 2.0
	g.position = _where(id) - Vector2(r, r)

func _draw() -> void:
	var sun := _where("sun")
	for id: String in PLACES:
		var p := _where(id)
		if PLACES[id][1] == 0:
			var far := p.distance_to(sun)                # as much of the way round as there is room for
			draw_arc(sun, far, -asin(minf((sun.y - 6.0) / far, 1.0)), asin(minf((size.y - sun.y - 6.0) / far, 1.0)), 96, Color(Look.INK, 0.11), 1.2, true)
		elif PLACES[id][1] == 1 or not PLACES.values().any(func(q: Array) -> bool: return q[1] == 1 and q[0] == PLACES[id][0]):
			var top := _where(game.world.sol.get_body(id).parent)
			draw_line(Vector2(p.x, top.y + _radius(game.world.sol.get_body(id).parent) + 28.0), p - Vector2(0, _radius(id) + 7.0), Color(Look.INK, 0.13), 1.2, true)

func _draw_top() -> void:
	var here := game.world.ref.id
	var goal := game.way_back()
	if picked != here and picked != "sun" and PLACES.has(here):
		_flight(_where(here), _where(picked), _radius(here), _radius(picked))
	for id: String in PLACES:
		var p := _where(id)
		var r := _radius(id)
		var open := game.state.can_reach(id)
		var nm := (Db.codex(id)["name"] as String).trim_prefix("The ")
		var col := Look.INK if id == picked or id == here else Look.DIM if open else Look.FAINT
		Look.write(_top, p + Vector2(0, r + 22.0), nm, 14, col, "semi", 0.5)
		if _signals.has(id):
			var pin := p + Vector2(-0.76, -0.65) * (r + 16.0)
			Look.draw_icon(_top, "radar-2", pin, 18.0, Look.CYAN if open else Look.FAINT)
		if game.state.landed.has(id) or not open:        # been there, or still out of reach
			var at := p + Vector2(0.72, 0.72) * (r + 1.0)
			Look.disc(_top, "disc", at, 8.0, Look.GREEN if open else Color(0.10, 0.125, 0.17))
			Look.draw_icon(_top, "check" if open else "lock", at, 11.0, Look.DARK if open else Look.DIM)
	if PLACES.has(here):
		var p := _where(here)
		var k := fmod(_t * 0.5, 1.0)
		var r := _radius(here) + 6.0
		_top.draw_arc(p, r, 0, TAU, 64, Look.INK, 2.0, true)
		_top.draw_arc(p, r + 12.0 * k, 0, TAU, 64, Color(Look.INK, 0.45 * pow(1.0 - k, 1.5)), 1.6, true)
	if picked != here:
		_top.draw_arc(_where(picked), _radius(picked) + 6.0, 0, TAU, 64, Look.ORANGE, 2.4, true)
	if goal != "" and PLACES.has(goal):
		var q := _where(goal) - Vector2(0, _radius(goal) + 21.0 + 2.5 * sin(_t * 3.0))
		var d := PackedVector2Array([q + Vector2(0, -7), q + Vector2(7, 0), q + Vector2(0, 7), q + Vector2(-7, 0)])
		_top.draw_colored_polygon(d, Look.ORANGE)
		d.append(d[0])
		_top.draw_polyline(d, Look.ORANGE, 1.2, true)

## The way there, in dashes that run along with it.
func _flight(a: Vector2, b: Vector2, ra: float, rb: float) -> void:
	var mid := (a + b) * 0.5 - Vector2(0, clampf(absf(b.x - a.x) * 0.22 + 24.0, 30.0, minf(a.y, b.y) - 10.0))
	var pts := PackedVector2Array()
	for i in 61:
		var t := i / 60.0
		pts.append(a.lerp(mid, t).lerp(mid.lerp(b, t), t))
	var run := -fmod(_t * 16.0, 14.0)
	for i in 60:
		var s := pts[i].distance_to(pts[i + 1])
		var x := 0.0
		while x < s:                    # 8 on, 6 off, counted along the line
			var at := fposmod(run + x, 14.0)
			var go := minf((8.0 - at) if at < 8.0 else (14.0 - at), s - x)
			var p := pts[i].lerp(pts[i + 1], x / s)
			if at < 8.0 and p.distance_to(a) > ra + 9.0 and p.distance_to(b) > rb + 9.0:
				_top.draw_line(p, pts[i].lerp(pts[i + 1], (x + go) / s), Look.ORANGE, 2.0, true)
			x += maxf(go, 0.01)
		run += s

func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		var best := ""
		var score := 1.0
		for id: String in PLACES:
			var d: float = e.position.distance_to(_where(id)) / maxf(_radius(id) + 16.0, 30.0)
			if d < score:
				score = d
				best = id
		if best == "" and e.position.distance_to(_where("sun")) < 52.0:
			best = "sun"
		if best != "":
			picked = best
			Sfx.play("tick")
			Settings.buzz(12, 0.4)
			_fill()

func _fill() -> void:
	for c in _info.get_children():
		c.queue_free()
	var id := picked
	var facts: Dictionary = Db.table("worlds")[id]
	var here := game.world.ref.id
	var v := Look.column(3)
	_info.add_child(v)
	v.add_child(Look.label(Db.codex(id)["name"], "semi", 30))
	var sub: String = facts["kind"]
	if not Db.site(id).is_empty():
		sub += "   ·   %d%% explored" % game.state.explored(id)
	v.add_child(Look.label(sub, "medium", 16, Look.DIM))
	v.add_child(Look.gap(4))
	v.add_child(Look.paragraph(Db.codex(id)["text"] if game.state.codex.has(id) or (here == id and game.near_site(Game.NEAR)) else "Nobody from Adelaide has been here yet.", 16, Look.INK))
	v.add_child(Look.spacer())
	var o := game.world.body_offset(game.world.sol.get_body(id), game.player_position())
	var list := [["Gravity", facts["g"]], ["Temperature", facts["temp"]], ["One day", facts["day"]]]
	if id != here:
		list.push_front(["Distance", Db.distance_text(maxf(D3.length(o) - game.world.sol.get_body(id).radius, 0.0), true)])
		if id != "sun":
			var s := game.ship
			if s.phase == Ship.Phase.DRIVE and s.auto_target == id:
				list.insert(1, ["ETA", Db.eta_text(s.drive_eta)])
			elif not game.on_foot and s.phase in [Ship.Phase.FLY, Ship.Phase.DRIVE]:
				list.insert(1, ["Drive ETA", Db.eta_text(s.drive_time(id))])
			else:
				list.insert(1, ["From pad", Db.eta_text(s.trip_time(id))])
	var quest: Dictionary = Db.site(id).get("expedition", {})
	if not quest.is_empty():
		var count := 2 - game.state.missing_signals(id).size()
		list.append([quest["name"], "Complete" if count == 2 else "%d/2 signals" % count])
	for r: Array in list:
		v.add_child(Look.fact(r[0], r[1]))
	v.add_child(Look.gap(8))
	v.add_child(_action(id, here))
	if id == "earth" or (id == "mars" and game.state.meridian.stage != Meridian.Stage.UNASSIGNED):
		var dock := Aurora.ID if id == "earth" else Freighter.ID
		var here_now := game.docked() and game.station.route == dock
		var title := "AURORA Station" if id == "earth" else "Meridian wreck"
		var route := Look.button("Docked at " + game.course_name(dock) if here_now else title, "rocket")
		route.disabled = here_now
		route.pressed.connect(func() -> void:
			if game.set_course(dock):
				tablet.close()
				tablet.hud.toast("info", title, "Fly to the approach lights, then tap Dock"))
		v.add_child(route)

func _action(id: String, here: String) -> Button:
	var b: Button
	if id == "sun":
		b = Look.button("Too hot to visit")
		b.disabled = true
	elif id == here and (Db.site(id).is_empty() or game.near_site(Game.NEAR)):
		if game.can_explore() and not game.state.missing_signals(id).is_empty():
			b = Look.button("Stop tracking" if game.signal_target else "Track signal", "radar-2", true)
			b.pressed.connect(func() -> void:
				if game.signal_target:
					game.clear_expedition()
				else:
					game.trace_signal()
				tablet.close())
			return b
		b = Look.button("Step out to track" if not game.on_foot and not game.state.missing_signals(id).is_empty() and game.ship.phase == Ship.Phase.LANDED else "You are here")
		b.disabled = true
	elif not game.state.can_reach(id):
		b = Look.button("Needs Drive " + (Db.upgrade("drive")["tiers"][Db.drive_tier(id)]["name"] as String))
		b.pressed.connect(func() -> void: tablet.show_page("workshop", "drive"))
	elif game.course == id and id != here:
		b = Look.button("Course is set")
		b.pressed.connect(_go)
	else:
		b = Look.button("Set course" if id != here else "Set course to the pad", "", true)
		b.pressed.connect(_go)
	return b

func _go() -> void:
	if game.set_course(picked):
		tablet.close()
		tablet.hud.toast("info", "Course set: " + game.course_name(picked), "Take off, then tap Drive" if game.on_foot or game.ship.phase == Ship.Phase.LANDED else "Tap Drive to go")
