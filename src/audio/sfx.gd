class_name Sfx
extends Node
## All sound goes through here. One-shots, loops that follow the game, footsteps and music.

const DIR := "res://assets/audio/"
static var me: Sfx
static var hushed := false

var _pool: Array[AudioStreamPlayer] = []
var _loops: Dictionary = {}            ## name -> {player, level, goal, pitch}
var _music: Array[AudioStreamPlayer] = []
var _track := ""
var _streams: Dictionary = {}
var _m := 0
var _next := 0

func _init() -> void:
	me = self
	name = "Sfx"
	process_mode = Node.PROCESS_MODE_ALWAYS

func _ready() -> void:
	for b: String in ["Music", "Fx"]:
		if AudioServer.get_bus_index(b) < 0:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, b)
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

func _process(dt: float) -> void:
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
		p.volume_db = linear_to_db(maxf(l["v"], 0.0001))
		p.pitch_scale = clampf(lerpf(p.pitch_scale, l["pitch"], 1.0 - exp(-dt * 6.0)), 0.1, 4.0)
	for i in 2:
		var goal := (-7.0 if hushed else 0.0) if i == _m and _track != "" else -60.0
		_music[i].volume_db = move_toward(_music[i].volume_db, goal, dt * (18.0 if goal < -1.0 else 24.0))
		if _music[i].volume_db <= -59.0 and _music[i].playing and i != _m:
			_music[i].stop()

static func music(n: String) -> void:
	if me and n != me._track:
		me._track = n
		var s := me._stream("music_" + n) if n != "" else null
		if s == null:
			return
		if s is AudioStreamOggVorbis:
			(s as AudioStreamOggVorbis).loop = true
		me._m = 1 - me._m
		var p := me._music[me._m]
		p.stream = s
		p.volume_db = -40.0
		p.play()

static func step(body: String, k: float) -> void:
	var n := {"earth": "step_grass", "europa": "step_ice", "pluto": "step_ice", "titan": "step_wet"}.get(body, "step_dust") as String
	play(n, linear_to_db(clampf(0.25 + k * 0.6, 0.1, 1.0)), randf_range(0.88, 1.12))

## Hushes the world while a menu is open.
static func quiet(on: bool) -> void:
	hushed = on

## Loops that follow the state of the game: engines, wind, breath, the world outside.
static func ambience(g: Game, _dt: float) -> void:
	if me == null:
		return
	var inside := not g.on_foot
	var w := g.world
	var air := w.air.density(maxf(w.camera_alt, 0.0)) if w.air else 0.0
	air = clampf(air, 0.0, 1.0)
	var e := g.ship.engine_level
	var near := 1.0 if inside or not g.playing else clampf(1.0 - g.hero.position.distance_to(g.ship.position) / 160.0, 0.0, 1.0) * (0.25 + 0.75 * air)
	loop("engine_low", clampf(e * 0.8, 0.0, 1.0) * near * 0.9 if e > 0.02 else 0.0, 0.7 + e * 0.35)
	loop("engine_high", clampf(e - 0.4, 0.0, 1.0) * near * 0.55, 0.75 + e * 0.35)
	var driving := g.ship.phase == Ship.Phase.DRIVE
	loop("drive", 0.8 if driving and inside else 0.0, clampf(0.7 + log(maxf(g.ship.speed, 10.0)) * 0.035, 0.7, 1.5))
	loop("cabin", 0.30 if inside and g.playing else 0.0)
	var rush := clampf(g.ship.speed / 420.0, 0.0, 1.3) * air if inside else clampf(g.hero.vel.length() / 26.0, 0.0, 0.6) * air
	loop("rush", rush * 0.6, 0.8 + rush * 0.4)
	loop("jet", 0.75 if g.on_foot and g.hero.jetting else 0.0, 1.0)
	loop("breath", 0.32 if g.on_foot and g.playing and w.ref.id != "earth" else 0.0, 1.15 if g.hero.oxygen < 0.2 else 1.0)
	var low := clampf(1.0 - w.camera_alt / 1500.0, 0.0, 1.0)
	loop("wind_earth", 0.5 * low if w.ref.id == "earth" else 0.0)
	loop("wind_thin", 0.42 * low if w.ref.id == "mars" else 0.0)
	loop("wind_deep", 0.5 * low if w.ref.id == "titan" else 0.0)
	loop("rumble", 0.35 * low if w.ref.id == "io" else 0.0)
	loop("hum_ice", 0.20 * low if w.ref.id in ["europa", "pluto"] else 0.0)
	var relay := 0.0
	if g.on_foot and g.site and g.site.relay:
		relay = clampf(1.0 - g.hero.position.distance_to(g.site.point("relay")) / 45.0, 0.0, 1.0) * (0.35 + 0.5 * g.site.relay._lamp)
	if g.site and g.site.gate and w.ref.id == "pluto":
		relay = maxf(relay, clampf(1.0 - g.player_position().distance_to(g.site.point("gate")) / 160.0, 0.0, 1.0) * (0.3 + 0.7 * g.site.gate.open))
	loop("relay_hum", relay)
