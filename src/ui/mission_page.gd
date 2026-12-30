class_name MissionPage
extends HBoxContainer
## Where you are in the story, what you have found, and the way back into the game.

var game: Game
var tablet: Tablet

## Seven pieces, one for each chapter.
class Chapters extends Control:
	var at := 0
	var part := 0.0                    ## of the one that is going on
	var names: Array = []

	func _init() -> void:
		custom_minimum_size = Vector2(0, 30)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var n := names.size()
		var w := (size.x - 6.0 * (n - 1)) / n
		for i in n:
			var r := Rect2(i * (w + 6.0), 0.0, w, 4.0)
			draw_style_box(Look.box(Color(Look.INK, 0.20), 2), r)
			var done := 1.0 if i < at else part if i == at else 0.0
			if done > 0.0:
				draw_style_box(Look.box(Look.INK if i < at else Look.ORANGE, 2), Rect2(r.position, Vector2(maxf(w * done, 4.0), 4.0)))
			if i <= at:
				Look.write(self, Vector2(r.position.x, 24.0), names[i], 13, Look.INK if i == at else Look.FAINT, "medium", 0.0, false)

func _ready() -> void:
	add_theme_constant_override("separation", 40)
	var st := game.state
	var s := game.story.current()
	var ch: Array = Db.table("story")["chapters"]
	var now := int(s["ch"])
	var left := Look.column(6)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.5
	add_child(left)
	left.add_child(Look.spacer())
	left.add_child(Look.eyebrow("Chapter %d   %s" % [now + 1, ch[now]], Look.ORANGE, 16))
	var g := Look.label(s["goal"], "semi", 38)
	g.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	g.add_theme_constant_override("line_spacing", -4)
	left.add_child(g)
	left.add_child(Look.paragraph(s["hint"], 19))
	var pr := game.story.progress_text()
	if pr != "":
		left.add_child(Look.label(pr, "num_s", 18, Look.CYAN))
	left.add_child(Look.gap(16))
	var go := Look.row(8)
	left.add_child(go)
	var on := Look.button("Resume", "", true)
	on.custom_minimum_size.x = 190
	on.pressed.connect(tablet.close)
	go.add_child(on)
	var quit := Look.quiet("Save and quit to title")
	quit.pressed.connect(func() -> void:
		game.save_now()
		tablet.hud.quit_to_title.emit())
	go.add_child(quit)
	left.add_child(Look.spacer())
	var c := Chapters.new()
	c.names = ch
	c.at = now
	var steps := Db.steps().filter(func(q: Dictionary) -> bool: return int(q["ch"]) == now)
	for i in steps.size():
		if steps[i]["id"] == s["id"]:
			c.part = float(i) / steps.size()
	left.add_child(c)
	add_child(_found(st))

func _found(st: GameState) -> Control:
	var p := Look.panel(Look.CARD, 24, Vector2(26, 20))
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.custom_minimum_size.x = 392
	var v := Look.column(9)
	p.add_child(v)
	v.add_child(Look.label("Horizon shards", "semi", 18))
	var h := Look.row(0)
	v.add_child(Look.spacer())
	v.add_child(h)
	for t: Dictionary in Db.steps():
		if t["kind"] != "relay":
			continue
		var id: String = t["body"]
		var have := id in st.shards
		var c := Look.column(1)
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var im := Look.image("diamond", 42, Look.CYAN if have else Look.fade(Look.FAINT, 0.55))
		im.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		c.add_child(im)
		var l := Look.label(Db.codex(id)["name"].trim_prefix("The ") if have or _seen(id) else "?", "medium", 14, Look.INK if have else Look.FAINT)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		c.add_child(l)
		h.add_child(c)
	v.add_child(Look.spacer())
	v.add_child(Look.rule())
	v.add_child(Look.spacer())
	v.add_child(Look.fact("You are at", _place(), "map-pin"))
	for r: Array in [["world-check", "Worlds landed on", st.landed.size(), Db.landings().size()], ["book-2", "Codex", st.codex.size(), Db.table("codex").size()],
			["flag-3", "Survey runs", st.runs.size(), Db.runs().size()], ["compass", "Waystones", st.echoes.size(), Db.waystones().size()]]:
		v.add_child(Look.fact(r[1], "%d of %d" % [r[2], r[3]], r[0]))
	var expedition := Look.button("Expeditions    %d / %d" % [st.expeditions_done(), Db.expeditions().size()], "radar-2")
	expedition.pressed.connect(func() -> void:
		var here := game.world.ref.id
		var body := here
		if st.missing_signals(here).is_empty():
			for id: String in Db.expeditions():
				if not st.missing_signals(id).is_empty():
					body = id
					break
		tablet.show_page("map", body))
	v.add_child(expedition)
	v.add_child(Look.fact("Time in the suit", _time(st.play_time), "clock-hour-3"))
	return p

func _seen(id: String) -> bool:
	return game.state.codex.has(id) or Db.step_index("to_" + id) <= game.state.step

func _place() -> String:
	var n: String = Db.codex(game.world.ref.id)["name"]
	if game.site and game.near_site(900.0):
		return game.site.data["name"]
	if game.world.camera_alt > game.world.ref.radius * 0.1:
		return "Near " + n.replace("The ", "the ")
	return n

func _time(s: float) -> String:
	return "%d h %02d min" % [int(s) / 3600, int(s) / 60 % 60] if s >= 3600.0 else "%d min" % maxi(int(s) / 60, 1)
