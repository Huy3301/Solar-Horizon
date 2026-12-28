extends Node
## Plays the whole story like a player would: stick, look, buttons and menus, nothing else.
##   godot --headless --path . res://src/dev/autoplay.tscn -- from=<step> to=<step> [limit=<seconds per step>] [saves=1]
## Prints how long each step took, and exits with 1 if it gets stuck.

const DT := 1.0 / 30.0

var game: Game
var hud: Hud
var args := {}
var t := 0.0
var step_t := 0.0
var limit := 240.0
var last := ""
var stuck := 0.0
var hop := 0.0
var _was := Vector3.ZERO
var _best := INF
var _cool := 0.0
var report: Array = []
var failed := false
var side := 1.0

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	limit = float(args.get("limit", "240"))
	add_child(Sfx.new())
	game = Game.new()
	game.set_process(false)
	add_child(game)
	hud = Hud.new()
	hud.game = game
	add_child(hud)
	hud.title.visible = false
	hud.toasted.connect(func(k: String, h: String, x: String) -> void: print("      [%s] %s  %s" % [k, h, x]))
	game.new_game()
	var from: String = args.get("from", "wake")
	if from != "wake":
		_prepare(from)
	game.begin(false)
	if from != "wake":
		game.story.jump_to(from)
	await play(args.get("to", "free"))
	print("total %.0f s simulated" % t)
	for r: String in report:
		print(r)
	print("RESULT ", "FAILED" if failed else "OK")
	get_tree().quit(1 if failed else 0)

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
		if not game.dead:
			act()
		game.step(DT)
		hud.tick(DT)
		t += DT
		step_t += DT
		_cool -= DT
		hop -= DT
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

func where() -> String:
	var g := game
	var tgt := goal()
	return "foot=%s phase=%d ref=%s alt=%.0f ground=%.0f site=%s goal=%.1f m prompt='%s' o2=%.2f hp=%.2f" % [g.on_foot, g.ship.phase, g.world.ref.id, g.world.altitude(g.player_position()), g.ship.ground, g.site.body_id if g.site else "-", (tgt - g.player_position()).length() if tgt != Vector3.INF else -1.0, g.prompt(), g.hero.oxygen, g.hero.health]

func goal() -> Vector3:
	return game.story.marker()

func act() -> void:
	var c := game.controls
	c.steer = Vector2.ZERO
	c.jump = false
	c.use = false
	c.boost = false
	c.throttle = -1.0
	if game.story.waiting > 0.0 or game.locked > 0.0:
		return
	var s := game.story.current()
	match str(s["kind"]):
		"move":
			walk_to(game.hero.position + game.world.north_at(game.hero.position) * 30.0, 0.0)
		"scan":
			if not on_foot():
				return
			if walk_to(goal(), 9.0) and _cool <= 0.0:
				c.tap("scan")
				_cool = 3.0
		"mine":
			mine()
		"jet":
			if on_foot():
				c.jump = game.hero.fuel > 0.05 and s["amount"] > game.state.step_progress
		"board":
			if walk_to(game.ship.position, 8.0) and _cool <= 0.0:
				c.tap("interact")
				_cool = 1.0
		"takeoff":
			launch()
		"rings":
			if launch() and game.run:
				fly_to(game.run.current(), 0.62)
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
			if game.state.can_afford(Db.upgrade(u)["tiers"][int(s["tier"])]["cost"]):
				game.state.buy(u)
			else:
				mine()
		"gate_key":
			if on_foot() and walk_to(goal(), 9.0) and _cool <= 0.0:
				c.tap("interact")
				_cool = 1.0
		"gate_fly":
			gate()

## Walks or flies out of the ship if needed. True once on foot.
func on_foot() -> bool:
	if game.on_foot:
		return true
	if game.ship.phase == Ship.Phase.LANDED:
		if _cool <= 0.0:
			game.controls.tap("interact")
			_cool = 1.0
	else:
		land()
	return false

func launch() -> bool:
	if game.on_foot:
		if walk_to(game.ship.position, 8.0) and _cool <= 0.0:
			game.controls.tap("interact")
			_cool = 1.0
		return false
	if game.ship.phase == Ship.Phase.LANDED:
		if _cool <= 0.0:
			game.controls.tap("land")
			_cool = 1.0
		return false
	return game.ship.phase == Ship.Phase.FLY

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
			if walk_to(game.site.point("relay"), 4.0) and _cool <= 0.0:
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
		if game.ship.phase != Ship.Phase.DRIVE and _cool <= 0.0:
			game.drive()
			_cool = 4.0
	else:
		game.controls.steer = Vector2(0, 0.5)
		game.controls.throttle = 0.6

func land() -> void:
	var sh := game.ship
	if game.on_foot or sh.phase != Ship.Phase.FLY or game.site == null:
		return
	var pad := game.site.point("pad")
	var d := sh.position.distance_to(pad)
	if d < 1500.0 and game.can_land():
		if _cool <= 0.0:
			game.controls.tap("land")
			_cool = 2.0
	else:
		fly_to(pad + game.world.up_at(pad) * clampf(d * 0.25, 60.0, 900.0), clampf(d / 6000.0, 0.25, 0.9))

func gate() -> void:
	if not launch():
		return
	var g := game.site.gate.global_transform
	var c := g * Gate.CENTER
	var ax := g.basis.z.normalized()
	var to := game.ship.position - c
	var s := signf(to.dot(ax))
	var off := (to - ax * to.dot(ax)).length()
	var along := absf(to.dot(ax))
	if off > 14.0 + along * 0.12 or along < 40.0 and off > 8.0:
		fly_to(c + ax * s * 420.0, 0.45)
	else:
		fly_to(c - ax * s * 60.0, 0.4)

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
	var aim := game.cam.aim
	aim = (aim - up * aim.dot(up)).normalized()
	var err := aim.signed_angle_to(to, up)
	c.look = Vector2(-err * 0.25, 0.0)
	if d < near:
		_best = INF
		return true
	if absf(err) < 0.7:
		c.steer = Vector2(0, clampf(d / 3.0, 0.35, 1.0))
		c.boost = d > 10.0
	# stuck against something: hop over it, then try around it
	if d < _best - 0.4:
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
