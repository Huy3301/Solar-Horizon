class_name CodexPage
extends HBoxContainer
## Everything found so far, and how much there still is to find.

const CATS := [["all", "All"], ["world", "Worlds"], ["place", "Places"], ["machine", "Machines"], ["mineral", "Minerals"], ["life", "Life"], ["relic", "Relics"]]
const KIND := {"world": "World", "machine": "Machine", "place": "Place", "mineral": "Mineral", "life": "Life", "relic": "Relic"}
const ICONS := {"world": "planet", "machine": "satellite", "place": "map-pin", "mineral": "hexagon", "life": "leaf", "relic": "diamond"}
const HOW := {"world": "Not visited yet. The map shows the way.", "machine": "Somebody left it out there. Scan it when you find it.", "place": "Land there and look around.",
	"mineral": "Still in the ground somewhere. A scan shows deposits.", "life": "Something is alive out there. Scan it when you find it.", "relic": "Nobody knows yet what it is."}

var game: Game
var tablet: Tablet
var picked := ""
var _head: HBoxContainer
var _segments: Look.Segments
var _grid: GridContainer
var _info: PanelContainer
var _globe: GlobeIcon
var _t := 0.0

func head() -> Control:
	return _head

func _ready() -> void:
	add_theme_constant_override("separation", 18)
	_head = Look.row(16)
	_head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_segments = Look.Segments.new(CATS.map(func(c: Array) -> String: return c[1]), 0, 15, 13)
	_segments.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_segments.picked.connect(func(_i: int) -> void: _fill.call_deferred())
	_head.add_child(_segments)
	_head.add_child(Look.spacer())
	_head.add_child(Look.label("%d of %d" % [game.state.codex.size(), Db.table("codex").size()], "num_s", 17, Look.DIM))
	_grid = GridContainer.new()
	_grid.columns = 3
	_grid.add_theme_constant_override("h_separation", 8)
	_grid.add_theme_constant_override("v_separation", 8)
	var s := Look.scroller(_grid)
	s.size_flags_stretch_ratio = 1.9
	add_child(s)
	_info = Look.panel(Look.CARD, 24, Vector2(26, 20))
	_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_info)
	if picked == "":
		for id: String in Db.table("codex"):
			if game.state.codex.has(id):
				picked = id
	_fill()
	_show()

func _fill() -> void:
	for c in _grid.get_children():
		c.queue_free()
	var cat: String = CATS[_segments.at][0]
	var t := Db.table("codex")
	for id: String in t:
		var e: Dictionary = t[id]
		if cat != "all" and e["cat"] != cat:
			continue
		var known := game.state.codex.has(id)
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.text = e["name"] if known or e["cat"] == "world" else "Unknown"
		b.icon = Look.icon(ICONS[e["cat"]])
		b.expand_icon = true
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		b.custom_minimum_size = Vector2(0, 54)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_override("font", Look.font("medium"))
		b.add_theme_font_size_override("font_size", 16)
		b.add_theme_constant_override("icon_max_width", 22)
		var on := id == picked
		for k: String in ["normal", "hover", "pressed"]:
			b.add_theme_stylebox_override(k, Look.box(Look.CARD_HI if on else Look.CARD if known else Look.fade(Look.CARD, 0.5), 16, Color.TRANSPARENT, 1, Vector2(15, 8)))
		for k: String in ["font_color", "font_hover_color", "font_pressed_color"]:
			b.add_theme_color_override(k, Look.INK if known else Look.fade(Look.FAINT, 0.8))
		for k: String in ["icon_normal_color", "icon_hover_color", "icon_pressed_color"]:
			b.add_theme_color_override(k, _color(id, e) if known else Look.fade(Look.FAINT, 0.6))
		Look._click(b)
		b.pressed.connect(func() -> void:
			picked = id
			_fill.call_deferred()
			_show())
		_grid.add_child(b)

func _color(id: String, e: Dictionary) -> Color:
	return Db.item_color(e.get("item", id)) if e["cat"] == "mineral" else {"world": Look.CYAN, "life": Look.GREEN, "relic": Color(0.72, 0.78, 1.0)}.get(e["cat"], Look.INK)

func _show() -> void:
	for c in _info.get_children():
		c.queue_free()
	_globe = null
	var v := Look.column(5)
	_info.add_child(v)
	if picked == "":
		v.add_child(Look.label("Nothing here yet", "semi", 26))
		v.add_child(Look.paragraph("Scan things. Land on things. They will turn up here.", 18))
		return
	var e := Db.codex(picked)
	var known := game.state.codex.has(picked)
	var world: bool = e["cat"] == "world"
	if world:
		_globe = GlobeIcon.new(picked, 176)
		_globe.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_globe.set_dim(0.0 if known else 0.6)
		v.add_child(_globe)
	else:
		v.add_child(Look.gap(2))
		var im := Look.image(ICONS[e["cat"]], 56, _color(picked, e) if known else Look.FAINT)
		im.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		v.add_child(im)
		v.add_child(Look.gap(4))
	v.add_child(Look.label(KIND[e["cat"]], "semi", 15, Look.DIM))
	var n := Look.label(e["name"] if known or world else "Unknown", "semi", 28)
	n.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	n.add_theme_constant_override("line_spacing", -3)
	v.add_child(n)
	var t := Look.paragraph(e["text"] if known else HOW[e["cat"]], 17, Look.INK if known else Look.DIM)
	v.add_child(Look.scroller(t))
	if world and picked != "sun":
		var b := Look.button("Show on the map")
		b.pressed.connect(func() -> void: tablet.show_page("map", picked))
		v.add_child(b)

func tick(dt: float) -> void:
	_t += dt
	if _globe:
		_globe.set_spin(_t * 0.25)
