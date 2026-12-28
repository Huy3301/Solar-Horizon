class_name SettingsPage
extends HBoxContainer
## Options. Every change applies at once.

var game: Game
var tablet: Tablet
var _due := 0.0                        ## seconds until a new graphics level is applied: stepping past the others is free

func _ready() -> void:
	add_theme_constant_override("separation", 16)
	var a := _section("Picture and sound")
	_choice(a, "Graphics", "quality", [["auto", "Auto (%s)" % Quality.detect().capitalize()], ["low", "Low"], ["medium", "Medium"], ["high", "High"], ["ultra", "Ultra"]])
	_choice(a, "Frame rate", "fps", [[30, "30"], [60, "60"], [120, "120"]])
	_choice(a, "Button size", "ui_scale", [[0.88, "Small"], [1.0, "Normal"], [1.15, "Large"], [1.3, "Huge"]])
	_slide(a, "Music", "music", 0.0, 1.0)
	_slide(a, "Sound", "sfx", 0.0, 1.0)
	_flag(a, "Radio chirps", "voice_blips")
	var b := _section("Controls and comfort")
	_slide(b, "Look speed", "look", 0.4, 2.0)
	_flag(b, "Flip flight pitch", "invert_fly")
	_flag(b, "Flip look up and down", "invert_look")
	_flag(b, "Level the ship by itself", "auto_level")
	_flag(b, "Vibration", "haptics")
	_flag(b, "Camera shake", "shake")

func _section(text: String) -> VBoxContainer:
	var p := Look.panel(Look.CARD, 16, Vector2(22, 16))
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(p)
	var v := Look.column(9)
	p.add_child(v)
	v.add_child(Look.eyebrow(text, Look.ORANGE, 14))
	return v

func _line(v: VBoxContainer, text: String) -> HBoxContainer:
	var h := Look.row(12)
	h.custom_minimum_size.y = 54
	var l := Look.label(text, "text_m", 19)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(l)
	v.add_child(h)
	return h

func _choice(v: VBoxContainer, text: String, key: String, opts: Array) -> void:
	var h := _line(v, text)
	var at := 0
	for i in opts.size():
		if is_same(opts[i][0], Settings.get_value(key)) or (opts[i][0] is float and is_equal_approx(opts[i][0], float(Settings.get_value(key)))):
			at = i
	var name_ := Look.label(opts[at][1], "text_s", 19)
	name_.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_.custom_minimum_size.x = 138
	var box := [at]
	var step := func(d: int) -> void:
		box[0] = posmod(box[0] + d, opts.size())
		name_.text = opts[box[0]][1]
		Settings.set_value(key, opts[box[0]][0])
		_apply(key)
	for d: int in [-1, 1]:
		var b := Look.button("", "chevron-left" if d < 0 else "chevron-right")
		b.custom_minimum_size = Vector2(56, 50)
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.pressed.connect(step.bind(d))
		h.add_child(b)
		if d < 0:
			h.add_child(name_)

func _slide(v: VBoxContainer, text: String, key: String, lo: float, hi: float) -> void:
	var h := _line(v, text)
	var s := HSlider.new()
	s.focus_mode = Control.FOCUS_NONE
	s.min_value = lo
	s.max_value = hi
	s.step = 0.05
	s.value = Settings.get_value(key)
	s.custom_minimum_size = Vector2(250, 48)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.value_changed.connect(func(x: float) -> void:
		Settings.set_value(key, x)
		_apply(key))
	h.add_child(s)

func _flag(v: VBoxContainer, text: String, key: String) -> void:
	var h := _line(v, text)
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(86, 46)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var paint := func() -> void:
		var on: bool = Settings.get_value(key)
		b.text = "ON" if on else "OFF"
		for k: String in ["normal", "hover", "pressed"]:
			b.add_theme_stylebox_override(k, Look.box(Look.ORANGE if on else Color(Look.CARD_HI, 0.9), 23, Color.TRANSPARENT, 1, Vector2(10, 6)))
		for k: String in ["font_color", "font_hover_color", "font_pressed_color"]:
			b.add_theme_color_override(k, Color(0.06, 0.05, 0.05) if on else Look.DIM)
	paint.call()
	b.pressed.connect(func() -> void:
		Settings.set_value(key, not Settings.get_value(key))
		paint.call()
		Sfx.play("tick")
		_apply(key))
	h.add_child(b)

func _process(dt: float) -> void:
	if _due > 0.0:
		_due -= dt
		if _due <= 0.0 or tablet.closing:
			_graphics()

func _exit_tree() -> void:
	if _due > 0.0:
		_graphics()

func _graphics() -> void:
	_due = 0.0
	Quality.apply_all(game.world, get_viewport())
	game.scatter.set_body(game.world.ref.id, game.site) if game.site else game.scatter.clear()

func _apply(key: String) -> void:
	match key:
		"quality":
			_due = 0.6
		"fps":
			Quality.apply_all(game.world, get_viewport())
		"music", "sfx":
			Sfx.volumes()
		"haptics":
			Settings.buzz(60, 0.7)
