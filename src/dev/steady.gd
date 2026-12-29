extends RefCounted
## Watches the game being played for what no single picture shows: a camera that leaps, sunlight that
## flares up or goes out at once, a burner that stutters or leaps, buttons and marks that blink. Call look()
## after every step of the game.
## However fast the camera moves, it is fine as long as it moves on: a leap is one step much bigger than
## the one before and the one after.

const LEAP := [36.0, 90.0, 60.0]       ## metres, degrees, degrees of zoom a second that a step may stand out by
const FLARE := [3.0, 3.0, 3.0, 6.0]    ## the same for sunlight, of which there is 1 to 2 by day, and for the engines' fire
const BLINK := 0.12                    ## being there, or gone, for less than this is a blink; two in a row are a fault

var game: Game
var hud: Hud
var faults: Array[String] = []
var looked := Vector2.ZERO             ## how far the player turned the view this time; to be set before look()
var most := [0.0, 0.0, 0.0]            ## the biggest step since reset(): metres, degrees, degrees of zoom
var burns := 0                         ## how often boost or jetpack went on or off since then
var _was := [Transform3D.IDENTITY, Vector3.ZERO, Vector3.ZERO, 0.0]     # camera, player, ship and zoom before
var _sun := [0.0, 0.0, 0.0, 0.0]       # the light before: the lamp, what reaches ship and astronaut, and the fire
var _dims: Array = []                  # its last three steps
var _known := false
var _steps: Array = []                 # the last two steps of the camera
var _where := ""
var _pressed := [false, false, 0.0]    # boost and jump as the player holds them, and since when
var _burning := false
var _there := {}                       # what is shown, and since when
var _gone := {}                        # what was shown, and until when
var _blinked := {}                     # what has blinked, and when
var _t := 0.0

func _init(g: Game, h: Hud = null) -> void:
	game = g
	hud = h
	game.world.rebased.connect(func(xf: Transform3D) -> void:
		_was[0] = xf * (_was[0] as Transform3D)
		_was[1] = xf * (_was[1] as Vector3)
		_was[2] = xf * (_was[2] as Vector3))

func reset() -> void:
	most = [0.0, 0.0, 0.0]
	burns = 0

## The next picture has nothing to do with the last one.
func forget() -> void:
	_known = false
	_steps.clear()
	_dims.clear()
	_there.clear()
	_gone.clear()

func look(dt: float, where := "") -> void:
	_t += dt
	var now := [game.cam.transform, game.hero.position, game.ship.position, game.cam.fov]
	var lamp := game.world.sun_light
	var sun := [lamp.light_energy * float(lamp.visible), game.ship._lit, game.hero._lit, game.ship.flame]
	var c := game.controls
	if c.boost != _pressed[0] or c.jump != _pressed[1]:
		_pressed = [c.boost, c.jump, _t]
	if hud and hud._fade.color.a > 0.9:
		forget()
	elif _known:
		var by: Vector3 = (now[0] as Transform3D).origin - (_was[0] as Transform3D).origin
		var step := [minf(by.length(), minf(by.distance_to(now[1] - _was[1]), by.distance_to(now[2] - _was[2]))),
			rad_to_deg((now[0] as Transform3D).basis.get_rotation_quaternion().angle_to((_was[0] as Transform3D).basis.get_rotation_quaternion())),
			absf(now[3] - _was[3])]
		for k in 3:
			most[k] = maxf(most[k], step[k])
		if looked.length() > 0.02:             # the player turns the view, not the camera
			_steps.clear()
			looked = Vector2.ZERO
		_steps.append(step)
		if _steps.size() > 3:
			_steps.pop_front()
		if _steps.size() == 3:
			for k in 3:
				if _steps[1][k] > maxf(_steps[0][k], _steps[2][k]) * 1.5 + LEAP[k] * dt:
					faults.append("%s: the camera leaps %.2f m, %.1f degrees, zoom %.1f (%s, before %.2f m, after %.2f m)" % [_where, _steps[1][0], _steps[1][1], _steps[1][2], "on foot" if game.on_foot else Ship.Phase.keys()[game.ship.phase], _steps[0][0], _steps[2][0]])
					break
		_dims.append([absf(sun[0] - _sun[0]), absf(sun[1] - _sun[1]), absf(sun[2] - _sun[2]), absf(sun[3] - _sun[3])])
		if _dims.size() > 3:
			_dims.pop_front()
		if _dims.size() == 3:
			for k in 4:
				if _dims[1][k] > maxf(_dims[0][k], _dims[2][k]) * 1.5 + FLARE[k] * dt:
					faults.append("%s: %s leaps by %.2f to %.2f" % [_where, ["the sunlight on the land", "the sunlight on the ship", "the sunlight on the astronaut", "the engines' fire"][k], _dims[1][k], _sun[k]])
		_blinks(where)
	else:
		_known = true
		_there.clear()
		_gone.clear()
		_blinks(where)
	_was = now
	_sun = sun
	_where = where
	var burning := game.ship.boost or game.hero.jetting
	burns += int(burning != _burning)
	_burning = burning

func _blinks(where: String) -> void:
	var seen := {}
	if game.playing:
		if _t - _pressed[2] > BLINK * 2.0:         # what the player switches on and off is no fault
			if game.ship.boost:
				seen["the boost"] = true
			if game.hero.jetting:
				seen["the jetpack"] = true
		else:
			_there.erase("the boost")
			_there.erase("the jetpack")
		for m in game.markers():
			seen["the mark %s %s" % [m.kind, m.text]] = true
		if hud:
			for id: String in hud.touch.pads:
				if hud.touch.pads[id].shown:
					seen["the button %s" % id] = true
	for what: String in seen:
		if not _there.has(what):
			_there[what] = _t
			if _gone.has(what) and _t - _gone[what] < BLINK:
				_blink(what, where)
	for what: String in _there.keys():
		if not seen.has(what):
			if _t - _there[what] < BLINK:
				_blink(what, where)
			_there.erase(what)
			_gone[what] = _t

func _blink(what: String, where: String) -> void:
	if _t - _blinked.get(what, -INF) < 2.0:
		faults.append("%s: %s blinks" % [where, what])
	_blinked[what] = _t
