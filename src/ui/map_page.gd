class_name MapPage
extends Control
## The solar system on one screen. Tap a world, set a course.

var game: Game
var tablet: Tablet
var picked := ""

# id: x (0..1), y offset row, radius in px
const PLACES := {
	"mercury": [0.145, 0, 13], "venus": [0.225, 0, 22], "earth": [0.32, 0, 24], "moon": [0.32, 1, 10], "mars": [0.415, 0, 17],
	"jupiter": [0.545, 0, 52], "io": [0.505, 1, 10], "europa": [0.585, 1, 9], "ganymede": [0.505, 2, 12], "callisto": [0.585, 2, 11],
	"saturn": [0.70, 0, 40], "titan": [0.70, 1, 13], "enceladus": [0.70, 2, 8], "uranus": [0.808, 0, 28], "neptune": [0.888, 0, 27], "triton": [0.888, 1, 9],
	"pluto": [0.962, 0, 11], "charon": [0.962, 1, 8]}

var _icons: Dictionary = {}
var _sun: GlobeIcon
var _info: PanelContainer
var _view: Control
var _top: Control                      ## labels, locks and rings, above the globes
var _t := 0.0
const INFO_W := 338.0

func _ready() -> void:
	_view = Control.new()
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_view)
	_sun = GlobeIcon.new("sun", 0)
	_view.add_child(_sun)
	for id: String in PLACES:
		var g := GlobeIcon.new(id, 0)
		_view.add_child(g)
		_icons[id] = g
	_top = Control.new()
	_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top.draw.connect(_draw_top)
	add_child(_top)
	_info = Look.panel(Look.CARD, 16, Vector2(20, 16))
	add_child(_info)
	var st := game.story.current()
	picked = game.course if game.course != "" else (st["body"] if st["kind"] == "travel" else game.world.ref.id)
	_fill()

func _where(id: String) -> Vector2:
	if id == "sun":
		return Vector2(-34.0, size.y * 0.42)
	var w := size.x - INFO_W - 24.0
	var p: Array = PLACES[id]
	return Vector2(p[0] * w, size.y * [0.30, 0.62, 0.86][p[1]])

func _radius(id: String) -> float:
	if id == "sun":
		return 118.0
	return PLACES[id][2] * clampf((size.x - INFO_W) / 880.0, 0.8, 1.3)

func tick(dt: float) -> void:
	_t += dt
	_info.position = Vector2(size.x - INFO_W, 0)
	_info.size = Vector2(INFO_W, size.y)
	for id: String in _icons:
		_put(_icons[id], id)
		(_icons[id] as GlobeIcon).set_dim(0.0 if game.state.can_reach(id) else 0.75)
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
		if PLACES[id][1] == 0:
			var r := _where(id).x - sun.x
			var row := _where(id)
			var rad := sqrt(r * r + (row.y - sun.y) * (row.y - sun.y))
			draw_arc(sun, rad, -1.9, 1.9, 96, Color(Look.LINE, 0.13), 1.3, true)
	for id: String in PLACES:
		var p := _where(id)
		var r := _radius(id)
		if PLACES[id][1] > 0:
			var par := game.world.sol.get_body(id).parent
			if par != "":
				var top := _where(par)
				draw_line(Vector2(lerpf(top.x, p.x, 0.4), top.y + _radius(par) + 26.0), p - Vector2(0, r + 6.0), Color(Look.LINE, 0.16), 1.2, true)

func _draw_top() -> void:
	var f := Look.font("semi")
	for id: String in PLACES:
		var p := _where(id)
		var r := _radius(id)
		var open := game.state.can_reach(id)
		var nm := (Db.codex(id)["name"] as String).trim_prefix("The ").to_upper()
		var fs := 14
		var tw := f.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		_top.draw_string(f, p + Vector2(-tw * 0.5, r + 21.0), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Look.INK if id == picked else (Look.DIM if open else Look.FAINT))
		if not open:
			_top.draw_texture_rect(Look.icon("lock"), Rect2(p + Vector2(-8, -8), Vector2(16, 16)), false, Color(Look.INK, 0.7))
	var here := game.world.ref.id
	if PLACES.has(here):
		var p := _where(here)
		var k := fmod(_t * 0.6, 1.0)
		_top.draw_arc(p, _radius(here) + 7.0, 0, TAU, 48, Look.CYAN, 2.4, true)
		_top.draw_arc(p, _radius(here) + 7.0 + 12.0 * k, 0, TAU, 48, Color(Look.CYAN, 0.5 * (1.0 - k)), 2.0, true)
	if picked != "" and picked != here and picked != "sun":
		_top.draw_arc(_where(picked), _radius(picked) + 7.0, 0, TAU, 48, Look.ORANGE, 2.4, true)
	var goal := _goal()
	if goal != "" and PLACES.has(goal):
		var q := _where(goal) - Vector2(0, _radius(goal) + 24.0 + 3.0 * sin(_t * 4.0))
		_top.draw_colored_polygon(PackedVector2Array([q + Vector2(0, -8), q + Vector2(8, 0), q + Vector2(0, 8), q + Vector2(-8, 0)]), Look.ORANGE)
	_top.draw_string(Look.font("text"), Vector2(size.x - INFO_W - 24.0 - 190.0, size.y - 2.0), "Sizes and gaps are not to scale", HORIZONTAL_ALIGNMENT_RIGHT, 190, 13, Look.FAINT)

func _goal() -> String:
	var s := game.story.current()
	if s.has("body") and s["body"] != game.world.ref.id:
		return s["body"]
	return ""

func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		var best := ""
		var score := 1.0
		for id: String in PLACES:
			var d: float = e.position.distance_to(_where(id)) / maxf(_radius(id) + 16.0, 30.0)
			if d < score:
				score = d
				best = id
		if best == "" and e.position.distance_to(_where("sun")) < 120.0:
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
	var v := Look.column(4)
	_info.add_child(v)
	v.add_child(Look.eyebrow(facts["kind"], Look.ORANGE, 14))
	v.add_child(Look.label(Db.codex(id)["name"], "semi", 34))
	var known := game.state.codex.has(id)
	v.add_child(Look.paragraph(Db.codex(id)["text"] if known else "Not visited yet. Fly there to add it to the codex.", 16))
	v.add_child(Look.spacer())
	var o := game.world.body_offset(game.world.sol.get_body(id), game.player_position())
	var d := maxf(D3.length(o) - game.world.sol.get_body(id).radius, 0.0)
	for r: Array in [["route", "Distance", Db.distance_text(d, true) if id != game.world.ref.id else "You are here"], ["weight", "Gravity", facts["g"]], ["temperature", "Temperature", facts["temp"]], ["clock-hour-3", "One day", facts["day"]]]:
		var h := Look.row(9)
		h.add_child(Look.image(r[0], 19, Look.DIM))
		h.add_child(Look.label(r[1], "text", 16, Look.DIM))
		h.add_child(Look.spacer())
		h.add_child(Look.label(r[2], "text_s", 16))
		v.add_child(h)
	var pad := Control.new()
	pad.custom_minimum_size.y = 6
	v.add_child(pad)
	var here := game.world.ref.id
	if not game.state.can_reach(id):
		var b := Look.button("NEEDS DRIVE " + (Db.upgrade("drive")["tiers"][Db.drive_tier(id)]["name"] as String).to_upper(), "lock")
		b.pressed.connect(func() -> void: tablet.show_page("workshop"))
		v.add_child(b)
	elif id == here and not Db.site(id).is_empty():
		var b := Look.button("COURSE TO " + (Db.site(id)["name"] as String).to_upper() if not game.near_site(3000.0) else "YOU ARE HERE", "map-pin")
		b.disabled = game.near_site(3000.0)
		b.pressed.connect(_go)
		v.add_child(b)
	elif id == here:
		var b := Look.button("YOU ARE HERE", "map-pin")
		b.disabled = true
		v.add_child(b)
	elif id == "sun":
		var b := Look.button("TOO HOT TO VISIT", "flame")
		b.disabled = true
		v.add_child(b)
	else:
		var b := Look.button("SET COURSE" if game.course != id else "COURSE IS SET", "rocket", true)
		b.pressed.connect(_go)
		v.add_child(b)

func _go() -> void:
	if game.set_course(picked):
		tablet.close()
		if game.on_foot or game.ship.phase == Ship.Phase.LANDED:
			tablet.hud.toast("info", "Course set: " + Db.codex(picked)["name"], "Take off, then tap DRIVE")
		else:
			tablet.hud.toast("info", "Course set: " + Db.codex(picked)["name"], "Tap DRIVE to go")
