class_name ExpeditionPage
extends HBoxContainer
## Pick a field expedition, review its readings, or take it to the nav computer.

var game: Game
var tablet: Tablet
var picked := ""

var _entries := Look.column(6)
var _details := Look.column(10)

func _ready() -> void:
	add_theme_constant_override("separation", 18)
	var catalog := Db.expeditions()
	if picked not in catalog and picked != Freighter.ID:
		picked = game.state.expedition
	if picked not in catalog and picked != Freighter.ID:
		var here := game.world.ref.id
		picked = here if here in catalog else catalog[0]
		if here not in catalog:
			for body: String in catalog:
				if game.state.can_reach(body) and not game.state.missing_signals(body).is_empty():
					picked = body
					break
	var index := Look.column(10)
	index.custom_minimum_size.x = 216
	index.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	index.add_child(Look.label("Field logs   %d / %d" % [game.state.expeditions_done(), catalog.size()], "num_s", 17, Look.CYAN))
	index.add_child(Look.scroller(_entries))
	add_child(index)
	var card := Look.panel(Look.CARD, 24, Vector2(22, 18))
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_stretch_ratio = 2.1
	card.add_child(_details)
	add_child(card)
	_fill()

func _fill() -> void:
	for c in _entries.get_children() + _details.get_children():
		c.get_parent().remove_child(c)
		c.queue_free()
	var orbital := Look.button("Orbital log", "rocket", picked == Freighter.ID)
	orbital.alignment = HORIZONTAL_ALIGNMENT_LEFT
	orbital.pressed.connect(func() -> void:
		picked = Freighter.ID
		_fill.call_deferred())
	_entries.add_child(orbital)
	for body: String in Db.expeditions():
		var entry: Dictionary = Db.site(body)["expedition"]
		var world_name: String = Db.codex(body)["name"]
		var icon := "check" if game.state.missing_signals(body).is_empty() else "radar-2"
		var b := Look.button("%s\n%s" % [entry["name"], world_name], icon, body == picked)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_size_override("font_size", 16)
		b.add_theme_constant_override("icon_max_width", 20)
		b.set_meta("expedition", body)
		b.pressed.connect(func() -> void:
			picked = body
			_fill.call_deferred())
		_entries.add_child(b)
	if picked == Freighter.ID:
		_orbital_log()
		return
	var site_data := Db.site(picked)
	var field: Dictionary = site_data["expedition"]
	var readings: Array = field["sites"]
	var missing := game.state.missing_signals(picked)
	_details.add_child(Look.eyebrow(site_data["name"], Look.CYAN, 14))
	_details.add_child(Look.paragraph(field["name"], 29, Look.INK))
	var log := Look.column(8)
	_details.add_child(Look.scroller(log))
	log.add_child(Look.paragraph(field["brief"], 17))
	log.add_child(Look.fact("Readings", "%d / %d" % [readings.size() - missing.size(), readings.size()]))
	for i in readings.size():
		var id: String = readings[i]
		var known := id not in missing
		if known:
			log.add_child(Look.label(Db.codex(id)["name"], "semi", 17, Look.CYAN))
			log.add_child(Look.paragraph(Db.codex(id)["text"], 16))
		else:
			log.add_child(Look.label("Signal %d unread" % (i + 1), "text", 16, Look.FAINT))
	log.add_child(Look.rule())
	log.add_child(Look.fact("Reward earned" if missing.is_empty() else "Reward", "+4 " + str(Db.item(field["reward"])["name"])))
	if game.state.expedition == picked:
		var status := "The next unread signal is marked." if game.signal_target else "Tracking this expedition. The walk resumes on foot near the landing site."
		log.add_child(Look.paragraph(status, 16, Look.ORANGE))
	elif not missing.is_empty():
		var done := game.state.expeditions_done()
		var paint := "Finish your first expedition for Rose paint." if done == 0 else "Finish all six for Aurora paint."
		log.add_child(Look.paragraph(paint, 16))
	var actions := Look.row(6)
	_details.add_child(actions)
	var map := Look.quiet("Map", "planet")
	map.pressed.connect(func() -> void: tablet.show_page("map", picked))
	actions.add_child(map)
	actions.add_child(Look.spacer())
	if game.state.expedition == picked:
		var stop := Look.quiet("Stop tracking")
		stop.pressed.connect(func() -> void:
			game.clear_expedition()
			_fill.call_deferred())
		actions.add_child(stop)
	if not missing.is_empty():
		actions.add_child(_main_action())

func _main_action() -> Button:
	var nearby := picked == game.world.ref.id and game.near_site(Game.NEAR)
	if not nearby and not game.state.can_reach(picked):
		var tier: String = Db.upgrade("drive")["tiers"][Db.drive_tier(picked)]["name"]
		var locked := Look.button("Needs Drive " + tier, "", true)
		locked.pressed.connect(func() -> void: tablet.show_page("workshop", "drive"))
		return locked
	var title := "Set course"
	var hint := "Tap Drive to go"
	if nearby:
		if game.on_foot:
			title = "Resume walk" if game.signal_target else "Track signal"
			hint = "" if game.can_explore() else "The walk resumes after the timed relay"
		else:
			title = "Track on landing"
			hint = "Step out near the landing site"
	elif game.on_foot or game.ship.phase == Ship.Phase.LANDED:
		hint = "Take off, then tap Drive"
	elif game.ship.phase == Ship.Phase.DRIVE:
		hint = "Drive route updated"
	var b := Look.button(title, "", true)
	b.pressed.connect(func() -> void:
		if game.follow_expedition(picked):
			tablet.close()
			if hint != "":
				tablet.hud.toast("info", Db.site(picked)["expedition"]["name"], hint))
	return b

func _orbital_log() -> void:
	var st := game.state
	var route := Aurora.ID
	var next := "Dock at AURORA above Earth and listen at the Flight Control desk."
	var cargo := "Awaiting assignment"
	var title := "Last light"
	if st.codex.has("mayday"):
		next = "Look for the console that matches Vale's distress signal."
	if st.codex.has("kestrel"):
		title = "The Silent Freighter"
		next = "Return to the Flight Control desk for Vale's briefing."
		var m := st.meridian
		if m.stage in [Meridian.Stage.SEARCH, Meridian.Stage.IDENTIFIED, Meridian.Stage.OPEN]:
			route = Freighter.ID
			cargo = "On Meridian"
		match m.stage:
			Meridian.Stage.SEARCH:
				next = "Dock at the wreck above Mars. Find MH-17 by the landing circle."
			Meridian.Stage.IDENTIFIED:
				next = "Cut the vented hatch. The gauge must read zero.   %d%% cut" % floori(100.0 * m.cut_seconds / Meridian.CUT_SECONDS)
			Meridian.Stage.OPEN:
				next = "Lift the relay from the exposed mount on Meridian."
			Meridian.Stage.ABOARD:
				next = "Install the relay at the central desk in Flight Control."
				cargo = "Aboard Horizon   ·   protected"
			Meridian.Stage.INSTALLED:
				next = "Traffic restored. The display at AURORA is live again."
				cargo = "Installed at AURORA"
	_details.add_child(Look.eyebrow("Orbital log", Look.CYAN, 14))
	_details.add_child(Look.paragraph(title, 29, Look.INK))
	var log := Look.column(8)
	_details.add_child(Look.scroller(log))
	log.add_child(Look.paragraph(next, 18, Look.ORANGE))
	if st.codex.has("kestrel"):
		log.add_child(Look.fact("Traffic relay", cargo))
	for key: String in ["traffic", "mh17", "manifest", "kestrel", "mayday"]:
		if st.codex.has(key):
			log.add_child(Look.rule())
			log.add_child(Look.label(Db.codex(key)["name"], "semi", 17, Look.CYAN))
			log.add_child(Look.paragraph(Db.codex(key)["text"], 16))
	var actions := Look.row(6)
	_details.add_child(actions)
	var map := Look.quiet("Map", "planet")
	map.pressed.connect(func() -> void: tablet.show_page("map", OrbitalDock.body(route)))
	actions.add_child(map)
	actions.add_child(Look.spacer())
	if not game.can_visit(route):
		var upgrade := Look.button("Upgrade Drive", "", true)
		upgrade.pressed.connect(func() -> void: tablet.show_page("workshop", "drive"))
		actions.add_child(upgrade)
	elif game.docked() and game.station.route == route:
		var resume := Look.button("Resume", "", true)
		resume.pressed.connect(tablet.close)
		actions.add_child(resume)
	else:
		var plot := Look.button("Plot " + game.course_name(route), "", true)
		plot.pressed.connect(func() -> void:
			if game.set_course(route):
				tablet.close())
		actions.add_child(plot)
