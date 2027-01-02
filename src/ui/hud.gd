class_name Hud
extends CanvasLayer
## The whole interface: touch controls, markers, messages, menus. Reads from Game, never the
## other way round.

signal quit_to_title
signal toasted(kind: String, head: String, text: String)

## A short message at the right edge.
class Message:
	var box: PanelContainer
	var stays := 3.4               ## seconds
	var t := 0.0                   ## how long there was time to read it
	var a := 0.0
	var y := 0.0

var game: Game
var touch: TouchLayer
var marks: MarkerLayer
var tablet: Tablet
var title: TitleScreen
var root: Control
var _live: Control                    # everything that lies on the live picture

const MEDALS := ["Gold", "Silver", "Bronze", "Finished"]
const COLUMN := 330.0                 ## width of what there is to read, at the left edge
const RIM := 230.0                    ## the shade behind the words fades out over so wide a rim, or it would look like a box
const ASIDE := 0.16                   ## how much of the interface is left while there is something to look at
const MANY := 3                       ## messages at a time
const GLANCE := 1.3                   ## seconds that every message gets, even if others are waiting

var _card: HBoxContainer              # what to do
var _gem: Control
var _goal: Label
var _sub: Label
var _weather: Label
var _hint_t := 0.0
var _card_x := 0.0
var _digits := RegEx.create_from_string("[0-9]+")
var _news := 0.0                      # a new goal lights up
var _step_shown := ""
var _comms: HBoxContainer             # what is said
var _bar: ColorRect
var _who: Label
var _line: Label
var _comms_y := 0.0
var _veil: NinePatchRect                # a soft shade behind both of them
var _shade := Rect2()
var _line_t := 0.0
var _line_len := 0.0
var _next: Array = []                 # who says what as soon as the line before has gone
var _chars := 0.0
var _voice := "c"
var _blip := 0.0
var _toasts: Control
var _messages: Array[Message] = []    # the first are on the screen, MANY at most
var _status: StatusLayer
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
var _m := Vector4(24, 18, 24, 18)
var _ending: Ending
var _show := 0.0
var _talk := 0.0                      # the same for what is being said: that is still said to the end during a vista
var _scrims: Array[TextureRect] = []

func _ready() -> void:
	layer = 10
	root = Control.new()
	root.name = "Root"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_hurt = ColorRect.new()
	_hurt.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hurt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hurt_mat = ShaderMaterial.new()
	_hurt_mat.shader = load("res://shaders/vignette.gdshader")
	_hurt.material = _hurt_mat
	_hurt.visible = false
	root.add_child(_hurt)
	_live = Control.new()
	_live.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_live.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_live)
	for up: bool in [true, false]:         # a breath of shade along the edges, or white writing drowns in a bright sky
		var t := TextureRect.new()
		t.texture = Look.shape("scrim")
		t.flip_v = not up
		t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		t.stretch_mode = TextureRect.STRETCH_SCALE
		t.mouse_filter = Control.MOUSE_FILTER_IGNORE
		t.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE if up else Control.PRESET_BOTTOM_WIDE)
		if up:
			t.offset_bottom = 120.0
		else:
			t.offset_top = -130.0
		t.modulate.a = 0.0
		_live.add_child(t)
		_scrims.append(t)
	marks = MarkerLayer.new()
	marks.game = game
	_live.add_child(marks)
	_status = StatusLayer.new()
	_status.game = game
	_live.add_child(_status)
	_build_card()
	_build_comms()
	_toasts = Control.new()
	_toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_live.add_child(_toasts)
	touch = TouchLayer.new()
	touch.game = game
	touch.menu_pressed = open
	_live.add_child(touch)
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
	_veil = NinePatchRect.new()
	_veil.texture = Look.shape("veil")
	for side in 4:
		_veil.set_patch_margin(side, 127)
	_veil.scale = Vector2.ONE * RIM / 127.0
	_veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_live.add_child(_veil)
	_card = Look.row(11)
	_gem = Control.new()
	_gem.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gem.custom_minimum_size = Vector2(16, 26)
	_gem.draw.connect(func() -> void:
		var c := Vector2(8.0, 14.0)
		var q := PackedVector2Array([c + Vector2(0, -7), c + Vector2(7, 0), c + Vector2(0, 7), c + Vector2(-7, 0)])
		if _news > 0.0:
			Look.disc(_gem, "halo", c, 7.0 + 26.0 * (1.0 - _news), Color(Look.ORANGE, _news))
		_gem.draw_colored_polygon(q, Look.ORANGE)
		q.append(q[0])
		_gem.draw_polyline(q, Look.ORANGE, 1.2, true))
	_card.add_child(_gem)
	var v := Look.column(1)
	_card.add_child(v)
	_goal = Look.soften(Look.label("", "semi", 20), true)
	_goal.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_goal.custom_minimum_size = Vector2(COLUMN - 27.0, 0)
	v.add_child(_goal)
	_sub = Look.soften(Look.label("", "medium", 16, Look.DIM.lerp(Look.INK, 0.4)), true)
	_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sub.custom_minimum_size = Vector2(COLUMN - 27.0, 0)
	v.add_child(_sub)
	_weather = Look.soften(Look.label("", "semi", 16), true)
	_weather.visible = false
	v.add_child(_weather)
	_live.add_child(_card)

func _build_comms() -> void:
	_comms = Look.row(13)
	_bar = ColorRect.new()
	_bar.custom_minimum_size = Vector2(2.5, 0)
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_comms.add_child(Look.gap(0))
	_comms.add_child(_bar)
	var v := Look.column(1)
	_comms.add_child(v)
	_who = Look.soften(Look.label("", "semi", 15), true)
	v.add_child(_who)
	_line = Look.soften(Look.label("", "medium", 18), true)
	_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_line.custom_minimum_size = Vector2(COLUMN - 20.0, 0)
	v.add_child(_line)
	_comms.visible = false
	_live.add_child(_comms)

# ---------------------------------------------------------------- events

func _on_said(who: String, text: String) -> void:
	if _comms.visible and _comms.modulate.a > 0.0:
		_next = [who, text]
		_line_t = maxf(_line_t, _line_len)
	else:
		_speak(who, text)

func _speak(who: String, text: String) -> void:
	_next = []
	var v: Array = Db.table("story")["voices"][who]
	_voice = "c" if who == "k" else who
	_who.text = v[0]
	var c := Look.ORANGE.lerp(Look.INK, 0.25) if who == "h" else Look.CYAN
	_who.add_theme_color_override("font_color", c)
	_bar.color = c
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
	var col: Color = {"codex": Look.CYAN, "upgrade": Look.ORANGE, "shard": Look.CYAN, "warn": Look.RED}.get(kind, Look.INK)
	var ic: String = {"codex": "book-2", "upgrade": "tools", "shard": "diamond", "warn": "alert-triangle"}.get(kind, "info-circle")
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.modulate.a = 0.0
	p.add_theme_stylebox_override("panel", Look.box(Look.GLASS, 24, Color.TRANSPARENT, 1, Vector2(16, 7)))
	var h := Look.row(11)
	p.add_child(h)
	h.add_child(Look.image(ic, 24, col))
	var v := Look.column(-2)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_child(v)
	v.add_child(Look.label(head, "semi", 16))
	if text != "":
		var l := Look.label(text, "text", 14, Look.DIM)
		if l.get_minimum_size().x > 262.0:                  # as wide as the column of messages has room for
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l.custom_minimum_size.x = 262.0
		v.add_child(l)
	h.add_child(Look.gap(0))
	_toasts.add_child(p)
	var m := Message.new()
	m.box = p
	if kind == "shard":
		m.stays = 5.0
	_messages.append(m)

## They come below each other. For a fourth one the oldest goes early, and when one has gone the others move up.
func _tick_messages(dt: float) -> void:
	_toasts.position = Vector2(root.size.x - _m.z, _m.y + 64.0 * clampf(Settings.ui_scale, 0.8, 1.3))
	_toasts.modulate.a = _show
	if title.visible:
		for m in _messages:
			m.box.queue_free()
		_messages.clear()
	if _messages.size() > MANY:
		_messages[0].stays = minf(_messages[0].stays, maxf(_messages[0].t, GLANCE))
	var goes_on := dt if touch.active and _show > 0.5 else 0.0       # they wait until somebody can read them
	var y := 0.0
	for i in mini(_messages.size(), MANY):
		var m := _messages[i]
		m.t += goes_on
		var done := m.t >= m.stays
		m.y = y if m.a <= 0.0 else lerpf(m.y, y, 1.0 - exp(-dt * 11.0))
		m.a = move_toward(m.a, 0.0 if done else 1.0, dt * 5.0)
		m.box.reset_size()
		m.box.position = Vector2(-m.box.size.x, m.y)
		m.box.modulate.a = m.a
		y = m.y + m.box.size.y + 8.0
		if done and m.a <= 0.0:
			m.box.queue_free()
	_messages = _messages.filter(func(m: Message) -> bool: return not m.box.is_queued_for_deletion())

func _on_objective() -> void:
	var s := game.story.current()
	if game.story.waiting > 0.0:
		return
	if _step_shown != s["id"]:
		_step_shown = s["id"]
		_card_x = -30.0
		_card.modulate.a = 0.0
		for l: Label in [_goal, _sub]:
			l.text = ""
			l.modulate.a = 0.0
		_hint_t = 14.0
		_news = 1.0

## Aim for the next medal on this world. After gold, try to beat the saved time.
func _survey_pace(r: SurveyRun) -> String:
	var best := float(game.state.runs.get(r.site.body_id, INF))
	var place := r.medal(best) - 1
	var target := r.limit(place) if place >= 0 else best
	var title: String = MEDALS[place] if place >= 0 else "Best"
	if not r.running or r.next < 2:
		return "%s    %.2f s" % [title + " target" if place >= 0 else "Personal best", target]
	var gap := r.pace_delta(target)
	if absf(gap) < 0.05:
		return "On %s pace" % title.to_lower()
	return "%s pace    %.1f s %s" % [title, absf(gap), "ahead" if gap < 0.0 else "behind"]

func _on_medal(place: int, seconds: float, best: bool) -> void:
	if _medal:
		_medal.queue_free()
	var col: Color = [Look.GOLD, Color(0.82, 0.88, 0.94), Color(0.90, 0.58, 0.36), Look.DIM][place]
	# Leave the sight clear below the result, even on the shortest phone layout.
	var v := Look.column(0)
	var heading := Look.row(9)
	heading.alignment = BoxContainer.ALIGNMENT_CENTER
	heading.add_child(Look.image("trophy", 34, col))
	heading.add_child(Look.soften(Look.label(MEDALS[place], "semi", 30)))
	v.add_child(heading)
	var b := Look.soften(Look.label("%.2f s" % seconds + ("  new best" if best else ""), "num", 18, Look.DIM))
	b.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(b)
	if place > 0 or not best:
		var target := Look.soften(Look.label(_survey_pace(game.run), "medium", 16, Look.CYAN))
		target.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(target)
	_live.add_child(v)
	_live.move_child(v, touch.get_index())
	var want := v.get_combined_minimum_size()
	v.size = want
	v.position = Vector2((root.size.x - want.x) * 0.5, _m.y + 88.0)
	v.pivot_offset = want * 0.5
	v.scale = Vector2(0.7, 0.7)
	v.modulate.a = 0.0
	_medal = v
	var tw := v.create_tween()
	tw.set_parallel(true)
	tw.tween_property(v, "scale", Vector2.ONE, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(v, "modulate:a", 1.0, 0.25)
	tw.chain().tween_interval(3.0)
	tw.chain().tween_property(v, "modulate:a", 0.0, 0.5)
	tw.chain().tween_callback(func() -> void:
		if _medal == v:
			_medal = null
		v.queue_free())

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
	_show = move_toward(_show, (ASIDE if game.vista.on() else 1.0) if play else 0.0, dt * (2.2 if game.vista.on() else 4.0))
	_talk = move_toward(_talk, 1.0 if play else 0.0, dt * 4.0)
	_live.visible = (not tablet.visible or tablet.closing) and not title.visible      # gone at once: the menu takes a picture of what is behind it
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
	_shade_words(dt)
	for t in _scrims:
		t.modulate.a = _show * 0.42
	_tick_messages(dt)
	_tick_hurt(dt)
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
	var racing := game.run and game.run.timed and game.run.running
	var route := game.state.expedition
	var at_expedition := route != "" and route == game.world.ref.id and game.near_site(Game.NEAR)
	var flying_to_expedition := route != "" and not game.on_foot and (game.course == route or at_expedition)
	var visiting := game.docked() or OrbitalDock.is_route(game.course)
	var idle := not visiting and game.story.waiting > 0.0 and not racing and not game.tracked and not game.signal_target and not flying_to_expedition
	if not idle and _step_shown != s["id"]:
		_on_objective()
	var k := 1.0 - exp(-dt * 7.0)
	_card_x = lerpf(_card_x, 0.0 if not idle else -20.0, k)
	_card.modulate.a = lerpf(_card.modulate.a, _show if not idle else 0.0, k)
	_card.visible = _card.modulate.a > 0.01
	_card.position = Vector2(_m.x + _card_x, _m.y - 2.0)
	if _news > 0.0:
		_news = maxf(_news - dt * 1.1, 0.0)
		_gem.queue_redraw()
	if idle:
		return
	_hint_t -= dt
	var goal: String = s["goal"]
	var away: bool = s.has("body") and s["kind"] != "travel" and game.way_back() != ""
	var hint := game.story.advice(away)
	if away:
		goal = "Return to " + game.course_name(game.way_back())
	if visiting and not racing:
		if game.docked() and game.on_foot:
			goal = "The Silent Freighter" if game.state.codex.has("kestrel") else "Last light"
		else:
			goal = game.course_name(game.station.route if game.docked() else game.course)
	elif racing:
		goal = "Survey run"
	elif game.signal_target:
		goal = game.site.data["expedition"]["name"]
	elif game.tracked:
		goal = "Gather " + str(Db.item(game.tracked.item)["name"])
	elif flying_to_expedition:
		goal = Db.site(route)["expedition"]["name"]
	_reword(_goal, goal, dt)
	var pr := game.story.progress_text() if not away else ""
	var t := pr if pr != "" else (hint if away or _hint_t > 0.0 or game.story.kind() in ["takeoff", "travel", "land", "board"] else "")
	if s["kind"] == "craft" and pr != "" and game.state.can_afford(Db.upgrade(s["upgrade"])["tiers"][int(s["tier"])]["cost"]):
		t = "Ready to build. Open the workshop."
	if racing:
		t = "Ring %d of %d     %s\n%s" % [game.run.next + 1, game.run.points.size(), Look.time_text(game.run.clock), _survey_pace(game.run)]
	elif visiting:
		t = _orbital_text()
	elif game.signal_target:
		t = _signal_text()
	elif game.tracked:
		t = _gather_text()
	elif flying_to_expedition:
		match game.ship.phase:
			Ship.Phase.DRIVE:
				t = "Arriving in " + Db.eta_text(game.ship.drive_eta)
			Ship.Phase.LANDING:
				t = "Landing…"
			Ship.Phase.TAKEOFF:
				t = "Climbing…"
			Ship.Phase.LANDED:
				t = "Step out to follow the signal" if at_expedition else "Take off, then tap Drive"
			_:
				t = "Land near " + str(Db.site(route)["name"]) if at_expedition else "Tap Drive for " + str(Db.codex(route)["name"])
	var front := game.world.front
	var weather := ""
	if not racing and not visiting and game.world.camera_alt - game.world.camera_ground < 380.0:
		weather = front.report(game.hero.speed if game.on_foot else game.ship.speed)
	_weather.modulate = Look.CYAN if front.shelter > 0.6 else Look.ORANGE.lerp(Color.WHITE, 0.35)
	_weather.text = weather
	_weather.visible = weather != ""
	_reword(_sub, t, dt)
	_card.reset_size()

func _orbital_text() -> String:
	if game.docked():
		if game.on_foot:
			return game.station.guide(game.state)
		if game.course != "":
			return "Undock for " + game.course_name(game.course)
		return "Exit ship for the freight lift" if game.station is Freighter else "Exit ship for Flight Control or undock"
	if game.on_foot:
		return "Board Horizon for " + game.course_name(game.course)
	match game.ship.phase:
		Ship.Phase.LANDED: return "Take off, then tap Drive"
		Ship.Phase.TAKEOFF: return "Climbing…"
		Ship.Phase.DRIVE: return "Approach in " + Db.eta_text(game.ship.drive_eta)
		Ship.Phase.LANDING: return "Docking…"
	if game.can_dock():
		return "Tap Dock to engage the landing guide"
	return "Tap Drive to line up with the berth"

func _signal_text() -> String:
	var left := game.scanner.distance_to_range(game.signal_target, game.hero.position)
	var signals: Array = game.site.data["expedition"]["sites"]
	var number := signals.find(game.signal_target.codex) + 1
	var prefix := "Signal %d of %d     " % [number, signals.size()]
	if game.scanner.busy and game.scanner.target == game.signal_target:
		return prefix + "Analyzing…"
	if left <= 0.0:
		return prefix + "Tap Scan"
	var closing := game.hero.vel.dot((game.destination() - game.hero.position).normalized())
	if closing > 0.5:
		return prefix + Db.eta_text(left / closing) + " to scan range"
	return prefix + Db.distance_text(ceilf(left)) + " to scan range"

func _gather_text() -> String:
	var count := "%d of %d     " % [game.state.count(game.tracked.item), game.tracked_cost()]
	var to := game.destination() - game.hero.position
	var left := to.length() - Game.MINE_RANGE
	if left <= 0.0:
		return count + "Ready to mine"
	var closing := game.hero.vel.dot(to.normalized())
	if closing > 0.5:
		return count + "Mining range in " + Db.eta_text(left / closing)
	return count + Db.distance_text(maxf(1.0, left)) + " to mining range"

## Other words: the old ones go, then the new ones come. A number in them that has changed is simply the new one.
func _reword(l: Label, t: String, dt: float) -> void:
	if l.text != t and (l.modulate.a <= 0.0 or _digits.sub(l.text, "", true) == _digits.sub(t, "", true)):
		l.text = t
	l.modulate.a = move_toward(l.modulate.a, 1.0, dt * 6.0) if l.text == t else move_toward(l.modulate.a, 0.0, dt * 8.0)
	l.visible = l.text != ""

func _tick_comms(dt: float) -> void:
	if title.visible:                     # what was said in another game
		_comms.visible = false
		_next = []
	if not _comms.visible:
		return
	var fresh := _comms.modulate.a <= 0.0
	var goes_on := dt if touch.active else 0.0        # while a menu is open it waits
	_line_t += goes_on
	var full := _line.text.length()
	var was := int(_chars)
	_chars = minf(_chars + goes_on * 46.0, full)
	_line.visible_characters = int(_chars)
	_blip -= dt
	if int(_chars) > was and _blip <= 0.0 and Settings.voice_blips and _chars < full:
		_blip = 0.075
		Sfx.play("blip_" + _voice, -14.0, randf_range(0.92, 1.1))
	var out := _line_t > _line_len
	_comms.modulate.a = move_toward(_comms.modulate.a, 0.0 if out else _talk, dt * (8.0 if _next else 3.0 if out else 6.0))
	if out and _comms.modulate.a <= 0.0:
		_comms.visible = false
		if _next:
			_speak(_next[0], _next[1])
	_comms.reset_size()
	var y := _card.position.y + (_card.size.y if _card.visible else 0.0) + 14.0      # below what to do, however long that is
	_comms_y = y if fresh else lerpf(_comms_y, y, 1.0 - exp(-dt * 9.0))
	_comms.position = Vector2(_m.x - 9.0, _comms_y)

## The darker spot behind the words grows and fades with them.
func _shade_words(dt: float) -> void:
	var a := 0.0
	var r := Rect2(_m.x, _m.y, 10, 10)
	for c: Control in [_card, _comms]:
		if c.visible:
			a = maxf(a, c.modulate.a)
			r = r.merge(Rect2(c.position, c.size))
	r = r.grow_individual(190.0, 190.0, 165.0, 150.0)                 # the rim is as wide as RIM, most of it outside the words
	r = r.grow_individual(0.0, 0.0, maxf(RIM * 2.0 - r.size.x, 0.0), maxf(RIM * 2.0 - r.size.y, 0.0))
	var k := 1.0 - exp(-dt * 7.0) if _veil.visible else 1.0
	_shade = Rect2(_shade.position.lerp(r.position, k), _shade.size.lerp(r.size, k))
	_veil.visible = a > 0.01
	_veil.modulate.a = a * 0.30
	_veil.position = _shade.position
	_veil.size = _shade.size / _veil.scale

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
	if e is InputEventScreenTouch and e.pressed and _comms.visible and _talk > 0.5:
		if Rect2(_comms.position, _comms.size).has_point(e.position):
			if _chars < _line.text.length():
				_chars = _line.text.length()
			else:
				_line_t = _line_len
				game.story.skip_line()
			get_viewport().set_input_as_handled()
