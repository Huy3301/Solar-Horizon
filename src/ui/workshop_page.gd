class_name WorkshopPage
extends VBoxContainer
## Everything the fabricator can build, and what is in the hold.

var game: Game
var tablet: Tablet
var _grid: GridContainer
var _hold: HBoxContainer

const ORDER := ["drive", "engine", "shield", "jet", "oxygen", "laser", "scanner"]

func _ready() -> void:
	add_theme_constant_override("separation", 12)
	_hold = Look.row(8)
	add_child(_hold)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(sc)
	_grid = GridContainer.new()
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 12)
	_grid.add_theme_constant_override("v_separation", 12)
	sc.add_child(_grid)
	_fill()

func tick(_dt: float) -> void:
	var c := 4 if size.x > 1090.0 else 3
	if _grid.columns != c:
		_grid.columns = c

func _fill() -> void:
	for c in _hold.get_children():
		c.queue_free()
	for c in _grid.get_children():
		c.queue_free()
	for id: String in Db.table("items"):
		var n := game.state.count(id)
		var known := n > 0 or game.state.codex.has(id)
		var p := Look.panel(Color(Look.CARD, 0.75 if known else 0.35), 10, Vector2(11, 5))
		p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var h := Look.row(8)
		h.alignment = BoxContainer.ALIGNMENT_CENTER
		p.add_child(h)
		h.add_child(_chip(id, 26 if known else 0))
		var v := Look.column(-3)
		v.add_child(Look.label(str(n) if known else "?", "semi", 21, Look.INK if n > 0 else Look.FAINT))
		v.add_child(Look.label((Db.item(id)["name"] as String) if known else "Unknown", "text", 13, Look.DIM if known else Look.FAINT))
		h.add_child(v)
		_hold.add_child(p)
	var st := game.story.current()
	for id: String in ORDER:
		_grid.add_child(_card(id, st["kind"] == "craft" and st["upgrade"] == id))
	_grid.add_child(_paint())

func _chip(id: String, px: int) -> Control:
	var c := Db.item_color(id)
	var l := Look.label(Db.item(id)["symbol"], "bold", 14 if (Db.item(id)["symbol"] as String).length() < 3 else 11, c)
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var s := Look.box(Color(c.r * 0.18, c.g * 0.18, c.b * 0.18, 0.9), 8, Color(c, 0.7), 1, Vector2(4, 1))
	p.add_theme_stylebox_override("panel", s)
	p.custom_minimum_size = Vector2(30, 26)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	p.add_child(l)
	p.visible = px > 0
	return p

func _card(id: String, wanted: bool) -> Control:
	var u := Db.upgrade(id)
	var t := game.state.tier(id)
	var next := game.state.next_tier(id)
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", Look.box(Look.CARD, 14, Look.ORANGE if wanted else Color.TRANSPARENT, 2, Vector2(14, 11)))
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.custom_minimum_size = Vector2(0, 186)
	var v := Look.column(3)
	p.add_child(v)
	var h := Look.row(10)
	v.add_child(h)
	h.add_child(Look.image(u["icon"], 28, Look.ORANGE if wanted else Look.CYAN))
	var hv := Look.column(-3)
	h.add_child(hv)
	hv.add_child(Look.label(u["name"], "text_s", 18))
	var pips := Look.row(4)
	var tiers: Array = u["tiers"]
	for i in tiers.size():
		var r := ColorRect.new()
		r.custom_minimum_size = Vector2(16, 4)
		r.color = Look.CYAN if i <= t else Color(Look.LINE, 0.35)
		r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		pips.add_child(r)
	pips.add_child(Look.label("  " + (tiers[t]["name"] as String), "text", 13, Look.DIM))
	hv.add_child(pips)
	var what := Look.paragraph(("%s: %s" % [next["name"], next["text"]]) if not next.is_empty() else "%s. Nothing better can be built." % tiers[t]["text"], 15)
	what.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(what)
	if next.is_empty():
		var d := Look.row(6)
		d.add_child(Look.image("check", 20, Look.GREEN))
		d.add_child(Look.label("Fully upgraded", "text_m", 16, Look.GREEN))
		v.add_child(d)
		return p
	var cost := Look.row(10)
	v.add_child(cost)
	for k: String in next["cost"]:
		var need := int(next["cost"][k])
		var have := game.state.count(k)
		cost.add_child(_chip(k, 24))
		cost.add_child(Look.label("%d/%d" % [mini(have, need), need], "semi", 18, Look.INK if have >= need else Look.RED.lightened(0.25)))
	var ok := game.state.can_afford(next["cost"])
	var b := Look.button("BUILD " + (next["name"] as String).to_upper(), "", ok)
	b.custom_minimum_size.y = 48
	b.add_theme_font_size_override("font_size", 18)
	b.disabled = not ok
	b.pressed.connect(func() -> void:
		if game.state.buy(id):
			Settings.buzz(120, 0.8)
			_fill.call_deferred())
	v.add_child(b)
	return p

func _paint() -> Control:
	var p := Look.panel(Look.CARD, 14, Vector2(14, 11))
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.custom_minimum_size = Vector2(0, 186)
	var v := Look.column(8)
	p.add_child(v)
	var h := Look.row(10)
	h.add_child(Look.image("palette", 28, Look.CYAN))
	h.add_child(Look.label("Paint", "text_s", 18))
	v.add_child(h)
	v.add_child(Look.paragraph("Ship and suit, free of charge", 15))
	var g := GridContainer.new()
	g.columns = 4
	g.add_theme_constant_override("h_separation", 8)
	g.add_theme_constant_override("v_separation", 8)
	v.add_child(g)
	for i in Game.ACCENTS.size():
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(46, 48)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var c: Color = Color(0.95, 0.42, 0.10) if i == 0 else Game.ACCENTS[i]
		var on := game.state.accent == i
		for k: String in ["normal", "hover", "pressed"]:
			b.add_theme_stylebox_override(k, Look.box(c, 10, Look.INK if on else Color(1, 1, 1, 0.15), 3 if on else 1, Vector2(4, 4)))
		b.pressed.connect(func() -> void:
			game.state.accent = i
			game.ship.set_accent(Game.ACCENTS[i])
			game.hero.set_accent(Game.ACCENTS[i])
			Sfx.play("tick")
			game.save_soon()
			_fill.call_deferred())
		g.add_child(b)
	return p
