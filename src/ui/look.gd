class_name Look
## Type, colours and the few pieces every screen is made of. White on the picture, one orange for what to do now, one
## blue for light and energy, and no box where writing can stand on its own.

const INK := Color(0.965, 0.978, 1.0)
const DIM := Color(0.90, 0.935, 0.98, 0.76)
const FAINT := Color(0.86, 0.91, 0.98, 0.50)
const DARK := Color(0.035, 0.045, 0.070)              ## writing on white and on orange
const GLASS := Color(0.030, 0.045, 0.075, 0.46)       ## over the live picture
const PANEL := Color(0.055, 0.072, 0.108, 0.94)
const CARD := Color(0.86, 0.92, 1.0, 0.062)           ## over the still one behind the menus
const CARD_HI := Color(0.86, 0.92, 1.0, 0.150)
const LINE := Color(0.86, 0.92, 1.0, 0.14)
const ORANGE := Color(1.0, 0.553, 0.180)
const CYAN := Color(0.56, 0.86, 1.0)
const GREEN := Color(0.50, 0.92, 0.66)
const RED := Color(1.0, 0.42, 0.36)
const GOLD := Color(1.0, 0.80, 0.36)

const F := "res://assets/ui/fonts/Figtree_"
const DISC := 100.0 / 128.0            ## radius of the discs in tools/make_shapes.py, in halves of their pictures

static var _fonts: Dictionary = {}
static var _icons: Dictionary = {}
static var _shapes: Dictionary = {}

## light, text, medium, semi, bold: one family from thin to thick. num, num_s: the same with digits of one width, for
## numbers that run.
static func font(k: String) -> Font:
	if not _fonts.has(k):
		if k.begins_with("num"):
			var v := FontVariation.new()
			v.base_font = font("semi" if k == "num_s" else "medium")
			v.opentype_features = {TextServerManager.get_primary_interface().name_to_tag("tnum"): 1}
			_fonts[k] = v
		else:
			_fonts[k] = load(F + {"light": "300Light", "text": "400Regular", "medium": "500Medium", "semi": "600SemiBold", "bold": "700Bold"}[k] + ".ttf")
	return _fonts[k]

## Same font with wider letter spacing, for the title.
static func spaced(k: String, px: int) -> Font:
	var key := "%s+%d" % [k, px]
	if not _fonts.has(key):
		var v := FontVariation.new()
		v.base_font = font(k)
		v.spacing_glyph = px
		_fonts[key] = v
	return _fonts[key]

static func icon(k: String) -> Texture2D:
	if not _icons.has(k):
		var p := "res://assets/ui/icons/%s.svg" % k
		_icons[k] = load(p) if ResourceLoader.exists(p) else null
	return _icons[k]

static func shape(k: String) -> Texture2D:
	if not _shapes.has(k):
		_shapes[k] = load("res://assets/ui/shapes/%s.png" % k)
	return _shapes[k]

static func fade(c: Color, a: float) -> Color:
	return Color(c.r, c.g, c.b, c.a * a)

# ---------------------------------------------------------------- drawing on the live picture

## Writing that can be read in front of anything: a soft dark breath around it instead of a box behind it.
## align: 0 begins at p, 0.5 stands over it, 1 ends there. Returns the width.
static func write(on: CanvasItem, p: Vector2, t: String, px: int, c: Color, f := "semi", align := 0.5, soft := true) -> float:
	var fo := font(f)
	var w := width(t, px, f)
	var at := Vector2(p.x - w * align, p.y)
	if soft:
		on.draw_string_outline(fo, at + Vector2(0, 1), t, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 9, Color(0.0, 0.012, 0.03, 0.15 * c.a))
		on.draw_string_outline(fo, at + Vector2(0, 1), t, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 4, Color(0.0, 0.012, 0.03, 0.30 * c.a))
	on.draw_string(fo, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, px, c)
	return w

static func width(t: String, px: int, f := "semi") -> float:
	return font(f).get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x

## glass, disc or halo, with this radius.
static func disc(on: CanvasItem, k: String, c: Vector2, r: float, col := Color.WHITE) -> void:
	var h := Vector2(r, r) / DISC
	on.draw_texture_rect(shape(k), Rect2(c - h, h * 2.0), false, col)

## The same shapes drawn out to the length of the rectangle.
static func pill(on: CanvasItem, k: String, rect: Rect2, col := Color.WHITE) -> void:
	var t := shape(k)
	var n := t.get_size()
	var r := rect.size.y * 0.5
	var h := r / DISC
	var y := rect.position.y + r - h
	var x0 := rect.position.x + r
	var x1 := rect.end.x - r
	on.draw_texture_rect_region(t, Rect2(x0 - h, y, h, h * 2.0), Rect2(0, 0, n.x * 0.5, n.y), col)
	on.draw_texture_rect_region(t, Rect2(x0, y, x1 - x0, h * 2.0), Rect2(n.x * 0.5 - 0.5, 0, 1, n.y), col)
	on.draw_texture_rect_region(t, Rect2(x1, y, h, h * 2.0), Rect2(n.x * 0.5, 0, n.x * 0.5, n.y), col)

static func draw_icon(on: CanvasItem, k: String, c: Vector2, px: float, col := INK) -> void:
	var t := icon(k)
	if t:
		on.draw_texture_rect(t, Rect2(c - Vector2(px, px) * 0.5, Vector2(px, px)), false, col)

# ---------------------------------------------------------------- pieces of screens

static func box(bg: Color, radius := 14, border := Color.TRANSPARENT, width_ := 1, pad := Vector2(16, 10)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.corner_detail = 10
	s.anti_aliasing_size = 0.8
	if border.a > 0.0:
		s.border_color = border
		s.set_border_width_all(width_)
	s.content_margin_left = pad.x
	s.content_margin_right = pad.x
	s.content_margin_top = pad.y
	s.content_margin_bottom = pad.y
	return s

static func label(text: String, f := "medium", size := 18, color := INK) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font(f))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

## A label that stands on the live picture: see write(). Whole sentences need more of it than a word or a number.
static func soften(l: Label, sentence := false) -> Label:
	l.add_theme_color_override("font_outline_color", Color(0.0, 0.012, 0.03, 0.36 if sentence else 0.30))
	l.add_theme_constant_override("outline_size", 4)
	l.add_theme_color_override("font_shadow_color", Color(0.0, 0.012, 0.03, 0.26 if sentence else 0.15))
	l.add_theme_constant_override("shadow_outline_size", 13 if sentence else 9)
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 1)
	return l

## A few words over a heading.
static func eyebrow(text: String, color := ORANGE, size := 15) -> Label:
	return label(text, "semi", size, color)

static func paragraph(text: String, size := 18, color := DIM) -> Label:
	var l := label(text, "text", size, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_constant_override("line_spacing", 4)
	return l

static func image(k: String, px: float, color := INK) -> TextureRect:
	var t := TextureRect.new()
	t.texture = icon(k)
	t.custom_minimum_size = Vector2(px, px)
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	t.modulate = color
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return t

## The insets that keep controls clear of camera holes and rounded corners, in canvas units.
static func safe(view: Viewport) -> Vector4:
	var size := view.get_visible_rect().size
	var m := Vector4(24, 18, 24, 18)
	if OS.has_feature("mobile"):
		var win := Vector2(DisplayServer.window_get_size())
		var r := DisplayServer.get_display_safe_area()
		if win.x > 0.0 and win.y > 0.0 and r.size.x > 0:
			var k := size / win
			m.x = maxf(m.x, r.position.x * k.x + 8.0)
			m.y = maxf(m.y, r.position.y * k.y + 6.0)
			m.z = maxf(m.z, (win.x - r.end.x) * k.x + 8.0)
			m.w = maxf(m.w, (win.y - r.end.y) * k.y + 6.0)
	return m

static func roman(n: int) -> String:
	return ["I", "II", "III", "IV", "V", "VI", "VII", "VIII"][clampi(n, 0, 7)]

static func time_text(s: float) -> String:
	return "%d:%04.1f" % [int(s) / 60, fmod(s, 60.0)] if s >= 60.0 else "%.1f s" % s

static var _theme: Theme

## Buttons, sliders and scroll bars for the menus.
static func theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font = font("medium")
	t.default_font_size = 18
	t.set_font("font", "Button", font("semi"))
	t.set_font_size("font_size", "Button", 19)
	for k: String in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color", "icon_normal_color", "icon_hover_color", "icon_pressed_color"]:
		t.set_color(k, "Button", INK)
	for k: String in ["font_disabled_color", "icon_disabled_color"]:
		t.set_color(k, "Button", FAINT)
	t.set_constant("icon_max_width", "Button", 24)
	t.set_constant("h_separation", "Button", 10)
	t.set_stylebox("normal", "Button", box(CARD_HI, 28, Color.TRANSPARENT, 1, Vector2(24, 12)))
	t.set_stylebox("hover", "Button", box(CARD_HI, 28, Color.TRANSPARENT, 1, Vector2(24, 12)))
	t.set_stylebox("pressed", "Button", box(Color(CARD_HI, 0.34), 28, Color.TRANSPARENT, 1, Vector2(24, 12)))
	t.set_stylebox("disabled", "Button", box(CARD, 28, Color.TRANSPARENT, 1, Vector2(24, 12)))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_stylebox("slider", "HSlider", box(Color(INK, 0.18), 3, Color.TRANSPARENT, 1, Vector2(3, 3)))
	t.set_stylebox("grabber_area", "HSlider", box(INK, 3, Color.TRANSPARENT, 1, Vector2(3, 3)))
	t.set_stylebox("grabber_area_highlight", "HSlider", box(INK, 3, Color.TRANSPARENT, 1, Vector2(3, 3)))
	var knob := _disc(13, INK)
	for k: String in ["grabber", "grabber_highlight", "grabber_disabled"]:
		t.set_icon(k, "HSlider", knob)
	for k: String in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", k, box(Color.TRANSPARENT, 2, Color.TRANSPARENT, 1, Vector2(2, 2)))
		for g: String in ["grabber", "grabber_highlight", "grabber_pressed"]:
			t.set_stylebox(g, k, box(Color(INK, 0.28), 2, Color.TRANSPARENT, 1, Vector2(2, 2)))
	_theme = t
	return t

static func _disc(r: int, c: Color) -> Texture2D:
	var n := r * 2 + 2
	var im := Image.create_empty(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var d := Vector2(x + 0.5 - n * 0.5, y + 0.5 - n * 0.5).length()
			im.set_pixel(x, y, Color(c.r, c.g, c.b, clampf(r - d + 0.5, 0.0, 1.0)))
	return ImageTexture.create_from_image(im)

static func button(text: String, ic := "", primary := false) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size.y = 56
	if ic != "":
		b.icon = icon(ic)
		b.expand_icon = true
	if primary:
		b.add_theme_stylebox_override("normal", box(ORANGE, 28, Color.TRANSPARENT, 1, Vector2(26, 12)))
		b.add_theme_stylebox_override("hover", box(ORANGE, 28, Color.TRANSPARENT, 1, Vector2(26, 12)))
		b.add_theme_stylebox_override("pressed", box(ORANGE.lightened(0.35), 28, Color.TRANSPARENT, 1, Vector2(26, 12)))
		for k: String in ["font_color", "font_hover_color", "font_pressed_color", "icon_normal_color", "icon_hover_color", "icon_pressed_color"]:
			b.add_theme_color_override(k, DARK)
	_click(b)
	return b

## Words that can be tapped, without a shape around them.
static func quiet(text: String, ic := "") -> Button:
	var b := button(text, ic)
	for k: String in ["normal", "hover"]:
		b.add_theme_stylebox_override(k, box(Color.TRANSPARENT, 28, Color.TRANSPARENT, 1, Vector2(16, 12)))
	b.add_theme_stylebox_override("pressed", box(CARD_HI, 28, Color.TRANSPARENT, 1, Vector2(16, 12)))
	for k: String in ["font_color", "font_hover_color", "icon_normal_color", "icon_hover_color"]:
		b.add_theme_color_override(k, DIM)
	return b

## A round one with nothing but a picture on it.
static func round_button(ic: String) -> Button:
	var b := button("", ic)
	b.custom_minimum_size = Vector2(52, 52)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	for k: String in ["normal", "hover", "pressed"]:
		b.add_theme_stylebox_override(k, box(Color(CARD_HI, 0.34) if k == "pressed" else CARD_HI, 26, Color.TRANSPARENT, 1, Vector2(14, 14)))
	return b

static func _click(b: BaseButton) -> void:
	b.pressed.connect(func() -> void:
		Sfx.play("tick")
		Settings.buzz(12, 0.4))

static func column(sep := 8) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return v

static func row(sep := 10) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return h

static func spacer(expand := true) -> Control:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if expand:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return c

static func gap(px: float) -> Control:
	var c := spacer(false)
	c.custom_minimum_size = Vector2(0, px)
	return c

static func rule() -> ColorRect:
	var r := ColorRect.new()
	r.color = LINE
	r.custom_minimum_size = Vector2(0, 1)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r

static func panel(bg := CARD, radius := 22, pad := Vector2(22, 18)) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", box(bg, radius, Color.TRANSPARENT, 1, pad))
	return p

## A list that scrolls under the finger.
static func scroller(inside: Control) -> ScrollContainer:
	var s := ScrollContainer.new()
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	inside.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.add_child(inside)
	return s

## A name on the left, a value on the right.
static func fact(name_: String, value: String, ic := "") -> HBoxContainer:
	var h := row(12)
	if ic != "":
		h.add_child(image(ic, 20, FAINT))
	h.add_child(label(name_, "text", 17, DIM))
	h.add_child(spacer())
	h.add_child(label(value, "semi", 17))
	return h

## One of a few: all of them are there to see, the one that counts is white.
class Segments extends PanelContainer:
	signal picked(i: int)
	var at := 0
	var _row: HBoxContainer

	func _init(names: Array, now: int, px := 16, pad := 14) -> void:
		add_theme_stylebox_override("panel", Look.box(Look.CARD, 26, Color.TRANSPARENT, 1, Vector2(3, 3)))
		_row = Look.row(0)
		add_child(_row)
		for i in names.size():
			var b := Button.new()
			b.focus_mode = Control.FOCUS_NONE
			b.text = names[i]
			b.set_meta("id", names[i])
			b.custom_minimum_size = Vector2(48, 46)
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.add_theme_font_size_override("font_size", px)
			b.set_meta("pad", pad)
			Look._click(b)
			b.pressed.connect(func() -> void:
				if at != i:
					choose(i)
					picked.emit(i))
			_row.add_child(b)
		choose(now)

	func choose(i: int) -> void:
		at = i
		for k in _row.get_child_count():
			var b := _row.get_child(k) as Button
			var on := k == i
			var s := Look.box(Look.INK if on else Color.TRANSPARENT, 23, Color.TRANSPARENT, 1, Vector2(int(b.get_meta("pad")), 6))
			for st: String in ["normal", "hover", "pressed"]:
				b.add_theme_stylebox_override(st, s)
			for c: String in ["font_color", "font_hover_color", "font_pressed_color"]:
				b.add_theme_color_override(c, Look.DARK if on else Look.DIM)

class Switch extends BaseButton:
	var k := 0.0                           ## 0 off .. 1 on

	func _init(on: bool) -> void:
		toggle_mode = true
		button_pressed = on
		focus_mode = Control.FOCUS_NONE
		k = float(on)
		custom_minimum_size = Vector2(60, 48)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		Look._click(self)

	func _process(dt: float) -> void:
		var to := float(button_pressed)
		if k != to:
			k = move_toward(k, to, dt * 7.0)
			queue_redraw()

	func _draw() -> void:
		var r := Rect2(size.x - 54.0, (size.y - 32.0) * 0.5, 54.0, 32.0)
		var e := smoothstep(0.0, 1.0, k)
		draw_style_box(Look.box(Look.CARD_HI.lerp(Look.INK, e), 16), r)
		Look.disc(self, "disc", Vector2(lerpf(r.position.x + 16.0, r.end.x - 16.0, e), r.get_center().y), 12.0, Look.INK.lerp(Look.DARK, e))
