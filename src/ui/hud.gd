class_name Hud
extends CanvasLayer
## The whole interface: touch controls, markers, messages, menus. Reads from Game, never the
## other way round.

signal quit_to_title
signal toasted(kind: String, head: String, text: String)

var game: Game
var touch: TouchLayer
var marks: MarkerLayer
var tablet: Tablet
var title: TitleScreen
var root: Control

var _card: PanelContainer
var _ch: Label
var _goal: Label
var _sub: Label
var _hint_t := 0.0
var _card_x := 0.0
var _step_shown := ""
var _comms: PanelContainer
var _who: Label
var _role: Label
var _line: Label
var _line_t := 0.0
var _line_len := 0.0
var _chars := 0.0
var _voice := "c"
var _blip := 0.0
var _toasts: VBoxContainer
var _status: StatusLayer
var _white: ColorRect                      # inside a cloud
var _hurt: ColorRect
var _hurt_mat: ShaderMaterial
var _pain := 0.0
var _last_health := 1.0
var _fade: ColorRect
var _fade_from := 0.0
var _fade_to := 0.0
var _fade_t := 1.0
var _fade_len := 1.0
var _medal: Control
var _m := Vector4(22, 16, 22, 16)
var _ending: Ending
var _show := 0.0

func _ready() -> void:
	layer = 10
	root = Control.new()
	root.name = "Root"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_white = ColorRect.new()
	_white.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_white.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_white.visible = false
	root.add_child(_white)
	_hurt = ColorRect.new()
	_hurt.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hurt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hurt_mat = ShaderMaterial.new()
	_hurt_mat.shader = load("res://shaders/vignette.gdshader")
	_hurt.material = _hurt_mat
	_hurt.visible = false
	root.add_child(_hurt)
	marks = MarkerLayer.new()
	marks.game = game
	root.add_child(marks)
	_status = StatusLayer.new()
	_status.game = game
	root.add_child(_status)
	_build_card()
	_build_comms()
	_toasts = VBoxContainer.new()
	_toasts.alignment = BoxContainer.ALIGNMENT_BEGIN
	_toasts.add_theme_constant_override("separation", 8)
	_toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_toasts)
	touch = TouchLayer.new()
	touch.game = game
	touch.menu_pressed = open
	root.add_child(touch)
	tablet = Tablet.new()
	tablet.game = game
	tablet.hud = self
	tablet.visible = false
	root.add_child(tablet)
	title = TitleScreen.new()
	title.game = game
	title.hud = self
	title.visible = false
	root.add_child(title)
	_fade = ColorRect.new()
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.color = Color(0, 0, 0, 0)
	_fade.visible = false
	root.add_child(_fade)
	game.said.connect(_on_said)
	game.toast.connect(toast)
	game.gained.connect(func(item: String, n: int, at: Vector3) -> void: marks.note(at, "+%d %s" % [n, Db.item(item)["name"]], Db.item_color(item)))
	game.fade.connect(fade)
	game.medal.connect(_on_medal)
	game.objective_changed.connect(_on_objective)
	game.ended.connect(_on_ended)
	game.world.rebased.connect(marks.on_rebased)
	refresh_layout()

func refresh_layout() -> void:
	_m = Look.safe(get_viewport())
	touch.margins = _m
	marks.margins = _m
	_status.margins = _m
	tablet.margins = _m
	title.margins = _m

# ---------------------------------------------------------------- pieces

func _build_card() -> void:
	_card = PanelContainer.new()
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := Look.box(Look.GLASS, 10, Color.TRANSPARENT, 1, Vector2(16, 9))
	sb.border_color = Look.ORANGE
	sb.border_width_left = 4
	_card.add_theme_stylebox_override("panel", sb)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_child(v)
	_ch = Look.eyebrow("", Look.ORANGE, 13)
	v.add_child(_ch)
	_goal = Look.label("", "text_s", 21)
	v.add_child(_goal)
	_sub = Look.label("", "text_m", 16, Look.DIM)
	_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sub.custom_minimum_size = Vector2(290, 0)
	v.add_child(_sub)
	root.add_child(_card)

func _build_comms() -> void:
	_comms = PanelContainer.new()
	_comms.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_comms.add_theme_stylebox_override("panel", Look.box(Color(Look.GLASS, 0.72), 12, Color.TRANSPARENT, 1, Vector2(18, 10)))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 1)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_comms.add_child(v)
	var h := HBoxContainer.new()
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_theme_constant_override("separation", 9)
	v.add_child(h)
	_who = Look.eyebrow("", Look.CYAN, 14)
	h.add_child(_who)
	_role = Look.label("", "text", 14, Look.FAINT)
	h.add_child(_role)
	_line = Look.label("", "text_m", 19)
	_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_line.custom_minimum_size = Vector2(500, 0)
	v.add_child(_line)
	_comms.visible = false
	root.add_child(_comms)

# ---------------------------------------------------------------- events

func _on_said(who: String, text: String) -> void:
	var v: Array = Db.table("story")["voices"][who]
	_voice = who
	_who.text = (v[0] as String).to_upper()
	_who.add_theme_color_override("font_color", Look.ORANGE if who == "h" else Look.CYAN)
	_role.text = v[1]
	_line.text = text
	_line.visible_characters = 0
	_chars = 0.0
	_line_t = 0.0
	_line_len = 1.9 + text.length() * 0.052
	_comms.visible = true
	_comms.modulate.a = 0.0

func toast(kind: String, head: String, text: String) -> void:
	toasted.emit(kind, head, text)
	if kind == "codex" and tablet.visible:
		return
	while _toasts.get_child_count() > 2:
		var old := _toasts.get_child(0)
		_toasts.remove_child(old)
		old.queue_free()
	var col: Color = {"codex": Look.CYAN, "upgrade": Look.ORANGE, "shard": Look.CYAN, "warn": Look.RED}.get(kind, Look.DIM)
	var ic: String = {"codex": "book-2", "upgrade": "tools", "shard": "diamond", "warn": "alert-triangle"}.get(kind, "info-circle")
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_horizontal = Control.SIZE_SHRINK_END
	p.add_theme_stylebox_override("panel", Look.box(Color(Look.GLASS, 0.78), 12, Color.TRANSPARENT, 1, Vector2(14, 8)))
	var h := HBoxContainer.new()
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_theme_constant_override("separation", 11)
	p.add_child(h)
	h.add_child(Look.image(ic, 25, col))
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", -2)
	h.add_child(v)
	v.add_child(Look.label(head, "text_s", 17))
	if text != "":
		v.add_child(Look.label(text, "text", 14, Look.DIM))
	_toasts.add_child(p)
	p.modulate.a = 0.0
	var tw := p.create_tween()
	tw.tween_property(p, "modulate:a", 1.0, 0.22)
	tw.tween_interval(3.4 if kind != "shard" else 5.0)
	tw.tween_property(p, "modulate:a", 0.0, 0.4)
	tw.tween_callback(p.queue_free)

func _on_objective() -> void:
	var s := game.story.current()
	if game.story.waiting > 0.0:
		return
	if _step_shown != s["id"]:
		_step_shown = s["id"]
		_card_x = -40.0
		_card.modulate.a = 0.0
		_hint_t = 14.0

func _on_medal(place: int, seconds: float, best: bool) -> void:
	if _medal:
		_medal.queue_free()
	var col: Color = [Look.GOLD, Color(0.82, 0.88, 0.94), Color(0.90, 0.58, 0.36), Look.DIM][place]
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", -4)
	var im := Look.image("trophy", 58, col)
	im.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(im)
	var a := Look.label(["GOLD", "SILVER", "BRONZE", "FINISHED"][place], "bold", 46, col)
	a.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(a)
	var b := Look.label(Look.time_text(seconds) + ("   NEW BEST" if best else ""), "semi", 24)
	b.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(b)
	var card := Look.panel(Look.GLASS, 18, Vector2(26, 12))
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(v)
	root.add_child(card)
	root.move_child(card, touch.get_index())
	var want := Vector2(maxf(card.get_combined_minimum_size().x, 300.0), card.get_combined_minimum_size().y)
	card.size = want
	card.position = Vector2((root.size.x - want.x) * 0.5, _m.y + 58.0)
	card.pivot_offset = want * 0.5
	card.scale = Vector2(0.6, 0.6)
	card.modulate.a = 0.0
	_medal = card
	var tw := card.create_tween()
	tw.set_parallel(true)
	tw.tween_property(card, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(card, "modulate:a", 1.0, 0.25)
	tw.chain().tween_interval(3.0)
	tw.chain().tween_property(card, "modulate:a", 0.0, 0.5)
	tw.chain().tween_callback(func() -> void:
		if _medal == card:
			_medal = null
		card.queue_free())

func fade(to: float, seconds: float, color: Color) -> void:
	var a := _fade.color.a
	_fade.color = Color(color.r, color.g, color.b, a)
	_fade_from = a
	_fade_to = to
	_fade_t = 0.0
	_fade_len = maxf(seconds, 0.01)

func _on_ended() -> void:
	_ending = Ending.new()
	_ending.hud = self
	_ending.game = game
	_ending.margins = _m
	root.add_child(_ending)
	_ending.finished.connect(func() -> void:
		_ending.queue_free()
		_ending = null
		game.return_from_gate())

# ---------------------------------------------------------------- menus

func open(what := "menu") -> void:
	if tablet.visible or title.visible or _ending:
		return
	touch.release_all()
	tablet.open("mission" if what == "menu" else what)

func close() -> void:
	tablet.close()

## True when the simulation should stand still.
func paused() -> bool:
	return tablet.visible and not title.visible

## Android's back button and the keyboard's escape. False = nothing left to close.
func back() -> bool:
	if _ending:
		return true
	if tablet.visible:
		tablet.close()
		return true
	if title.visible:
		return title.back()
	open("menu")
	return true

func show_title() -> void:
	title.open()

func hide_title() -> void:
	title.visible = false

func page(id: String) -> void:
	tablet.show_page(id)

# ---------------------------------------------------------------- every frame

func tick(dt: float) -> void:
	var play := game.playing and not title.visible and not tablet.visible and _ending == null
	touch.active = play
	_show = move_toward(_show, 1.0 if play else 0.0, dt * 4.0)
	touch.opacity = _show
	marks.opacity = _show
	marks.covered = [_card, _comms, _medal]
	marks.thumbs = touch.thumb_rects()
	_status.opacity = _show
	touch.tick(dt)
	marks.tick(dt)
	_status.tick(dt)
	_tick_card(dt)
	_tick_comms(dt)
	_toasts.position = Vector2(root.size.x - _m.z - 340.0, _m.y + 66.0)
	_toasts.size = Vector2(340, 10)
	_toasts.modulate.a = 1.0 if not title.visible else 0.0
	_tick_hurt(dt)
	_tick_cloud()
	if _fade_t < 1.0:
		_fade_t = minf(_fade_t + dt / _fade_len, 1.0)
		_fade.color.a = lerpf(_fade_from, _fade_to, smoothstep(0.0, 1.0, _fade_t))
	_fade.visible = _fade.color.a > 0.003
	if tablet.visible:
		tablet.tick(dt)
	if title.visible:
		title.tick(dt)
	if _ending:
		_ending.tick(dt)

func _tick_card(dt: float) -> void:
	var s := game.story.current()
	var idle := game.story.waiting > 0.0
	if not idle and _step_shown != s["id"]:
		_on_objective()
	var k := 1.0 - exp(-dt * 7.0)
	_card_x = lerpf(_card_x, 0.0 if not idle else -30.0, k)
	_card.modulate.a = lerpf(_card.modulate.a, _show if not idle else 0.0, k)
	_card.visible = _card.modulate.a > 0.01
	_card.position = Vector2(_m.x + _card_x, _m.y)
	if idle:
		return
	_hint_t -= dt
	var ch: Array = Db.table("story")["chapters"]
	_ch.text = "%s  %s" % [Look.roman(int(s["ch"])), (ch[int(s["ch"])] as String).to_upper()]
	var goal: String = s["goal"]
	var hint: String = s["hint"]
	var away: bool = s.has("body") and s["kind"] != "travel" and game.way_back() != ""
	if away:
		var here: bool = s["body"] == game.world.ref.id
		goal = "Return to " + (Db.site(s["body"])["name"] if here else Db.codex(s["body"])["name"] as String)
		hint = "Tap DRIVE to go there." if game.can_drive() else "Take off, then tap DRIVE."
	if _goal.text != goal:
		_goal.text = goal
	var pr := game.story.progress_text() if not away else ""
	var t := pr if pr != "" else (hint if away or _hint_t > 0.0 or game.story.kind() in ["takeoff", "travel", "land", "board"] else "")
	if s["kind"] == "craft" and pr != "" and game.state.can_afford(Db.upgrade(s["upgrade"])["tiers"][int(s["tier"])]["cost"]):
		t = "Ready to build. Open the workshop."
	if game.run and game.run.timed and game.run.running:
		_goal.text = "Survey run"
		t = "Ring %d of %d     %s" % [game.run.next + 1, game.run.points.size(), Look.time_text(game.run.clock)]
	if _sub.text != t:
		_sub.text = t
	_sub.visible = t != ""
	_card.reset_size()

func _tick_comms(dt: float) -> void:
	if not _comms.visible:
		return
	_line_t += dt
	var full := _line.text.length()
	var was := int(_chars)
	_chars = minf(_chars + dt * 46.0, full)
	_line.visible_characters = int(_chars)
	_blip -= dt
	if int(_chars) > was and _blip <= 0.0 and Settings.voice_blips and _chars < full:
		_blip = 0.075
		Sfx.play("blip_" + _voice, -14.0, randf_range(0.92, 1.1))
	var out := _line_t > _line_len
	_comms.modulate.a = move_toward(_comms.modulate.a, 0.0 if out else _show, dt * (3.0 if out else 6.0))
	if out and _comms.modulate.a <= 0.0:
		_comms.visible = false
	var w := minf(540.0, root.size.x * 0.46)
	_line.custom_minimum_size.x = w - 36.0
	_comms.reset_size()
	var x := (root.size.x - _comms.size.x) * 0.5
	var y := _m.y + 52.0
	if _card.visible and x < _card.position.x + _card.size.x + 14.0:
		y = maxf(y, _card.position.y + _card.size.y + 10.0)
	_comms.position = Vector2(x, y)

func _tick_cloud() -> void:
	var w := game.world
	var k := w.cumulus.inside
	_white.visible = k > 0.01
	if _white.visible:
		var mu := maxf(w.sun_dir.dot(w.up_at(game.cam.position)), 0.0)
		var e := (w.sun_color * 0.16 * mu + w.sky_light * 0.45) * w.sun_strength(w.ref) * w.exposure
		_white.color = Color(1.0 - exp(-e.x * 1.3), 1.0 - exp(-e.y * 1.3), 1.0 - exp(-e.z * 1.3)).linear_to_srgb()
		_white.color.a = k * 0.92

func _tick_hurt(dt: float) -> void:
	var h := game.hero.health if game.on_foot else game.ship.hull
	if h < _last_health - 0.004:
		_pain = minf(_pain + 0.35 + (_last_health - h) * 2.0, 1.0)
	_last_health = h
	_pain = move_toward(_pain, 0.0, dt * 0.9)
	var low := clampf((0.35 - h) / 0.35, 0.0, 1.0) * (0.55 + 0.15 * sin(Time.get_ticks_msec() * 0.005))
	var air := 0.0
	if game.on_foot and not game.hero.breathing:
		air = clampf((0.12 - game.hero.oxygen) / 0.12, 0.0, 1.0)
	var a := maxf(maxf(_pain, low), air * 0.9) * _show
	_hurt.visible = a > 0.01
	if _hurt.visible:
		_hurt_mat.set_shader_parameter("amount", a)
		_hurt_mat.set_shader_parameter("tint", Vector3(0.02, 0.03, 0.07) if air * 0.9 >= maxf(_pain, low) else Vector3(0.75, 0.06, 0.03))

## A finger on the message skips to the next line.
func _input(e: InputEvent) -> void:
	if e is InputEventScreenTouch and e.pressed and _comms.visible and _show > 0.5:
		if Rect2(_comms.position, _comms.size).has_point(e.position):
			if _chars < _line.text.length():
				_chars = _line.text.length()
			else:
				_line_t = _line_len
				game.story.skip_line()
			get_viewport().set_input_as_handled()
