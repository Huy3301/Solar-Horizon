class_name Ending
extends Control
## What is on the other side: a sky full of light, a voice, the credits.

signal finished

var game: Game
var hud: Hud
var margins := Vector4(22, 16, 22, 16)
var _bg: ColorRect
var _mat: ShaderMaterial
var _text: Label
var _t := 0.0
var _i := -1
var _next := 1.6
var _lines: Array = []
var _roll: Control
var _skip: Button

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = Look.theme()
	mouse_filter = Control.MOUSE_FILTER_STOP
	_bg = ColorRect.new()
	_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://shaders/ending.gdshader")
	_mat.set_shader_parameter("sky", load("res://assets/sky/milkyway.jpg"))
	_bg.material = _mat
	_bg.modulate.a = 0.0
	add_child(_bg)
	_text = Look.label("", "text_m", 28)
	_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_text)
	_lines = Db.table("story")["ending"]
	Sfx.music("ending")

func tick(dt: float) -> void:
	_t += dt
	_bg.modulate.a = move_toward(_bg.modulate.a, 1.0, dt * 0.7)
	_mat.set_shader_parameter("t", _t)
	_mat.set_shader_parameter("aspect", size.x / maxf(size.y, 1.0))
	if _t > 1.8 and hud._fade.color.a > 0.0 and hud._fade_to > 0.0:
		hud.fade(0.0, 1.6, Color.WHITE)
	_text.size = Vector2(minf(size.x * 0.66, 760.0), 120)
	_text.position = Vector2((size.x - _text.size.x) * 0.5, size.y * 0.66)
	if _roll:
		_roll.position = Vector2((size.x - _roll.size.x) * 0.5, margins.y + 10.0)
		_roll.size = Vector2(minf(size.x - 160.0, 820.0), size.y - margins.y - margins.w - 20.0)
		return
	_next -= dt
	if _next <= 0.0:
		_i += 1
		if _i >= _lines.size():
			_show_roll()
			return
		var l: String = _lines[_i][1]
		_next = 2.6 + l.length() * 0.058
		_text.text = l
		_text.modulate.a = 0.0
		var tw := _text.create_tween()
		tw.tween_property(_text, "modulate:a", 1.0, 0.7)
		tw.tween_interval(maxf(_next - 1.5, 0.4))
		tw.tween_property(_text, "modulate:a", 0.0, 0.7)
		Sfx.play("node", -8.0, 0.5 * pow(2.0, float(Sfx.MOTIF[_i % 5]) / 12.0))

func _show_roll() -> void:
	_text.visible = false
	var p := Look.panel(Color(Look.PANEL, 0.86), 18, Vector2(30, 22))
	var v := Look.column(12)
	p.add_child(v)
	v.add_child(Look.eyebrow("Solar Horizon", Look.ORANGE, 16))
	v.add_child(Look.label("Thank you for coming all this way.", "semi", 32))
	v.add_child(Look.paragraph("%d of %d codex entries     %d min in the suit" % [game.state.codex.size(), Db.table("codex").size(), int(game.state.play_time / 60.0)], 18))
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	var t := Look.column(4)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(t)
	for s: Array in Db.table("credits")["sections"]:
		t.add_child(Look.eyebrow(s[0], Look.CYAN, 13))
		for l: String in s[1]:
			t.add_child(Look.paragraph(l, 16, Look.INK))
	var b := Look.button("KEEP EXPLORING", "rocket", true)
	b.pressed.connect(func() -> void:
		hud.fade(1.0, 0.01, Color.WHITE)
		finished.emit())
	v.add_child(b)
	add_child(p)
	_roll = p
	p.modulate.a = 0.0
	p.create_tween().tween_property(p, "modulate:a", 1.0, 1.0)
