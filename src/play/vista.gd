class_name Vista
extends RefCounted
## The first steps on a new world. If another world stands low in its sky, large and in the light, the view rests on that
## for a few seconds, and then turns to where the way goes on. The radio waits, the interface steps back. Nobody has to
## sit through it: the first touch ends it, and from there on the player looks around as always.

const REST := 4.4                          ## seconds it stays with the other world
const TURN := 1.9                          ## and so long it takes to turn to the goal
const SMALL := 0.030                       ## radius in radians: anything smaller is a dot to look for, not a sight
const HIGH := 0.80                         ## higher up than this it does not fit into one picture with the ground
const BESIDE := 0.23                       ## the astronaut stands on one side of the picture, the other world on the other
const PAN := 0.05                          ## the view moves a little all the while

var game: Game
var left := 0.0                            ## seconds to go; 0 when there is nothing to see
var globe: Celestial.Globe

func on() -> bool:
	return left > 0.0

## The world that is worth a look from p, or null.
func sight(p: Vector3) -> Celestial.Globe:
	var w := game.world
	var up := w.up_at(p)
	var best: Celestial.Globe = null
	for id: String in w.sky.globes:
		var g: Celestial.Globe = w.sky.globes[id]
		if g.body == w.ref or g.ang < SMALL or (best and g.ang < best.ang):
			continue
		var h := asin(clampf(g.dir.dot(up), -1.0, 1.0))
		if h > HIGH or h + g.ang * 0.6 < _ridge(p, g.dir) or 0.5 - 0.5 * g.dir.dot(w.sun_dir) < 0.12:
			continue
		best = g
	return best

## How high the land stands that way, in radians.
func _ridge(p: Vector3, dir: Vector3) -> float:
	var w := game.world
	if w.field == null:
		return -PI
	var up := w.up_at(p)
	var flat := (dir - up * dir.dot(up)).normalized()
	var eye := w.altitude(w.surface_point(p)) + 1.2
	var out := -0.2
	for i in range(1, 26):
		var far := 6.0 * i * i
		out = maxf(out, atan2(w.surface_height(p + flat * far) - far * far * 0.5 / w.ref.radius - eye, far))
	return out

func begin() -> bool:
	globe = sight(game.hero.position)
	left = REST + TURN if globe else 0.0
	return on()

func end() -> void:
	left = 0.0
	globe = null

## Where to look now.
func aim() -> Vector3:
	var up := game.world.up_at(game.hero.position)
	var flat := (globe.dir - up * globe.dir.dot(up)).normalized()
	var h := asin(clampf(globe.dir.dot(up), -1.0, 1.0))
	var past := clampf((REST + TURN - left) / REST, 0.0, 1.0)
	var turn := BESIDE * signf(game.cam.over()) + PAN * (0.5 - past)
	var there := (flat.rotated(up, turn) + up * tan(clampf(h * 0.55 + 0.01, 0.0, 0.40))).normalized()
	var k := smoothstep(TURN, 0.0, left)
	var goal := game.story.marker()
	if k <= 0.0 or goal == Vector3.INF:
		return there
	var on_ := game.level(goal - game.hero.position, -0.07)
	return there.slerp(on_, k) if there.angle_to(on_) < 3.0 else there.rotated(up, there.signed_angle_to(on_, up) * k)

func tick(dt: float) -> void:
	if left <= 0.0:
		return
	if not game.on_foot or not game.playing or game.dead or game.controls.busy():
		end()
		return
	left = maxf(left - dt, 0.0)
	game.cam.aim = aim()
	if left <= 0.0:
		end()
