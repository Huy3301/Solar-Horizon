class_name Look
## Fonts, colours and small drawing helpers shared by every screen.

const INK := Color(0.93, 0.965, 1.0)
const DIM := Color(0.70, 0.78, 0.87, 0.86)
const FAINT := Color(0.70, 0.80, 0.92, 0.45)
const GLASS := Color(0.030, 0.052, 0.088, 0.62)
const PANEL := Color(0.022, 0.036, 0.062, 0.93)
const CARD := Color(0.075, 0.110, 0.165, 0.92)
const CARD_HI := Color(0.115, 0.165, 0.240, 0.96)
const LINE := Color(0.55, 0.72, 0.92, 0.22)
const ORANGE := Color(1.0, 0.553, 0.180)
const CYAN := Color(0.490, 0.850, 1.0)
const GREEN := Color(0.48, 0.92, 0.62)
const RED := Color(1.0, 0.36, 0.30)
const GOLD := Color(1.0, 0.80, 0.36)

const F := "res://assets/ui/fonts/"

static var _fonts: Dictionary = {}
static var _icons: Dictionary = {}

## light, medium, semi, bold = Saira Condensed; text, text_m, text_s = Barlow
static func font(k: String) -> Font:
	if not _fonts.has(k):
		var files := {"light": "SairaCondensed_300Light", "medium": "SairaCondensed_500Medium", "semi": "SairaCondensed_600SemiBold", "bold": "SairaCondensed_700Bold",
			"text": "Barlow_400Regular", "text_m": "Barlow_500Medium", "text_s": "Barlow_600SemiBold"}
		var f: Font = load(F + files[k] + ".ttf")
		_fonts[k] = f
	return _fonts[k]

## Same font with wider letter spacing, for small capitals and titles.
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

static func box(bg: Color, radius := 14, border := Color.TRANSPARENT, width := 1, pad := Vector2(16, 10)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.corner_detail = 6
	s.anti_aliasing_size = 0.8
	if border.a > 0.0:
		s.border_color = border
		s.set_border_width_all(width)
	s.content_margin_left = pad.x
	s.content_margin_right = pad.x
	s.content_margin_top = pad.y
	s.content_margin_bottom = pad.y
	return s

static func label(text: String, f := "text_m", size := 18, color := INK) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font(f))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

## Small capitals over a heading.
static func eyebrow(text: String, color := ORANGE, size := 14) -> Label:
	var l := label(text.to_upper(), "semi", size, color)
	l.add_theme_font_override("font", spaced("semi", 2))
	return l

static func paragraph(text: String, size := 18, color := DIM) -> Label:
	var l := label(text, "text", size, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_constant_override("line_spacing", 3)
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
	var m := Vector4(22, 16, 22, 16)
	if OS.has_feature("mobile"):
		var win := Vector2(DisplayServer.window_get_size())
		var r := DisplayServer.get_display_safe_area()
		if win.x > 0.0 and win.y > 0.0 and r.size.x > 0:
			var k := size / win
			m.x = maxf(m.x, r.position.x * k.x + 6.0)
			m.y = maxf(m.y, r.position.y * k.y + 4.0)
			m.z = maxf(m.z, (win.x - r.end.x) * k.x + 6.0)
			m.w = maxf(m.w, (win.y - r.end.y) * k.y + 4.0)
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
	t.default_font = font("text_m")
	t.default_font_size = 18
	t.set_font("font", "Button", font("semi"))
	t.set_font_size("font_size", "Button", 21)
	t.set_color("font_color", "Button", INK)
	t.set_color("font_hover_color", "Button", INK)
	t.set_color("font_pressed_color", "Button", Color(0.06, 0.05, 0.05))
	t.set_color("font_focus_color", "Button", INK)
	t.set_color("font_disabled_color", "Button", FAINT)
	t.set_color("icon_normal_color", "Button", INK)
	t.set_color("icon_hover_color", "Button", INK)
	t.set_color("icon_pressed_color", "Button", Color(0.06, 0.05, 0.05))
	t.set_color("icon_disabled_color", "Button", FAINT)
	t.set_constant("icon_max_width", "Button", 26)
	t.set_constant("h_separation", "Button", 10)
	t.set_stylebox("normal", "Button", box(CARD, 12, LINE, 1, Vector2(20, 12)))
	t.set_stylebox("hover", "Button", box(CARD_HI, 12, LINE, 1, Vector2(20, 12)))
	t.set_stylebox("pressed", "Button", box(ORANGE, 12, Color.TRANSPARENT, 1, Vector2(20, 12)))
	t.set_stylebox("disabled", "Button", box(Color(CARD, 0.45), 12, Color.TRANSPARENT, 1, Vector2(20, 12)))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	var groove := box(Color(0.55, 0.72, 0.92, 0.20), 4, Color.TRANSPARENT, 1, Vector2(4, 4))
	t.set_stylebox("slider", "HSlider", groove)
	t.set_stylebox("grabber_area", "HSlider", box(ORANGE, 4, Color.TRANSPARENT, 1, Vector2(4, 4)))
	t.set_stylebox("grabber_area_highlight", "HSlider", box(ORANGE, 4, Color.TRANSPARENT, 1, Vector2(4, 4)))
	var knob := _disc(15, INK)
	for k: String in ["grabber", "grabber_highlight", "grabber_disabled"]:
		t.set_icon(k, "HSlider", knob)
	for k: String in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", k, box(Color(1, 1, 1, 0.03), 3, Color.TRANSPARENT, 1, Vector2(3, 3)))
		for g: String in ["grabber", "grabber_highlight", "grabber_pressed"]:
			t.set_stylebox(g, k, box(Color(0.6, 0.75, 0.95, 0.35), 3, Color.TRANSPARENT, 1, Vector2(3, 3)))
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
		b.add_theme_stylebox_override("normal", box(ORANGE, 12, Color.TRANSPARENT, 1, Vector2(22, 12)))
		b.add_theme_stylebox_override("hover", box(ORANGE.lightened(0.12), 12, Color.TRANSPARENT, 1, Vector2(22, 12)))
		b.add_theme_stylebox_override("pressed", box(INK, 12, Color.TRANSPARENT, 1, Vector2(22, 12)))
		for k: String in ["font_color", "font_hover_color", "icon_normal_color", "icon_hover_color"]:
			b.add_theme_color_override(k, Color(0.06, 0.05, 0.05))
	b.pressed.connect(func() -> void:
		Sfx.play("tick")
		Settings.buzz(12, 0.4))
	return b

static func column(sep := 8) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v

static func row(sep := 10) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h

static func spacer(expand := true) -> Control:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if expand:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return c

static func panel(bg := CARD, radius := 14, pad := Vector2(18, 14)) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", box(bg, radius, Color.TRANSPARENT, 1, pad))
	return p
