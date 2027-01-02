extends Node
## Plays the opening through real touch events only, exactly as a phone delivers them, and checks
## what happened. Runs on the desktop (touchtest.tscn), there also without a screen, or as an autoload inside a test APK.
## Args after "--": out=<folder for screenshots>, noshots, part=1 (on foot, menus), part=2 (ship, saving)
## part=3 (to the Moon and out onto it), part=5 (every landing site) or part=7 (orbital docking). Omit part to play all of these.
## With part=5, world=titan looks at that one only, world=jupiter,saturn at those two.
## part=4 only listens: it reports real fingers and Back swipes, for example from "adb shell input swipe".
## part=6 steps through the graphics levels in the settings and takes a picture of each.
## level=low, medium, high or ultra sets the graphics.
## On a phone the words come from user://touch_args.txt.

var main: Node
var game: Game
var hud: Hud
var out := ""
var fails := 0
var passed := 0
var part := 0
var only := ""
var shots := true
var _t0 := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	GameState.use_folder("touch")
	GameState.erase()
	var words := OS.get_cmdline_user_args()
	if FileAccess.file_exists("user://touch_args.txt"):
		words.append_array(FileAccess.get_file_as_string("user://touch_args.txt").split(" ", false))
	for a in words:
		a = a.strip_edges()
		if a.begins_with("out="):
			out = a.substr(4)
		if a.begins_with("part="):
			part = int(a.substr(5))
		if a.begins_with("world="):
			only = a.substr(6)
		if a.begins_with("level="):
			Settings.load_all()
			Settings.quality = a.substr(6)
		if a == "noshots":
			shots = false
		if a == "plain":           # shadows as on an Adreno 8xx
			Quality.plain_shadows = true
	if out == "":
		out = "user://"
	if DisplayServer.get_name() == "headless":
		shots = false
	_t0 = Time.get_ticks_msec()
	say("start on %s, %s, screen %s" % [OS.get_name(), RenderingServer.get_video_adapter_name(), DisplayServer.window_get_size()])
	# Software renderers need seconds for one frame of the world, so it is drawn for screenshots
	# only. Frames are drawn by hand and never presented, because the emulator's screen can block.
	RenderingServer.render_loop_enabled = false
	if OS.has_feature("mobile"):
		Engine.max_fps = 30
	_run.call_deferred()

func _process(_delta: float) -> void:
	RenderingServer.force_draw(false, 1.0 / 60.0)

func say(s: String) -> void:
	print("TOUCH %6.1f  %s" % [(Time.get_ticks_msec() - _t0) / 1000.0, s])

## Pipelines the graphics driver had to build since the last call: canvas, mesh, surface, draw. Any of them can be felt.
var _pipes := [0, 0, 0, 0]
func pipes() -> String:
	var t := ""
	for i in 4:
		var n := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_CANVAS + i)
		t += " %d" % (n - int(_pipes[i]))
		_pipes[i] = n
	return "[pipelines%s]" % t

func check(what: String, ok: bool, more := "") -> void:
	if ok:
		passed += 1
	else:
		fails += 1
	say("%s  %s %s  %s" % ["ok  " if ok else "FAIL", what, more, pipes()])

# ---------------------------------------------------------------- fingers

func _px(p: Vector2) -> Vector2:
	return get_tree().root.get_final_transform() * p

func touch(finger: int, p: Vector2, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = finger
	e.position = _px(p)
	e.pressed = down
	Input.parse_input_event(e)

func slide(finger: int, a: Vector2, b: Vector2, frames: int) -> void:
	for i in frames:
		var e := InputEventScreenDrag.new()
		e.index = finger
		e.position = _px(a.lerp(b, float(i + 1) / frames))
		e.relative = _px(b) / frames - _px(a) / frames
		e.screen_relative = e.relative
		Input.parse_input_event(e)
		await frame(1)

func frame(n: int) -> void:
	for i in n:
		await get_tree().process_frame

## Game time, not wall time: the game never advances more than 50 ms per frame.
func seconds(t: float) -> void:
	while t > 0.0:
		await get_tree().process_frame
		t -= minf(get_process_delta_time(), 0.05)

func tap(p: Vector2, finger := 0) -> void:
	touch(finger, p, true)
	await frame(3)
	touch(finger, p, false)
	await frame(3)

func tap_pad(id: String, finger := 0) -> bool:
	var p: TouchLayer.Pad = hud.touch.pads[id]
	if not await until(func() -> bool: return p.shown and p.alpha > 0.5, 3.0):
		check("pad " + id + " is on screen", false)
		return false
	await tap(p.c, finger)
	return true

func find_button(root: Node, text: String) -> Button:
	for b: Button in root.find_children("*", "Button", true, false):
		if b.is_visible_in_tree() and (b.text.to_upper().contains(text) or str(b.get_meta("id", "")).to_upper() == text):
			return b
	for l: Label in root.find_children("*", "Label", true, false):
		if l.is_visible_in_tree() and l.text.to_upper().contains(text):
			var n: Node = l
			while n and not n is Button:
				n = n.get_parent()
			if n is Button:
				return n
	return null

func tap_button(root: Node, text: String) -> bool:
	var b := find_button(root, text)
	if b == null:
		check("button '%s' exists" % text, false)
		return false
	await tap(b.get_global_rect().get_center())
	return true

func until(cond: Callable, limit: float) -> bool:
	while limit > 0.0:
		if cond.call():
			return true
		await get_tree().process_frame
		limit -= minf(get_process_delta_time(), 0.05)
	return cond.call()

func shot(n: String, world := true) -> void:
	if not shots:
		return
	get_viewport().disable_3d = not world
	await frame(3)
	var im := get_viewport().get_texture().get_image()
	if im:
		im.save_png(out.path_join("touch_%s.png" % n))
	say("shot %s  %s" % [n, pipes()])
	get_viewport().disable_3d = true

# ---------------------------------------------------------------- the test

func _run() -> void:
	main = get_node_or_null("/root/Main")
	if main == null:
		main = (load("res://src/main.tscn") as PackedScene).instantiate()
		main.name = "Main"
		get_tree().root.add_child(main)
	await until(func() -> bool: return main.get("hud") != null, 60.0)
	game = main.get("game")
	hud = main.get("hud")
	await until(func() -> bool: return int(main.get("_boot")) >= int(main.get("STEPS")), 30.0)
	get_viewport().disable_3d = true
	await until(func() -> bool: return not (main.get("_cover") as Control).visible, 30.0)
	check("title is showing", hud.title.visible)
	await until(func() -> bool: return not Stock.kept.is_empty(), 60.0)
	check("sounds, icons and models are read ahead", Stock.kept.size() > 150 and null not in Stock.kept, "%d files" % Stock.kept.size())
	await shot("title")
	if not await tap_button(hud.title, "NEW"):
		return finish()
	await seconds(1.0)
	var sure := find_button(hud, "START OVER")       # only when a save exists
	if sure:
		await tap(sure.get_global_rect().get_center())
	check("new journey starts", await until(func() -> bool: return game.playing and not hud.title.visible, 20.0))
	check("controls unlock", await until(func() -> bool: return game.locked <= 0.0 and hud.touch.pads["jump"].shown, 30.0))
	await shot("spawn")
	var s := hud.touch.size
	if part in [0, 1]:
		await _foot(s)
	if part in [0, 2]:
		await _ship(s)
	if part in [0, 3]:
		await _moon(s)
	if part in [0, 5]:
		await _tour()
	if part in [0, 7]:
		await _orbital()
	if part == 4:
		await _listen()
	if part == 6:
		await _levels()
	finish()

func _orbital() -> void:
	game.new_game()
	game.begin(false)
	game.story.jump_to("free")
	game.hero.place(game.ship.position + game.ship.basis.x * 6.5, -game.ship.basis.x)
	await seconds(2.5)
	await tap_pad("map")
	await seconds(0.6)
	if not await tap_button(hud.tablet, "AURORA STATION"):
		return
	await seconds(0.6)
	check("Earth map sets a station course", not hud.tablet.visible and game.course == Aurora.ID)
	if game.course != Aurora.ID:
		return
	await tap_pad("go")
	await seconds(0.7)
	await tap_pad("land")
	check("launch for AURORA", await until(game.can_drive, 12.0))
	await tap_pad("drive")
	check("arrive in the approach lane", await until(game.can_dock, 50.0))
	await seconds(0.5)
	check("Dock replaces Land", hud.touch.pad("land").text == "Dock")
	await tap_pad("land")
	check("guided capture", await until(game.docked, 45.0))
	await seconds(0.5)
	check("Undock replaces Take off", hud.touch.pad("land").text == "Undock")
	await tap_pad("go")
	await seconds(2.5)
	check("magnetic boots on deck", game.on_foot and game.hero.on_metal() and not hud.touch.pad("jump").shown)
	game.hero.place(game.station.to_global(Vector3(0, 0, -34)), -game.station.basis.z, true)
	await seconds(0.7)
	await tap_pad("go")
	check("receive Kestrel on touch", game.state.codex.has("mayday"))

	await _deck_action(Vector3(7, 0, -30), "Link two")
	check("Kestrel docks before the contract", await until(func() -> bool: return game.state.codex.has("kestrel"), 12.0))
	game.state.tiers["drive"] = 1
	await _deck_action(Vector3(0, 0, -34), "Briefing")
	check("follow Vale's lead", game.course == Freighter.ID)
	await tap_pad("map")
	await seconds(0.7)
	if not await tap_button(hud.tablet, "MERIDIAN WRECK"):
		return
	await seconds(0.6)
	await _deck_action(Vector3(6, 0, -6), "Board")
	await seconds(0.7)
	await tap_pad("land")
	check("undock for Mars", await until(game.can_drive, 12.0))
	await tap_pad("drive")
	if not await until(game.can_dock, 100.0):
		check("approach the freighter", false)
		return
	await tap_pad("land")
	check("dock at Meridian", await until(game.docked, 40.0) and game.station is Freighter)
	await tap_pad("go")
	await seconds(2.5)
	await _deck_action(Vector3(0, 0, -16), "Read log")
	game.hero.place(game.station.to_global(Vector3(6, 0, -29)), -game.station.basis.z, true)
	await seconds(0.7)
	var cutter := hud.touch.pad("use")
	check("Cut replaces Mine", cutter.shown and cutter.text == "Cut")
	touch(0, cutter.c, true)
	await seconds(1.0)
	touch(0, cutter.c, false)
	await seconds(0.4)
	check("partial cut gauge", cutter.ring > 0.20 and cutter.ring < 0.45)
	touch(0, cutter.c, true)
	await seconds(3.0)
	touch(0, cutter.c, false)
	await seconds(0.4)
	await tap_pad("go")
	check("recover and plot the return", game.state.meridian.stage == Meridian.Stage.ABOARD and game.course == Aurora.ID)

func _deck_action(local: Vector3, label: String) -> void:
	game.hero.place(game.station.to_global(local), -game.station.basis.z, true)
	await seconds(0.8)
	check("action on deck " + label, hud.touch.pad("go").shown and hud.touch.pad("go").text == label)
	await tap_pad("go")

func _levels() -> void:
	const ORDER := ["auto", "low", "medium", "high", "ultra"]
	for i in ORDER.size():
		await tap_pad("menu")
		await tap_button(hud.tablet, "SETTINGS")
		await seconds(0.4)
		var want: String = ORDER[(ORDER.find(Settings.quality) + 1) % ORDER.size()]
		get_viewport().disable_3d = false            # what is built now does not have to be built in play
		await tap_button(hud.tablet, want.to_upper())
		await seconds(0.8)
		get_viewport().disable_3d = true
		check("graphics are set to " + want, Settings.quality == want and Quality.level == (want if want != "auto" else Quality.detect()), "(%s)" % Quality.level)
		hud.back()
		await seconds(0.6)
		await shot("level_" + want)

func _listen() -> void:
	await seconds(1.0)
	say("LISTENING, edges: " + _edges())
	var was := false
	var end := Time.get_ticks_msec() + 240000
	while Time.get_ticks_msec() < end:
		await frame(1)
		if was != hud.tablet.visible:
			was = hud.tablet.visible
			await seconds(1.0)
			say("menu is %s, edges: %s" % ["open" if was else "closed", _edges()])

## What Android thinks this app keeps for itself.
func _edges() -> String:
	if not Engine.has_singleton("AndroidRuntime"):
		return "not a phone"
	var activity: Object = Engine.get_singleton("AndroidRuntime").call("getActivity")
	var view: Object = activity.call("findViewById", 0x01020002)
	var rects: Object = view.call("getSystemGestureExclusionRects")
	return str(rects.call("toString")) if rects else "null"

func _input(e: InputEvent) -> void:
	if part == 4 and e is InputEventScreenTouch and game and game.playing:
		say("finger %d %s at %s" % [e.index, "down" if e.pressed else "up", e.position])

func _notification(what: int) -> void:
	if part == 4 and what == NOTIFICATION_WM_GO_BACK_REQUEST:
		say("BACK from Android")

func _foot(s: Vector2) -> void:
	# ---- walk with the left thumb while the right one looks around
	var p0 := game.hero.position
	var stick := Vector2(150, s.y - 130)
	touch(0, stick, true)
	await slide(0, stick, stick + Vector2(0, -60), 6)
	var aim := game.cam.aim
	touch(1, Vector2(s.x * 0.62, s.y * 0.45), true)
	await slide(1, Vector2(s.x * 0.62, s.y * 0.45), Vector2(s.x * 0.52, s.y * 0.45), 12)
	touch(1, Vector2(s.x * 0.52, s.y * 0.45), false)
	check("right thumb turns the view", aim.angle_to(game.cam.aim) > 0.15, "%.0f deg" % rad_to_deg(aim.angle_to(game.cam.aim)))
	await seconds(2.5)
	check("left thumb walks", game.hero.position.distance_to(p0) > 5.0, "%.1f m" % game.hero.position.distance_to(p0))
	# ---- jump while walking: three fingers
	var h0 := game.world.altitude(game.hero.position)
	var jump: Vector2 = hud.touch.pads["jump"].c
	touch(2, jump, true)
	await seconds(1.5)
	check("holding JUMP flies the jetpack", game.world.altitude(game.hero.position) > h0 + 2.0, "%.1f m up" % (game.world.altitude(game.hero.position) - h0))
	touch(2, jump, false)
	touch(0, stick + Vector2(0, -60), false)
	await until(func() -> bool: return game.hero.grounded, 12.0)
	check("lands again", game.hero.grounded)
	var rest := game.hero.position
	await seconds(1.0)
	check("lifting the thumb stops", game.hero.position.distance_to(rest) < 2.5, "%.1f m" % game.hero.position.distance_to(rest))
	await until(func() -> bool: return hud.touch.pads["scan"].shown, 10.0)
	await tap_pad("scan")
	check("SCAN pulses", game.scanner._cool > 0.0)
	await seconds(0.8)
	await shot("scan")
	await _look_for_mark()
	# ---- map and pause
	await tap_pad("map")
	check("MAP opens", hud.tablet.visible)
	await seconds(0.6)
	await shot("map", false)
	check("game is paused behind it", hud.paused())
	hud.back()
	await seconds(0.6)
	check("back closes it", not hud.tablet.visible)
	await tap_pad("menu")
	check("PAUSE opens", hud.tablet.visible)
	for t: String in ["WORKSHOP", "CODEX", "SETTINGS", "MISSION"]:
		if await tap_button(hud.tablet, t):
			await seconds(0.4)
			await shot("tab_" + t.to_lower(), false)
	# Find an ingredient, then return to the same recipe to stop tracking it.
	for button: String in ["WORKSHOP", "ENGINE", "FIND IRON"]:
		if not await tap_button(hud.tablet, button):
			break
		await seconds(0.5)
	check("Find Iron marks a deposit and closes the workshop", game.tracked != null and game.tracked.item == "iron" and not hud.paused())
	if game.tracked and not hud.paused():
		await tap_pad("menu")
		await seconds(0.4)
		await tap_button(hud.tablet, "WORKSHOP")
		await seconds(0.4)
		await tap_button(hud.tablet, "STOP TRACKING")
		await seconds(0.5)
		check("stop tracking restores the mission", game.tracked == null and not hud.paused())
	if hud.tablet.visible:
		hud.back()
	await seconds(0.6)

## The orange mark has to be on the goal in the picture itself.
func _look_for_mark() -> void:
	if not shots:
		return
	var goal := game.story.marker()
	game.cam.aim = (goal - game.hero.position).normalized()
	game.cut()
	await seconds(0.8)
	await frame(3)
	var im := get_viewport().get_texture().get_image()
	var at := _px(game.cam.unproject_position(goal))
	var k := im.get_height() / hud.root.size.y
	var n := 0
	for y in range(int(74.0 * k), int(im.get_height() - 104.0 * k)):
		for x in range(int(at.x - 13.0 * k), int(at.x + 13.0 * k)):
			var c := im.get_pixel(x, y)
			if absf(c.r - 1.0) < 0.06 and absf(c.g - 0.55) < 0.06 and absf(c.b - 0.16) < 0.06:
				n += 1
	check("the goal is marked in the picture", n > 60.0 * k * k, "%d orange pixels, %s" % [n, game.story.current()["id"]])

func _look_from_cockpit(view: Vector2) -> void:
	var was := Settings.cockpit
	Settings.cockpit = true
	await seconds(0.2)
	var from := view * Vector2(0.61, 0.40)
	var to := from + Vector2(320.0, 32.0)
	touch(2, from, true)
	await slide(2, from, to, 8)
	touch(2, to, false)
	await seconds(0.3)
	var away := game.cam._free
	check("dragging reaches the side window", game.cam.in_cockpit and absf(away.x) > PI * 0.5)
	await seconds(3.0)
	check("the side view stays after lifting a finger", game.cam._free.is_equal_approx(away))
	if await tap_pad("look_ahead"):
		await seconds(1.0)
		var part := game.cam._free.length() / maxf(away.length(), 0.001)
		check("Look ahead eases back through the window", part > 0.2 and part < 0.7)
		await seconds(3.2)
		check("the camera points ahead again", not game.cam.can_look_ahead() and game.cam.forward().dot(game.ship.forward()) > 0.9999)
	Settings.cockpit = was

func _ship(s: Vector2) -> void:
	var stick := Vector2(150, s.y - 130)
	game.hero.place(game.ship.position + game.ship.basis.x * 6.5, -game.ship.basis.x)
	await seconds(0.5)
	check("BOARD is offered", hud.touch.pads["go"].shown and hud.touch.pads["go"].text == "Board", hud.touch.pads["go"].text)
	await tap_pad("go")
	check("boards", await until(func() -> bool: return not game.on_foot and game.locked <= 0.0, 10.0))
	await seconds(0.5)
	await shot("cockpit")
	await tap_pad("land")
	check("Forward is available during takeoff", await until(func() -> bool: return hud.touch.pad("forward").shown, 3.0) and game.ship.phase == Ship.Phase.TAKEOFF)
	var forward := hud.touch.pad("forward").c
	touch(0, forward, true)
	check("takes off", await until(func() -> bool: return game.ship.phase == Ship.Phase.FLY, 15.0))
	await seconds(3.0)
	check("holding Forward through takeoff accelerates", game.ship.throttle > 0.95 and game.ship.speed > 60.0, "%.0f m/s" % game.ship.speed)
	touch(0, forward, false)
	await seconds(2.0)
	check("releasing Forward slows to a hover", game.ship.throttle == 0.0 and game.ship.speed < 1.0, "%.2f m/s" % game.ship.speed)
	var up0 := game.ship.altitude
	touch(0, stick, true)
	await slide(0, stick, stick + Vector2(0, -55), 6)
	touch(1, hud.touch.pads["boost"].c, true)
	await seconds(3.0)
	await shot("flight")
	touch(1, hud.touch.pads["boost"].c, false)
	touch(0, stick + Vector2(0, -55), false)
	check("stick and BOOST climb", game.ship.altitude > up0 + 150.0, "%.0f m" % (game.ship.altitude - up0))
	await _look_from_cockpit(s)
	await seconds(1.0)
	if hud.touch.pads["land"].shown:
		await tap_pad("land")
		check("LAND lands by itself", await until(func() -> bool: return game.ship.phase == Ship.Phase.LANDED, 90.0), str(Ship.Phase.keys()[game.ship.phase]))
	else:
		say("too high for LAND, skipped")
	await shot("landed")
	# ---- the phone interrupts: save, title, continue
	var before := game.player_position()
	GameState.erase()
	main.notification(NOTIFICATION_APPLICATION_PAUSED)
	main.notification(NOTIFICATION_APPLICATION_RESUMED)
	check("leaving the app saves", GameState.read() != null)
	check("and the game waits in its menu", hud.paused())
	var where := game.world.dir_at(before)
	await seconds(0.3)
	if await tap_button(hud.tablet, "TITLE"):
		check("back at the title", await until(func() -> bool: return hud.title.visible and not game.playing, 15.0))
		await seconds(1.5)
		await tap_button(hud.title, "CONTINUE")
		check("continue loads the save", await until(func() -> bool: return game.playing and game.locked <= 0.0, 20.0))
		var now := game.world.dir_at(game.player_position())
		var off := Vector3(now[0] - where[0], now[1] - where[1], now[2] - where[2]).length() * game.world.ref.radius
		check("and puts you back where you were", off < 60.0, "%.0f m off" % off)
		await seconds(1.0)
		await shot("continued")

## The first big trip: DRIVE, LAND with the left thumb still on the stick, step out.
func _moon(s: Vector2) -> void:
	var stick := Vector2(150, s.y - 130)
	game.story.jump_to("to_moon")
	if game.on_foot:
		game.hero.place(game.ship.position + game.ship.basis.x * 6.5, -game.ship.basis.x)
		await seconds(0.5)
		await tap_pad("go")
		await until(func() -> bool: return not game.on_foot and game.locked <= 0.0, 10.0)
	await seconds(0.5)
	await tap_pad("land")
	check("takes off for the Moon", await until(func() -> bool: return game.ship.phase == Ship.Phase.FLY, 15.0))
	touch(0, stick, true)
	await slide(0, stick, stick + Vector2(0, -55), 6)
	check("DRIVE is offered", await until(func() -> bool: return hud.touch.pads["drive"].shown, 20.0), hud.touch.pads["drive"].text)
	touch(0, stick + Vector2(0, -55), false)
	await tap_pad("drive")
	check("DRIVE engages", await until(func() -> bool: return game.ship.phase == Ship.Phase.DRIVE, 5.0))
	await seconds(9.0)
	await shot("drive")
	# ---- far out in space the phone rings: title, continue, and on
	await until(func() -> bool: return game.ship.altitude > game.world.ref.radius * 2.0, 20.0)
	await tap_pad("menu")
	await seconds(0.3)
	# The menu has stopped the clock. ship.altitude is one frame old, and one frame of the drive is 3 km out here.
	var height := game.world.altitude(game.ship.position)
	var near := game.world.ref.id
	await tap_button(hud.tablet, "TITLE")
	check("the title shows the base again", await until(func() -> bool: return hud.title.visible and not game.playing, 15.0) and game.world.ref.id == "earth" and game.site != null and game.ship.phase == Ship.Phase.LANDED)
	await seconds(1.5)
	await shot("title_again")
	await tap_button(hud.title, "CONTINUE")
	check("continue brings back the ship in space", await until(func() -> bool: return game.playing and game.locked <= 0.0, 20.0) and game.ship.phase == Ship.Phase.FLY and not game.on_foot)
	var now := game.world.altitude(game.ship.position)
	check("where it was", game.world.ref.id == near and absf(now - height) < 100.0, "%.2f km over %s, was %.2f km over %s" % [now / 1000.0, game.world.ref.id, height / 1000.0, near])
	await shot("in_space")
	check("DRIVE is offered again", await until(func() -> bool: return hud.touch.pads["drive"].shown, 20.0), hud.touch.pads["drive"].text)
	await tap_pad("drive")
	check("and goes on", await until(func() -> bool: return game.ship.phase == Ship.Phase.DRIVE, 5.0))
	check("the Moon's ground loads on the way", await until(func() -> bool: return game.world.ref.id == "moon" and game.world.field != null, 90.0))
	check("arrives", await until(func() -> bool: return game.ship.phase == Ship.Phase.FLY, 90.0), "%.0f m up, %.0f m/s" % [game.ship.ground, game.ship.speed])
	await shot("arrival")
	touch(0, stick, true)
	await slide(0, stick, stick + Vector2(0, -60), 6)
	check("LAND is offered", await until(func() -> bool: return hud.touch.pads["land"].shown and hud.touch.pads["land"].text == "Land", 20.0))
	await tap_pad("land", 1)
	check("lands with a thumb on the stick", await until(func() -> bool: return game.ship.phase == Ship.Phase.LANDING and hud.touch.pads["land"].text == "Stop", 3.0), hud.touch.pads["land"].text)
	touch(0, stick + Vector2(0, -60), false)
	check("touches down on the Moon", await until(func() -> bool: return game.ship.phase == Ship.Phase.LANDED, 40.0))
	await seconds(0.8)
	await tap_pad("go")
	check("steps out", await until(func() -> bool: return game.on_foot and game.locked <= 0.0, 10.0))
	await seconds(1.0)
	await shot("moon")

## Everything a world needs has to be in the APK and has to work on the phone's graphics chip.
func _tour() -> void:
	game.story.jump_to("free")
	for id: String in Db.table("sites"):
		if only and id not in only.split(","):
			continue
		var d := Db.site(id)
		var t0 := Time.get_ticks_msec()
		if d.has("hour"):                         # as on the first flight there
			game.world.sol.set_local_time(game.world.sol.get_body(id), d["lon"], d["hour"])
		if game.site:
			game._on_reference(id)
		game._enter(id, d["lon"], d["lat"])
		game._park_on_pad()
		game._set_foot(true)
		game.leave_ship()
		game.locked = 0.0
		var look := "gate" if game.site.gate else "relay"
		if game.site.tags.has(look) or game.site.gate:
			var p: Vector3 = game.site.gate.global_position if game.site.gate else game.site.point(look)
			game.cam.aim = (p - game.hero.position).normalized()
		game.cam.switch(CameraRig.Mode.FOOT, 0.0)
		game.cut()
		await seconds(1.5)
		var gap := game.world.altitude(game.hero.position) - game.world.ground_height(game.hero.position)
		check("%s is there to stand on" % id, game.world.ref.id == id and game.site != null and absf(gap) < 2.5, "%.2f m, %.1f s" % [gap, (Time.get_ticks_msec() - t0) / 1000.0])
		if shots:
			var off := await _shade_off()
			check("hills throw their shade where they should", off < 0.04, "%.1f %% of the places near by are wrong" % (off * 100.0))
		await shot("tour_" + id)

## The graphics chip works out how high the shade of the hills reaches, and the processor does the same for the astronaut.
## How often one of them says sun and the other one shade, for places all over the two finest pictures in use. A station
## floats so high over the clouds that the very finest one is left out there.
func _shade_off() -> float:
	var w := game.world
	var m := w.sunmap
	w.cut()
	await frame(2)
	await RenderingServer.frame_post_draw
	var im := m.get_texture().get_image()
	var side := m.size.y
	var wrong := 0
	if m.first > SunMap.LEVELS - 2:
		return 1.0
	for i in 400:
		var level := m.first + i % 2
		var px := Vector2i(i * 7 % side, i * 29 % side)
		var q := m.middles[level] + (Vector2(px) + Vector2.ONE * 0.5 * (1.0 - side)) * 2.0 * SunMap.reach(level) / side
		var here := w.surface_point(Vector3(q.x, w.ref.radius, q.y).normalized() * w.ref.radius - Vector3(0, w.ref.radius + w.origin_alt, 0))
		var top := im.get_pixel(level * side + px.x, px.y)        # red: from there on all of the sun. Green: up to there nothing of it
		var drawn := clampf((w.altitude(here) - w.origin_alt - top.g) / maxf(top.r - top.g, 0.01), 0.0, 1.0)
		wrong += int(absf(drawn - w.hill_light(here)) > 0.6)
	return wrong / 400.0

func finish() -> void:
	say("DONE  %d passed, %d failed" % [passed, fails])
	if not OS.has_feature("mobile"):
		set_process(false)
		Warmup.quit(get_tree(), 1 if fails else 0)
