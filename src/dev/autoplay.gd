extends Node
## Plays the whole story like a player would: stick, look, buttons and menus, nothing else.
##   godot --headless --path . res://src/dev/autoplay.tscn -- from=<step> to=<step> [limit=<seconds per step>] [restless=<number>]
## Prints how long each step took, and exits with 1 if it gets stuck.
## With film=<folder>, and without --headless, it takes a picture whenever the player does something new.
## A restless player strays at every step: flies to other worlds, quits and continues, faints, loses the
## ship, spends what the story needs on something else. The number picks what happens when.

const DT := 1.0 / 30.0
const Steady := preload("res://src/dev/steady.gd")
const Tidy := preload("res://src/dev/tidy.gd")

var game: Game
var hud: Hud
var args := {}
var t := 0.0
var step_t := 0.0
var limit := 240.0
var last := ""
var stuck := 0.0
var hop := 0.0
var _lined_up := false
var _was := Vector3.ZERO
var _best := INF
var _cool := 0.0
var report: Array = []
var failed := false
var side := 1.0
var rng := RandomNumberGenerator.new()
var ideas: Array = []                  ## what the restless player does before going on: [what, where]
var _spot := 0.0
var film := ""
var _scene := ""                       ## what is going on, and since when
var _since := 0.0
var _filmed := {}
var _walk := [0, 0, 0]                 ## steps on foot, those seen from inside the helmet, and how often that began
var _was_aside := false
var _calm := 0.0                       ## how long nothing has changed
var _doing: Array = []
var _aloft := 0.0
var _rich := 0.0
var steady: Steady                     ## watches for leaps of the camera and things that blink
var tidy: Tidy                         ## watches how buttons, marks and words come and go

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	limit = float(args.get("limit", "900" if args.has("restless") else "240"))
	rng.seed = int(args.get("restless", "0"))
	GameState.use_folder("bot_%s_%s" % [args.get("from", "wake"), args.get("restless", "")])
	GameState.erase()
	film = args.get("film", "")
	if film != "":
		DirAccess.make_dir_recursive_absolute(film)
		RenderingServer.render_loop_enabled = false
		get_viewport().disable_3d = true             # with the loop off, Godot still draws after resources were freed
	add_child(Sfx.new())
	game = Game.new()
	game.set_process(false)
	add_child(game)
	hud = Hud.new()
	hud.game = game
	add_child(hud)
	hud.title.visible = false
	hud.toasted.connect(func(k: String, h: String, x: String) -> void: print("      [%s] %s  %s" % [k, h, x]))
	steady = Steady.new(game, hud)
	tidy = Tidy.new(game, hud)
	game.new_game()
	var from: String = args.get("from", "wake")
	if from != "wake":
		_prepare(from)
	game.begin(false)
	if from != "wake":
		game.story.jump_to(from)
	await play(args.get("to", "free"))
	print("total %.0f s simulated" % t)
	print("view from the helmet: %.1f %% of the time on foot, %d times" % [100.0 * _walk[1] / maxi(_walk[0], 1), _walk[2]])
	for r: String in report:
		print(r)
	for w: Array in [["UNSTEADY", steady.faults], ["UNTIDY", tidy.faults]]:
		print("%s %d times" % [w[0], w[1].size()])
		for f: String in w[1].slice(0, 40):
			print("  ", f)
		failed = failed or not w[1].is_empty()
	print("RESULT ", "FAILED" if failed else "OK")
	GameState.leave_folder()
	Warmup.quit(get_tree(), 1 if failed else 0)

## Puts the save in the state it would have at that step.
func _prepare(from: String) -> void:
	var i := Db.step_index(from)
	var st := game.state
	var body := "earth"
	for k in i:
		var s: Dictionary = Db.steps()[k]
		if s["kind"] == "mine":
			for item: String in s["need"]:
				st.add(item, maxi(int(s["need"][item]) - st.count(item), 0))
		if s["kind"] == "craft":
			st.tiers[s["upgrade"]] = int(s["tier"])
			var cost: Dictionary = Db.upgrade(s["upgrade"])["tiers"][int(s["tier"])]["cost"]
			for item: String in cost:
				st.add(item, -int(cost[item]))
		if s["kind"] == "relay":
			st.shards.append(s["body"])
		if s["kind"] == "travel":
			body = s["body"]
	game._apply_upgrades()
	if body != "earth":
		var d := Db.site(body)
		game._on_reference(body)
		game._enter(body, d["lon"], d["lat"])
		game._park_on_pad()
		game.arrived_at = body
	var kind: String = Db.steps()[i]["kind"]
	game._set_foot(kind not in ["travel", "land", "rings", "takeoff", "gate_fly"])
	if game.on_foot:
		game.leave_ship()
	if kind == "land":
		var up := game.world.up_at(game.ship.position)
		game.ship.place_flying(game.ship.position + up * 900.0, Basis.looking_at(game.world.north_at(game.ship.position), up), 150.0, 0.3)

func play(to: String) -> void:
	last = game.story.current()["id"]
	var n := 0
	while game.story.current()["id"] != to or game.story.waiting > 0.0:
		var id: String = game.story.current()["id"]
		if id != last:
			report.append("  %-14s %6.1f s" % [last, step_t])
			print(report[-1])
			last = id
			step_t = 0.0
			_best = INF
			stuck = 0.0
			if args.has("restless") and ideas.is_empty():
				have_ideas()
		if not game.dead and not astray():
			act()
		steady.looked = game.controls.look
		game.step(DT)
		hud.tick(DT)
		steady.look(DT, "%s after %.1f s" % [id, step_t])
		tidy.look(DT, "%s after %.1f s" % [id, step_t])
		var doing := [game.on_foot, game.ship.phase, game.can_land(), game.can_drive()]
		_calm = _calm + DT if doing == _doing else 0.0
		_doing = doing
		_aloft = _aloft + DT if game.ship.phase == Ship.Phase.FLY else 0.0
		t += DT
		step_t += DT
		_cool -= DT
		hop -= DT
		if game.on_foot:
			_walk[0] += 1
			_walk[1] += int(game.hero.aside)
			_walk[2] += int(game.hero.aside and not _was_aside)
			_was_aside = game.hero.aside
		if film != "":
			await _watch()
		if game.dead and not args.has("restless") and not failed:
			print("HURT at ", id, " although it only followed the marker: ", where())
			failed = true
		if step_t > limit:
			print("STUCK at ", id, " pos ", where())
			failed = true
			return
		n += 1
		# give the loader threads real time while a surface is on its way
		var loading := game.world.field == null and HeightField.exists(game.world.ref.id)
		if loading and game.world.camera_alt < game.world.ref.radius * 2.0:
			OS.delay_msec(12)
			await get_tree().process_frame
		elif n % 30 == 0:
			await get_tree().process_frame

## A picture of every new situation, once it has lasted a moment.
func _watch() -> void:
	var g := game
	var now := "foot" if g.on_foot else (Ship.Phase.keys()[g.ship.phase] as String).to_lower()
	if hud.tablet.visible:
		now = "menu"
	elif g.site and g.site.relay and g.site.relay.state == Relay.State.RUNNING:
		now = "relay"
	elif g.on_foot and g.scanner.busy:
		now = "scan"
	elif g.on_foot and g.mining:
		now = "mine"
	now = "%s_%s" % [last, now]
	if now != _scene:
		_scene = now
		_since = t
	if t - _since < 0.7 or g.cam._blend < 1.0 or _filmed.has(now):
		return
	_filmed[now] = true
	get_viewport().disable_3d = false
	g.scatter.fill_now(g.cam.position)
	for i in 3:
		await get_tree().process_frame
		RenderingServer.force_draw(false, DT)
	get_viewport().get_texture().get_image().save_png("%s/%02d_%s_%03d.png" % [film, Db.step_index(last), now, roundi(t)])
	get_viewport().disable_3d = true

func where() -> String:
	var g := game
	var tgt := goal()
	return "foot=%s phase=%d ref=%s alt=%.0f ground=%.0f site=%s goal=%.1f m prompt='%s' o2=%.2f hp=%.2f" % [g.on_foot, g.ship.phase, g.world.ref.id, g.world.altitude(g.player_position()), g.ship.ground, g.site.body_id if g.site else "-", (tgt - g.player_position()).length() if tgt != Vector3.INF else -1.0, g.prompt(), g.hero.oxygen, g.hero.health]

func goal() -> Vector3:
	return game.story.marker()

func let_go() -> void:
	var c := game.controls
	c.steer = Vector2.ZERO
	c.jump = false
	c.use = false
	c.boost = false
	c.throttle = -1.0

func act() -> void:
	var c := game.controls
	let_go()
	if game.story.waiting > 0.0 or game.locked > 0.0:
		return
	if game.way_back() != "":
		follow()
		return
	var s := game.story.current()
	match str(s["kind"]):
		"move":
			walk_to(game.hero.position + game.world.north_at(game.hero.position) * 30.0, 0.0)
		"scan":
			if not on_foot():
				return
			if walk_to(goal(), 9.0) and rested():
				c.tap("scan")
				_cool = 3.0
		"mine":
			mine()
		"jet":
			if on_foot():
				c.jump = game.hero.fuel > 0.05 and s["amount"] > game.state.step_progress
		"board":
			if walk_to(game.ship.position, 8.0) and rested():
				c.tap("interact")
				_cool = 1.0
		"takeoff":
			launch()
		"rings":
			if launch() and game.run:
				var ring := game.run.ring()
				thread(ring.origin, ring.basis.y.normalized(), 0.62)
		"travel":
			travel(s["body"])
		"land":
			land()
		"goto":
			if on_foot():
				walk_to(goal(), 6.0)
		"relay":
			relay()
		"craft":
			var u: String = s["upgrade"]
			if not game.state.can_afford(Db.upgrade(u)["tiers"][int(s["tier"])]["cost"]):
				mine()
				_rich = t
			elif t - _rich > 0.5:                      # the time it takes to see the button
				game.state.buy(u)
		"gate_key":
			if on_foot() and walk_to(goal(), 9.0) and rested():
				c.tap("interact")
				_cool = 1.0
		"gate_fly":
			gate()

# ---------------------------------------------------------------- the restless player

func have_ideas() -> void:
	var worlds: Array = []
	for id: String in game.world.sol.order:
		if id != "sun" and game.state.can_reach(id):
			worlds.append(id)
	for i in rng.randi_range(1, 2):
		var what: String = ["quit", "halfway", "faint", "wreck", "spend", "fly", "visit", "elsewhere"][rng.randi_range(0, 7)]
		ideas.append([what, worlds[rng.randi_range(0, worlds.size() - 1)]])

## True while the bot is busy with something other than the story.
func astray() -> bool:
	if ideas.is_empty():
		return false
	let_go()
	if game.story.waiting > 0.0 or game.locked > 0.0:
		return true
	var what: String = ideas[0][0]
	var to: String = ideas[0][1]
	var over := true
	match what:
		"quit":
			quit_and_continue()
		"faint":
			if game.on_foot:
				game.hero.fainted.emit()
		"wreck":
			if not game.on_foot and game.ship.phase == Ship.Phase.FLY:
				game.ship.hull = 0.0
		"spend":
			for id: String in Db.table("upgrades"):
				if rng.randf() < 0.5:
					game.state.buy(id)
		"halfway":
			if game.ship.phase == Ship.Phase.DRIVE and game.ship.altitude > game.world.ref.radius * 1.5:
				quit_and_continue()
			elif game.world.ref.id != to or game.ship.phase == Ship.Phase.DRIVE:
				travel(to)
				over = false
		"elsewhere":
			over = land_anywhere()
		"fly", "visit":
			var there := game.world.ref.id == to and game.arrived_at == to and game.ship.phase != Ship.Phase.DRIVE
			if not there:
				travel(to)
				over = false
			elif what == "visit" and game.site and not on_foot():
				over = false
	if over:
		print("      (strayed: %s %s)" % [what, to if what in ["fly", "visit", "halfway"] else ""])
		ideas.pop_front()
	return true

## Somewhere on this world, as if flown there: come down if there is dry ground, step out, look around.
func land_anywhere() -> bool:
	if not HeightField.exists(game.world.ref.id):
		return true
	if _spot == 0.0:
		var b := game.world.ref
		var lon := rng.randf_range(-180.0, 180.0)
		var lat := rng.randf_range(-70.0, 70.0)
		_spot = t
		game.scanner.clear()
		game._enter(b.id, lon, lat)
		game._set_foot(false)
		game.ship.place_flying(game.world.surface_point(Vector3.ZERO) + Vector3.UP * 400.0, Basis.IDENTITY, 80.0, 0.3)
		game.cam.switch(CameraRig.Mode.SHIP, 0.0)
		steady.forget()
		tidy.forget()
		print("      (is at %.0f, %.0f on %s)" % [lon, lat, b.id])
	if t - _spot > 40.0 or (game.on_foot and t - _spot > 25.0):
		_spot = 0.0
		return true
	if game.on_foot:
		walk_to(game.hero.position + game.world.north_at(game.hero.position) * 30.0, 0.0)
	elif game.ship.phase == Ship.Phase.LANDED:
		on_foot()
	elif game.can_land() and rested():
		game.controls.tap("land")
		_cool = 4.0
	return false

func quit_and_continue() -> void:
	game.save_now()
	game.new_game()
	game.menu_scene()
	for i in 30:
		game.step(DT)
		hud.tick(DT)
	game.load_game(GameState.read())
	game.begin(true)
	steady.forget()
	tidy.forget()

## Goes where the DRIVE button leads. If the game does not offer the way back to the story, the bot is stuck.
func follow() -> void:
	if not launch():
		return
	if game.can_drive():
		if game.ship.phase != Ship.Phase.DRIVE and rested():
			game.drive()
			_cool = 4.0
	else:
		game.controls.steer = Vector2(0, 0.5)
		game.controls.throttle = 0.6

## Leaves the ship if needed, and flies there first if it is too far to walk. True once on foot.
func on_foot() -> bool:
	if goal() != Vector3.INF and goal().distance_to(game.player_position()) > 900.0:
		land()
		return false
	if game.on_foot:
		return true
	if game.ship.phase == Ship.Phase.LANDED:
		if rested():
			game.controls.tap("interact")
			_cool = 1.0
	else:
		land()
	return false

func launch() -> bool:
	if game.on_foot:
		if walk_to(game.ship.position, 8.0) and rested():
			if game.prompt() == "BOARD":
				game.controls.tap("interact")
			else:                              # it is right above
				game.call_ship()
			_cool = 1.0
		return false
	if game.ship.phase == Ship.Phase.LANDED:
		if rested():
			game.controls.tap("land")
			_cool = 1.0
		return false
	return game.ship.phase == Ship.Phase.FLY and _aloft > 0.4

## Nobody presses a button in the moment it appears.
func rested() -> bool:
	return _cool <= 0.0 and _calm > 0.4

func mine() -> void:
	if not on_foot():
		return
	var g := goal()
	if g == Vector3.INF:
		return
	if walk_to(g, 5.5):
		game.controls.use = true

func relay() -> void:
	if not on_foot():
		return
	var r := game.site.relay
	var c := game.controls
	match r.state:
		Relay.State.ASLEEP:
			if walk_to(game.site.point("relay"), 4.0) and rested():
				c.tap("interact")
				_cool = 1.0
		Relay.State.RUNNING:
			var q := r.global_transform * r.nearest(r.global_transform.affine_inverse() * game.hero.chest())
			_reach(q)
		Relay.State.OPEN:
			walk_to(r.shard.global_position, 0.3)

## Goes for something hanging in the air: get underneath, then jet up to it.
func _reach(q: Vector3) -> void:
	var h := game.hero
	var up := game.world.up_at(h.position)
	var to := q - h.chest()
	var high := to.dot(up)
	var side_ := to - up * high
	var flat := side_.length()
	walk_to(q - up * high, 0.5)
	var c := game.controls
	c.boost = false
	if h.grounded:
		c.jump = flat < 4.0 + high * 0.8 and high > 0.8 and h.fuel > minf(0.9, high * 0.14)
		return
	# in the air: steer by speed, and burn only while the coast would fall short
	var vs := h.vel.dot(up)
	var g := h.feel(0)
	var apex := vs * vs / (2.0 * g) if vs > 0.0 else vs * 0.3
	c.jump = high > apex + 0.2 and h.fuel > 0.02
	var f := game.cam.aim - up * game.cam.aim.dot(up)
	f = f.normalized()
	var want := side_ * 0.9 / Astronaut.AIR_SPEED
	c.steer = Vector2(want.dot(f.cross(up)), want.dot(f)).limit_length(1.0)

func travel(body: String) -> void:
	if not launch():
		return
	if game.course != body:
		game.set_course(body)
	if game.can_drive():
		if game.ship.phase != Ship.Phase.DRIVE and rested():
			game.drive()
			_cool = 4.0
	else:
		game.controls.steer = Vector2(0, 0.5)
		game.controls.throttle = 0.6

func land() -> void:
	var sh := game.ship
	if not launch() or game.site == null:         # on foot or on the ground in the wrong place: up again first
		return
	var pad := game.site.point("pad")
	var d := sh.position.distance_to(pad)
	if d < 1500.0 and game.can_land():
		if rested():
			game.controls.tap("land")
			_cool = 2.0
	else:
		fly_to(pad + game.world.up_at(pad) * clampf(d * 0.25, 60.0, 900.0), clampf(d / 6000.0, 0.25, 0.9))

func gate() -> void:
	if not launch():
		return
	var g := game.site.gate.global_transform
	thread(g * Gate.CENTER, g.basis.z.normalized(), 0.42)

## Through an opening around c: line up with it on the side the ship is on, then straight on.
func thread(c: Vector3, axis: Vector3, throttle: float) -> void:
	var to := game.ship.position - c
	var out_ := axis * signf(to.dot(axis))
	var along := to.dot(out_)
	var off := (to - out_ * along).length()
	if off < 14.0 + along * 0.12 or to.distance_to(out_ * 420.0) < 140.0:
		_lined_up = true
	if along < 40.0 and off > 8.0 or along > 1500.0:
		_lined_up = false
	if not _lined_up:
		fly_to(c + out_ * 420.0, throttle)
	else:
		fly_to(c - out_ * (60.0 if along < 60.0 else 0.0), throttle)

## Turns the ship towards p the way a thumb would.
func fly_to(p: Vector3, throttle: float) -> void:
	var sh := game.ship
	var l := sh.basis.inverse() * (p - sh.position)
	var yaw := atan2(l.x, -l.z)
	var pitch := atan2(l.y, Vector2(l.x, l.z).length())
	game.controls.steer = Vector2(clampf(yaw * 2.2, -1, 1), clampf(pitch * 2.4, -1, 1))
	game.controls.throttle = throttle * (0.55 if absf(yaw) > 1.0 else 1.0)

## True when close enough.
func walk_to(p: Vector3, near: float) -> bool:
	if p == Vector3.INF or not game.on_foot:
		return false
	var h := game.hero
	var c := game.controls
	var up := game.world.up_at(h.position)
	var to := p - h.position
	to -= up * to.dot(up)
	var d := to.length()
	var detour := _round_the_lava(to, up)
	var aim := game.cam.aim
	aim = (aim - up * aim.dot(up)).normalized()
	var err := aim.signed_angle_to(detour, up)
	c.look = Vector2(-err * 0.25, 0.0)
	if d < near:
		_best = INF
		return true
	if absf(err) < 0.7:
		c.steer = Vector2(0, clampf(d / 3.0, 0.35, 1.0))
		c.boost = d > 10.0
	# stuck against something: hop over it, then try around it
	if d < _best - 0.4 or detour != to:
		_best = d
		stuck = 0.0
	else:
		stuck += DT
	if stuck > 1.5:
		c.jump = fmod(stuck, 3.0) < 1.3
		if stuck > 4.5:
			c.steer = Vector2(side, 0.2)
			if stuck > 6.0:
				stuck = 0.0
				side = -side
				_best = d
	return false

## Nobody with eyes walks through glowing lava. The bot has none, so it is told.
func _round_the_lava(to: Vector3, up: Vector3) -> Vector3:
	var s := game.site
	if s == null or s.lava_radius <= 0.0:
		return to
	var c := s.transform * s.lava - game.hero.position
	c -= up * c.dot(up)
	var r := s.lava_radius + 2.0
	var way := to.normalized()
	if (c - way * clampf(c.dot(way), 0.0, to.length())).length() > r:
		return to
	return c.normalized().rotated(up, asin(minf(r / c.length(), 1.0)) * (1.0 if c.cross(way).dot(up) > 0.0 else -1.0)) * to.length()
