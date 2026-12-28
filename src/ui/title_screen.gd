class_name TitleScreen
extends Control
## The title, over the live view of the base.

signal chosen(what: String)            ## continue, new

var game: Game
var hud: Hud
var margins := Vector4(22, 16, 22, 16)
var _box: VBoxContainer
var _menu: VBoxContainer
var _shade: TextureRect
var _credits: Control
var _ask: Control
var _note: Control                     ## the graphics stepped back
var _a := 0.0
var _going := false

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = Look.theme()
	mouse_filter = Control.MOUSE_FILTER_STOP
	_shade = TextureRect.new()
	var g := Gradient.new()
	g.set_color(0, Color(0.01, 0.02, 0.045, 0.86))
	g.set_color(1, Color(0.01, 0.02, 0.045, 0.0))
	g.add_point(0.45, Color(0.01, 0.02, 0.045, 0.52))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.width = 256
	gt.height = 4
	_shade.texture = gt
	_shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_shade.stretch_mode = TextureRect.STRETCH_SCALE
	_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_shade)
	_box = Look.column(0)
	add_child(_box)
	var t := Look.label("SOLAR", "light", 84)
	t.add_theme_font_override("font", Look.spaced("light", 14))
	t.add_theme_constant_override("line_spacing", -30)
	_box.add_child(t)
	var t2 := Look.label("HORIZON", "bold", 84)
	t2.add_theme_font_override("font", Look.spaced("bold", 9))
	_box.add_child(t2)
	_box.add_theme_constant_override("separation", -42)
	_menu = Look.column(10)
	add_child(_menu)
	_note = Look.panel(Look.PANEL, 14, Vector2(18, 12))
	var words := Look.paragraph("", 17)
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
	if s:
		var b := Look.button("CONTINUE", "player-play", true)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(_choose.bind("continue"))
		_menu.add_child(b)
		var place: String = Db.codex(s.body).get("name", "")
		_menu.add_child(Look.label("%s     %d of 5 shards     %d min" % [place, s.shards.size(), maxi(int(s.play_time / 60.0), 1)], "text", 15, Look.DIM))
	var n := Look.button("NEW JOURNEY", "rocket", s == null)
	n.alignment = HORIZONTAL_ALIGNMENT_LEFT
	n.pressed.connect(func() -> void:
		if s:
			_confirm()
		else:
			_choose("new"))
	_menu.add_child(n)
	var o := Look.button("SETTINGS", "settings")
	o.alignment = HORIZONTAL_ALIGNMENT_LEFT
	o.pressed.connect(func() -> void: hud.tablet.open("settings", true))
	_menu.add_child(o)
	var c := Look.button("CREDITS", "info-circle")
	c.alignment = HORIZONTAL_ALIGNMENT_LEFT
	c.pressed.connect(_show_credits)
	_menu.add_child(c)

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
	var p := Look.panel(Look.PANEL, 18, Vector2(26, 22))
	var v := Look.column(10)
	p.add_child(v)
	v.add_child(Look.label("Start a new journey?", "semi", 30))
	var t := Look.paragraph("This replaces your saved journey.", 18)
	t.custom_minimum_size.x = 380
	v.add_child(t)
	var h := Look.row(12)
	v.add_child(h)
	var y := Look.button("START OVER", "", true)
	y.pressed.connect(func() -> void: _choose("new"))
	h.add_child(y)
	var n := Look.button("KEEP MY SAVE")
	n.pressed.connect(_close_sub)
	h.add_child(n)
	add_child(p)
	_ask = p

func _show_credits() -> void:
	_close_sub()
	_menu.visible = false
	_box.visible = false
	var p := Look.panel(Look.PANEL, 18, Vector2(28, 20))
	p.add_child(credits_view(_close_sub, _show_licences))
	add_child(p)
	_credits = p

func _show_licences() -> void:
	for c in _credits.get_children():
		c.queue_free()
	var l := Licences.new()
	l.done = _show_credits
	_credits.add_child(l)

static func credits_view(done: Callable, licences: Callable) -> Control:
	var v := Look.column(10)
	var h := Look.row(12)
	h.add_child(Look.label("Credits", "semi", 30))
	h.add_child(Look.spacer())
	var texts := Look.button("LICENCES", "list-details")
	texts.pressed.connect(licences)
	h.add_child(texts)
	var x := Look.button("CLOSE", "x")
	x.pressed.connect(done)
	h.add_child(x)
	v.add_child(h)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	var t := Look.column(4)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(t)
	for s: Array in Db.table("credits")["sections"]:
		var e := Look.eyebrow(s[0], Look.ORANGE, 14)
		t.add_child(e)
		for l: String in s[1]:
			t.add_child(Look.paragraph(l, 17, Look.INK))
		var gap := Control.new()
		gap.custom_minimum_size.y = 10
		t.add_child(gap)
	return v

func tick(dt: float) -> void:
	_a = move_toward(_a, 0.0 if _going else 1.0, dt * (2.2 if _going else 1.2))
	modulate.a = _a
	if _going and _a <= 0.0:
		visible = false
		return
	var k := clampf(size.y / 576.0, 0.8, 1.2)
	_shade.position = Vector2.ZERO
	_shade.size = Vector2(size.x * 0.62, size.y)
	var x := margins.x + 26.0
	_box.position = Vector2(x, margins.y + 6.0 * k)
	_menu.position = Vector2(x, margins.y + 214.0 * k)
	_menu.size = Vector2(320, 10)
	_note.visible = Quality.note != "" and not _credits
	(_note.get_child(0) as Label).text = Quality.note
	_note.size = Vector2.ZERO
	_note.position = size - Vector2(margins.z, margins.w) - _note.size - Vector2(14, 14)
	if _credits:
		_credits.position = Vector2(margins.x + 20.0, margins.y + 8.0)
		_credits.size = Vector2(minf(size.x - margins.x - margins.z - 40.0, 860.0), size.y - margins.y - margins.w - 16.0)
	if _ask:
		_ask.position = Vector2(x, margins.y + 214.0 * k)
