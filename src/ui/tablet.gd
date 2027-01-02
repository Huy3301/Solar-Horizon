class_name Tablet
extends Control
## The menu: journey, map, workshop, codex, settings. The game stands still behind it, and is not even drawn.

const TABS := [["mission", "compass", "Journey"], ["map", "planet", "Map"], ["workshop", "tools", "Workshop"], ["codex", "book-2", "Codex"], ["settings", "adjustments-horizontal", "Settings"]]
const RAIL := Vector2(84, 78)

var game: Game
var hud: Hud
var margins := Vector4(24, 18, 24, 18)
var current := ""
var from_title := false
var closing := false
var covering := false                  ## nothing of the world is to be seen now

var _back: Backdrop
var _rail: VBoxContainer
var _head: HBoxContainer
var _name: Label
var _slot: HBoxContainer               ## what a page puts next to its name
var _body: MarginContainer
var _page: Control
var _a := 0.0
var _wait := 0                         ## pictures until the one behind the menu can be taken
var _wake := 0                         ## pictures for which the world is drawn all the same
var _was_off := false

## A picture with a word under it. The one that is open stands on white.
class RailButton extends Button:
	var on := false
	var ic := ""
	var word := ""
	var _k := 0.0

	func _init(id: String, icon_: String, word_: String) -> void:
		ic = icon_
		word = word_
		set_meta("id", id)
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = RAIL
		for s: String in ["normal", "hover", "pressed", "focus"]:
			add_theme_stylebox_override(s, StyleBoxEmpty.new())
		Look._click(self)

	func _process(dt: float) -> void:
		var to := float(on)
		if _k != to:
			_k = move_toward(_k, to, dt * 6.0)
			queue_redraw()

	func _draw() -> void:
		var c := Vector2(size.x * 0.5, 27.0)
		if _k > 0.0:
			Look.pill(self, "disc", Rect2(c.x - 31.0, c.y - 18.0, 62.0, 36.0), Color(Look.INK, _k))
		Look.draw_icon(self, ic, c, 25.0, Look.DIM.lerp(Look.DARK, _k))
		Look.write(self, Vector2(c.x, 66.0), word, 14, Look.DIM.lerp(Look.INK, _k), "semi", 0.5, false)

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = Look.theme()
	mouse_filter = Control.MOUSE_FILTER_STOP
	_back = Backdrop.new()
	add_child(_back)
	_rail = Look.column(2)
	add_child(_rail)
	for t: Array in TABS:
		var b := RailButton.new(t[0], t[1], t[2])
		b.pressed.connect(func() -> void: show_page(t[0]))
		_rail.add_child(b)
	_head = Look.row(20)
	add_child(_head)
	_name = Look.label("", "semi", 30)
	_head.add_child(_name)
	_slot = Look.row(0)
	_slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_head.add_child(_slot)
	var x := Look.round_button("x")
	x.set_meta("id", "close")
	x.pressed.connect(close)
	_head.add_child(x)
	_body = MarginContainer.new()
	add_child(_body)

func open(page: String, title := false) -> void:
	from_title = title
	closing = false
	visible = true
	modulate.a = 0.0
	_a = 0.0
	_wait = 3
	_rail.visible = not title
	show_page(page)
	Sfx.quiet(true)

func close() -> void:
	if closing or not visible:
		return
	closing = true
	_cover(false)
	Settings.save()
	Sfx.quiet(false)

## Without fading: what comes next is another place.
func dismiss() -> void:
	close()
	_gone()

func _gone() -> void:
	visible = false
	closing = false
	_a = 0.0
	for c in _slot.get_children() + _body.get_children():
		c.queue_free()
	_page = null

## about: what the page should begin with, for example a world on the map.
func show_page(id: String, about := "") -> void:
	current = id
	for c in _slot.get_children() + _body.get_children():
		c.queue_free()
	match id:
		"expeditions": _page = ExpeditionPage.new()
		"map": _page = MapPage.new()
		"workshop": _page = WorkshopPage.new()
		"codex": _page = CodexPage.new()
		"settings": _page = SettingsPage.new()
		_: _page = MissionPage.new()
	_page.set("game", game)
	_page.set("tablet", self)
	if about != "":
		_page.set("picked", about)
	_page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_page.modulate.a = 0.0
	_body.add_child(_page)
	if _page.has_method("head"):
		var h: Control = _page.call("head")
		h.modulate.a = 0.0
		_slot.add_child(h)
	for i in TABS.size():
		(_rail.get_child(i) as RailButton).on = TABS[i][0] == ("mission" if id == "expeditions" else id)
		if TABS[i][0] == id:
			_name.text = TABS[i][2]
	if id == "expeditions":
		_name.text = "Expeditions"

## The world has to be drawn for a moment although nobody sees it: its shaders are being built.
func wake() -> void:
	_wake = 8

func _cover(on: bool) -> void:
	if on == covering:
		return
	covering = on
	var v := get_viewport()
	if on:
		_was_off = v.disable_3d
	v.disable_3d = on or _was_off

func tick(dt: float) -> void:
	if _wait > 0:                      # the last picture still shows buttons and words
		_wait -= 1
		if _wait > 0:
			return
		_back.take()
	_a = move_toward(_a, 0.0 if closing else 1.0, dt * 6.0)
	modulate.a = smoothstep(0.0, 1.0, _a)
	if closing and _a <= 0.0:
		_gone()
		return
	_wake -= 1
	_cover(_a >= 1.0 and not closing and _wake <= 0)
	var x := margins.x + (RAIL.x + 28.0 if not from_title else 0.0)
	var wide := size.x - margins.z - x
	_rail.position = Vector2(margins.x, (size.y - _rail.size.y) * 0.5)
	_head.position = Vector2(x, margins.y)
	_head.size = Vector2(wide, 52)
	_body.position = Vector2(x, margins.y + 66.0)
	_body.size = Vector2(wide, size.y - margins.y - margins.w - 66.0)
	for c: Control in _body.get_children() + _slot.get_children():
		c.modulate.a = move_toward(c.modulate.a, 1.0, dt * 7.0)
	if _page and _page.has_method("tick"):
		_page.call("tick", dt)
