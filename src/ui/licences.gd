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
	add_theme_constant_override("separation", 14)
	var h := Look.row(12)
	h.add_child(Look.label("Licences", "semi", 28))
	h.add_child(Look.spacer())
	var x := Look.button("Back", "arrow-back-up")
	x.custom_minimum_size.y = 52
	x.pressed.connect(func() -> void: done.call())
	h.add_child(x)
	add_child(h)
	var r := Look.row(22)
	r.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(r)
	_list = Look.column(4)
	r.add_child(Look.scroller(_list))
	_text = Look.paragraph("", 16, Look.INK)
	_scroll = Look.scroller(_text)
	_scroll.size_flags_stretch_ratio = 2.6
	r.add_child(_scroll)
	_all = texts()
	for i in _all.size():
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.text = _all[i][0]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		b.custom_minimum_size.y = 48
		b.add_theme_font_override("font", Look.font("medium"))
		b.add_theme_font_size_override("font_size", 16)
		Look._click(b)
		b.pressed.connect(show_text.bind(i))
		_list.add_child(b)
	show_text(0)

func show_text(i: int) -> void:
	_at = i
	_text.text = _all[i][1]
	_scroll.scroll_vertical = 0
	for k in _list.get_child_count():
		for st: String in ["normal", "hover", "pressed"]:
			(_list.get_child(k) as Button).add_theme_stylebox_override(st, Look.box(Look.CARD_HI if k == i else Color.TRANSPARENT, 14, Color.TRANSPARENT, 1, Vector2(14, 6)))

static func texts() -> Array:
	var out: Array = [
		["Godot Engine", "Godot Engine\nhttps://godotengine.org\n\n" + _flow(Engine.get_license_text())],
		["Figtree", _file("res://assets/ui/fonts/OFL-Figtree.txt")],
		["Tabler Icons", "Tabler Icons\nhttps://tabler.io/icons\n\n" + _file("res://assets/ui/icons/LICENSE.txt")],
		["Solar System Scope", "The colour of Mercury, the cloud tops of Venus, Jupiter, Saturn and its rings, Uranus, Neptune, and Earth's clouds and city lights\nhttps://www.solarsystemscope.com/textures\n\nCreative Commons Attribution 4.0 International (CC BY 4.0)\nhttps://creativecommons.org/licenses/by/4.0/\n\nChanged for this game: turned into cube maps, colours adjusted, relief added."]]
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
