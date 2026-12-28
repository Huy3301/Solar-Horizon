class_name TouchLayer
extends Control
## The touch controls: a stick that appears under the left thumb, a look area under the right one,
## a speed lever and a few big buttons. Handles any number of fingers and draws itself.

class Pad:
	var id := ""
	var icon := ""
	var text := ""
	var c := Vector2.ZERO
	var r := 40.0
	var wide := 0.0                ## > 0: a pill this wide instead of a circle
	var hold := false              ## held action instead of a tap
	var shown := false
	var alpha := 0.0
	var ring := -1.0               ## 0..1 draws a gauge around the button
	var ring_color := Look.CYAN
	var hot := false               ## orange: do this now
	var dim := false
	var finger := -1
	var press := 0.0

const STICK_R := 62.0
const DEAD := 0.13
const LOOK := 0.0054               ## radians per canvas unit

var game: Game
var active := true
var opacity := 1.0
var margins := Vector4(22, 16, 22, 16)
var pads: Dictionary = {}
var menu_pressed := Callable()

var stick_finger := -1
var stick_o := Vector2.ZERO
var stick_v := Vector2.ZERO
var sprint := false
var look_finger := -1
var lever_finger := -1
var lever := 0.0
var used_touch := false

var _look := Vector2.ZERO
var _last: Dictionary = {}         # finger -> last position
var _stick_a := 0.0
var _lever_a := 0.0
var _scale := 1.0
var _t := 0.0
var _keys := Controls.new()

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for d: Array in [["jump", "arrow-big-up-lines", "JUMP", 52.0, true], ["use", "focus-2", "MINE", 44.0, true], ["scan", "radar-2", "SCAN", 38.0, false],
			["call", "rocket", "CALL SHIP", 32.0, false], ["boost", "flame", "BOOST", 50.0, true], ["land", "plane-arrival", "LAND", 42.0, false],
			["go", "", "", 31.0, false], ["drive", "", "", 31.0, false], ["shop", "tools", "OPEN WORKSHOP", 31.0, false], ["map", "map-2", "", 27.0, false], ["menu", "player-pause", "", 27.0, false]]:
		var p := Pad.new()
		p.id = d[0]
		p.icon = d[1]
		p.text = d[2]
		p.r = d[3]
		p.hold = d[4]
		pads[p.id] = p

func pad(id: String) -> Pad:
	return pads[id]

func _layout() -> void:
	_scale = clampf(Settings.ui_scale, 0.8, 1.3)
	var s := size
	var k := _scale
	var rx := s.x - margins.z
	var by := s.y - margins.w
	var put := func(id: String, x: float, y: float) -> void: pads[id].c = Vector2(rx - x * k, by - y * k)
	var fly := game.playing and not game.on_foot
	put.call("jump", 62.0, 64.0)
	put.call("use", 176.0, 50.0)
	if fly:
		put.call("scan", 238.0, 148.0)
	else:
		put.call("scan", 54.0, 178.0)
	put.call("call", 146.0, 160.0)
	put.call("boost", 140.0, 60.0)
	put.call("land", 140.0, 172.0)
	for id: String in ["go", "drive", "shop"]:
		put.call(id, 0.0, 38.0 if id != "shop" else 110.0)
		pads[id].c.x = rx - (224.0 if not fly or id != "go" else 206.0) * k - pads[id].wide * 0.5
	pads["menu"].c = Vector2(rx - 24.0 * k, margins.y + 28.0 * k)
	pads["map"].c = Vector2(rx - 88.0 * k, margins.y + 28.0 * k)

func lever_rect() -> Rect2:
	var k := _scale
	return Rect2(size.x - margins.z - 54.0 * k, size.y - margins.w - 262.0 * k, 46.0 * k, 256.0 * k)

## Where the thumbs live. Arrows at the edge of the screen keep out of it.
func thumb_rects() -> Array[Rect2]:
	var k := _scale
	var b := size.y - margins.w
	var w := (282.0 if _flying() else 232.0) * k
	return [Rect2(size.x - margins.z - w, b - 352.0 * k, w + margins.z, 470.0 * k), Rect2(0, b - 176.0 * k, margins.x + 172.0 * k, 400.0 * k)]

# ---------------------------------------------------------------- what is on offer

func _choose() -> void:
	var on := active and game.playing and game.locked < 1.0 and not game.dead
	for p: Pad in pads.values():
		p.shown = false
		p.hot = false
		p.dim = false
		p.ring = -1.0
	pads["menu"].shown = active and game.playing
	pads["map"].shown = active and game.playing
	if not on:
		return
	var st := game.story.current()
	var kind: String = st["kind"] if game.story.waiting <= 0.0 else ""
	var prompt := game.prompt()
	var go := pad("go")
	var drive := pad("drive")
	var scan := pad("scan")
	scan.shown = true
	scan.ring = 1.0 - clampf(game.scanner._cool / 1.6, 0.0, 1.0) if game.scanner._cool > 0.0 else -1.0
	scan.ring_color = Look.CYAN
	if game.on_foot:
		var h := game.hero
		var jump := pad("jump")
		jump.shown = true
		jump.ring = h.fuel
		jump.ring_color = Look.CYAN if h.fuel > 0.25 else Look.RED
		jump.hot = kind == "jet"
		jump.text = "JUMP" if h.grounded else "JET"
		var near := game.near_deposit()
		var use := pad("use")
		use.shown = near != null
		use.hot = near != null
		use.ring = 1.0 - near.left if near and near.left < 1.0 else -1.0
		use.ring_color = Look.INK
		scan.hot = kind == "scan" and _scan_ready()
		var call_ := pad("call")
		call_.shown = game.ship.phase == Ship.Phase.LANDED and game.hero.position.distance_to(game.ship.position) > 70.0
		go.shown = prompt != ""
		if go.shown:                       # a button keeps its words while it fades away
			go.text = prompt
			go.icon = {"BOARD": "door-enter", "TOUCH": "hand-finger", "PLACE SHARDS": "diamond"}.get(prompt, "")
		go.hot = prompt != "BOARD" or kind in ["board", "travel", "gate_fly"]
	else:
		var sh := game.ship
		var landed := sh.phase == Ship.Phase.LANDED
		var flying := sh.phase == Ship.Phase.FLY
		var boost := pad("boost")
		boost.shown = flying
		boost.ring = sh.boost_energy
		boost.ring_color = Look.CYAN if sh.boost_energy > 0.25 else Look.RED
		scan.shown = flying or landed
		scan.hot = false
		var land := pad("land")
		var settling := sh.can_call_off()
		land.shown = landed or settling or game.can_land()
		if land.shown:
			land.icon = "plane-departure" if landed else "player-stop" if settling else "plane-arrival"
			land.text = "TAKE OFF" if landed else "STOP" if settling else "LAND"
		land.hot = (landed and kind in ["takeoff", "travel", "gate_fly", "rings"]) or (not landed and kind == "land" and game.world.ref.id == st.get("body", "") and game.near_site(2600.0))
		go.shown = landed
		go.text = "EXIT SHIP"
		go.icon = "door-exit"
		go.hot = landed and kind in ["scan", "goto", "relay", "gate_key", "mine"] and st.get("body", game.world.ref.id) == game.world.ref.id
		drive.shown = game.can_drive()
		if drive.shown:
			drive.icon = "player-stop" if sh.phase == Ship.Phase.DRIVE else "rocket"
			var to: String = "PAD" if game.course == game.arrived_at else (Db.codex(game.course).get("name", "") as String).to_upper().trim_prefix("THE ")
			drive.text = "STOP" if sh.phase == Ship.Phase.DRIVE else "DRIVE TO " + to
		drive.hot = sh.phase != Ship.Phase.DRIVE
	var shop := pad("shop")
	shop.shown = kind == "craft" and game.state.can_afford(Db.upgrade(st["upgrade"])["tiers"][int(st["tier"])]["cost"])
	shop.hot = true
	for p: Pad in [go, drive, shop]:
		if p.shown:
			p.wide = maxf(_text_w(p.text, 20) + (74.0 if p.icon != "" else 44.0), 150.0) * _scale

func _scan_ready() -> bool:
	var m := game.story.marker()
	return m != Vector3.INF and m.distance_to(game.player_position()) < 26.0

func _text_w(t: String, px: int) -> float:
	return Look.font("semi").get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x

# ---------------------------------------------------------------- fingers

func _input(e: InputEvent) -> void:
	if not active or not is_visible_in_tree():
		return
	if e is InputEventScreenTouch:
		if e.pressed:
			if press(e.index, e.position):
				get_viewport().set_input_as_handled()
		else:
			release(e.index)
	elif e is InputEventScreenDrag:
		drag(e.index, e.position)

func press(i: int, p: Vector2) -> bool:
	used_touch = true
	_last[i] = p
	var best: Pad = null
	var score := 1.0
	for b: Pad in pads.values():
		if not b.shown or b.finger >= 0:
			continue
		var d := _hit(b, p)
		if d < score:
			score = d
			best = b
	if best:
		best.finger = i
		Settings.buzz(12, 0.4)
		if best.id in ["menu", "map", "shop"]:
			Sfx.play("tick")
			best.finger = -1
			if menu_pressed.is_valid():
				menu_pressed.call("workshop" if best.id == "shop" else best.id)
		elif best.id == "call":
			game.call_ship()
		elif best.id == "drive":
			game.drive()
		elif not best.hold:
			game.controls.tap("interact" if best.id == "go" else best.id)
		return true
	if not game.playing:
		return false
	if _flying() and lever_rect().grow_individual(22, 18, 40, 30).has_point(p) and lever_finger < 0:
		lever_finger = i
		_move_lever(p)
		return true
	if p.x < size.x * 0.45 and stick_finger < 0:
		stick_finger = i
		var m := STICK_R * _scale
		stick_o = Vector2(clampf(p.x, margins.x + m, size.x), clampf(p.y, m + 60.0, size.y - margins.w - m * 0.8))
		stick_v = Vector2.ZERO
		sprint = false
		return true
	if look_finger < 0:
		look_finger = i
		return true
	return false

## Distance as a fraction of the touch target: below 1 is a hit.
func _hit(b: Pad, p: Vector2) -> float:
	var r := maxf(b.r * _scale * 1.16, 34.0)
	if b.wide > 0.0:
		var h := maxf(b.wide * 0.5 - b.r * _scale, 0.0)
		return Vector2(maxf(absf(p.x - b.c.x) - h, 0.0), p.y - b.c.y).length() / (r + 4.0)
	return p.distance_to(b.c) / r

func drag(i: int, p: Vector2) -> void:
	if i == stick_finger:
		var m := STICK_R * _scale
		var d := p - stick_o
		var l := d.length()
		if l > m * 1.7:                      # the base follows a thumb that wanders
			stick_o += d * (1.0 - m * 1.7 / l)
			d = p - stick_o
			l = d.length()
		stick_v = d / m
		if game.on_foot:
			sprint = l > m * 1.28 or (sprint and l > m * 0.95)
	elif i == lever_finger:
		_move_lever(p)
	elif i == look_finger and _last.has(i):
		var d := p - (_last[i] as Vector2)
		var gain := clampf(0.8 + d.length() * 0.02, 0.8, 1.5)
		_look += Vector2(d.x, -d.y) * LOOK * gain
	_last[i] = p

func release(i: int) -> void:
	_last.erase(i)
	if i == stick_finger:
		stick_finger = -1
		stick_v = Vector2.ZERO
		sprint = false
	if i == look_finger:
		look_finger = -1
	if i == lever_finger:
		lever_finger = -1
	for b: Pad in pads.values():
		if b.finger == i:
			b.finger = -1

func release_all() -> void:
	for i: int in _last.keys():
		release(i)
	stick_finger = -1
	stick_v = Vector2.ZERO
	look_finger = -1
	lever_finger = -1
	_look = Vector2.ZERO
	for b: Pad in pads.values():
		b.finger = -1

func _move_lever(p: Vector2) -> void:
	var r := lever_rect()
	var was := lever
	lever = clampf(1.0 - (p.y - r.position.y - 20.0) / (r.size.y - 40.0), 0.0, 1.0)
	if floori(was * 10.0) != floori(lever * 10.0):
		Settings.buzz(8, 0.25)

func _flying() -> bool:
	return not game.on_foot and game.ship.phase == Ship.Phase.FLY

# ---------------------------------------------------------------- every frame

## Turns fingers, keys and gamepad into what the player wants. Call before Game.step().
func feed(dt: float) -> void:
	var c := game.controls
	c.steer = Vector2.ZERO
	c.boost = false
	c.jump = false
	c.use = false
	if not active:
		return
	c.throttle_delta = 0.0
	if Input.get_connected_joypads().size() > 0 or not OS.has_feature("mobile"):
		c.poll_devices(not game.on_foot, dt)
	if stick_finger >= 0:
		var l := minf(stick_v.length(), 1.0)
		if l > DEAD:
			var k := (l - DEAD) / (1.0 - DEAD)
			if _flying():
				k = pow(k, 1.45)
			c.steer = Vector2(stick_v.x, -stick_v.y).normalized() * k
		c.boost = c.boost or (sprint and game.on_foot)
	c.boost = c.boost or (pad("boost").finger >= 0 and pad("boost").shown)
	c.jump = c.jump or pad("jump").finger >= 0
	c.use = c.use or pad("use").finger >= 0
	c.look += _look
	_look = Vector2.ZERO
	if lever_finger >= 0:
		c.throttle = lever
	elif absf(c.throttle_delta) > 0.0:
		c.throttle = clampf(game.ship.throttle + c.throttle_delta, 0.0, 1.0)
	if c.take("menu") and menu_pressed.is_valid():
		menu_pressed.call("menu")
	if c.take("map") and menu_pressed.is_valid():
		menu_pressed.call("map")

func tick(dt: float) -> void:
	_t += dt
	_layout()
	_choose()
	for b: Pad in pads.values():
		b.alpha = move_toward(b.alpha, 1.0 if b.shown else 0.0, dt * 6.0)
		b.press = move_toward(b.press, 1.0 if b.finger >= 0 else 0.0, dt * (14.0 if b.finger >= 0 else 7.0))
		if not b.shown:
			b.finger = -1
	_stick_a = move_toward(_stick_a, 1.0 if stick_finger >= 0 else 0.0, dt * (9.0 if stick_finger >= 0 else 4.0))
	_lever_a = move_toward(_lever_a, 1.0 if active and game.playing and _flying() and not game.dead else 0.0, dt * 5.0)
	if lever_finger < 0:
		lever = game.ship.throttle
	queue_redraw()

func _draw() -> void:
	if opacity <= 0.01:
		return
	if game == null or not game.playing:
		return
	_draw_stick()
	if _lever_a > 0.0:
		_draw_lever(_lever_a * opacity)
	for b: Pad in pads.values():
		if b.alpha > 0.01:
			_draw_pad(b, b.alpha * opacity)

func _fade(c: Color, a: float) -> Color:
	return Color(c.r, c.g, c.b, c.a * a)

func _draw_stick() -> void:
	var m := STICK_R * _scale
	var a := _stick_a * opacity
	if a < 1.0 and active and not game.dead and (game.on_foot or _flying()):
		# where the thumb can go
		var home := Vector2(margins.x + m + 34.0 * _scale, size.y - margins.w - m - 26.0 * _scale)
		var g := (1.0 - a) * 0.55 * opacity
		draw_circle(home, m, _fade(Look.GLASS, g * 0.55))
		draw_arc(home, m, 0, TAU, 56, _fade(Look.INK, g * 0.34), 1.6, true)
		draw_circle(home, m * 0.36, _fade(Look.INK, g * 0.20))
	if a <= 0.0:
		return
	draw_circle(stick_o, m, _fade(Look.GLASS, a * 0.7))
	draw_arc(stick_o, m, 0, TAU, 64, _fade(Look.INK, a * 0.40), 1.8, true)
	var v := stick_v.limit_length(1.0)
	var col := Look.ORANGE if sprint else Look.INK
	if v.length() > DEAD:
		var ang := v.angle()
		draw_arc(stick_o, m, ang - 0.55, ang + 0.55, 24, _fade(col, a * 0.95), 4.0, true)
	var knob := stick_o + stick_v.limit_length(1.3 if sprint else 1.0) * m
	draw_circle(knob, m * 0.42, _fade(col, a * 0.30))
	draw_circle(knob, m * 0.34, _fade(col, a * 0.85))
	if game.on_foot and v.length() > 0.8 and not sprint:
		var n := v.normalized()
		var t := stick_o + n * m * 1.32
		var s := n.orthogonal()
		draw_polyline(PackedVector2Array([t - s * 9.0 - n * 6.0, t + n * 3.0, t + s * 9.0 - n * 6.0]), _fade(Look.INK, a * 0.6), 3.0, true)

func _draw_lever(a: float) -> void:
	var r := lever_rect()
	var x := r.position.x + r.size.x * 0.5
	var y0 := r.position.y + 20.0
	var y1 := r.end.y - 20.0
	var w := 13.0 * _scale
	draw_line(Vector2(x, y0), Vector2(x, y1), _fade(Look.GLASS, a * 1.2), w * 2.0)
	draw_circle(Vector2(x, y0), w, _fade(Look.GLASS, a * 1.2))
	draw_circle(Vector2(x, y1), w, _fade(Look.GLASS, a * 1.2))
	for i in 11:
		var ty := lerpf(y1, y0, i / 10.0)
		var major := i % 5 == 0
		draw_line(Vector2(x - (24.0 if major else 20.0) * _scale, ty), Vector2(x - 16.0 * _scale, ty), _fade(Look.INK, a * (0.75 if major else 0.35)), 1.6)
	var ky := lerpf(y1, y0, lever)
	draw_line(Vector2(x, y1), Vector2(x, ky), _fade(Look.CYAN, a * 0.75), 5.0 * _scale)
	var on := lever_finger >= 0
	var kr := Rect2(x - 25.0 * _scale, ky - 11.0 * _scale, 50.0 * _scale, 22.0 * _scale)
	draw_style_box(Look.box(_fade(Look.INK, a * (1.0 if on else 0.90)), 8), kr)
	draw_line(Vector2(kr.position.x + 10.0, ky), Vector2(kr.end.x - 10.0, ky), _fade(Color(0.05, 0.08, 0.12), a * 0.6), 2.0)
	_text(Vector2(x, r.position.y - 6.0), "SPEED", 14, _fade(Look.DIM, a))

func _draw_pad(b: Pad, a: float) -> void:
	var r := b.r * _scale * lerpf(1.0, 0.93, b.press)
	var hot := b.hot
	var pulse := 0.5 + 0.5 * sin(_t * 4.2)
	var bg := Look.GLASS.lerp(Color(Look.ORANGE, 0.94), maxf(b.press, 0.90 if hot and b.wide > 0.0 else 0.0))
	var ink := Look.INK if not (hot and b.wide > 0.0) else Color(0.06, 0.05, 0.05)
	if b.press > 0.5:
		ink = Color(0.06, 0.05, 0.05)
	if b.wide > 0.0:
		var w := b.wide * lerpf(1.0, 0.97, b.press)
		var rect := Rect2(b.c - Vector2(w * 0.5, r), Vector2(w, r * 2.0))
		if hot:
			draw_style_box(Look.box(_fade(Look.ORANGE, a * 0.22 * pulse), int(r + 7.0)), rect.grow(7.0))
		draw_style_box(Look.box(_fade(bg, a), int(r), _fade(Look.INK, a * (0.0 if hot else 0.42)), 2), rect)
		var tw := _text_w(b.text, roundi(20 * _scale))
		var ic := Look.icon(b.icon) if b.icon != "" else null
		var iw := 26.0 * _scale if ic else 0.0
		var x := b.c.x - (tw + (iw + 9.0 * _scale if ic else 0.0)) * 0.5
		if ic:
			draw_texture_rect(ic, Rect2(x, b.c.y - iw * 0.5, iw, iw), false, _fade(ink, a))
			x += iw + 9.0 * _scale
		draw_string(Look.font("semi"), Vector2(x, b.c.y + 7.0 * _scale), b.text, HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(20 * _scale), _fade(ink, a))
		return
	if hot:
		draw_circle(b.c, r + 5.0 + 5.0 * pulse, _fade(Look.ORANGE, a * 0.20))
	draw_circle(b.c, r, _fade(bg, a))
	draw_arc(b.c, r, 0, TAU, 60, _fade(Look.ORANGE if hot else Look.INK, a * (0.95 if hot else 0.36)), 2.4 if hot else 1.6, true)
	if b.ring >= 0.0:
		draw_arc(b.c, r - 5.0, -PI * 0.5, -PI * 0.5 + TAU, 60, _fade(Look.INK, a * 0.12), 4.0, true)
		if b.ring > 0.004:
			draw_arc(b.c, r - 5.0, -PI * 0.5, -PI * 0.5 + TAU * b.ring, 60, _fade(b.ring_color, a * 0.95), 4.0, true)
	var s := r * (0.86 if b.text != "" else 1.02)
	var up := r * 0.14 if b.text != "" else 0.0
	var tex := Look.icon(b.icon)
	if tex:
		draw_texture_rect(tex, Rect2(b.c - Vector2(s, s) * 0.5 - Vector2(0, up), Vector2(s, s)), false, _fade(ink, a * (0.5 if b.dim else 1.0)))
	if b.text != "":
		var fs := roundi((15 if b.r > 40.0 else 13) * _scale)
		if b.text.length() > 6 and b.r < 40.0:          # long names go under small buttons
			_text(b.c + Vector2(0, r + 15.0 * _scale), b.text, fs, _fade(Look.INK, a))
		else:
			_text(b.c + Vector2(0, r * 0.66), b.text, fs, _fade(ink, a), b.press < 0.5)

func _text(p: Vector2, t: String, px: int, c: Color, shade := true) -> void:
	var f := Look.font("semi")
	var w := f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var at := p - Vector2(w * 0.5, 0)
	if shade:
		draw_string_outline(f, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 4, Color(0.0, 0.02, 0.05, 0.45 * c.a))
	draw_string(f, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, px, c)
