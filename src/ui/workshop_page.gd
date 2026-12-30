class_name WorkshopPage
extends HBoxContainer
## Everything the fabricator can build. On the left what there is, on the right one thing at a time.

const ORDER := ["drive", "engine", "shield", "jet", "oxygen", "laser", "scanner"]

var game: Game
var tablet: Tablet
var picked := ""
var _hold: HBoxContainer
var _list: VBoxContainer
var _info: PanelContainer

## The levels of one thing, from what came with the ship to the best there is.
class Ladder extends Control:
	var names: Array = []
	var at := 0

	func _init(names_: Array, at_: int) -> void:
		names = names_
		at = at_
		custom_minimum_size = Vector2(0, 46)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var n := names.size()
		var w := size.x / n
		for i in n:
			var c := Vector2(w * i + 8.0, 11.0)
			if i < n - 1:
				draw_line(c + Vector2(11.0, 0), c + Vector2(w - 11.0, 0), Look.INK if i < at else Color(Look.INK, 0.24), 2.0, true)
			if i <= at:
				Look.disc(self, "disc", c, 6.0, Look.INK)
			else:
				draw_arc(c, 5.5, 0, TAU, 32, Look.ORANGE if i == at + 1 else Color(Look.INK, 0.40), 2.0, true)
			Look.write(self, Vector2(w * i + 1.0, 39.0), names[i], 14, Look.INK if i == at else Look.ORANGE if i == at + 1 else Look.FAINT, "semi", 0.0, false)

func head() -> Control:
	return _hold

func _ready() -> void:
	add_theme_constant_override("separation", 18)
	_hold = Look.row(16)
	_hold.alignment = BoxContainer.ALIGNMENT_END
	_hold.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list = Look.column(6)
	var s := Look.scroller(_list)
	s.size_flags_stretch_ratio = 0.8
	add_child(s)
	_info = Look.panel(Look.CARD, 24, Vector2(28, 22))
	_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_info)
	if picked == "" and game.tracked:
		picked = game.tracked_upgrade
	if picked == "":
		var st := game.story.current()
		picked = st["upgrade"] if st["kind"] == "craft" else "drive"
	_fill()

func _fill() -> void:
	for box: Node in [_hold, _list, _info]:
		for c in box.get_children():
			c.queue_free()
	for id: String in Db.table("items"):
		var n := game.state.count(id)
		if n > 0 or game.state.codex.has(id):
			var h := Look.row(6)
			h.add_child(chip(id, 28.0))
			h.add_child(Look.label(str(n), "num_s", 18, Look.INK if n > 0 else Look.FAINT))
			_hold.add_child(h)
	if _hold.get_child_count() == 0:
		_hold.add_child(Look.label("The hold is empty", "medium", 16, Look.DIM))
	var st := game.story.current()
	for id: String in ORDER + ["paint"]:
		_list.add_child(_row(id, st["kind"] == "craft" and st["upgrade"] == id))
	_info.add_child(_paint() if picked == "paint" else _thing(picked))

## A mineral: its sign on a disc of its colour.
static func chip(id: String, px: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(px, px)
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var t: String = Db.item(id)["symbol"]
	c.draw.connect(func() -> void:
		var fs := roundi(px * (0.46 if t.length() < 3 else 0.36))
		Look.disc(c, "disc", c.size * 0.5, px * 0.5, Color(Db.item_color(id), 0.92))
		Look.write(c, Vector2(px * 0.5, c.size.y * 0.5 + fs * 0.36), t, fs, Look.DARK, "bold", 0.5, false))
	return c

func _row(id: String, wanted: bool) -> Button:
	var paint := id == "paint"
	var u := Db.upgrade(id) if not paint else {"name": "Paint", "icon": "palette"}
	var on := id == picked
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 53)
	b.set_meta("id", id)
	for k: String in ["normal", "hover", "pressed"]:
		b.add_theme_stylebox_override(k, Look.box(Look.CARD_HI if on else Look.CARD, 16))
	Look._click(b)
	b.pressed.connect(func() -> void:
		picked = id
		_fill.call_deferred())
	var h := Look.row(14)
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 18
	h.offset_right = -18
	b.add_child(h)
	h.add_child(Look.image(u["icon"], 24, Look.INK if on else Look.DIM))
	h.add_child(Look.label(u["name"], "semi", 18, Look.INK if on else Look.DIM))
	h.add_child(Look.spacer())
	if paint:
		return b
	var next := game.state.next_tier(id)
	var ready_ := not next.is_empty() and game.state.can_afford(next["cost"])
	h.add_child(Look.label(u["tiers"][game.state.tier(id)]["name"], "medium", 15, Look.FAINT))
	if wanted or ready_ or next.is_empty():
		h.add_child(Look.image("check" if next.is_empty() else "chevron-up", 20, Look.GREEN if next.is_empty() else Look.ORANGE))
	return b

func _title(icon: String, name_: String, what: String) -> Control:
	var h := Look.row(16)
	h.add_child(Look.image(icon, 42, Look.INK))
	var v := Look.column(-2)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(Look.label(name_, "semi", 26))
	v.add_child(Look.paragraph(what, 16))
	h.add_child(v)
	return h

func _thing(id: String) -> Control:
	var u := Db.upgrade(id)
	var tiers: Array = u["tiers"]
	var t := game.state.tier(id)
	var next := game.state.next_tier(id)
	var v := Look.column(8)
	v.add_child(_title(u["icon"], u["name"], u["desc"]))
	v.add_child(Look.gap(4))
	v.add_child(Ladder.new(tiers.map(func(q: Dictionary) -> String: return q["name"]), t))
	v.add_child(Look.gap(4))
	if next.is_empty():
		v.add_child(Look.label(tiers[t]["text"], "medium", 19))
		v.add_child(Look.spacer())
		var d := Look.row(8)
		d.add_child(Look.image("circle-check", 24, Look.GREEN))
		d.add_child(Look.label("Nothing better can be built", "semi", 18, Look.GREEN))
		v.add_child(d)
		return v
	v.add_child(Look.fact("Now", tiers[t]["text"]))
	v.add_child(Look.fact(next["name"], next["text"]))
	if next.has("fitting"):
		v.add_child(Look.fact("Ship change" if u["group"] == "ship" else "Suit change", next["fitting"]))
	v.add_child(Look.rule())
	for k: String in next["cost"]:
		var need := int(next["cost"][k])
		var have := game.state.count(k)
		var h := Look.row(12)
		h.add_child(chip(k, 30.0))
		h.add_child(Look.label(Db.item(k)["name"], "medium", 18))
		h.add_child(Look.spacer())
		h.add_child(Look.label("%d of %d" % [mini(have, need), need], "num_s", 18, Look.GREEN if have >= need else Look.INK))
		v.add_child(h)
	v.add_child(Look.spacer())
	var ok := game.state.can_afford(next["cost"])
	if not ok:
		var actions := Look.row(8)
		for item: String in next["cost"]:
			var active := game.tracked and game.tracked.item == item and game.tracked_upgrade == id
			if not active and (game.state.count(item) >= int(next["cost"][item]) or not game.local_deposit(item)):
				continue
			var find := Look.button("Stop tracking" if active else "Find " + str(Db.item(item)["name"]), "map-pin")
			find.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			find.pressed.connect(_find.bind(id, item, active))
			actions.add_child(find)
		if actions.get_child_count() > 0:
			v.add_child(actions)
			return v
		actions.free()
	var b := Look.button("Build " + next["name"] if ok else "Not enough in the hold", "", ok)
	b.disabled = not ok
	b.pressed.connect(func() -> void:
		if game.state.buy(id):
			Settings.buzz(120, 0.8)
			_fill.call_deferred())
	v.add_child(b)
	return v

func _find(id: String, item: String, active: bool) -> void:
	if active:
		game.stop_tracking()
	else:
		game.track(id, item)
	tablet.close()

func _paint() -> Control:
	var v := Look.column(8)
	v.add_child(_title("palette", "Paint", "For the ship and the suit, free of charge."))
	v.add_child(Look.spacer())
	var g := GridContainer.new()
	g.columns = 5
	g.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	g.add_theme_constant_override("h_separation", 26)
	g.add_theme_constant_override("v_separation", 22)
	v.add_child(g)
	var all := game.state.echoes.size() >= Db.waystones().size()
	var done := game.state.expeditions_done()
	var count := Db.expeditions().size()
	for i in Game.ACCENTS.size():
		var c: Color = Color(0.95, 0.42, 0.10) if i == 0 else Game.ACCENTS[i]
		var open := (i != Game.REWARD or all) and (i != Game.ROSE or done >= 1) and (i != Game.AURORA or done == count)
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(72, 72)
		b.disabled = not open
		for k: String in ["normal", "hover", "pressed", "disabled"]:
			b.add_theme_stylebox_override(k, StyleBoxEmpty.new())
		b.draw.connect(func() -> void:
			var m := b.size * 0.5
			var on := game.state.accent == i
			Look.disc(b, "disc", m, 27.0 if on else 31.0, c if open else Color(c, 0.30))
			b.draw_arc(m, 34.0 if on else 31.0, 0, TAU, 64, Look.INK if on else Color(Look.INK, 0.22), 3.0 if on else 1.4, true)
			if not open:
				Look.draw_icon(b, "lock", m, 24.0, Look.INK))
		Look._click(b)
		b.pressed.connect(func() -> void:
			game.state.accent = i
			game.ship.set_accent(Game.ACCENTS[i])
			game.hero.set_accent(Game.ACCENTS[i])
			game.save_soon()
			_fill.call_deferred())
		g.add_child(b)
	v.add_child(Look.spacer())
	var l := Look.label("Turquoise   ·   %d / %d waystones\nRose   ·   1 expedition     Aurora   ·   %d / %d expeditions" % [game.state.echoes.size(), Db.waystones().size(), done, count], "text", 16, Look.DIM)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(l)
	return v
