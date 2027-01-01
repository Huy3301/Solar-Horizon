class_name Scanner
extends RefCounted
## A pulse that lights up the neighbourhood, then a closer look at the most interesting thing.

signal result(codex: String, tag: String, item: String, fresh: bool)
signal nothing

const ANALYSE := 1.25
const CLOSE := 24.0

var game: Game
var radius := -1.0
var origin := Vector3.ZERO
var reach := 140.0
var busy := false
var progress := 0.0
var label := ""
var target: Site.Thing
var target_body := ""
var revealed: Dictionary = {}          ## Site.Thing -> seconds left
var _cool := 0.0

func start() -> bool:
	if busy or _cool > 0.0:
		return false
	_cool = 1.6
	origin = game.player_position()
	reach = float(game.state.tier_data("scanner")["range"])
	radius = 0.0
	target = null
	target_body = ""
	if game.on_foot:
		target = _best_thing()
	else:
		target_body = _best_body()
	busy = target != null or target_body != ""
	progress = 0.0
	if target:
		label = Db.codex(target.codex).get("name", "")
	elif target_body != "":
		label = Db.codex(target_body).get("name", "")
	else:
		nothing.emit()
	return true

func on_rebased(xf: Transform3D) -> void:
	origin = xf * origin

func tick(dt: float) -> void:
	_cool -= dt
	if radius >= 0.0:
		var before := radius
		radius += dt * (70.0 + radius * 1.1)
		if game.site:
			for t in game.site.things:
				if t.node is Deposit and not (t.node as Deposit).alive():
					continue
				var d := (game.site.transform * t.pos).distance_to(origin)
				if d >= before - 0.01 and d < radius and d < reach:
					revealed[t] = 40.0
					if game.on_foot and not game.state.codex.has(t.codex) and t.codex in game.site.data.get("expedition", {}).get("sites", []):
						Sfx.play("return_ping", -3.0, 1.3 - 0.6 * d / reach)
		if radius > maxf(reach, 200.0):
			radius = -1.0
	var gone: Array = []
	for t: Site.Thing in revealed:
		revealed[t] -= dt
		if revealed[t] <= 0.0 or not is_instance_valid(t.node) or (t.node is Deposit and not (t.node as Deposit).alive()):
			gone.append(t)
	for t: Site.Thing in gone:
		revealed.erase(t)
	if busy and target and target.node is Deposit and not (target.node as Deposit).alive():
		busy = false
		target = null
	if busy:
		progress += dt / ANALYSE
		if progress >= 1.0:
			busy = false
			var id := target.codex if target else target_body
			var fresh := game.state.learn(id)
			result.emit(id, target.tag if target else "", target.item if target else "", fresh)
	RenderingServer.global_shader_parameter_set("sh_scan", Vector4(origin.x, origin.y, origin.z, radius))

func clear() -> void:
	revealed.clear()
	busy = false
	radius = -1.0

## Signed distance to analysis range. Use the same boundary in the HUD and the scan.
func distance_to_range(thing: Site.Thing, from: Vector3) -> float:
	var point := game.site.transform * thing.pos
	return from.distance_to(point) - thing.radius - CLOSE

func _best_thing() -> Site.Thing:
	if game.site == null:
		return null
	var best: Site.Thing = null
	var score := INF
	var want := game.story.current()
	var goal := game.destination()
	var fwd := game.cam.forward()
	for t: Site.Thing in game.site.things + _around():
		if t.node is Deposit and not (t.node as Deposit).alive():
			continue
		var point := game.site.transform * t.pos
		var to := point - origin
		var left := distance_to_range(t, origin)
		if left > 0.0:
			continue
		if t == game.signal_target or (t.node is Deposit and point == goal):
			return t
		var s := maxf(left + CLOSE, 0.0) * (1.6 - 0.6 * fwd.dot(to.normalized()))
		if not game.state.codex.has(t.codex):
			s -= 14.0
		if want.get("kind", "") == "scan" and (want["codex"] == t.codex):
			s -= 40.0
		if s < score:
			score = s
			best = t
	return best

## What does not belong to the site but can be scanned all the same: the ship, and the nearest tree.
func _around() -> Array[Site.Thing]:
	var out: Array[Site.Thing] = []
	var up := game.world.up_at(origin)
	var tree := game.scatter.nearest_tree(origin, 30.0)
	for x: Array in [["horizon", game.ship.position + up * 2.0, 6.0, game.ship], ["gumtree", tree, 2.5, game.scatter]]:
		if x[1] == Vector3.INF:
			continue
		var t := Site.Thing.new()
		t.codex = x[0]
		t.pos = game.site.transform.affine_inverse() * (x[1] as Vector3)
		t.radius = x[2]
		t.node = x[3]
		out.append(t)
	return out

## A world in front of the ship that is not in the codex yet.
func unknown_ahead() -> bool:
	origin = game.player_position() if radius < 0.0 else origin
	var id := _best_body()
	return id != "" and not game.state.codex.has(id)

func _best_body() -> String:
	var best := ""
	var score := 0.5
	var fwd := game.cam.forward()
	for id in game.world.sol.order:
		var b := game.world.sol.get_body(id)
		var o := game.world.body_offset(b, origin)
		var d := D3.length(o)
		var lim := 5000.0 if id == "sun" else 22.0
		if d > b.radius * lim:
			continue
		var ang := fwd.angle_to(Vector3(o[0] / d, o[1] / d, o[2] / d)) - asin(minf(b.radius / d, 1.0))
		var s := ang - (0.25 if not game.state.codex.has(id) else 0.0)
		if s < score:
			score = s
			best = id
	if best == "" and game.world.camera_alt < game.world.ref.radius * 0.3:
		best = game.world.ref.id
	return best
