class_name TouchLayer
extends Control
## The touch controls: a stick that appears under the left thumb, a look area under the right one, a speed lever and a
## few big buttons. One of them is the biggest, and what is of no use at the moment is not there. On foot, on the ground,
## in the air and in the drive the buttons are not the same ones: first the old set goes, then the new one comes. Handles
## any number of fingers and draws itself.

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
	var glow := 0.0
	var finger := -1
	var press := 0.0

const STICK_R := 58.0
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
var _home_a := 0.0                 # the ring where the left thumb can go
var _lever_a := 0.0
var _set := ""                     # the buttons that are up: foot, parked, air, drive, or auto while the ship flies itself
var _up := false                   # they are the ones that are needed now
var _room := 0.0                   # how far the words have moved aside for a second button
var _scale := 1.0
var _t := 0.0
var _news := 0.0                   # until the ship looks again for a world it does not know
var _new_world := false
var _groove := Look.box(Look.GLASS, 17)
var _level := Look.box(Look.INK, 17)

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for d: Array in [["jump", "arrow-big-up-lines", "Jump", 46.0, true], ["use", "pick", "Mine", 38.0, true], ["scan", "radar-2", "Scan", 32.0, false],
			["call", "rocket", "Call ship", 32.0, false], ["boost", "flame", "Boost", 46.0, true], ["land", "arrow-bar-to-down", "Land", 36.0, false],
			["go", "", "", 25.0, false], ["drive", "", "", 25.0, false], ["shop", "tools", "Open workshop", 25.0, false], ["map", "map-2", "", 25.0, false], ["menu", "player-pause", "", 25.0, false]]:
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
	var k := _scale
	var rx := size.x - margins.z
	var by := size.y - margins.w
	var put := func(id: String, x: float, y: float) -> void: pads[id].c = Vector2(rx - x * k, by - y * k)
	var fly := _set == "air"
	# the biggest one lies where the thumb rests; on the wing the lever has that place
	put.call("jump", 56.0, 72.0)
	put.call("use", 164.0, 62.0)
	put.call("scan", 46.0 if not fly else 224.0, 182.0 if not fly else 174.0)
	put.call("call", 134.0, 164.0)
	put.call("boost", 128.0, 72.0)
	if fly:
		put.call("land", 128.0, 190.0)
	else:
		put.call("land", 56.0, 72.0)
	pads["land"].r = 36.0 if fly else 46.0
	# what it says in words stands in line with the biggest one
	var aside := 192.0 if fly else lerpf(120.0, 222.0, smoothstep(0.0, 1.0, _room))
	for id: String in ["go", "drive"]:
		put.call(id, 0.0, 72.0)
		pads[id].c.x = rx - aside * k - pads[id].wide * 0.5
	put.call("shop", 0.0, 245.0 if fly else 138.0)          # clear of "Scan" in the air, and of "Call ship" on foot
	pads["shop"].c.x = rx - (192.0 if fly else 184.0 if _set == "foot" else 120.0) * k - pads["shop"].wide * 0.5
	pads["menu"].c = Vector2(rx - 25.0 * k, margins.y + 25.0 * k)
	pads["map"].c = Vector2(rx - 87.0 * k, margins.y + 25.0 * k)

func lever_rect() -> Rect2:
	var k := _scale
	return Rect2(size.x - margins.z - 47.0 * k, size.y - margins.w - 262.0 * k, 34.0 * k, 238.0 * k)

## Where the thumbs live, and the words between them. Arrows at the edge of the screen keep out of it.
func thumb_rects() -> Array[Rect2]:
	var k := _scale
	var b := size.y - margins.w
	var w := (270.0 if _flying() else 214.0) * k
	var h := (296.0 if _flying() else 226.0) * k + 36.0
	var out: Array[Rect2] = [Rect2(size.x - margins.z - w, b - h, w + margins.z, h + 120.0), Rect2(0, b - 184.0 * k, margins.x + 176.0 * k, 400.0 * k)]
	for id: String in ["go", "drive", "shop"]:
		var p := pad(id)
		if p.shown:
			out.append(Rect2(p.c.x - p.wide * 0.5 - 34.0, p.c.y - p.r * k - 30.0, size.x, size.y))
	return out

# ---------------------------------------------------------------- what is on offer

func _wanted() -> String:
	if game.on_foot:
		return "foot"
	match game.ship.phase:
		Ship.Phase.LANDED: return "parked"
		Ship.Phase.FLY: return "air"
		Ship.Phase.DRIVE: return "drive"
	return "auto"

func _all_gone() -> bool:
	return _lever_a <= 0.0 and _room <= 0.0 and pads.values().all(func(p: Pad) -> bool: return p.alpha <= 0.0 or p.id in ["menu", "map"])

func _choose() -> void:
	for p: Pad in pads.values():
		p.shown = false
	pads["menu"].shown = active and game.playing
	pads["map"].shown = active and game.playing
	_up = active and game.playing and game.locked < 1.0 and not game.dead
	if _up and _set != _wanted():
		_up = _all_gone()                  # until then those that go keep their places and their words
		if _up:
			_set = _wanted()
	if not _up:
		return
	for p: Pad in pads.values():
		p.hot = false
		p.ring = -1.0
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
		jump.text = "Jump" if h.can_jump() else "Jetpack"
		var near := game.near_deposit()
		var use := pad("use")
		use.shown = near != null
		use.hot = near != null
		use.ring = 1.0 - near.left if near and near.left < 1.0 else -1.0
		use.ring_color = Look.INK
		scan.hot = kind == "scan" and _scan_ready()
		var call_ := pad("call")
		call_.shown = game.can_call()
		go.shown = prompt != ""
		if go.shown:                       # a button keeps its words while it fades away
			go.text = prompt.left(1) + prompt.substr(1).to_lower()
			go.icon = {"BOARD": "door-enter", "TOUCH": "hand-finger", "PLACE SHARDS": "diamond"}.get(prompt, "")
		go.hot = prompt != "BOARD" or kind in ["board", "travel", "gate_fly", "land"]
	else:
		var sh := game.ship
		var landed := sh.phase == Ship.Phase.LANDED
		var flying := sh.phase == Ship.Phase.FLY
		var boost := pad("boost")
		boost.shown = flying
		boost.ring = sh.boost_energy
		boost.ring_color = Look.RED if sh.boost_dry or sh.boost_energy < 0.25 else Look.CYAN
		scan.shown = flying and _new_world
		scan.hot = false
		var land := pad("land")
		land.shown = landed or sh.can_call_off() or game.can_land()
		land.text = "Take off" if landed else "Land" if flying else "Stop"
		land.icon = "arrow-bar-up" if landed else "arrow-bar-to-down" if flying else "x"
		land.hot = (landed and kind in ["takeoff", "travel", "gate_fly", "rings", "land"]) or (flying and kind == "land" and game.world.ref.id == st.get("body", "") and game.near_site(2600.0))
		go.shown = landed
		go.text = "Exit ship"
		go.icon = "door-exit"
		go.hot = landed and kind in ["scan", "goto", "relay", "gate_key", "mine"] and st.get("body", game.world.ref.id) == game.world.ref.id
		drive.shown = game.can_drive()
		if drive.shown:
			drive.icon = "x" if sh.phase == Ship.Phase.DRIVE else "rocket"
			var to: String = "the pad" if game.to_pad(game.course) else game.course_name(game.course).replace("The ", "the ")
			drive.text = "Stop here" if sh.phase == Ship.Phase.DRIVE else "Drive to " + to
		drive.hot = sh.phase != Ship.Phase.DRIVE
	var shop := pad("shop")
	shop.shown = kind == "craft" and game.state.can_afford(Db.upgrade(st["upgrade"])["tiers"][int(st["tier"])]["cost"])
	shop.hot = true
	for p: Pad in [go, drive, shop]:
		if p.shown:
			p.wide = (Look.width(p.text, 19) + (76.0 if p.icon != "" else 48.0)) * _scale

func _scan_ready() -> bool:
	var m := game.story.marker()
	return m != Vector3.INF and m.distance_to(game.player_position()) < 26.0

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
		elif best.id == "jump" or not best.hold:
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
	c.poll_devices(not game.on_foot, dt)       # on a phone, too: a gamepad, a keyboard, a Chromebook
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
	_news -= dt
	if _news <= 0.0:
		_news = 0.4
		_new_world = _flying() and game.scanner.unknown_ahead()
	_choose()
	_layout()
	var use := pad("use")
	var clear := not use.shown or _room >= 1.0 or pad("go").alpha <= 0.0      # the words move aside before it comes, and back once it is gone
	_room = move_toward(_room, 1.0 if use.shown or use.alpha > 0.0 else 0.0, dt * 6.0)
	for b: Pad in pads.values():
		if b.alpha <= 0.0:                 # it comes up in the colour it will have
			b.glow = float(b.hot)
			b.press = 0.0
		b.alpha = move_toward(b.alpha, 1.0 if b.shown and (b != use or clear) else 0.0, dt * (6.0 if b.shown else 8.0))
		b.glow = move_toward(b.glow, float(b.hot), dt * 5.0)
		b.press = move_toward(b.press, 1.0 if b.finger >= 0 else 0.0, dt * (14.0 if b.finger >= 0 else 7.0))
		if not b.shown:
			b.finger = -1
	var steers := game.on_foot or _flying() or game.ship.phase == Ship.Phase.LANDING
	_stick_a = move_toward(_stick_a, 1.0 if stick_finger >= 0 else 0.0, dt * (9.0 if stick_finger >= 0 else 4.0))
	_home_a = move_toward(_home_a, 1.0 if steers and active and not game.dead else 0.0, dt * 6.0)
	var held := _up and _set == "air"
	_lever_a = move_toward(_lever_a, 1.0 if held else 0.0, dt * (6.0 if held else 8.0))
	if held and lever_finger < 0:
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

func _draw_stick() -> void:
	var m := STICK_R * _scale
	var a := _stick_a * opacity
	if a < 1.0 and _home_a > 0.0:
		var home := Vector2(margins.x + m + 30.0 * _scale, size.y - margins.w - m - 24.0 * _scale)
		var g := (1.0 - a) * opacity * _home_a
		draw_arc(home, m, 0, TAU, 72, Color(0.0, 0.012, 0.03, 0.16 * g), 5.0, true)
		draw_arc(home, m, 0, TAU, 72, Color(Look.INK, 0.36 * g), 1.6, true)
		draw_circle(home, 7.0 * _scale, Color(Look.INK, 0.42 * g), true, -1.0, true)
	if a <= 0.0:
		return
	Look.disc(self, "glass", stick_o, m, Color(1, 1, 1, a * 0.6))
	var v := stick_v.limit_length(1.0)
	var col := Look.ORANGE if sprint else Look.INK
	if v.length() > DEAD:
		var ang := v.angle()
		draw_arc(stick_o, m + 4.0, ang - 0.5, ang + 0.5, 24, Color(col, a * 0.95), 3.0, true)
	var knob := stick_o + stick_v.limit_length(1.3 if sprint else 1.0) * m
	Look.disc(self, "disc", knob, m * 0.40, Color(col, a * 0.94))
	if game.on_foot and v.length() > 0.8 and not sprint:           # further out he runs
		var n := v.normalized()
		var t := stick_o + n * m * 1.34
		var s := n.orthogonal()
		draw_polyline(PackedVector2Array([t - s * 8.0 - n * 6.0, t + n * 2.0, t + s * 8.0 - n * 6.0]), Color(Look.INK, a * 0.7), 2.4, true)

## A capsule that fills up, like the sound level of a phone.
func _draw_lever(a: float) -> void:
	var r := lever_rect()
	var held := lever_finger >= 0
	if held:
		r = r.grow(3.0)
	var w := r.size.x
	var bottom := r.end.y - w * 0.5
	for b: StyleBoxFlat in [_groove, _level]:
		b.set_corner_radius_all(int(w * 0.5))
	_groove.bg_color = Color(Look.GLASS, Look.GLASS.a * a)
	_groove.border_color = Color(Look.INK, 0.20 * a)
	_groove.set_border_width_all(1)
	draw_style_box(_groove, r)
	var h := lerpf(w, r.size.y, lever)
	_level.bg_color = Color(Look.INK, a * lerpf(0.30, 0.94 if held else 0.86, smoothstep(0.0, 0.05, lever)))
	draw_style_box(_level, Rect2(r.position.x, r.end.y - h, w, h))
	Look.draw_icon(self, "gauge", Vector2(r.get_center().x, bottom - 1.0), w * 0.62, Color(Look.INK.lerp(Look.DARK, smoothstep(0.0, 0.05, lever)), a))
	Look.write(self, Vector2(r.get_center().x, r.position.y - 9.0), "Speed", 14, Color(Look.INK, a * 0.85))

func _draw_pad(b: Pad, a: float) -> void:
	var k := lerpf(1.0, 0.93, b.press)
	var r := b.r * _scale * k
	var lit := maxf(b.glow, b.press)                 # filled with colour, and then the writing on it is dark
	var fill := Look.INK.lerp(Look.ORANGE, b.glow)
	var ink := Look.INK.lerp(Look.DARK, lit)
	var beat := 0.55 + 0.45 * sin(_t * 3.6)
	if b.wide > 0.0:
		var rect := Rect2(b.c - Vector2(b.wide * 0.5 * k, r), Vector2(b.wide * k, r * 2.0))
		if b.glow > 0.0:
			Look.pill(self, "halo", rect.grow(2.0), Color(Look.ORANGE, a * b.glow * 0.7 * beat))
		Look.pill(self, "glass", rect, Color(1, 1, 1, a))
		if lit > 0.0:
			Look.pill(self, "disc", rect, Color(fill, a * lit))
		var px := roundi(19 * _scale)
		var ic := 24.0 * _scale if b.icon != "" else 0.0
		var gap := 9.0 * _scale if b.icon != "" else 0.0
		var x := b.c.x - (Look.width(b.text, px) + ic + gap) * 0.5
		if ic > 0.0:
			Look.draw_icon(self, b.icon, Vector2(x + ic * 0.5, b.c.y), ic, Color(ink, a))
		Look.write(self, Vector2(x + ic + gap, b.c.y + px * 0.35), b.text, px, Color(ink, a), "semi", 0.0, false)
		return
	if b.glow > 0.0:
		Look.disc(self, "halo", b.c, r + 2.0, Color(Look.ORANGE, a * b.glow * 0.7 * beat))
	Look.disc(self, "glass", b.c, r, Color(1, 1, 1, a))
	if lit > 0.0:
		Look.disc(self, "disc", b.c, r, Color(fill, a * lit))
	if b.ring >= 0.0:
		var o := r + 5.0
		draw_arc(b.c, o, 0, TAU, 72, Color(Look.INK, a * 0.18), 3.0, true)
		if b.ring > 0.004:
			draw_arc(b.c, o, -PI * 0.5, -PI * 0.5 + TAU * b.ring, 72, Color(b.ring_color, a * 0.95), 3.0, true)
	Look.draw_icon(self, b.icon, b.c, r * (0.96 if b.r > 30.0 else 1.04), Color(ink, a))
	if b.text != "":
		Look.write(self, b.c + Vector2(0, b.r * _scale + 21.0 * _scale), b.text, roundi(14 * _scale), Color(Look.INK, a * 0.92))
