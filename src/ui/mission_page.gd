class_name MissionPage
extends HBoxContainer
## Where you are in the story, the shards, and a way out.

var game: Game
var tablet: Tablet

const SHARD_WORLDS := ["moon", "mars", "io", "europa", "titan"]

func _ready() -> void:
	add_theme_constant_override("separation", 18)
	var st := game.state
	var s := game.story.current()
	var left := Look.panel(Look.CARD, 16, Vector2(24, 20))
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.5
	add_child(left)
	var v := Look.column(6)
	left.add_child(v)
	var ch: Array = Db.table("story")["chapters"]
	v.add_child(Look.eyebrow("Chapter %s   %s" % [Look.roman(int(s["ch"])), ch[int(s["ch"])]]))
	var g := Look.label(s["goal"], "semi", 36)
	g.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(g)
	v.add_child(Look.paragraph(s["hint"], 19))
	var pr := game.story.progress_text()
	if pr != "":
		v.add_child(Look.label(pr, "text_s", 18, Look.CYAN))
	v.add_child(Look.spacer())
	v.add_child(Look.eyebrow("Horizon shards", Look.DIM, 13))
	var h := Look.row(12)
	v.add_child(h)
	for id: String in SHARD_WORLDS:
		var on := id in st.shards
		var c := Look.column(2)
		c.custom_minimum_size.x = 74
		var im := Look.image("diamond", 38, Look.CYAN if on else Color(Look.FAINT, 0.35))
		im.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		c.add_child(im)
		var l := Look.label((Db.codex(id)["name"] as String).trim_prefix("The ") if on or id == "moon" or _seen(id) else "?", "text_m", 15, Look.INK if on else Look.FAINT)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		c.add_child(l)
		h.add_child(c)
	var right := Look.column(12)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(right)
	var stats := Look.panel(Look.CARD, 16, Vector2(22, 16))
	stats.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(stats)
	var sv := Look.column(7)
	stats.add_child(sv)
	var worlds := 0
	for id: String in game.world.sol.order:
		if st.codex.has(id):
			worlds += 1
	var golds := 0
	for id: String in st.runs:
		golds += 1
	for r: Array in [["map-pin", "You are at", _place()], ["world", "Worlds visited", "%d of 19" % worlds], ["book-2", "Codex", "%d of %d" % [st.codex.size(), Db.table("codex").size()]],
			["trophy", "Survey runs flown", "%d of 7" % golds], ["clock-hour-3", "Time in the suit", _time(st.play_time)]]:
		var q := Look.row(12)
		q.add_child(Look.image(r[0], 23, Look.DIM))
		q.add_child(Look.label(r[1], "text_m", 18, Look.DIM))
		q.add_child(Look.spacer())
		q.add_child(Look.label(r[2], "text_s", 18))
		sv.add_child(q)
	var go := Look.button("RESUME", "player-play", true)
	go.custom_minimum_size.y = 64
	go.pressed.connect(tablet.close)
	right.add_child(go)
	var quit := Look.button("SAVE AND QUIT TO TITLE", "home")
	quit.pressed.connect(func() -> void:
		game.save_now()
		tablet.hud.quit_to_title.emit())
	right.add_child(quit)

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
