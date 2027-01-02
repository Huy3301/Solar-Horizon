class_name Game
extends Node3D
## Runs one play session: owns the world, the ship, the astronaut and the story, and moves the
## player between them. The interface only ever talks to this class.

signal mode_changed
signal said(who: String, text: String)
signal toast(kind: String, title: String, text: String)
signal objective_changed
signal gained(item: String, n: int, at: Vector3)
signal fade(to: float, seconds: float, color: Color)
signal ended
signal medal(place: int, seconds: float, best: bool)

const REBASE := 1500.0
const BOARD_RANGE := 10.5
const MINE_RANGE := 9.0
const NEAR := 4000.0                   ## from the pad: here the ship needs no drive to find it
const FAR := 15000.0                   ## and from here on it is out of sight
const PAD_NEAR := 420.0                ## whoever would come to rest so close to the pad wants to land on it
const PAD_REACH := 2600.0              ## and it can be reached from here
const FALL := 150.0                    ## metres below a station: nobody comes back from there alone
const ACCENTS: Array[Color] = [Color(1, 1, 1), Color(0.10, 0.50, 0.95), Color(0.80, 0.07, 0.09), Color(0.05, 0.62, 0.42), Color(0.95, 0.70, 0.05), Color(0.42, 0.22, 0.85), Color(0.09, 0.09, 0.10), Color(0.10, 0.78, 0.86), Color(0.98, 0.20, 0.46), Color(0.46, 0.95, 0.54)]
const REWARD := 7                      ## turquoise for reading all waystones
const ROSE := 8
const AURORA := 9

var state := GameState.new()
var controls := Controls.new()
var world: World
var ship: Ship
var hero: Astronaut
var cam: CameraRig
var story: Story
var scanner: Scanner
var beam: Beam
var warp: Warp
var wisps: Wisps
var station: OrbitalDock
var _cutter := 0
var site: Site
var run: SurveyRun
var scatter: Scatter
var footing := Footing.new()           ## where the ship can stand, and people
var prints: Footprints
var drifting: SurfaceDust
var vista := Vista.new()               ## the first look round on a new world

var on_foot := true
var playing := false                   ## false while the main menu is up
var locked := 0.0                      ## no input for this long
var arrived_at := ""
var course := ""
var clock := 0.0
var mining: Deposit
var tracked: Deposit                   ## optional Workshop destination for this walk
var tracked_upgrade := ""
var signal_target: Site.Thing          ## temporary detour on the current world
var ship_solids := Colliders.new()
var dead := false

var _save_in := -1.0
var _autosave := 60.0
var _regrow_in := 0.0
var _last_ship := Vector3.ZERO
var _ship_sun := World.Spot.new()
var _hero_sun := World.Spot.new()
var _prev_low := false
var _pulse := 0.0
var _new_ground := ""                  # the ship has just come down here for the first time
var _fade_done := Callable()
var _fade_t := -1.0

func _ready() -> void:
	Settings.load_all()
	Controls.register_actions()
	world = World.new()
	world.name = "World"
	Quality.apply_world(world)
	add_child(world)
	ship = Ship.new()
	ship.name = "Ship"
	ship.world = world
	add_child(ship)
	footing.world = world
	ship.footing = footing
	hero = Astronaut.new()
	hero.name = "Astronaut"
	hero.world = world
	add_child(hero)
	cam = CameraRig.new()
	cam.name = "Camera"
	cam.world = world
	cam.ship = ship
	cam.hero = hero
	add_child(cam)
	cam.make_current()
	beam = Beam.new()
	add_child(beam)
	warp = Warp.new()
	cam.add_child(warp)
	wisps = Wisps.new()
	add_child(wisps)
	drifting = SurfaceDust.new()
	add_child(drifting)
	prints = Footprints.new()
	add_child(prints)
	scatter = Scatter.new()
	scatter.name = "Scatter"
	scatter.world = world
	add_child(scatter)
	world.quality_changed.connect(scatter.retune)
	footing.scatter = scatter
	story = Story.new()
	story.game = self
	scanner = Scanner.new()
	scanner.game = self
	vista.game = self
	ship_solids.box(Transform3D(Basis.IDENTITY, Vector3(0, 0.6, -0.4)), Vector3(1.5, 1.35, 7.6))
	# Each cross-section runs through the hull. A player starting inside can step clear
	# without one engine pushing them straight into the other side of the ship.
	ship_solids.box(Transform3D(Basis.IDENTITY, Vector3(0, 0.2, 3.6)), Vector3(3.62, 0.95, 3.6))
	ship_solids.box(Transform3D(Basis.IDENTITY, Vector3(0, -0.44, 3.95)), Vector3(4.8, 0.14, 2.38))
	ship_solids.box(Transform3D(Basis.IDENTITY, Vector3(0, -0.51, 5.0)), Vector3(6.54, 0.10, 1.62))
	# At helmet height the tips turn up and back. Leave the space below them open.
	for side: float in [-1.0, 1.0]:
		var inner := ship_solids.box(Transform3D(Basis.IDENTITY, Vector3(side * 6.71, -0.40, 5.68)), Vector3(0.17, 0.11, 1.14))
		var outer := ship_solids.box(Transform3D(Basis.IDENTITY, Vector3(side * 7.06, -0.22, 6.0)), Vector3(0.18, 0.11, 1.0))
		# The two narrow pieces are part of one wing. The camera must pull in
		# immediately, just as it does for the rest of the hull.
		inner.core = inner.half
		outer.core = outer.half
	world.rebased.connect(_on_rebased)
	world.reference_changed.connect(_on_reference)
	world.surface_ready.connect(func(_id: String) -> void: _ensure_site())
	ship.landed.connect(_on_landed)
	ship.touched_down.connect(func(v: float) -> void:
		cam.shake(clampf(0.16 + v * 0.05, 0.16, 0.4))
		Sfx.play("land_ship")
		Settings.buzz(90, 0.8))
	ship.took_off.connect(func() -> void: Sfx.play("spool"))
	ship.ignited.connect(func() -> void:
		Sfx.play("burn")
		cam.shake(0.38)
		Settings.buzz(160, 0.9))
	ship.gear_moved.connect(func() -> void: Sfx.play("gear", -4.0))
	ship.squeezed.connect(func() -> void:
		Sfx.play("creak", 0.0, randf_range(0.8, 1.1))
		cam.shake(0.2)
		Settings.buzz(60, 0.5))
	ship.arrived.connect(_on_arrived)
	ship.drive_changed.connect(_on_drive)
	ship.scraped.connect(func(d: float) -> void:
		cam.shake(0.35 + d)
		Sfx.play("impact", 0.0, randf_range(0.8, 1.0))
		Settings.buzz(80, 0.9))
	ship.message.connect(func(t: String, hint: String) -> void: toast.emit("info", t, hint))
	hero.touched.connect(func(v: float) -> void:
		Sfx.play("land_foot", linear_to_db(clampf(v / 9.0, 0.15, 1.0)) - 5.0)
		if v > 2.0:
			Sfx.step(_underfoot(), v / 9.0, -7.0)
		if v > 5.0:
			cam.shake(clampf(v / 40.0, 0.05, 0.5))
			Settings.buzz(25, 0.5))
	hero.footstep.connect(func(k: float) -> void: Sfx.step(_underfoot(), k))
	hero.printed.connect(_on_printed)
	hero.hurt.connect(func(a: float) -> void:
		if a > 0.03:
			cam.shake(0.3 + a)
			Sfx.play("hurt")
			Settings.buzz(60, 0.8))
	hero.fainted.connect(func() -> void: _on_fainted())
	scanner.result.connect(_on_scan)
	scanner.nothing.connect(func() -> void: pass)
	story.step_started.connect(_on_step)
	story.step_done.connect(_on_step_done)
	story.say.connect(func(w: String, t: String) -> void: said.emit(w, t))

# ---------------------------------------------------------------- starting

## The last journey may have been left at any moment, even in the middle of a faint.
func _forget() -> void:
	dead = false
	locked = 0.0
	course = ""
	arrived_at = ""                    # step() notices where we are
	_fade_t = -1.0
	_save_in = -1.0
	_prev_low = false
	hero.health = 1.0
	hero.oxygen = 1.0
	hero.fuel = 1.0
	ship.hull = 1.0
	ship.shield = 1.0
	story.forget()
	vista.end()
	_new_ground = ""

func new_game() -> void:
	_forget()
	state = GameState.new()
	_wire_state()
	var d := Db.site("earth")
	var earth := world.sol.get_body("earth")
	world.sol.time = 0.0
	world.sol.set_local_time(earth, d["lon"], d["hour"])
	var mars := Db.site("mars")
	world.sol.set_local_time(world.sol.get_body("mars"), mars["lon"], mars["hour"])
	_enter("earth", d["lon"], d["lat"])
	_park_on_pad()
	var s: Array = d["spawn"]
	hero.place(site.transform * site.on_ground(s[0], s[1]), site.transform.basis * Vector3(sin(deg_to_rad(s[2])), 0, -cos(deg_to_rad(s[2]))))
	cam.aim = hero.face.rotated(world.up_at(hero.position), 0.35)
	_set_foot(true)
	state.learn("earth")

## What the first version of the game left behind comes aboard.
func inherit() -> void:
	var got := Legacy.hand_over(state)
	if got != "":
		_apply_upgrades()
		toast.emit("info", "Aboard from your first journey", got)

func load_game(s: GameState) -> void:
	_forget()
	state = s
	_wire_state()
	world.sol.time = s.sol_time
	for id: String in s.spins:
		if world.sol.bodies.has(id):
			world.sol.get_body(id).spin0 = float(s.spins[id])
	world.sol.advance(0.0)
	_drop_site()
	var b := world.sol.get_body(s.body)
	var sh: Dictionary = s.ship
	var p := PackedFloat64Array(sh.get("bp", [0, b.radius + 100.0, 0]))
	var ll := SolarSystem.lonlat_from_dir(b, D3.normalized(p))
	var alt := D3.length(p) - b.radius
	world.enter(s.body, ll.x, ll.y, alt)
	if HeightField.exists(s.body):
		world.ensure_loaded_blocking()
	_ensure_site()
	var ax := PackedFloat64Array(sh.get("axes", [1, 0, 0, 0, 1, 0, 0, 0, 1]))
	var ba := World._relative(world.frame, ax)
	var saved_course := str(sh.get("orbital_route", Aurora.ID if sh.get("aurora_route", false) else ""))
	if OrbitalDock.is_route(saved_course) and can_visit(saved_course):
		course = saved_course
	if station and sh.get("berth", "") == station.route:
		state.learn(station.route)
		if station is Aurora:
			(station as Aurora).inbound_seconds = clampf(float(sh.get("rescue_left", 0.0)), 0.0, Aurora.RESCUE_TIME)
		ship.park(station.stand())
		if s.on_foot:
			var saved := PackedFloat64Array(s.foot.get("bp", []))
			var at := station.walk_point(world.from_body(saved)) if saved.size() == 3 else ship.stand.door
			hero.place(at, -station.basis.z, true)
			cam.aim = hero.face
		_set_foot(s.on_foot)
		return
	var stands := bool(sh.get("landed", true)) and world.field != null
	if stands:
		var at := _safe_stand(world.from_body(p), -ba.z)
		if at:
			ship.park(at)
		else:                                  # nowhere to stand: it waits in the air, whoever was outside is on board
			stands = false
			var up := world.up_at(world.from_body(p))
			ship.place_flying(world.surface_point(world.from_body(p)) + up * 220.0, Basis.looking_at(world.north_at(world.from_body(p)), up), 0.0, 0.0)
	else:
		ship.place_flying(world.from_body(p), ba, 0.0, 0.0)
	var out := s.on_foot and stands
	if out:
		var q := world.from_body(PackedFloat64Array(s.foot["bp"])) if s.foot.has("bp") else Vector3.INF
		if q == Vector3.INF or not footing.can_stand(q):
			q = ship.stand.door
		hero.place(q, -ship.basis.z)
		cam.aim = hero.face
	_set_foot(out)
	if s.step > Db.step_index("gate_key") and site and site.gate:
		site.gate.set_open()

## The place itself if the ship can stand there, or the nearest one where it can, or the landing pad. A save can be older
## than the ground it was made on, and it can have been made in the middle of a landing.
func _safe_stand(p: Vector3, heading: Vector3) -> Footing.Stand:
	var s := footing.look(p, heading, true)
	if not s.good():
		s = footing.find(p, heading, 520.0, Vector3.INF, 0.0, true)
	if s == null and site:
		s = _pad_stand()
	return s

func _pad_stand() -> Footing.Stand:
	return footing.look(site.point("pad"), _pad_heading())

func _wire_state() -> void:
	_apply_upgrades()
	state.upgraded.connect(func(id: String, t: int) -> void:
		_apply_upgrades()
		toast.emit("upgrade", Db.upgrade(id)["name"], Db.upgrade(id)["tiers"][t]["name"])
		Sfx.play("upgrade")
		save_soon())
	state.discovered.connect(func(_id: String) -> void: save_soon())
	var paint: Color = ACCENTS[clampi(state.accent, 0, ACCENTS.size() - 1)]
	ship.set_accent(paint)
	hero.set_accent(paint)

func _apply_upgrades() -> void:
	var e := state.tier_data("engine")
	ship.engine_mult = e["mult"]
	ship.shield_mult = state.tier_data("shield")["mult"]
	var j := state.tier_data("jet")
	hero.fuel_seconds = j["fuel"]
	hero.jet_power = j["thrust"]
	hero.oxygen_seconds = state.tier_data("oxygen")["seconds"]
	hero.fit_suit(state)
	ship.fit_hull(state)

func _enter(id: String, lon: float, lat: float) -> void:
	_drop_site()
	world.enter(id, lon, lat, 0.0)
	world.ensure_loaded_blocking()
	world.enter(id, lon, lat, world.surface_height(Vector3.ZERO))
	_ensure_site()

func _park_on_pad() -> void:
	ship.park(_pad_stand())

func _pad_heading() -> Vector3:
	var a := deg_to_rad(float(site.data["heading"]))
	return site.transform.basis * Vector3(sin(a), 0, -cos(a))

## The pretty view behind the main menu.
func menu_scene() -> void:
	playing = false
	hero.appear(false)
	cam.orbit_target = ship.position + world.up_at(ship.position) * 1.2
	cam.orbit_dist = 25.0
	cam.orbit_pitch = 0.11
	cam.orbit_speed = 0.045
	cam.set_orbit(2.5)
	cam.switch(CameraRig.Mode.ORBIT, 0.0)
	cut()

func begin(resume: bool) -> void:
	playing = true
	hero.appear(on_foot)
	cam.switch(CameraRig.Mode.FOOT if on_foot else CameraRig.Mode.SHIP, 2.2)
	locked = 1.6
	_resume_signal()
	story.begin(resume)
	objective_changed.emit()
	mode_changed.emit()

# ---------------------------------------------------------------- frame

func player_position() -> Vector3:
	return hero.position if on_foot else ship.position

## Whoever owns the game calls this once per frame (there is no _process on purpose).
func step(dt: float) -> void:
	if world.ref == null:
		return
	clock += dt
	locked = maxf(locked - dt, 0.0)
	if locked > 0.0 or not playing:
		controls.clear()
	world.advance(dt)
	_last_ship = ship.position
	vista.tick(dt)
	if playing:
		state.play_time += dt
		if on_foot:
			_foot(dt)
			ship.simulate(dt, _idle())
		else:
			_fly(dt)
	else:
		ship.simulate(dt, _idle())
	hero.fade(dt)
	# ---- keep the origin close
	var p := player_position()
	if p.length() > REBASE:
		world.rebase(p)
	world.update_reference(player_position())
	if world.camera_alt < world.ref.radius * 0.10:
		arrived_at = world.ref.id
	_ensure_site()
	if station:
		station.tick(dt, state, player_position())
	if site:
		site.tick(dt)
	# ---- camera, sky, ground
	cam.solids = _solids()
	cam.subject = _subject()
	story.hush = vista.on()
	if controls.take("look_ahead"):
		cam.look_ahead()
	cam.update(dt, controls.look)
	world.station_light = 1.0 - smoothstep(400.0, 1150.0, cam.position.distance_to(station.position)) if station else 0.0
	world.update_view(cam.position, dt, -cam.basis.z)
	_contact()
	_sunshine(dt)
	scatter.update(cam.position, dt)
	_atmospherics(dt)
	if playing:
		scanner.tick(dt)
		story.tick(dt)
		if site and site.relay and site.relay.state == Relay.State.RUNNING:
			signal_target = null
		if tracked:
			_update_tracking()
		elif signal_target == null and state.expedition == world.ref.id:
			_resume_signal()
		if course == world.ref.id and near_site(NEAR):
			course = ""
		if course == "" and not docked():
			course = way_back()
		if run:
			if not run.timed or (not on_foot and ship.phase == Ship.Phase.FLY):
				run.tick(_last_ship, ship.position, dt)
			elif run.running:
				run.cancel()
		_low_supplies()
		_regrow(dt)
		_saving(dt)
	_fading(dt)
	controls.end_frame()

## Ship and astronaut each stand in their own light.
func _sunshine(dt: float) -> void:
	var clouds := world.cumulus.shade
	ship.sunlit(_ship_sun.tick(world, ship.position, dt) * clouds)
	if on_foot:
		_hero_sun.tick(world, hero.chest(), dt)
	else:
		_hero_sun.join(_ship_sun)
	hero.sunlit(_hero_sun.light * clouds)

## What the eye should not lose behind the astronaut's back.
func _subject() -> Vector3:
	if not on_foot or not playing:
		return Vector3.INF
	if hero.aim != Vector3.INF:
		return hero.aim
	if scanner.busy and scanner.target and site:
		return site.transform * scanner.target.pos
	return destination()

func destination() -> Vector3:
	if docked():
		return station.objective(state) if on_foot else Vector3.INF
	if OrbitalDock.is_route(course) and not on_foot:
		return Vector3.INF
	if signal_target:
		return site.transform * signal_target.pos
	return site.transform * tracked.target() if tracked else story.marker()

## Boots and wheels take light from the ground they stand on (shaders/lib/contact.gdshaderinc).
func _contact() -> void:
	var p := hero.position
	var high := maxf(world.altitude(p) - world.surface_height(p), 0.0) if hero.there > 0.0 and world.field else 9.0
	RenderingServer.global_shader_parameter_set("sh_feet", Vector4(p.x, p.y, p.z, 0.62 * hero.there * clampf(1.0 - high * 1.6, 0.0, 1.0)))
	var to := Projection((ship.transform * Transform3D(Basis.IDENTITY, Vector3(0, -Ship.GEAR_HEIGHT, 0))).affine_inverse())
	to.w.w = clampf(remap(ship.ground, 12.0, 25.0, 1.0, 0.0), 0.0, 1.0) if ship.phase != Ship.Phase.DRIVE else 0.0
	RenderingServer.global_shader_parameter_set("sh_hull", to)

## The next picture shows another place: neither camera nor light pass over into it.
func cut() -> void:
	cam.snap()
	world.cut()
	_ship_sun.cut()
	_hero_sun.cut()

var _still := Controls.new()
func _idle() -> Controls:
	_still.clear()
	return _still

func _solids() -> Array:
	var out: Array = []
	if docked():
		out.append([station.transform, station.walls])
	if site:
		out.append([site.transform, site.solids])
	if on_foot and ship.phase == Ship.Phase.LANDED:
		out.append([ship.transform, ship_solids])
	out.append_array(scatter.solids)
	return out

func _foot(dt: float) -> void:
	hero.solids = _solids()
	hero.hazard = _hazard
	var up := world.up_at(hero.position)
	var near_ship := hero.position.distance_to(ship.position) < 14.0
	hero.breathing = world.ref.id == "earth" or near_ship or docked()
	hero.lamp_on = world.sun_dir.dot(up) < 0.0 or (world.air == null and _hero_sun.light < (0.4 if hero.lamp_on else 0.25))
	hero.scanning = scanner.busy
	if docked():
		# Magnetic boots stay engaged on the pressure deck.
		controls.jump = false
		controls.take("jump")
	if docked() and station is Freighter:
		_salvage(dt)
	else:
		_mine(dt)
	hero.simulate(dt, controls, cam.aim)
	if world.field and world.field.gas and not dead and world.altitude(hero.position) < world.ground_height(site.point("pad") if site else hero.position) - FALL:
		_on_fainted("That was a long way down", "HORIZON caught you above the clouds")
	if site and site.relay and site.relay.state != Relay.State.ASLEEP:
		site.relay.tick(site.relay.global_transform.affine_inverse() * hero.chest(), dt)
	for a: String in ["interact", "land"]:
		if controls.take(a):
			interact()
	if controls.take("scan") and not docked():
		scan()

func _hazard(p: Vector3) -> float:
	if site and site.lava_radius > 0.0:
		var l := site.transform.affine_inverse() * p - site.lava
		if Vector2(l.x, l.z).length() < site.lava_radius * 0.97 and l.y < 0.25:
			return 0.45
	return 0.0

func hatch_in_reach() -> int:
	if on_foot and docked() and station is Freighter and state.meridian.stage == Meridian.Stage.IDENTIFIED:
		return (station as Freighter).hatch_at(hero.position)
	return 0

func _stop_cutter() -> void:
	if _cutter > 0:
		beam.hide_beam()
		Sfx.loop("beam", 0.0)
		hero.aim = Vector3.INF
		save_soon()
	_cutter = 0

func _salvage(dt: float) -> void:
	var side := hatch_in_reach() if controls.use else 0
	if side != _cutter:
		_stop_cutter()
		_cutter = side
		if side < 0:
			Sfx.play("warning", -6.0)
			toast.emit("warn", "Interlock   ·   98 kPa", "This bay still holds air. Find the 0 kPa gauge.")
	if side <= 0:
		return
	var progress := state.meridian.cut_seconds / Meridian.CUT_SECONDS
	var hit := station.to_global(Vector3(4.2 + 3.6 * progress, 1.02, -31.39))
	hero.aim = hit
	beam.show_beam(hero.muzzle(), hit, station.basis.y, hero.feel(0), Color(1.0, 0.52, 0.13), Vector3(0.9, 0.33, 0.06), dt)
	Sfx.loop("beam", 0.54, 0.93 + 0.21 * progress)
	if state.meridian.cut(true, dt):
		_stop_cutter()
		Sfx.play("hatch", -5.0)
		Settings.buzz(70, 0.45)
		save_now()

func _mine(dt: float) -> void:
	var was := mining
	mining = null
	if controls.use and site:
		mining = near_deposit()
	if mining == null:
		if was:
			beam.hide_beam()
			Sfx.loop("beam", 0.0)
		hero.aim = Vector3.INF
		return
	var up := world.up_at(hero.position)
	var hit := site.transform * mining.target()
	hero.aim = hit
	var c := Db.item_color(mining.item)
	beam.show_beam(hero.muzzle(), hit, up, hero.feel(0), Color(1.0, 0.75, 0.4).lerp(c, 0.4).srgb_to_linear(), Vector3(c.r, c.g, c.b) * 0.5, dt)
	Sfx.loop("beam", 0.65, 0.95 + 0.18 * (1.0 - mining.left))
	var l := state.tier_data("laser")
	var got := mining.cut(dt, l["rate"], l["yield"])
	_pulse -= dt
	if _pulse <= 0.0:
		_pulse = 0.09
		Settings.buzz(12, 0.35)
	if got > 0:
		state.add(mining.item, got)
		gained.emit(mining.item, got, hit)
		var brittle := mining.item in ["helium", "sulfur", "ice", "nitrogen"]
		Sfx.play("fracture", -8.0, (1.26 if brittle else 0.78) * randf_range(0.94, 1.06))
		Sfx.play("pickup", -5.0, randf_range(0.95, 1.1))
	if not mining.alive():
		state.mined[mining.key] = state.play_time
		site.solids.remove(mining.shape)
		Sfx.play("shatter", -5.0)
		Settings.buzz(45, 0.8)
		cam.shake(0.18)
		save_soon()

func _regrow(dt: float) -> void:
	_regrow_in -= dt
	if _regrow_in <= 0.0 and site:
		_regrow_in = 1.0
		site.regrow(state, story.lacking(), player_position())

## The workshop can guide a walk without changing story progress or the ship's course.
func local_deposit(item: String) -> Deposit:
	if not on_foot or not near_site(NEAR) or (site.relay and site.relay.state == Relay.State.RUNNING):
		return null
	return site.closest_deposit(item, hero.position)

func track(upgrade: String, item: String) -> void:
	var deposit := local_deposit(item)
	if not deposit:
		return
	var price: Dictionary = state.next_tier(upgrade).get("cost", {})
	if state.count(item) >= int(price.get(item, 0)):
		return
	signal_target = null
	tracked_upgrade = upgrade
	tracked = deposit

func can_explore() -> bool:
	return on_foot and near_site(NEAR) and site.data.has("expedition") and not (site.relay and site.relay.state == Relay.State.RUNNING)

## Select a field route and plot a flight only if the landing site is elsewhere.
func follow_expedition(body_id: String) -> bool:
	if state.missing_signals(body_id).is_empty():
		return false
	if (body_id != world.ref.id or not near_site(NEAR)) and not set_course(body_id):
		return false
	stop_tracking()
	state.expedition = body_id
	_resume_signal()
	save_soon()
	return true

func trace_signal() -> void:
	if can_explore():
		follow_expedition(site.body_id)

func clear_expedition() -> void:
	state.expedition = ""
	signal_target = null
	save_soon()

func _resume_signal() -> void:
	if not can_explore() or site.body_id != state.expedition or tracked:
		return
	var left := state.missing_signals(site.body_id)
	if left.is_empty():
		return
	for thing in site.things:
		if thing.codex == left[0]:
			signal_target = thing
			return

func stop_tracking() -> void:
	signal_target = null
	tracked = null
	tracked_upgrade = ""

func tracked_cost() -> int:
	var cost: Dictionary = state.next_tier(tracked_upgrade).get("cost", {})
	return int(cost.get(tracked.item, 0))

func _update_tracking() -> void:
	var item := tracked.item
	if site.relay and site.relay.state == Relay.State.RUNNING:
		stop_tracking()
	elif state.count(item) >= tracked_cost():
		toast.emit("info", str(Db.item(item)["name"]) + " collected", "Open the workshop to check the upgrade")
		stop_tracking()
	elif not tracked.alive():
		# Keep the chosen rock until it runs out, even if another comes closer.
		tracked = site.closest_deposit(item, hero.position)
		if not tracked:
			toast.emit("info", "No more " + str(Db.item(item)["name"]) + " nearby", "Deposits grow back over time")
			stop_tracking()

func near_deposit() -> Deposit:
	if site == null or not on_foot:
		return null
	var best: Deposit = null
	var score := INF
	var fwd := cam.forward()
	var goal := destination()
	for d in site.deposits:
		if not d.alive():
			continue
		var point := site.transform * d.target()
		var to := point - hero.position
		var l := to.length()
		if l > MINE_RANGE:
			continue
		# Two deposits can be within reach. Prefer the one under the diamond.
		if point == goal:
			return d
		var s := l * (1.7 - 0.7 * fwd.dot(to / maxf(l, 0.1)))
		if s < score:
			score = s
			best = d
	return best

func _fly(dt: float) -> void:
	if controls.take("interact"):
		interact()
	if ship.phase != Ship.Phase.DRIVE and controls.take("land"):
		land_or_launch()
	if controls.take("drive"):
		drive()
	if controls.take("scan"):
		scan()
	var c := controls
	if Settings.invert_fly:
		c.steer.y = -c.steer.y
	ship.simulate(dt, c)
	if station and ship.phase == Ship.Phase.FLY:
		station.protect_approach(ship, _last_ship)
	if ship.altitude < 9000.0 and ship.phase == Ship.Phase.FLY:
		if site:
			_ship_against(site.transform, site.solids)
		if ship.ground < 24.0:
			for s: Array in scatter.solids:
				_ship_against(s[0], s[1])
	if ship.hull <= 0.0 and not dead:
		_lose_ship()
	if site and site.gate and site.gate.crossed(_last_ship, ship.position):
		if story.kind() == "gate_fly":
			_finale()

## Buildings and rocks throw the ship back.
func _ship_against(at: Transform3D, solids: Colliders) -> void:
	var q := at.affine_inverse() * ship.position
	var r := solids.resolve(q - Vector3(0, 1.6, 0), 3.4, 3.2, 0.0)
	if r["hit"]:
		var p: Vector3 = at * ((r["pos"] as Vector3) + Vector3(0, 1.6, 0))
		var push := p - ship.position
		if push.length() > 0.02:
			ship.position = p
			var n := push.normalized()
			var into := -ship.vel.dot(n)
			if into > 4.0:
				ship.vel += n * into * 1.5
				ship.damage(clampf(into / 220.0, 0.04, 0.4))
				ship.scraped.emit(0.2)
				ship.speed *= 0.4

func _atmospherics(dt: float) -> void:
	var k := 0.0
	var warm := 0.0
	if not on_foot and playing:
		if ship.phase == Ship.Phase.DRIVE:
			k = Warp.drive_intensity(ship.speed)
		elif ship.boost:
			k = clampf(ship.speed / 900.0, 0.0, 0.32)
		elif ship.speed > 260.0:
			k = clampf((ship.speed - 260.0) / 3000.0, 0.0, 0.3)
		k = maxf(k, ship.free_warp())
		warm = ship.heat
	warp.set_level(k, warm, dt)
	if warp.visible:
		var path := ship.vel.normalized() if ship.phase == Ship.Phase.DRIVE and ship.vel.length_squared() > 1.0 else ship.forward()
		warp.aim_along(cam.basis.transposed() * path, dt)
	else:
		warp.basis = Basis.IDENTITY
	wisps.tick(world, cam.position)
	drifting.tick(world, cam.position)
	prints.erode(world, dt)
	if ship.heat > 0.15 and not on_foot:
		cam.shake(ship.heat * dt * 2.2)
	Sfx.ambience(self, dt)

# ---------------------------------------------------------------- actions

## What the big context button says right now; empty = hidden.
func prompt() -> String:
	if not playing or locked > 0.0 or dead:
		return ""
	if on_foot:
		if docked():
			var action := station.prompt(hero.position, state)
			if action != "":
				return action
		if site and site.relay and site.relay.state == Relay.State.ASLEEP and hero.position.distance_to(site.point("relay")) < 5.0:
			return "TOUCH"
		if story.kind() == "gate_key" and site and site.gate and hero.position.distance_to(site.point("gate")) < 13.0:
			return "PLACE SHARDS"
		if hero.position.distance_to(ship.position) < BOARD_RANGE and ship.phase == Ship.Phase.LANDED:
			return "BOARD"
	elif ship.phase == Ship.Phase.LANDED:
		return "EXIT SHIP"
	return ""

func interact() -> void:
	match prompt():
		"BRIEFING":
			if state.meridian.accept():
				state.learn("manifest")
				story.queue([["k", "That blackout hit every ship. Meridian was carrying our spare relay. I saw her break up over Mars."],
					["k", "Look for MH-17 on the freight lift. Bring the relay back here and we can see who's still flying."]])
				set_course(Freighter.ID)
				save_now()
		"READ LOG":
			if state.meridian.identify():
				state.learn("mh17")
				Sfx.play("return_ping")
				story.queue([["h", "MH-17, final log. We vented the relay bay to stop the fire. The other bay is still holding air."]])
				save_now()
		"RECOVER":
			if state.meridian.recover():
				Sfx.play("pickup", -3.0)
				toast.emit("info", "Traffic relay secured", "Protected cargo   ·   Return to AURORA")
				set_course(Aurora.ID)
				save_now()
		"INSTALL":
			if state.meridian.install():
				state.learn("traffic")
				Sfx.play("upgrade", -3.0)
				story.queue([["k", "I've got them! Earth to the Moon, all the way to Mars. Wait. One of the signals is Meridian's escape pod."]])
				toast.emit("upgrade", "Traffic restored", "The Silent Freighter   ·   Relay installed")
				save_now()
		"LISTEN":
			state.learn("mayday")
			Sfx.play("return_ping")
			story.queue([["k", "Kestrel to Flight Control. No guidance. Two short flashes from my lamp. Light my lane."]])
			save_soon()
		"LINK ONE":
			Sfx.play("fail", -6.0)
			toast.emit("info", "Lane one carries freight", "Look for the console with two illuminated strips")
		"LINK TWO":
			station.inbound_seconds = Aurora.RESCUE_TIME
			Sfx.play("return_ping")
			story.queue([["k", "I see the lane! Coming in on your right."]])
			save_now()
		"TOUCH":
			site.relay.begin()
			Sfx.play("relay_start")
			cam.shake(0.3)
			Settings.buzz(90, 0.8)
		"PLACE SHARDS":
			site.gate.place_shards(maxi(state.shards.size(), 5))
			Sfx.play("gate_open")
			cam.shake(0.5)
			story.notify("gate_key")
		"BOARD":
			board()
		"EXIT SHIP":
			leave_ship()

func board() -> void:
	_set_foot(false, true)
	cam.switch(CameraRig.Mode.SHIP, 1.3)
	Sfx.play("hatch")
	Settings.buzz(30, 0.5)
	hero.oxygen = 1.0
	locked = 0.4
	save_soon()

func leave_ship() -> void:
	if ship.phase != Ship.Phase.LANDED or world.field == null:
		return
	var side := _step_out()
	hero.oxygen = 1.0
	hero.health = 1.0
	_set_foot(true, true)
	_resume_signal()
	cam.aim = level(station.first_look() - hero.position, -0.08) if docked() else _first_look(side)
	hero.face = level(cam.aim)
	cam.switch(CameraRig.Mode.FOOT, 2.2 if vista.on() else 1.3)
	Sfx.play("hatch")
	Settings.buzz(30, 0.5)
	locked = 0.4
	save_soon()

## What is before the eyes of somebody who has just left the ship: another world if one stands over this new one, or where
## the way goes on, or else simply what lies away from the ship.
func _first_look(side: Vector3) -> Vector3:
	var fresh := _new_ground == world.ref.id
	_new_ground = ""
	var out := level(side - ship.basis.z * 0.2, -0.1)
	var head := hero.position + world.up_at(hero.position) * 1.6
	cam.solids = _solids()
	if fresh and vista.begin():
		if cam.free_way(head, vista.globe.dir, 14.0):
			return vista.aim()
		vista.end()
	var goal := story.after_landing()
	if goal != Vector3.INF and goal.distance_to(ship.position) > 9.0 and cam.free_way(head, level(goal - head), 14.0):
		out = level(goal - head, -0.07)
	return out

## The same thing while the ship is still in the air: the door will open on that side if it can.
func _next_sight() -> Vector3:
	var p := site.point("pad") if site and _pad_calls() else ship.position
	if world.ref.id not in state.landed:
		var g := vista.sight(p)
		if g:
			return level(g.dir)
	var goal := story.after_landing()
	return level(goal - p) if goal != Vector3.INF else Vector3.ZERO

## A direction along the ground, or this much above it (in radians).
func level(d: Vector3, high := 0.0) -> Vector3:
	var up := world.up_at(player_position())
	var flat := d - up * d.dot(up)
	flat = flat.normalized() if flat.length() > 0.001 else world.north_at(player_position())
	return (flat + up * tan(high)).normalized()

## Puts the astronaut beside the ship, on the side where there is room, and says which one that is.
func _step_out() -> Vector3:
	var s := ship.stand
	var p := s.door
	if p == Vector3.INF:                       # nothing around here is a good place, so the usual one has to do
		p = s.ground - s.ahead.cross(s.up) * Footing.DOOR.x + s.ahead * Footing.DOOR.y
	var side := ship.basis.x * signf((p - ship.position).dot(ship.basis.x))
	hero.place(p, side - ship.basis.z * 0.4, docked())
	return side

func _set_foot(f: bool, softly := false) -> void:
	_stop_cutter()
	on_foot = f
	if not f:
		stop_tracking()
	hero.appear(f and playing, softly)
	beam.hide_beam()
	Sfx.loop("beam", 0.0)
	hero.aim = Vector3.INF
	mode_changed.emit()

func land_or_launch() -> void:
	match ship.phase:
		Ship.Phase.LANDED:
			ship.take_off()
			Settings.buzz(120, 0.5)
			cam.shake(0.16)
		Ship.Phase.FLY:
			land()
		Ship.Phase.LANDING:
			ship.call_off()

## Comes down on the pad if that is where this flight leads, or else on the nearest good ground ahead.
func land() -> void:
	if can_dock():
		ship.begin_landing(station.stand())
		Sfx.play("return_ping", -3.0)
		toast.emit("info", course_name(station.route) + " cleared for docking", "Guidance engaged   ·   Tap Stop to break away")
		return
	if world.field == null:
		toast.emit("info", "Nothing solid to land on", "")
		return
	if ship.ground > PAD_REACH:
		toast.emit("info", "Too high to land", "Get below %s first" % Db.distance_text(PAD_REACH))
		return
	footing.toward = _next_sight()
	if site and _pad_calls():
		var s := _pad_stand()
		if s.good():
			ship.begin_landing(s)
			return
	var up := world.up_at(ship.position)
	var way := ship.vel - up * ship.vel.dot(up)
	var f := ship.forward()
	f = f - up * f.dot(up)
	if way.length() > 12.0:
		f = way
	f = f.normalized() if f.length() > 0.01 else world.north_at(ship.position)
	var p := world.surface_point(ship.position + f * Touchdown.reach(way.length()))
	var to := footing.find(p, f)
	if to == null:
		to = footing.find(ship.position, f, 900.0)
	if to:
		ship.begin_landing(to)
	elif world.field.gas:
		toast.emit("info", "Nothing but clouds below", "%s is %s from here" % [site.data["name"], Db.distance_text(ship.position.distance_to(site.point("pad")))] if site else "")
	elif world.field.sea and world.ground_height(p) < Footing.SHORE:
		toast.emit("info", "No solid ground below", "Try nearer to the coast")
	else:
		toast.emit("info", "Too steep to land here", "Try flatter ground")

## The pad it is if the ship would come to rest near it anyway, if it flies towards it, if the story waits there,
## or if there is nothing else to land on.
func _pad_calls() -> bool:
	var pad := site.point("pad")
	var d := ship.position.distance_to(pad)
	if d > PAD_REACH:
		return false
	if world.field.gas or story.kind() == "land":
		return true
	var up := world.up_at(ship.position)
	var way := ship.forward()
	way = (way - up * way.dot(up)).normalized()
	var to := pad - ship.position
	to -= up * to.dot(up)
	return to.distance_to(way * Touchdown.reach(ship.speed)) < PAD_NEAR or (to.length() > 1.0 and way.angle_to(to) < 0.6)

func docked() -> bool:
	return station != null and ship.phase == Ship.Phase.LANDED and ship.stand != null and ship.stand.orbital

func can_dock() -> bool:
	return station != null and not on_foot and station.can_dock(ship)

func can_land() -> bool:
	return not on_foot and ship.phase == Ship.Phase.FLY and world.field != null and ship.ground < PAD_REACH and ship.speed < 1500.0

func can_visit(id: String) -> bool:
	if id == Freighter.ID and state.meridian.stage == Meridian.Stage.UNASSIGNED:
		return false
	return state.can_reach(OrbitalDock.body(id))

func set_course(id: String) -> bool:
	if docked() and id == station.route:
		return false
	if not can_visit(id):
		var tier := Db.drive_tier(OrbitalDock.body(id))
		toast.emit("info", "Out of range", "Needs Drive %s" % Db.upgrade("drive")["tiers"][tier]["name"])
		return false
	course = id
	save_soon()
	if ship.phase == Ship.Phase.DRIVE and ship.auto_target != id:
		_engage()                       # change course on the way
	objective_changed.emit()
	return true

## The world the story goes on in, for a player who has strayed from it. That can be this one, seen from
## far above or from its other side.
func way_back() -> String:
	var id := story.place()
	return "" if id == "" or (id == world.ref.id and near_site(FAR)) or not state.can_reach(id) else id

func can_drive() -> bool:
	if on_foot or course == "" or not (ship.phase == Ship.Phase.FLY or ship.phase == Ship.Phase.DRIVE):
		return false
	if ship.phase == Ship.Phase.DRIVE:
		return true
	if OrbitalDock.is_route(course):
		return not (can_dock() and station.route == course)
	if course == world.ref.id:
		return not near_site(NEAR)
	return true

func drive() -> void:
	if ship.phase == Ship.Phase.DRIVE:
		ship.disengage()
		return
	if can_drive():
		_engage()

func _engage() -> void:
	if OrbitalDock.is_route(course):
		ship.engage_drive(course, OrbitalDock.direction(world.sol.get_body(OrbitalDock.body(course))))
		return
	var d := Db.site(course)
	var dir := PackedFloat64Array()
	if not d.is_empty():
		var b := world.sol.get_body(course)
		# A day on Mars takes 37 minutes of play. The first visit should not come at night.
		if d.has("hour") and not state.codex.has(course):
			world.sol.set_local_time(b, d["lon"], d["hour"])
		var pad: Array = d["pad"]
		var c := SolarSystem.dir_from_lonlat(b, d["lon"], d["lat"])
		var f := D3.tangent_frame(c)
		dir = D3.normalized(D3.add(D3.mul(c, b.radius), D3.xform(f, PackedFloat64Array([pad[0], 0.0, pad[1]]))))
	ship.engage_drive(course, dir)

func scan() -> void:
	if scanner.start():
		Sfx.play("scan")
		Settings.buzz(25, 0.5)

## The ship comes to someone who is far away from it, or at the foot of the hill it stands on.
func can_call() -> bool:
	if docked():
		return false
	if not on_foot or ship.phase != Ship.Phase.LANDED or world.field == null:
		return false
	var to := ship.position - hero.position
	return to.length() > 70.0 or absf(to.dot(world.up_at(hero.position))) > 12.0

func call_ship() -> void:
	if not can_call():
		return
	var up := world.up_at(hero.position)
	var f := cam.aim - up * cam.aim.dot(up)
	f = f.normalized() if f.length() > 0.01 else hero.face
	var h := (f.cross(up) + f * 0.3).normalized()              # it crosses the view, so one sees it come
	var to := footing.find(hero.position + f * 20.0, h, 150.0, hero.position, 13.0, true)
	if to == null:
		toast.emit("info", "No room to land here", "Try more open ground")
		return
	# from the side where the hills are lowest
	var best := -h
	var least := INF
	for i in 8:
		var way := h.rotated(up, i * TAU / 8.0)
		var top := 0.0
		for k: float in [120.0, 260.0, 420.0]:
			top = maxf(top, world.surface_height(to.ground + way * k) - world.surface_height(to.ground))
		var score := top + 14.0 * absf(way.angle_to(-h))
		if score < least:
			least = score
			best = way
	var from := to.ground + best * 420.0
	var high := maxf(world.surface_height(from), world.surface_height(to.ground)) + 130.0
	from += world.up_at(from) * (high - world.altitude(from))
	ship.place_flying(from, Basis.looking_at(-best, up), 125.0, 0.0)
	ship.begin_landing(to)
	Sfx.play("takeoff")

# ---------------------------------------------------------------- events

func _on_rebased(xf: Transform3D) -> void:
	ship.on_rebased(xf)
	hero.on_rebased(xf)
	cam.on_rebased(xf)
	scanner.on_rebased(xf)
	prints.on_rebased(xf)
	wisps.on_rebased(xf)
	drifting.reset()
	_last_ship = xf * _last_ship
	if station:
		station.refresh()
	if site:
		site.refresh()
	scatter.refresh()

func _underfoot() -> String:
	return Sfx.ground_sound(world.ref.id, hero.surface)

func _on_printed(at: Vector3, side: float) -> void:
	if site and at.distance_to(site.point("pad")) < site.pad_radius:
		return
	prints.add(world, at, hero.face, side)
	if hero.surface == Astronaut.Surface.GROUND:
		drifting.boot(world, at, hero.face, side)

func _on_reference(_id: String) -> void:
	_drop_site()
	arrived_at = ""
	objective_changed.emit()

func _drop_site() -> void:
	prints.clear()
	if station:
		station.queue_free()
		station = null
		ship.station = null
	stop_tracking()
	_drop_run()
	scanner.clear()
	scatter.clear()
	if site:
		site.queue_free()
		site = null
	footing.site = null

func _drop_run() -> void:
	if run:
		run.queue_free()
		run = null

func _ensure_site() -> void:
	if station == null:
		if world.ref.id == "earth":
			var hub := Aurora.new()
			hub.recovered.connect(_on_recovered)
			station = hub
		elif world.ref.id == "mars" and state.meridian.stage != Meridian.Stage.UNASSIGNED:
			station = Freighter.new()
		if station:
			add_child(station)
			station.build(world)
			ship.station = station
	if site or world.field == null or Db.site(world.ref.id).is_empty() or world.camera_alt > world.ref.radius * 1.2:
		return
	site = Site.new()
	add_child(site)
	site.build(world, state)
	footing.site = site
	scatter.set_body(world.ref.id, site)
	if site.relay:
		site.relay.node_caught.connect(func(left: int) -> void:
			Sfx.note(site.relay.count - left - 1)
			Settings.buzz(40, 0.8))
		site.relay.failed.connect(func() -> void:
			Sfx.play("fail")
			toast.emit("info", "The lights went out", "Touch the stone to try again"))
		site.relay.solved.connect(func() -> void:
			Sfx.play("relay_solved")
			cam.shake(0.35))
		site.relay.taken.connect(_on_echo if site.relay.waystone else _on_shard)
	if site.gate and state.step > Db.step_index("gate_key"):
		site.gate.set_open()
	_make_run()

## The rings of the flying lesson, or the survey run of a place that has given up its secret.
func _make_run() -> void:
	if run or site == null:
		return
	var s := story.current()
	if s["kind"] == "rings":
		if s["body"] != site.body_id:
			return
		var a := float(site.data["heading"])
		var p := Vector2(site.pad.x, site.pad.z) + Vector2(sin(deg_to_rad(a)), -cos(deg_to_rad(a))) * 340.0
		run = SurveyRun.new()
		site.add_child(run)
		run.setup(site, p, a, int(s["count"]), 56.0, 240.0, 9.0, false)
	else:
		if not site.data.has("run") or not (_run_open() or state.finished):
			return
		var d: Dictionary = site.data["run"]
		run = SurveyRun.new()
		site.add_child(run)
		run.setup(site, Vector2(d["start"][0], d["start"][1]), d["dir"], d["n"], d["alt"], d["gap"], d["turn"], true)
	_wire_run()

## Where there is a stone, it comes first. Elsewhere the story decides, and over the giants there is nothing to wait for.
func _run_open() -> bool:
	if site.relay:
		return site.body_id in state.shards or site.body_id in state.echoes
	return state.step > Db.step_index({"earth": "to_moon", "pluto": "gate_fly"}[site.body_id]) if site.body_id in ["earth", "pluto"] else true

func _wire_run() -> void:
	run.passed.connect(func(i: int, _n: int) -> void:
		Sfx.play("ring", 0.0, 1.0 + 0.05 * i)
		Settings.buzz(30, 0.6)
		objective_changed.emit())
	run.finished.connect(func(t: float, _b: bool) -> void:
		if not run.timed:
			story.notify("rings")
			_drop_run_later()
			return
		var old := float(state.runs.get(world.ref.id, 1e9))
		var best := t < old
		if best:
			state.runs[world.ref.id] = t
		medal.emit(run.medal(t), t, best)
		Sfx.play("medal")
		save_soon()
		run.reset())
	run.cancelled.connect(func() -> void: toast.emit("info", "Survey run abandoned", "Fly through the blue ring to start again"))

func _drop_run_later() -> void:
	var r := run
	run = null
	r.create_tween().tween_callback(r.queue_free).set_delay(0.6)

func _on_shard() -> void:
	var id := world.ref.id
	if id not in state.shards:
		state.shards.append(id)
	state.learn("shard")
	state.learn("relay")
	Sfx.play("shard")
	Settings.buzz(200, 1.0)
	toast.emit("shard", "Horizon shard", "%d of %d" % [state.shards.size(), Db.shards()])
	_make_run()
	save_soon()

## A waystone has told what it knows.
func _on_echo() -> void:
	var id := world.ref.id
	if id not in state.echoes:
		state.echoes.append(id)
	state.learn("waystone")
	Sfx.play("shard")
	Settings.buzz(200, 1.0)
	toast.emit("shard", "Waystone", "%d of %d" % [state.echoes.size(), Db.waystones().size()])
	story.queue([["h", site.data["echo"]]])
	if state.echoes.size() == Db.waystones().size():
		toast.emit("upgrade", "New paint", "It is waiting in the workshop")
	_make_run()
	save_soon()

func _on_recovered() -> void:
	if state.learn("kestrel"):
		state.add("titanium", 3)
		Sfx.play("objective")
		story.queue([["k", "Clamps locked. I can see you through the glass. Thank you, Horizon."]])
		toast.emit("upgrade", "Kestrel secured", "Pilot rescued   ·   +3 Titanium")
		save_now()

func _on_landed() -> void:
	if docked():
		if course == station.route:
			course = ""
		state.learn(station.route)
		Sfx.play("hatch", -3.0)
		var deck := "the freight lift" if station is Freighter else "Flight Control"
		toast.emit("info", course_name(station.route), "Berth secured   ·   Exit ship for " + deck)
		save_soon()
		return
	if world.ref.id not in state.landed:
		state.landed.append(world.ref.id)
		_new_ground = world.ref.id
	if site and near_site(500.0):
		var place: String = site.data["codex"]
		if state.learn(place):
			toast.emit("codex", Db.codex(place)["name"], "New place in the codex")
	state.learn(world.ref.id)
	save_soon()

func near_site(d: float) -> bool:
	return site != null and player_position().distance_to(site.point("pad")) < d

func _on_arrived(id: String) -> void:
	if OrbitalDock.is_route(id):
		Settings.buzz(80, 0.7)
		Sfx.play("return_ping", -3.0)
		objective_changed.emit()
		save_soon()
		return
	arrived_at = id
	Settings.buzz(80, 0.7)
	if course == id:
		course = ""
	if state.learn(id):
		toast.emit("codex", Db.codex(id)["name"], "New world in the codex")
	objective_changed.emit()
	save_soon()

func _on_drive(on: bool) -> void:
	warp.pulse(0.82 if on else 0.52)
	if on:
		Sfx.play("drive_on")
		cam.shake(0.45)
		Settings.buzz(180, 0.9)
	else:
		Sfx.play("drive_off")
		cam.shake(0.24)
	mode_changed.emit()

func _on_scan(id: String, tag: String, item: String, fresh: bool) -> void:
	var field: Dictionary = site.data.get("expedition", {}) if site else {}
	if fresh and id in field.get("sites", []):
		var left := state.missing_signals(site.body_id)
		if left.is_empty():
			if state.expedition == site.body_id:
				clear_expedition()
			var item_id: String = field["reward"]
			state.add(item_id, 4)
			var total := state.expeditions_done()
			var paint := "   ·   Rose paint" if total == 1 else ("   ·   Aurora paint" if total == Db.expeditions().size() else "")
			toast.emit("codex", field["name"] + " complete", "+4 " + str(Db.item(item_id)["name"]) + paint)
			Sfx.play("upgrade")
		else:
			if signal_target:
				signal_target = null
				_resume_signal()
			toast.emit("codex", Db.codex(id)["name"], "Second signal located" if signal_target else "See the next signal in Expeditions")
			Sfx.play("discover")
		save_soon()
	elif fresh:
		Sfx.play("discover")
		toast.emit("codex", Db.codex(id)["name"], "Added to the codex")
	else:
		Sfx.play("tick")
	story.notify("scan", id, tag, item)

func _on_step(s: Dictionary) -> void:
	objective_changed.emit()
	match str(s["kind"]):
		"rings":
			_drop_run()
			_make_run()
		"travel":
			if not OrbitalDock.is_route(course):
				course = s["body"]
		"free":
			_make_run()

func _on_step_done(_s: Dictionary) -> void:
	Sfx.play("objective")
	objective_changed.emit()

func _on_fainted(title := "Emergency recall", text := "HORIZON carried you back to the ship") -> void:
	if dead:
		return
	dead = true
	locked = 4.0
	Sfx.play("faint")
	_fade_then(0.9, func() -> void:
		hero.health = 1.0
		hero.oxygen = 1.0
		if ship.phase != Ship.Phase.LANDED:            # it was on its way here
			var s := _safe_stand(ship.landing.spot.ground if ship.landing else ship.position, ship.forward())
			if s:
				ship.park(s)
		_step_out()
		cam.aim = hero.face
		cam.switch(CameraRig.Mode.FOOT, 0.0)
		cut()
		if site and site.relay and site.relay.state == Relay.State.RUNNING:
			site.relay.time_left = 0.0
		dead = false
		toast.emit("info", title, text))

func _lose_ship() -> void:
	dead = true
	locked = 4.0
	Sfx.play("impact")
	cam.shake(1.0)
	_fade_then(0.7, func() -> void:
		ship.hull = 1.0
		ship.shield = 1.0
		if site:
			_park_on_pad()
		else:
			var up := world.up_at(ship.position)
			ship.place_flying(ship.position + up * 600.0, Basis.looking_at(ship.basis.y.cross(up).normalized() if absf(ship.basis.y.dot(up)) < 0.9 else ship.basis.x, up), 40.0, 0.3)
		cam.switch(CameraRig.Mode.SHIP, 0.0)
		cut()
		dead = false
		toast.emit("info", "Hull lost", "Rebuilt from backup at the landing pad"))

func _finale() -> void:
	locked = 60.0
	Sfx.play("gate_cross")
	state.finished = true
	story.notify("gate_fly")
	fade.emit(1.0, 1.2, Color.WHITE)
	save_now()
	ended.emit()

## Back from the other side.
func return_from_gate() -> void:
	if site and site.gate:
		var g := site.gate.global_transform
		var out := g.basis.z.normalized()
		ship.place_flying(g * Gate.CENTER + out * 70.0, Basis.looking_at(out, world.up_at(ship.position)), 60.0, 0.35)
	locked = 0.8
	cam.switch(CameraRig.Mode.SHIP, 0.0)
	cut()
	fade.emit(0.0, 2.5, Color.WHITE)
	save_soon()

func _fade_then(seconds: float, f: Callable) -> void:
	fade.emit(1.0, seconds, Color.BLACK)
	_fade_done = f
	_fade_t = seconds + 0.35

func _fading(dt: float) -> void:
	if _fade_t > 0.0:
		_fade_t -= dt
		if _fade_t <= 0.0:
			_fade_done.call()
			locked = 0.6
			fade.emit(0.0, 1.0, Color.BLACK)

func _low_supplies() -> void:
	var low := on_foot and hero.oxygen < 0.2 and not hero.breathing
	if low and not _prev_low:
		toast.emit("warn", "Oxygen low", "Return to the ship")
		Sfx.play("warning")
	_prev_low = low

# ---------------------------------------------------------------- saving

func save_soon() -> void:
	if _save_in < 0.0:
		_save_in = 1.5

func _saving(dt: float) -> void:
	_autosave -= dt
	if _autosave <= 0.0:
		_autosave = 60.0
		save_soon()
	if _save_in >= 0.0:
		_save_in -= dt
		if _save_in < 0.0:
			save_now()

func save_now() -> void:
	if not playing or dead:
		return
	state.body = world.ref.id
	# in the middle of a landing or a take-off, the place on the ground counts, and only if the ship can stand there
	var at := ship.rest()
	if at and not at.good() and ship.phase != Ship.Phase.LANDED:
		at = null
	var axes := at.basis() if at else ship.basis
	var ax := PackedFloat64Array()
	for c: Vector3 in [axes.x, axes.y, axes.z]:
		ax.append_array(D3.xform(world.frame, D3.from3(c)))
	state.ship = {"bp": Array(world.to_body(at.ground if at else ship.position)), "axes": Array(ax), "landed": at != null}
	if at and at.orbital:
		state.ship["berth"] = at.berth
		if station is Aurora and (station as Aurora).inbound_seconds > 0.0:
			state.ship["rescue_left"] = (station as Aurora).inbound_seconds
	if OrbitalDock.is_route(course) and (not at or at.berth != course):
		state.ship["orbital_route"] = course
	state.foot = {"bp": Array(world.to_body(hero.position))}
	state.on_foot = on_foot
	state.sol_time = world.sol.time
	state.spins = {}
	for id: String in world.sol.order:
		if world.sol.get_body(id).spin_rate != 0.0:
			state.spins[id] = world.sol.get_body(id).spin0
	state.write()

# ---------------------------------------------------------------- for the interface

class Mark:
	var pos: Vector3
	var text := ""
	var dist := 0.0
	var space := false             ## distances between worlds use the solar system scale
	var kind := ""                     ## goal, ship, item, thing, node, body, ring, offer
	var color := Color.WHITE
	var key := ""                      ## the same in every picture; without one it never stands at the edge

func markers() -> Array[Mark]:
	var out: Array[Mark] = []
	if not playing:
		return out
	var me := player_position()
	# While racing, steer to the next ring. The plotted course is still there on exit.
	if run and run.timed and run.running and run.current() != Vector3.INF:
		out.append(_mark(run.current(), "ring", "", Color(1.0, 0.55, 0.16), me))
		return out
	var goal := destination()
	if goal != Vector3.INF:
		out.append(_mark(goal, "goal", "", Color(1.0, 0.55, 0.16), me))
		_lift_over_horizon(out[-1], me)
	if on_foot:
		if ship.position.distance_to(me) > 14.0:
			out.append(_mark(ship.position + world.up_at(ship.position) * 3.2, "ship", "HORIZON", Color(0.85, 0.93, 1.0), me))
	elif run and run.timed and ship.phase == Ship.Phase.FLY and run.current().distance_to(me) < 1500.0:
		out.append(_mark(run.current(), "offer", "Survey run", Look.CYAN, me))
	if site and site.relay and site.relay.waystone and site.relay.state == Relay.State.ASLEEP and me.distance_to(site.point("relay")) < 1200.0 and ship.phase != Ship.Phase.DRIVE:
		out.append(_mark(site.point("relay") + world.up_at(site.point("relay")) * 6.0, "offer", "Waystone", Look.CYAN, me))
		out[-1].key = "waystone"
	if site and site.relay and site.relay.state == Relay.State.RUNNING:
		for n in site.relay.nodes:
			out.append(_mark(n.global_position, "node", "", Color(0.4, 0.9, 1.0), me))
			out[-1].key = "node%d" % n.get_instance_id()
	else:                                  # against the clock, ore can wait
		var wanted: String = story.current().get("tag", "") if goal != Vector3.INF and not tracked else ""
		for t: Site.Thing in scanner.revealed:
			var p := site.transform * t.pos if site else Vector3.INF
			if p == Vector3.INF or (goal != Vector3.INF and p.distance_to(goal) < 4.0) or (wanted != "" and t.tag == wanted):
				continue
			if not state.codex.has(t.codex) and t.codex in site.data.get("expedition", {}).get("sites", []):
				out.append(_mark(p, "offer", "Signal", Look.CYAN, me))
				out[-1].key = t.codex
			elif t.item != "":
				out.append(_mark(p, "item", Db.item(t.item)["symbol"], Db.item_color(t.item), me))
			else:
				out.append(_mark(p, "thing", "" if state.codex.has(t.codex) else "?", Color(0.55, 0.9, 1.0), me))
	if not on_foot and station and course != station.route and ship.phase == Ship.Phase.FLY and me.distance_to(station.position) < 5500.0:
		out.append(_mark(station.position, "offer", course_name(station.route), Look.CYAN, me))
	if not on_foot and course != "" and not (course == world.ref.id and goal != Vector3.INF):
		if not can_dock() or station.route != course or cam.forward().dot(me.direction_to(station.position)) < 0.94:
			out.append(course_mark(course))
	return out

## Something on the other side of a world: its mark stands on the horizon, where the way there begins.
func _lift_over_horizon(m: Mark, me: Vector3) -> void:
	if world.field == null:
		return
	# A deep basin can be hundreds of metres below the reference sphere.
	# Only lift a chord that dips below both ends as well as the sphere.
	var floor_alt := minf(0.0, minf(world.altitude(me), world.altitude(m.pos)))
	if world.altitude((m.pos + me) * 0.5) >= floor_alt - 60.0:
		return
	var up := world.up_at(me)
	var way := m.pos - me
	way = (way - up * way.dot(up)).normalized()
	var r := world.ref.radius
	var h := maxf(world.altitude(me) - world.ground_height(me), 0.0)
	m.dist = maxf(m.dist, r * up.angle_to(world.up_at(m.pos)))
	m.pos = me + (way - up * tan(acos(r / (r + h)))) * 5000.0

## The drive leads to a world, or to the pad if that world is this one.
func to_pad(id: String) -> bool:
	return id == world.ref.id and site != null

func course_name(id: String) -> String:
	if OrbitalDock.is_route(id):
		return OrbitalDock.title(id)
	return site.data["name"] if to_pad(id) else Db.codex(id)["name"]

func course_mark(id: String) -> Mark:
	if OrbitalDock.is_route(id):
		if station and station.route == id:
			var at := station.position if can_dock() else station.to_global(OrbitalDock.approach(world.ref))
			var mark := _mark(at, "body", course_name(id), Look.CYAN, player_position())
			mark.key = id
			_lift_over_horizon(mark, player_position())
			return mark
		var remote := body_mark(OrbitalDock.body(id))
		remote.text = course_name(id)
		remote.key = id
		return remote
	var m := body_mark(id)
	if to_pad(id):
		m.pos = site.point("pad")
		m.space = false
		m.dist = m.pos.distance_to(player_position())
		m.text = course_name(id)
		_lift_over_horizon(m, cam.position)
	return m

func _mark(p: Vector3, kind: String, text: String, c: Color, me: Vector3) -> Mark:
	var m := Mark.new()
	m.pos = p
	m.kind = kind
	m.text = text
	m.color = c
	m.dist = p.distance_to(me)
	m.key = "" if kind in ["item", "thing"] else kind
	return m

func body_mark(id: String) -> Mark:
	var b := world.sol.get_body(id)
	var o := world.body_offset(b, cam.position)
	var d := D3.length(o)
	var m := Mark.new()
	m.kind = "body"
	m.space = true
	m.key = "body " + id
	m.text = Db.codex(id).get("name", b.name)
	m.color = Color(1.0, 0.55, 0.16)
	m.dist = maxf(d - b.radius, 0.0)
	m.pos = cam.position + Vector3(o[0] / d, o[1] / d, o[2] / d) * 5000.0
	return m
