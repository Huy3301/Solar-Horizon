class_name Story
extends RefCounted
## Walks through data/story.json one step at a time.

signal step_started(step: Dictionary)
signal step_done(step: Dictionary)
signal say(who: String, text: String)
signal ending

var game: Game
var steps: Array = Db.steps()
var waiting := 0.0                     ## breathing space between steps
var moved := 0.0
var _lines: Array = []
var _line_wait := 0.0
var _started := false
var hush := false                      ## nobody begins to speak now

func current() -> Dictionary:
	return steps[game.state.step]

func kind() -> String:
	return current()["kind"]

func begin(resume := false) -> void:
	_started = true
	moved = 0.0
	var s := current()
	if not resume:
		game.state.step_progress = 0.0
	for l: Array in s.get("say", []):
		_lines.append(l + [s["id"]])
	step_started.emit(s)

## Nothing half said, nothing half begun.
func forget() -> void:
	_lines.clear()
	_line_wait = 0.0
	waiting = 0.0
	_started = false

func speaking() -> bool:
	return not _lines.is_empty() or _line_wait > 0.0

func skip_line() -> void:
	_line_wait = 0.0

func queue(lines: Array) -> void:
	_lines.append_array(lines)

func tick(dt: float) -> void:
	_line_wait = maxf(_line_wait - dt, 0.0)
	if _line_wait <= 0.0 and not _lines.is_empty() and not hush:
		var l: Array = _lines.pop_front()
		say.emit(l[0], l[1])
		_line_wait = 1.9 + str(l[1]).length() * 0.052
	if waiting > 0.0:
		waiting -= dt
		if waiting <= 0.0:
			begin()
		return
	if _started and _check(dt):
		complete()

func complete() -> void:
	var s := current()
	step_done.emit(s)
	# nobody wants to be told how to do what is done
	_lines = _lines.filter(func(l: Array) -> bool: return l.size() < 3 or l[2] != s["id"])
	for l: Array in s.get("after", []):
		_lines.append(l)
	if game.state.step < steps.size() - 1:
		game.state.step += 1
		game.state.step_progress = 0.0
	waiting = 1.2
	game.save_soon()

func jump_to(id: String) -> void:
	game.state.step = Db.step_index(id)
	_lines.clear()
	waiting = 0.0
	begin()

func _check(dt: float) -> bool:
	var s := current()
	var st := game.state
	match str(s["kind"]):
		"move":
			if game.on_foot:
				st.step_progress += game.hero.speed * dt
			return st.step_progress >= float(s["amount"])
		"mine":
			for k: String in s["need"]:
				if st.count(k) < int(s["need"][k]):
					return false
			return true
		"jet":
			if game.on_foot and not game.hero.grounded:
				st.step_progress = maxf(st.step_progress, game.world.altitude(game.hero.position) - game.world.ground_height(game.hero.position))
			return st.step_progress >= float(s["amount"]) and game.hero.grounded
		"board":
			return not game.on_foot
		"takeoff":
			return not game.on_foot and game.ship.phase != Ship.Phase.LANDED and game.ship.phase != Ship.Phase.TAKEOFF
		"travel":
			return game.world.ref.id == s["body"] and game.arrived_at == s["body"] and game.ship.phase != Ship.Phase.DRIVE
		"land":
			return game.world.ref.id == s["body"] and game.ship.phase == Ship.Phase.LANDED and game.near_site(420.0)
		"goto":
			return game.world.ref.id == s["body"] and game.site != null and game.on_foot and game.hero.position.distance_to(game.site.point(s["tag"])) < float(s["radius"])
		"relay":
			return str(s["body"]) in st.shards
		"craft":
			return st.tier(s["upgrade"]) >= int(s["tier"])
	return false

## Things that happen elsewhere: scans, rings, the gate.
func notify(event: String, a := "", b := "", c := "") -> void:
	if waiting > 0.0:
		return
	var s := current()
	match event:
		"scan":
			if s["kind"] == "scan" and (a == s["codex"]) and (not s.has("item") or c == s["item"]):
				complete()
		"rings", "gate_key", "gate_fly":
			if s["kind"] == event:
				complete()

## Where the objective marker belongs, in render space, or INF.
func marker() -> Vector3:
	return _place_of(current()) if waiting <= 0.0 else Vector3.INF

## The same for what comes after the landing.
func after_landing() -> Vector3:
	var i := game.state.step
	while i < steps.size() - 1 and steps[i]["kind"] in ["travel", "land"]:
		i += 1
	return _place_of(steps[i])

func _place_of(s: Dictionary) -> Vector3:
	var here := game.world.ref.id
	if s.has("body") and s["kind"] != "travel" and s["body"] != here:
		return Vector3.INF
	match str(s["kind"]):
		"scan":
			if s.has("item"):
				return _deposit(s["item"])
			return game.site.way_to(s["tag"], game.player_position()) if game.site else Vector3.INF
		"goto", "relay", "gate_key", "gate_fly":
			var tag: String = s.get("tag", "relay")
			if game.site == null:
				return Vector3.INF
			var up := game.world.up_at(game.site.point(tag))
			if s["kind"] == "relay" and game.site.relay and game.site.relay.state == Relay.State.RUNNING:
				return game.site.transform * game.site.relay.transform * game.site.relay.nearest(game.site.relay.global_transform.affine_inverse() * game.hero.chest())
			return game.site.point(tag) + up * (26.0 if s["kind"] == "gate_fly" else 3.0)
		"mine", "craft":
			for k in lacking(s):
				var p := _deposit(k)
				if p != Vector3.INF:
					return p
			if s["kind"] == "mine":
				return Vector3.INF
			return game.ship.position + game.world.up_at(game.ship.position) * 3.0 if game.on_foot else Vector3.INF
		"board":
			return game.ship.position + game.world.up_at(game.ship.position) * 3.0
		"land":
			return game.site.point("pad") if game.site else Vector3.INF
		"rings":
			return game.run.current() if game.run else Vector3.INF
	return Vector3.INF

## What a step still needs from the ground.
func lacking(s := current()) -> Array[String]:
	var need: Dictionary = {}
	if s["kind"] == "mine":
		need = s["need"]
	elif s["kind"] == "craft" and game.state.tier(s["upgrade"]) < int(s["tier"]):
		need = Db.upgrade(s["upgrade"])["tiers"][int(s["tier"])]["cost"]
	var out: Array[String] = []
	for k: String in need:
		if game.state.count(k) < int(need[k]):
			out.append(k)
	return out

## The world where the current step goes on, or "" if any will do.
func place() -> String:
	if current().has("body"):
		return current()["body"]
	var need := lacking()
	if need.is_empty():
		return ""
	# this one if something is left to do here, then where the story was last, then any other
	var ids: Array = [game.world.ref.id]
	for i in range(game.state.step, -1, -1):
		if steps[i].has("body"):
			ids.append(steps[i]["body"])
			break
	ids.append_array(Db.table("sites").keys())
	for id: String in ids:
		for q: Array in Db.site(id).get("deposits", []):
			if q[0] in need:
				return id
	return ""

func _deposit(item: String) -> Vector3:
	if game.site == null:
		return Vector3.INF
	var best := Vector3.INF
	var bd := INF
	var me := game.player_position()
	for d in game.site.deposits:
		if d.item == item and d.alive():
			var p := game.site.transform * d.position
			var l := p.distance_to(me)
			if l < bd:
				bd = l
				best = p
	return best + game.world.up_at(best) * 1.2 if best != Vector3.INF else best

## What the player can do for it right now. A hint that has been followed goes away. back: the story waits on another world.
func advice(back := false) -> String:
	var s := current()
	var hint: String = s["hint"]
	var phase := game.ship.phase
	var down := game.on_foot or phase == Ship.Phase.LANDED
	var flying := not game.on_foot and phase == Ship.Phase.FLY
	match "travel" if back else str(s["kind"]):
		"travel":
			if flying and game.can_drive():
				if game.course != (game.way_back() if back else str(s["body"])):
					return "Pick it on the map, then tap Drive."       # the drive is set for some other world
				return hint if not back and hint.begins_with("Tap") else "Tap Drive to go there."
			return "Take off, then tap Drive." if down else ""
		"takeoff":
			return "Walk to the ship and tap Board." if game.on_foot else hint if down else ""
		"land":
			return hint if flying else "Take off, then tap Land near the marker." if down else ""
		"gate_fly":
			return hint if down else "Aim for the light."
	return hint

## "4 / 12 titanium" and the like for the objective card.
func progress_text() -> String:
	var s := current()
	var st := game.state
	match str(s["kind"]):
		"mine":
			return _counts(s["need"])
		"craft":
			if st.tier(s["upgrade"]) >= int(s["tier"]):
				return ""
			var t := _counts(Db.upgrade(s["upgrade"])["tiers"][int(s["tier"])]["cost"])
			return t
		"rings":
			return "%d / %d" % [game.run.next, game.run.points.size()] if game.run else ""
		"relay":
			if game.site and game.site.relay and game.site.relay.state == Relay.State.RUNNING:
				return "%d left   %d s" % [game.site.relay.nodes.size(), ceili(game.site.relay.time_left)]
	return ""

func _counts(need: Dictionary) -> String:
	var out: PackedStringArray = []
	for k: String in need:
		out.append("%s %d/%d" % [Db.item(k)["name"], mini(game.state.count(k), int(need[k])), int(need[k])])
	return "   ".join(out)
