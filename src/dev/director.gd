extends Node
## Developer tool: plays a scripted scene and takes pictures of it.
##   godot --path . res://src/dev/director.tscn -- script=<file.json> out=<dir> [ui=0] [plain] [sound]
## With plain, shadows are read as on an Adreno 8xx (Quality.plain_shadows).
## The simulation is stepped at 30 Hz without drawing; frames are only rendered for "shot".

const DT := 1.0 / 30.0

var game: Game
var ui: Node
var out := "user://"
var args := {}

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	GameState.use_folder("director")
	out = args.get("out", out)
	if args.has("plain"):
		Quality.plain_shadows = true
	DirAccess.make_dir_recursive_absolute(out)
	if args.has("fresh"):
		GameState.erase()
	game = Game.new()
	game.set_process(false)
	add_child(game)
	if args.get("ui", "1") == "1" and ResourceLoader.exists("res://src/ui/hud.gd"):
		ui = (load("res://src/ui/hud.gd") as GDScript).new()
		ui.set("game", game)
		add_child(ui)
	if args.has("sound"):                       # sound=fx: without music. Godot records it with --write-movie file.avi
		add_child(Sfx.new())
		if args["sound"] == "fx":
			AudioServer.set_bus_mute(AudioServer.get_bus_index("Music"), true)
	var cmds: Array = JSON.parse_string(FileAccess.get_file_as_string(args["script"]))
	for c: Dictionary in cmds:
		var t0 := Time.get_ticks_msec()
		await perform(c)
		var ms := Time.get_ticks_msec() - t0
		if ms > 1500:
			print("  (%s took %.1f s)" % [c["do"], ms / 1000.0])
	Warmup.quit(get_tree())

func perform(c: Dictionary) -> void:
	match str(c["do"]):
		"new":
			game.new_game()
			game.begin(false)
		"menu":
			game.new_game()
			game.menu_scene()
		"run":
			await simulate(c)
		"tap":
			game.controls.tap(c["a"])
			game.step(DT)
		"call":
			game.callv(c["f"], c.get("args", []))
		"trip":
			await trip(c)
		"story":
			game.story.jump_to(c["step"])
		"give":
			for k: String in c["items"]:
				game.state.add(k, int(c["items"][k]))
		"tiers":
			game.state.tiers = c["t"]
			game._apply_upgrades()
		"learn":
			for id: String in c["ids"]:
				game.state.learn(id)
		"tapscan":
			game.controls.tap("scan")
			game.step(DT)
		"uitick":
			for i in ceili(float(c["t"]) / DT):
				ui.call("tick", DT)
				if i < 4:                           # a menu looks at what is behind it first
					await get_tree().process_frame
			await get_tree().process_frame
		"approach":
			approach(c)
			await get_tree().process_frame
		"visit":
			visit(c)
		"place":                                    # the ship over any place at any time of day; "hover" sets its height
			var b := game.world.sol.get_body(c["body"])
			if c.has("hour"):                       # degrees after noon: 90 is sunset
				game.world.sol.set_local_time(b, c["lon"], c["hour"])
			game._enter(c["body"], c["lon"], c["lat"])
			game._set_foot(false)
			game.locked = 0.0
			game.ship.position = Vector3.ZERO
			game.ship.phase = Ship.Phase.FLY
		"tag":
			var p := game.site.point(c["tag"])
			var up := game.world.up_at(p)
			var off := game.site.transform.basis * Vector3(c.get("x", 0.0), 0, c.get("z", 5.0))
			game.hero.place(game.world.surface_point(p + off), -off)
			game.cam.aim = (-off.normalized().rotated(up, deg_to_rad(float(c.get("turn", 0.0)))) - up * float(c.get("down", 0.12))).normalized()
			game.cut()
		"stand":                                    # on foot at a place of the site, in metres east and south, looking at another
			var s := game.site
			var me := s.transform * s.on_ground(c["at"][0], c["at"][1])
			var to := s.transform * s.on_ground(c["see"][0], c["see"][1], float(c.get("over", 1.5)))
			game.hero.place(me, to - me)
			game.cam.aim = (to - (me + game.world.up_at(me) * 2.0)).normalized()
			game.cut()
		"ore":                                      # in front of a deposit
			var o: Vector3 = game.site.deposits[int(c.get("i", 0))].global_position
			var side := (game.hero.position - o).slide(game.world.up_at(o)).normalized()
			game.hero.place(game.world.surface_point(o + side * 2.6), -side)
			game.cam.aim = (-side - game.world.up_at(o) * 0.18).normalized()
			game.cut()
		"set":                                      # an option, only for this run
			Settings.set_value(c["k"], c["v"])
		"sig":                                      # any of the game's own signals
			game.callv("emit_signal", [c["name"]] + c.get("args", []))
		"aim":
			var up2 := game.world.up_at(game.player_position())
			var n := game.world.north_at(game.player_position())
			var way := -game.hero.face if c.has("back") else n.rotated(up2, -deg_to_rad(float(c.get("yaw", 0))))
			game.cam.aim = (way + up2 * tan(deg_to_rad(float(c.get("pitch", -6))))).normalized()
			if not c.has("back"):
				game.hero.face = (game.cam.aim - up2 * game.cam.aim.dot(up2)).normalized()
			game.cut()
		"hover":                                    # ship at a height, nose at yaw / pitch degrees
			var u := game.world.up_at(game.ship.position)
			game.ship.position += u * (float(c["alt"]) - game.world.altitude(game.ship.position))
			game.world.rebase(game.ship.position)
			u = game.world.up_at(game.ship.position)
			var f := game.world.north_at(game.ship.position).rotated(u, -deg_to_rad(float(c.get("yaw", 0))))
			f = (f + u * tan(deg_to_rad(float(c.get("pitch", -8))))).normalized()
			game.ship.basis = Basis.looking_at(f, u)
			game.ship.phase = Ship.Phase.FLY
			game.ship.speed = float(c.get("speed", 60.0))
			game.cam.switch(CameraRig.Mode.SHIP, 0.0)
			game.cut()
		"until":                                    # fly on until the ground is this near
			for i in 400:
				if game.ship.altitude < float(c["alt"]) and game.world.ref.id == c.get("body", game.world.ref.id):
					break
				await simulate({"t": 0.2})
		"cloud":                                    # in front of the biggest cloud nearby, level with it
			var big := {}
			for q: Dictionary in game.world.cumulus._clouds:
				if q.has("o") and (big.is_empty() or float(q["w"]) > float(big["w"])):
					big = q
			var at: Vector3 = game.world.cumulus.global_transform * (big["o"] as Vector3)
			var cu := game.world.up_at(at)
			var way := game.world.north_at(at).rotated(cu, deg_to_rad(float(c.get("from", 0.0))))
			game.ship.position = at + way * float(big["w"]) * float(c.get("off", 1.0)) + cu * float(c.get("up", 0.0)) * float(big["w"])
			game.ship.basis = Basis.looking_at(-way, cu)
			game.ship.phase = Ship.Phase.FLY
			game.ship.speed = float(c.get("speed", 60.0))
			game.cam.switch(CameraRig.Mode.SHIP, 0.0)
			game.cut()
			print("cloud %.0f m wide, %.0f m away" % [big["w"], game.ship.position.distance_to(at)])
		"orbit":
			game.cam.orbit_target = game.ship.position + game.world.up_at(game.ship.position) * float(c.get("up", 1.2))
			game.cam.orbit_dist = c.get("dist", 25.0)
			game.cam.orbit_pitch = c.get("pitch", 0.12)
			game.cam.set_orbit(deg_to_rad(c.get("a", 140.0)))
			game.cam.switch(CameraRig.Mode.ORBIT, 0.0)
		"fill":
			game.scatter.fill_now(game.cam.position)
		"ui":
			if ui and ui.has_method(c["f"]):
				ui.callv(c["f"], c.get("args", []))
		"press":                                    # the menu button with these words on it
			for b: Button in ui.find_children("*", "Button", true, false):
				if b.is_visible_in_tree() and b.text == c["text"]:
					b.pressed.emit()
					break
			await get_tree().process_frame
		"shot":
			await shot(c)
		"print":
			status(c.get("note", ""))

func visit(c: Dictionary) -> void:
	var id: String = c["body"]
	var d := Db.site(id)
	var w := game.world
	if c.has("hour") or d.has("hour"):
		w.sol.set_local_time(w.sol.get_body(id), d["lon"], c.get("hour", d.get("hour")))
	if game.site:
		game._on_reference(id)
	game._enter(id, d["lon"], d["lat"])
	game._park_on_pad()
	game._set_foot(false)
	if c.get("foot", true):
		game.leave_ship()
	game.locked = 0.0
	game.cam.switch(CameraRig.Mode.FOOT if game.on_foot else CameraRig.Mode.SHIP, 0.0)
	game.cut()

## In flight, so far from the pad and so high over it, and off by so many degrees from the way there.
func approach(c: Dictionary) -> void:
	visit({"body": c["body"], "foot": false}.merged({"hour": c["hour"]} if c.has("hour") else {}))
	var pad := game.site.point("pad")
	var up := game.world.up_at(pad)
	var way := game._pad_heading().rotated(up, deg_to_rad(float(c.get("from", 0.0))))
	var p := pad - way * float(c.get("away", 1250.0))
	p += game.world.up_at(p) * (game.world.altitude(pad) + float(c.get("up", 460.0)) - game.world.altitude(p))
	game.ship.place_flying(p, Basis.looking_at(way.rotated(up, deg_to_rad(float(c.get("off", 0.0)))), up), float(c.get("speed", 90.0)), 0.4)
	game.cam.switch(CameraRig.Mode.SHIP, 0.0)
	game.cut()

## With "film" every step is drawn and kept as film_0001.jpg and so on. Start Godot with --fixed-fps 30 for that; with
## "each": 5 only every fifth is, and it wants --fixed-fps 6. Without "film" time flies, and what is read in the background
## would come too late. So the flight waits for it, as one does whose every step takes seconds to draw.
func simulate(c: Dictionary) -> void:
	var film: String = c.get("film", "")
	var each := int(c.get("each", 1))
	get_viewport().disable_3d = film == ""
	if film != "":                              # shadows need a frame after 3D was off
		await get_tree().process_frame
		await get_tree().process_frame
		print("FILM %s begins with frame %d" % [film, Engine.get_frames_drawn()])
	var n := ceili(float(c["t"]) / DT)
	for i in n:
		var k := game.controls
		var s: Array = c.get("steer", [0, 0])
		k.steer = Vector2(s[0], s[1])
		k.throttle = c.get("throttle", -1.0)
		k.boost = c.get("boost", false)
		k.jump = c.get("jump", false)
		k.use = c.get("use", false)
		var l: Array = c.get("look", [0, 0])
		k.look = Vector2(l[0], l[1]) * DT
		var was := game.ship.phase
		if i == 0 and c.has("tap"):               # in the picture, too: a "tap" of its own takes a step nobody sees
			k.tap(c["tap"])
		game.step(DT)
		if i == 0 and c.get("tap", "") in ["land", "drive"] and game.ship.phase == was:
			push_error("Nothing came of the tap on %s" % c["tap"])      # what follows would be another flight
			get_tree().quit(1)
		if ui and ui.has_method("tick"):
			ui.call("tick", DT)
		if film != "" and i % each == each - 1:
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_jpg("%s/%s_%04d.jpg" % [out, film, i], 0.93)
			await get_tree().process_frame
		elif film == "":
			while game.world._loading != "":
				await get_tree().process_frame
			if i % 60 == 59 or c.has("sound"):    # with every step the sound of a film goes on, too
				await get_tree().process_frame
	get_viewport().disable_3d = false

## Flies to a world with the drive and reports how long it took.
func trip(c: Dictionary) -> void:
	game.state.tiers["drive"] = 4
	if game.on_foot:
		game.hero.place(game.ship.position - game.ship.basis.x * 6.0, game.ship.basis.x)
		game.board()
	await simulate({"t": 0.6})
	game.land_or_launch()
	await until_phase(Ship.Phase.FLY, 12.0)
	await simulate({"t": 2.0, "throttle": 0.6, "steer": [0, 0.4]})
	game.set_course(c["to"])
	game.drive()
	var t := 0.0
	var low := INF
	while game.ship.phase == Ship.Phase.DRIVE and t < 150.0:
		await simulate({"t": 0.5})
		t += 0.5
		if c.has("log") and fmod(t, float(c["log"])) < 0.01:
			status("t%.0f" % t)
		if t > 8.0:
			low = minf(low, game.ship.ground)
	print("TRIP to %s: %.1f s, lowest %.0f m" % [c["to"], t, low])
	await simulate({"t": 1.0})
	status("arrived")
	if game.world.field:
		game.land()
		await until_phase(Ship.Phase.LANDED, 40.0)
		status("down")

func until_phase(p: Ship.Phase, most: float) -> void:
	var t := 0.0
	while game.ship.phase != p and t < most:
		await simulate({"t": 0.25})
		t += 0.25

func shot(c: Dictionary) -> void:
	if not c.has("asis"):                       # else: with the rocks and plants that are there by now
		game.scatter.fill_now(game.cam.position)
	for i in int(c.get("warm", 2)):
		game.step(DT * float(c.get("dt", 0.2)))
		if ui and ui.has_method("tick"):
			ui.call("tick", DT)
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s/%s.png" % [out, c["name"]])
	print("SHOT ", c["name"], "  draws=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		" tris=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))

func status(note: String) -> void:
	var g := game
	var p := g.player_position()
	print("[%s] body=%s foot=%s phase=%s alt=%.1f ground=%.1f speed=%.1f step=%s items=%s |p|=%.0f site=%s" % [note, g.world.ref.id, g.on_foot, Ship.Phase.keys()[g.ship.phase],
		g.world.altitude(p), g.world.altitude(p) - g.world.surface_height(p) if g.world.field else -1.0, g.hero.speed if g.on_foot else g.ship.speed, g.story.current()["id"], g.state.items, p.length(), g.site.name if g.site else "-"])
