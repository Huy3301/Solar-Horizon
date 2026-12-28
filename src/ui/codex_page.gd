class_name CodexPage
extends HBoxContainer
## Everything found so far. Undiscovered entries stay as question marks.

var game: Game
var tablet: Tablet
var picked := ""
var _grid: GridContainer
var _info: PanelContainer
var _cat := "all"
var _chips: HBoxContainer
var _globe: GlobeIcon
var _t := 0.0

const CATS := [["all", "ALL"], ["world", "WORLDS"], ["machine", "MACHINES"], ["place", "PLACES"], ["mineral", "MINERALS"], ["life", "LIFE"], ["relic", "RELICS"]]
const ICONS := {"world": "world", "machine": "satellite", "place": "map-pin", "mineral": "hexagon", "life": "leaf", "relic": "diamond"}

func _ready() -> void:
	add_theme_constant_override("separation", 16)
	var left := Look.column(10)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.9
	add_child(left)
	_chips = Look.row(6)
	left.add_child(_chips)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left.add_child(sc)
	_grid = GridContainer.new()
	_grid.columns = 3
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 8)
	_grid.add_theme_constant_override("v_separation", 8)
	sc.add_child(_grid)
	_info = Look.panel(Look.CARD, 16, Vector2(22, 18))
	_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_info)
	for id: String in Db.table("codex"):
		if game.state.codex.has(id):
			picked = id
	_fill()
	_show()

func _fill() -> void:
	for c in _chips.get_children():
		c.queue_free()
	for c in _grid.get_children():
		c.queue_free()
	for c: Array in CATS:
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.text = c[1]
		b.custom_minimum_size.y = 46
		b.add_theme_font_size_override("font_size", 16)
		var on: bool = _cat == c[0]
		for k: String in ["normal", "hover"]:
			b.add_theme_stylebox_override(k, Look.box(Look.INK if on else Look.CARD, 23, Color.TRANSPARENT, 1, Vector2(13, 6)))
			b.add_theme_color_override("font_color" if k == "normal" else "font_hover_color", Color(0.05, 0.07, 0.1) if on else Look.DIM)
		b.pressed.connect(func() -> void:
			_cat = c[0]
			Sfx.play("tick")
			_fill.call_deferred())
		_chips.add_child(b)
	var t := Db.table("codex")
	for id: String in t:
		var e: Dictionary = t[id]
		if _cat != "all" and e["cat"] != _cat:
			continue
		var known := game.state.codex.has(id)
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.text = e["name"] if known else "???"
		b.icon = Look.icon(ICONS[e["cat"]])
		b.expand_icon = true
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		b.custom_minimum_size = Vector2(0, 54)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_override("font", Look.font("text_m"))
		b.add_theme_font_size_override("font_size", 17)
		b.add_theme_constant_override("icon_max_width", 22)
		b.disabled = not known
		var bg := Look.box(Look.CARD_HI if id == picked else Color(Look.CARD, 0.8), 10, Look.ORANGE if id == picked else Color.TRANSPARENT, 2, Vector2(13, 8))
		b.add_theme_stylebox_override("normal", bg)
		b.add_theme_stylebox_override("hover", bg)
		b.add_theme_color_override("icon_normal_color", _color(id, e))
		b.pressed.connect(func() -> void:
			picked = id
			Sfx.play("tick")
			_fill.call_deferred()
			_show())
		_grid.add_child(b)

func _color(id: String, e: Dictionary) -> Color:
	return Db.item_color(id) if e["cat"] == "mineral" else {"world": Look.CYAN, "machine": Look.INK, "place": Look.ORANGE, "life": Look.GREEN, "relic": Color(0.62, 0.72, 1.0)}.get(e["cat"], Look.INK)

func _show() -> void:
	for c in _info.get_children():
		c.queue_free()
	_globe = null
	var v := Look.column(6)
	_info.add_child(v)
	if picked == "":
		v.add_child(Look.label("Nothing here yet", "semi", 26))
		v.add_child(Look.paragraph("Scan things. Land on things. They will turn up here.", 18))
		return
	var e := Db.codex(picked)
	if e["cat"] == "world":
		_globe = GlobeIcon.new(picked, 168)
		_globe.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		v.add_child(_globe)
	else:
		var im := Look.image(ICONS[e["cat"]], 66, _color(picked, e))
		im.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		v.add_child(im)
	v.add_child(Look.eyebrow({"world": "World", "machine": "Machine", "place": "Place", "mineral": "Mineral", "life": "Life", "relic": "Relic"}[e["cat"]], Look.ORANGE, 13))
	var n := Look.label(e["name"], "semi", 30)
	n.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(n)
	v.add_child(Look.paragraph(e["text"], 19, Look.INK))
	v.add_child(Look.spacer())
	v.add_child(Look.label("%d of %d found" % [game.state.codex.size(), Db.table("codex").size()], "text", 15, Look.FAINT))

func tick(dt: float) -> void:
	_t += dt
	if _globe:
		_globe.set_spin(_t * 0.25)
