class_name Sfx
extends Node
## All sound goes through here. One-shots, loops that follow the game, footsteps and music.

const DIR := "res://assets/audio/"
static var me: Sfx
static var hushed := false

## The Signal: five notes, in semitones above the first. The relay lights play it as you catch them.
const MOTIF := [0, 7, 14, 11, 16]
## Music plays for a while, then leaves you alone with the wind.
const PLAY := 150.0
const REST := 75.0
const TRACKS := {"earth": "earth", "moon": "ice", "mars": "dust", "io": "dust", "europa": "ice", "titan": "dust", "pluto": "ice",
	"mercury": "ice", "venus": "dust", "ganymede": "ice", "callisto": "ice", "enceladus": "ice", "triton": "ice", "charon": "ice",
	"jupiter": "clouds", "saturn": "clouds", "uranus": "clouds", "neptune": "clouds"}
## What one hears of a world near its ground: loop -> level.
const WEATHER := {
	"earth": {"wind_earth": 0.5}, "mars": {"wind_thin": 0.42}, "titan": {"wind_deep": 0.5}, "io": {"rumble": 0.35},
	"venus": {"wind_deep": 0.45, "rumble": 0.10}, "triton": {"wind_thin": 0.16, "hum_ice": 0.10},
	"europa": {"hum_ice": 0.20}, "pluto": {"hum_ice": 0.20}, "charon": {"hum_ice": 0.15}, "callisto": {"hum_ice": 0.12},
	"ganymede": {"hum_ice": 0.16}, "enceladus": {"hum_ice": 0.20, "rumble": 0.12},
	"jupiter": {"wind_high": 0.55, "rumble": 0.14}, "saturn": {"wind_high": 0.48}, "uranus": {"wind_high": 0.40}, "neptune": {"wind_high": 0.62}}
const WINDS := ["wind_earth", "wind_thin", "wind_deep", "wind_high", "rumble", "hum_ice"]
const STEPS := {"earth": "step_grass", "titan": "step_wet", "europa": "step_ice", "pluto": "step_ice", "ganymede": "step_ice", "enceladus": "step_ice", "triton": "step_ice", "charon": "step_ice"}

var _pool: Array[AudioStreamPlayer] = []
var _loops: Dictionary = {}            ## name -> {player, level, goal, pitch}
var _music: Array[AudioStreamPlayer] = []
var _track := ""
var _streams: Dictionary = {}
var _m := 0
var _since := 0.0
var _next := 0
var _last_step := {}                  ## last recording used on each surface
var _boot_rng := RandomNumberGenerator.new()

func _init() -> void:
	me = self
	name = "Sfx"
	process_mode = Node.PROCESS_MODE_ALWAYS

func _ready() -> void:
	for b: String in ["Music", "Fx"]:
		if AudioServer.get_bus_index(b) < 0:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, b)
	if AudioServer.get_bus_effect_count(0) == 0:          # engines, wind, music and a crash at once must not crackle
		var limit := AudioEffectHardLimiter.new()
		limit.ceiling_db = -0.5
		AudioServer.add_bus_effect(0, limit)
	for i in 12:
		var p := AudioStreamPlayer.new()
		p.bus = "Fx"
		add_child(p)
		_pool.append(p)
	for i in 2:
		var p := AudioStreamPlayer.new()
		p.bus = "Music"
		p.volume_db = -80.0
		add_child(p)
		_music.append(p)
	volumes()

static func volumes() -> void:
	var m := AudioServer.get_bus_index("Music")
	var f := AudioServer.get_bus_index("Fx")
	if m >= 0:
		AudioServer.set_bus_volume_db(m, linear_to_db(maxf(Settings.music, 0.0001)))
	if f >= 0:
		AudioServer.set_bus_volume_db(f, linear_to_db(maxf(Settings.sfx, 0.0001)))

func _stream(n: String) -> AudioStream:
	if not _streams.has(n):
		var p := DIR + n + ".ogg"
		_streams[n] = load(p) if ResourceLoader.exists(p) else null
	return _streams[n]

static func play(n: String, db := 0.0, pitch := 1.0) -> void:
	if me:
		me._play(n, db, pitch)

func _play(n: String, db: float, pitch: float) -> void:
	var s := _stream(n)
	if s == null:
		return
	var p: AudioStreamPlayer = null
	for i in _pool.size():
		var q := _pool[(_next + i) % _pool.size()]
		if not q.playing:
			p = q
			break
	if p == null:
		p = _pool[_next]
	_next = (_pool.find(p) + 1) % _pool.size()
	p.stream = s
	p.volume_db = db
	p.pitch_scale = pitch
	p.play()

## Sets how loud a looping sound should be (0..1); it fades there by itself.
static func loop(n: String, level: float, pitch := 1.0) -> void:
	if me:
		me._loop(n, level, pitch)

func _loop(n: String, level: float, pitch: float) -> void:
	if not _loops.has(n):
		if level <= 0.0:
			return
		var s := _stream(n)
		if s == null:
			return
		if s is AudioStreamOggVorbis:
			(s as AudioStreamOggVorbis).loop = true
		var p := AudioStreamPlayer.new()
		p.bus = "Fx"
		p.stream = s
		p.volume_db = -80.0
		add_child(p)
		_loops[n] = {"p": p, "v": 0.0, "goal": level, "pitch": pitch}
	_loops[n]["goal"] = level
	_loops[n]["pitch"] = pitch

func _resting() -> bool:
	return _track not in ["title", "relay", "ending"] and fmod(_since, PLAY + REST) > PLAY

## Godot 4.7.2 replaces the playback's bus data on each write, even at the same
## volume. Keep the mixer out of that swap. Loading, starting and stopping stay outside.
static func _level(p: AudioStreamPlayer, db: float) -> void:
	if is_equal_approx(p.volume_db, db):
		return
	AudioServer.lock()
	p.volume_db = db
	AudioServer.unlock()

func _process(dt: float) -> void:
	_since += dt
	for n: String in _loops:
		var l: Dictionary = _loops[n]
		var goal_v: float = 0.0 if hushed else l["goal"]
		l["v"] = lerpf(l["v"], goal_v, 1.0 - exp(-dt * 7.0))
		var p: AudioStreamPlayer = l["p"]
		if l["v"] < 0.004 and goal_v <= 0.0:
			if p.playing:
				p.stop()
			continue
		if not p.playing:
			p.play()
		_level(p, linear_to_db(maxf(l["v"], 0.0001)))
		p.pitch_scale = clampf(lerpf(p.pitch_scale, l["pitch"], 1.0 - exp(-dt * 6.0)), 0.1, 4.0)
	for i in 2:
		var goal := (-7.0 if hushed else 0.0) if i == _m and _track != "" else -60.0
		if _resting() and goal > -30.0:
			goal = -58.0
		var v := db_to_linear(_music[i].volume_db)
		var g := db_to_linear(goal)
		_level(_music[i], linear_to_db(maxf(move_toward(v, g, dt * (0.45 if g < v else 0.35)), 0.0001)))
		if _music[i].volume_db <= -56.0 and _music[i].playing and i != _m:
			_music[i].stop()

static func music(n: String) -> void:
	if me and n != me._track:
		me._track = n
		me._since = 0.0
		var s := me._stream("music_" + n) if n != "" else null
		if s == null:
			return
		if s is AudioStreamOggVorbis:
			(s as AudioStreamOggVorbis).loop = true
		me._m = 1 - me._m
		var p := me._music[me._m]
		p.stream = s
		p.volume_db = -50.0
		p.play()

static func ground_sound(body: String, surface: Astronaut.Surface) -> String:
	match surface:
		Astronaut.Surface.METAL:
			return "step_metal"
		Astronaut.Surface.WATER:
			return "step_wet"
		Astronaut.Surface.ROCK:
			return "step_ice" if STEPS.get(body) == "step_ice" else "step_dust"
	return STEPS.get(body, "step_dust")

func _boot_take(surface: String) -> int:
	var last: int = _last_step.get(surface, -1)
	var take := _boot_rng.randi_range(0, 2) if last < 0 else (last + _boot_rng.randi_range(1, 2)) % 3
	_last_step[surface] = take
	return take

static func step(surface: String, force: float, db := 0.0) -> void:
	if not me:
		return
	var weight := clampf(force, 0.0, 1.0)
	var pitch := lerpf(1.04, 0.94, weight) + me._boot_rng.randf_range(-0.035, 0.035)
	play(surface + str(me._boot_take(surface)), linear_to_db(0.25 + weight * 0.6) + db, pitch)

## Hushes the world while a menu is open.
static func quiet(on: bool) -> void:
	hushed = on

## The game ends.
static func stop() -> void:
	if me:
		me.set_process(false)
		for p: AudioStreamPlayer in me.get_children():
			p.stop()

## Loops that follow the state of the game: engines, wind, breath, the world outside.
static func ambience(g: Game, _dt: float) -> void:
	if me == null:
		return
	if g.playing and me._track != "ending":
		music(_pick(g))
	var inside := not g.on_foot
	var w := g.world
	var air := w.air.density(maxf(w.camera_alt, 0.0)) if w.air else 0.0
	air = clampf(air, 0.0, 1.0)
	var e := g.ship.engine_level
	var seated := g.cam.in_cockpit
	var near := 1.0 if inside or not g.playing else clampf(1.0 - g.hero.position.distance_to(g.ship.position) / 160.0, 0.0, 1.0) * (0.25 + 0.75 * air)
	loop("engine_low", clampf(e * 0.8, 0.0, 1.0) * near * 0.9 if e > 0.02 else 0.0, 0.7 + e * 0.35)
	loop("engine_high", clampf(e - 0.4, 0.0, 1.0) * near * (0.27 if seated else 0.55), 0.75 + e * 0.35)
	var driving := g.ship.phase == Ship.Phase.DRIVE
	var free := g.ship.free_warp()
	var surge := Warp.drive_intensity(g.ship.speed) if driving else free
	var drive_gain := lerpf(0.46, 0.9, surge) if driving else free * 0.75
	loop("drive", drive_gain if inside else 0.0, lerpf(0.86, 1.34, surge))
	loop("cabin", (0.68 if seated else 0.30) if inside and g.playing else 0.0, 1.0 + e * 0.055)
	var rush := clampf(g.ship.speed / 420.0, 0.0, 1.3) * air if inside else clampf(g.hero.vel.length() / 26.0, 0.0, 0.6) * air
	# At Drive speeds the canopy and hull carry some of the vibration into the cabin.
	if inside and (driving or free > 0.0):
		rush = maxf(rush, surge * (0.48 if seated else 0.8))
	loop("rush", rush * 0.6, 0.8 + rush * 0.4)
	var lift := g.on_foot and g.hero.jetting
	var climb := clampf(g.hero.vel.dot(g.hero.basis.y) / 7.0, -1.0, 1.0) if lift else 0.0
	loop("jet", 0.75 if lift else 0.0, 1.0 + climb * 0.12)
	var exertion := smoothstep(4.5, 11.0, g.hero.speed)
	loop("breath", (0.32 + 0.16 * exertion) if g.on_foot and g.playing and w.ref.id != "earth" else 0.0, 1.0 + 0.1 * exertion + (0.15 if g.hero.oxygen < 0.2 else 0.0))
	var height := w.camera_alt - w.camera_ground if w.ref.id == "mars" else w.camera_alt
	var low := clampf(1.0 - height / 1500.0, 0.0, 1.0)
	var here: Dictionary = WEATHER.get(w.ref.id, {})
	for n: String in WINDS:
		var gain := float(here.get(n, 0.0)) * (1.0 + w.gust * 0.45)
		if n == "rumble":
			gain += w.front.intensity * 0.34
		loop(n, gain * low * (0.46 if seated else 1.0), 1.0 + w.front.intensity * 0.18)
	loop("lift", g.ship.jets * 0.8 * near, 0.85 + g.ship.jets * 0.25)
	var relay := 0.0
	if g.on_foot and g.site and g.site.relay:
		relay = clampf(1.0 - g.hero.position.distance_to(g.site.point("relay")) / 45.0, 0.0, 1.0) * (0.35 + 0.5 * g.site.relay._lamp)
	if g.site and g.site.gate and w.ref.id == "pluto":
		relay = maxf(relay, clampf(1.0 - g.player_position().distance_to(g.site.point("gate")) / 160.0, 0.0, 1.0) * (0.3 + 0.7 * g.site.gate.open))
	loop("relay_hum", relay)

## One light caught: the next note of the Signal.
static func note(i: int) -> void:
	play("node", 0.0, pow(2.0, float(MOTIF[i % MOTIF.size()]) / 12.0))

static func _pick(g: Game) -> String:
	if g.site and g.site.relay and g.on_foot and g.site.relay.state == Relay.State.RUNNING:
		return "relay"
	if g.on_foot and g.signal_target:
		return "expedition"
	if g.world.camera_alt > g.world.ref.radius * 0.06 or not HeightField.exists(g.world.ref.id):
		return "space"
	return TRACKS.get(g.world.ref.id, "space")
