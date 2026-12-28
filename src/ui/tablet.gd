class_name Tablet
extends Control
## The full-screen menu: mission, map, workshop, codex, settings. The game stands still behind it.

const TABS := [["mission", "home", "MISSION"], ["map", "map-2", "MAP"], ["workshop", "tools", "WORKSHOP"], ["codex", "book-2", "CODEX"], ["settings", "settings", "SETTINGS"]]

var game: Game
var hud: Hud
var margins := Vector4(22, 16, 22, 16)
var current := ""
var from_title := false

var _body: MarginContainer
var _bar: HBoxContainer
var _tabs: Dictionary = {}
var _page: Control
var _bg: ColorRect
var _a := 0.0
var closing := false

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = Look.theme()
	mouse_filter = Control.MOUSE_FILTER_STOP
	_bg = ColorRect.new()
	_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/menu_bg.gdshader")
	_bg.material = m
	add_child(_bg)
	_bar = Look.row(6)
	add_child(_bar)
	_body = MarginContainer.new()
	add_child(_body)

func _build_bar() -> void:
	for c in _bar.get_children():
		c.queue_free()
	_tabs.clear()
	for t: Array in TABS:
		if from_title and t[0] != "settings":
			continue
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.text = t[2]
		b.icon = Look.icon(t[1])         # not expanded: then it would only get the room the word leaves
		b.custom_minimum_size = Vector2(0, 54)
		b.add_theme_constant_override("icon_max_width", 22)
		b.add_theme_font_size_override("font_size", 19)
		b.pressed.connect(func() -> void:
			Sfx.play("tick")
			show_page(t[0]))
		_bar.add_child(b)
		_tabs[t[0]] = b
	_bar.add_child(Look.spacer())
	var x := Button.new()
	x.focus_mode = Control.FOCUS_NONE
	x.icon = Look.icon("x")
	x.expand_icon = true
	x.custom_minimum_size = Vector2(64, 54)
	x.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	x.pressed.connect(func() -> void:
		Sfx.play("tick")
		close())
	_bar.add_child(x)

func _style_tabs() -> void:
	for k: String in _tabs:
		var b: Button = _tabs[k]
		var on := k == current
		var s := Look.box(Look.CARD_HI if on else Color.TRANSPARENT, 12, Color.TRANSPARENT, 1, Vector2(16, 10))
		if on:
			s.border_color = Look.ORANGE
			s.border_width_bottom = 3
		b.add_theme_stylebox_override("normal", s)
		b.add_theme_stylebox_override("hover", s)
		b.add_theme_color_override("font_color", Look.INK if on else Look.DIM)
		b.add_theme_color_override("icon_normal_color", Look.ORANGE if on else Look.DIM)

func open(page: String, title := false) -> void:
	from_title = title
	closing = false
	visible = true
	_build_bar()
	show_page(page)
	Sfx.quiet(true)

func close() -> void:
	if closing or not visible:
		return
	closing = true
	Settings.save()
	Sfx.quiet(false)

func show_page(id: String) -> void:
	current = id
	for c in _body.get_children():
		c.queue_free()
	match id:
		"map": _page = MapPage.new()
		"workshop": _page = WorkshopPage.new()
		"codex": _page = CodexPage.new()
		"settings": _page = SettingsPage.new()
		_: _page = MissionPage.new()
	_page.set("game", game)
	_page.set("tablet", self)
	_page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_child(_page)
	_style_tabs()

func tick(dt: float) -> void:
	_a = move_toward(_a, 0.0 if closing else 1.0, dt * 6.0)
	modulate.a = smoothstep(0.0, 1.0, _a)
	if closing and _a <= 0.0:
		visible = false
		closing = false
		for c in _body.get_children():
			c.queue_free()
		_page = null
		return
	_bar.position = Vector2(margins.x, margins.y)
	_bar.size = Vector2(size.x - margins.x - margins.z, 54)
	_body.position = Vector2(margins.x, margins.y + 66)
	_body.size = Vector2(size.x - margins.x - margins.z, size.y - margins.y - margins.w - 66)
	if _page and _page.has_method("tick"):
		_page.call("tick", dt)
