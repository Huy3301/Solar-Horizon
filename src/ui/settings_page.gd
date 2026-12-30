class_name SettingsPage
extends HBoxContainer
## Options. Every change applies at once.

var game: Game
var tablet: Tablet
var _due := 0.0                        ## seconds until a new graphics level is applied: stepping past the others is free

func _ready() -> void:
	add_theme_constant_override("separation", 18)
	var a := _section()
	_choice(a, "Graphics", "quality", [["auto", "Auto"], ["low", "Low"], ["medium", "Medium"], ["high", "High"], ["ultra", "Ultra"]], "Auto is %s here" % Quality.detect().capitalize())
	_choice(a, "Frame rate", "fps", [[30, "30"], [60, "60"], [120, "120"]])
	_choice(a, "Button size", "ui_scale", [[0.88, "S"], [1.0, "M"], [1.15, "L"], [1.3, "XL"]])
	_slide(a, "Music", "music", 0.0, 1.0)
	_slide(a, "Sound", "sfx", 0.0, 1.0)
	_flag(a, "Radio chirps", "voice_blips")
	var b := _section()
	_slide(b, "Look speed", "look", 0.4, 2.0)
	_flip(b)
	_flag(b, "Level the ship by itself", "auto_level")
	_flag(b, "Cockpit in flight", "cockpit")
	_flag(b, "Vibration", "haptics")
	_flag(b, "Camera shake", "shake")
	_speed(b)

func _section() -> VBoxContainer:
	var p := Look.panel(Look.CARD, 24, Vector2(26, 14))
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(p)
	var v := Look.column(4)
	v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	p.add_child(Look.scroller(v))
	return v

func _line(v: VBoxContainer, text: String, more := "") -> HBoxContainer:
	var h := Look.row(16)
	h.custom_minimum_size.y = 54
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var t := Look.column(-3)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t.alignment = BoxContainer.ALIGNMENT_CENTER
	t.add_child(Look.label(text, "medium", 18))
	if more != "":
		t.add_child(Look.label(more, "text", 14, Look.DIM))
	h.add_child(t)
	v.add_child(h)
	return h

func _choice(v: VBoxContainer, text: String, key: String, opts: Array, more := "") -> void:
	var at := 0
	for i in opts.size():
		if is_same(opts[i][0], Settings.get_value(key)) or (opts[i][0] is float and is_equal_approx(opts[i][0], float(Settings.get_value(key)))):
			at = i
	var s := Look.Segments.new(opts.map(func(o: Array) -> String: return o[1]), at, 16, 13)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.picked.connect(func(i: int) -> void:
		Settings.set_value(key, opts[i][0])
		_apply(key))
	_line(v, text, more).add_child(s)

func _slide(v: VBoxContainer, text: String, key: String, lo: float, hi: float) -> void:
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
	_line(v, text).add_child(s)

func _flag(v: VBoxContainer, text: String, key: String) -> void:
	var b := Look.Switch.new(Settings.get_value(key))
	b.toggled.connect(func(on: bool) -> void:
		Settings.set_value(key, on)
		_apply(key))
	_line(v, text).add_child(b)

func _flip(v: VBoxContainer) -> void:
	var s := Look.Segments.new(["Never", "Flying", "Looking", "Both"], int(Settings.invert_fly) + 2 * int(Settings.invert_look), 16, 13)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.picked.connect(func(i: int) -> void:
		Settings.set_value("invert_fly", i & 1 != 0)
		Settings.set_value("invert_look", i & 2 != 0))
	_line(v, "Flip up and down").add_child(s)

## How well it runs here, see Gauge.
func _speed(v: VBoxContainer) -> void:
	var b := Look.button("Copy report")
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.disabled = Gauge.all.time < 1.0
	b.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(Gauge.report())
		b.text = "Copied")
	_line(v, "Speed", Gauge.in_short()).add_child(b)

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
	tablet.wake()
	Quality.apply_all(game.world, get_viewport())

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
