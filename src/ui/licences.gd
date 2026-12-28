class_name Licences
extends VBoxContainer
## The licence texts of everything built into the app. MIT, OFL and friends ask for exactly that.

var done := Callable()
var _list: VBoxContainer
var _text: Label
var _scroll: ScrollContainer
var _all: Array = []               # [name, text]
var _at := -1

func _ready() -> void:
	add_theme_constant_override("separation", 10)
	var h := Look.row(12)
	h.add_child(Look.label("Licences", "semi", 30))
	h.add_child(Look.spacer())
	var x := Look.button("BACK", "arrow-back-up")
	x.pressed.connect(func() -> void: done.call())
	h.add_child(x)
	add_child(h)
	var r := Look.row(18)
	r.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(r)
	var left := _scroller(1.0)
	r.add_child(left)
	_list = Look.column(6)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_child(_list)
	_scroll = _scroller(2.6)
	r.add_child(_scroll)
	_text = Look.paragraph("", 16, Look.INK)
	_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_text)
	_all = texts()
	for i in _all.size():
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.text = _all[i][0]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		b.custom_minimum_size.y = 48
		b.add_theme_font_override("font", Look.font("text_m"))
		b.add_theme_font_size_override("font_size", 17)
		b.pressed.connect(func() -> void:
			Sfx.play("tick")
			show_text(i))
		_list.add_child(b)
	show_text(0)

func _scroller(share: float) -> ScrollContainer:
	var s := ScrollContainer.new()
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.size_flags_stretch_ratio = share
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	return s

func show_text(i: int) -> void:
	_at = i
	_text.text = _all[i][1]
	_scroll.scroll_vertical = 0
	for k in _list.get_child_count():
		var on := k == i
		var bg := Look.box(Look.CARD_HI if on else Color(Look.CARD, 0.8), 10, Look.ORANGE if on else Color.TRANSPARENT, 2, Vector2(13, 6))
		for st: String in ["normal", "hover"]:
			(_list.get_child(k) as Button).add_theme_stylebox_override(st, bg)

static func texts() -> Array:
	var out: Array = [
		["Godot Engine", "Godot Engine\nhttps://godotengine.org\n\n" + _flow(Engine.get_license_text())],
		["Barlow", _file("res://assets/ui/fonts/OFL-Barlow.txt")],
		["Saira Condensed", _file("res://assets/ui/fonts/OFL-SairaCondensed.txt")],
		["Tabler Icons", "Tabler Icons\nhttps://tabler.io/icons\n\n" + _file("res://assets/ui/icons/LICENSE.txt")],
		["Solar System Scope", "Mercury, Venus, Jupiter, Saturn and its rings, Uranus, Neptune, and Earth's clouds and city lights\nhttps://www.solarsystemscope.com/textures\n\nCreative Commons Attribution 4.0 International (CC BY 4.0)\nhttps://creativecommons.org/licenses/by/4.0/\n\nChanged for this game: turned into cube maps, colours adjusted, relief added."]]
	var parts := "Godot Engine is built from the work of many others:\n"
	for c: Dictionary in Engine.get_copyright_info():
		parts += "\n" + c["name"] + "\n"
		for p: Dictionary in c["parts"]:
			for w: String in p["copyright"]:
				parts += "Copyright " + w + "\n"
			parts += "Licence: " + p["license"] + "\n"
	out.append(["Parts of the engine", parts])
	var info := Engine.get_license_info()
	for k: String in info:
		var called := k + (" (MIT)" if k == "Expat" else "")
		out.append([called, called + "\n\n" + _flow(info[k])])
	return out

static func _file(path: String) -> String:
	return _flow(FileAccess.get_file_as_string(path))

## Licence texts come broken into 70-column lines; let them fill the width of the page instead.
## Short lines are headings and stay alone.
static func _flow(t: String) -> String:
	return RegEx.create_from_string("(?m)^(?!-+[ \\t\\r]*$)(.{48,}?)[ \\t]*\\r?\\n(?=[ \\t]*[A-Za-z\"(])(?!Copyright)").sub(t, "$1 ", true)
