class_name TitleScreen
extends Control
## The title, over the live view of the base.

signal chosen(what: String)            ## continue, new

const COLUMN := 330.0

var game: Game
var hud: Hud
var margins := Vector4(24, 18, 24, 18)
var _box: Wordmark
var _menu: VBoxContainer
var _shade: TextureRect
var _credits: Control
var _ask: Control
var _note: Control                     ## the graphics stepped back, or there is a journey from the first version
var _old := false
var _a := 0.0
var _going := false

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = Look.theme()
	mouse_filter = Control.MOUSE_FILTER_STOP
	_shade = TextureRect.new()
	var g := Gradient.new()
	g.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CUBIC
	g.set_color(0, Color(0.008, 0.016, 0.036, 0.80))
	g.set_color(1, Color(0.008, 0.016, 0.036, 0.0))
	g.add_point(0.5, Color(0.008, 0.016, 0.036, 0.46))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.width = 256
	gt.height = 4
	_shade.texture = gt
	_shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_shade.stretch_mode = TextureRect.STRETCH_SCALE
	_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_shade)
	_box = Wordmark.new(48)
	add_child(_box)
	_menu = Look.column(4)
	add_child(_menu)
	_note = Look.panel(Look.GLASS, 20, Vector2(20, 13))
	var words := Look.paragraph("", 16, Look.INK)
	words.custom_minimum_size.x = 330
	_note.add_child(words)
	add_child(_note)

func open() -> void:
	visible = true
	_going = false
	_a = 0.0
	modulate.a = 0.0
	_close_sub()
	for c in _menu.get_children():
		c.queue_free()
	var s := GameState.read()
	_old = s == null and Legacy.there()
	if s:
		var b := Look.button("Continue", "", true)
		b.pressed.connect(_choose.bind("continue"))
		_menu.add_child(b)
		var place: String = Db.codex(s.body).get("name", "")
		_menu.add_child(Look.gap(0))
		var l := Look.label("%s   %d of %d shards   %s" % [place, s.shards.size(), Db.shards(), _time(s.play_time)], "medium", 15, Look.DIM)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_menu.add_child(l)
		_menu.add_child(Look.gap(8))
	var n := Look.quiet("New journey", "rocket") if s else Look.button("New journey", "", true)
	n.pressed.connect(func() -> void:
		if s:
			_confirm()
		else:
			_choose("new"))
	_menu.add_child(n)
	if s == null:
		_menu.add_child(Look.gap(8))
	var o := Look.quiet("Settings", "adjustments-horizontal")
	o.pressed.connect(func() -> void: hud.tablet.open("settings", true))
	_menu.add_child(o)
	var c := Look.quiet("Credits", "info-circle")
	c.pressed.connect(_show_credits)
	_menu.add_child(c)
	for b in _menu.get_children():
		if b is Button and b != _menu.get_child(0):
			(b as Button).alignment = HORIZONTAL_ALIGNMENT_LEFT

func _time(s: float) -> String:
	return "%d h %02d min" % [int(s) / 3600, int(s) / 60 % 60] if s >= 3600.0 else "%d min" % maxi(int(s / 60.0), 1)

func _choose(what: String) -> void:
	if _going:
		return
	_going = true
	chosen.emit(what)

func close() -> void:
	_going = true

func back() -> bool:
	if _credits or _ask:
		_close_sub()
		return true
	return false

func _close_sub() -> void:
	if _credits:
		_credits.queue_free()
		_credits = null
	if _ask:
		_ask.queue_free()
		_ask = null
	_menu.visible = true
	_box.visible = true

func _confirm() -> void:
	_menu.visible = false
	var v := Look.column(8)
	v.custom_minimum_size.x = 420
	v.add_child(Look.label("Start a new journey?", "semi", 28))
	v.add_child(Look.paragraph("This replaces your saved journey.", 18))
	v.add_child(Look.gap(8))
	var h := Look.row(10)
	v.add_child(h)
	var y := Look.button("Start over", "", true)
	y.pressed.connect(func() -> void: _choose("new"))
	h.add_child(y)
	var n := Look.button("Keep my save")
	n.pressed.connect(_close_sub)
	h.add_child(n)
	add_child(v)
	_ask = v

func _show_credits() -> void:
	_close_sub()
	_menu.visible = false
	_box.visible = false
	var p := Look.panel(Look.PANEL, 26, Vector2(30, 20))
	p.add_child(credits_view(_close_sub, _show_licences))
	add_child(p)
	_credits = p

func _show_licences() -> void:
	for c in _credits.get_children():
		c.queue_free()
	var l := Licences.new()
	l.done = _show_credits
	_credits.add_child(l)

## The people and the works behind the game, in one long column.
static func credits_list(head_color := Look.DIM) -> Control:
	var t := Look.column(3)
	for s: Array in Db.table("credits")["sections"]:
		t.add_child(Look.label(s[0], "semi", 15, head_color))
		for l: String in s[1]:
			t.add_child(Look.paragraph(l, 17, Look.INK))
		t.add_child(Look.gap(14))
	return Look.scroller(t)

static func credits_view(done: Callable, licences: Callable) -> Control:
	var v := Look.column(14)
	var h := Look.row(12)
	h.add_child(Look.label("Credits", "semi", 28))
	h.add_child(Look.spacer())
	var texts := Look.button("Licences", "list-details")
	texts.custom_minimum_size.y = 52
	texts.pressed.connect(licences)
	h.add_child(texts)
	var x := Look.round_button("x")
	x.pressed.connect(done)
	h.add_child(x)
	v.add_child(h)
	v.add_child(credits_list())
	return v

func tick(dt: float) -> void:
	if hud and hud.tablet.visible and not hud.tablet.closing:
		_a = 0.0                       # the settings take a picture of what is behind them
	else:
		_a = move_toward(_a, 0.0 if _going else 1.0, dt * (2.2 if _going else 1.6))
	modulate.a = _a
	if _going and _a <= 0.0:
		visible = false
		return
	_shade.position = Vector2.ZERO
	_shade.size = Vector2(size.x * 0.66, size.y)
	var x := margins.x + 32.0
	var high := _menu.get_combined_minimum_size().y
	var top := clampf(size.y * 0.11, 0.0, 90.0) + margins.y
	_box.position = Vector2(x, top)
	_menu.position = Vector2(x - 2.0, maxf(size.y - margins.w - 22.0 - high, top + 110.0))
	_menu.size = Vector2(COLUMN, 10)
	var words := Quality.note
	if words == "" and _old:
		words = "This is a new game with a new story, so your earlier journey cannot go on. Its ore and equipment come aboard when you start."
	_note.visible = words != "" and not _credits
	(_note.get_child(0) as Label).text = words
	_note.size = Vector2.ZERO
	_note.position = size - Vector2(margins.z, margins.w) - _note.size - Vector2(10, 10)
	if _credits:
		_credits.position = Vector2(margins.x + 12.0, margins.y + 4.0)
		_credits.size = Vector2(minf(size.x - margins.x - margins.z - 24.0, 900.0), size.y - margins.y - margins.w - 8.0)
	if _ask:
		_ask.position = Vector2(x, size.y - margins.w - 32.0 - _ask.size.y)
