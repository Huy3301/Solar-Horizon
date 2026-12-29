extends RefCounted
## Watches the interface while the game is being played. Buttons, marks and words come and go softly. What goes keeps its
## place and its words until nobody can see it any more, and only then the next thing comes there. So nothing ever lies on
## anything else, and nothing leaps. The astronaut comes and goes softly, too. Call look() after every step of the game.

const SEEN := 0.03                     ## what is fainter than this nobody sees
const FASTEST := 8.5                   ## a fade takes at least an eighth of a second
const SLIDE := 960.0                   ## what makes room for something else may move so fast, in canvas units a second

class Thing:
	var up := 0.0                      ## how far it has come up
	var seen := 0.0                    ## how much of it can be seen. A mark also gives way to a more important one
	var at := Vector2.ZERO
	var says := ""

	func _init(a: float, p := Vector2.ZERO, words := "") -> void:
		up = a
		seen = a
		at = p
		says = words

var game: Game
var hud: Hud
var faults: Array[String] = []
var sets: Array[String] = []           ## the sets of buttons that have been up, in order
var said: Array[String] = []           ## and the kinds of numbers
var _was := {}

func _init(g: Game, h: Hud) -> void:
	game = g
	hud = h

## The next picture has nothing to do with the last one.
func forget() -> void:
	_was = {}

func look(dt: float, where := "") -> void:
	var touch := hud.touch
	if sets.is_empty() or sets[-1] != touch._set:
		sets.append(touch._set)
	var what := hud._status.what
	if what != "" and (said.is_empty() or said[-1] != what):
		said.append(what)
	if hud._fade.color.a > 0.9 or not hud._live.visible:
		forget()
		return
	for o in overlaps():
		_fault(where, o)
	var now := _all()
	for id: String in now if _was else {}:
		var b: Thing = now[id]
		var a: Thing = _was.get(id, Thing.new(0.0, b.at, b.says))
		if a.seen > SEEN and b.seen > SEEN:
			if a.at.distance_to(b.at) > SLIDE * dt:
				_fault(where, "%s leaps by %.0f" % [id, a.at.distance_to(b.at)])
			if a.says != b.says:
				_fault(where, "%s says '%s' and all at once '%s'" % [id, a.says, b.says])
		if absf(b.up - a.up) > FASTEST * dt and not now.has(id + " that goes"):
			_fault(where, "%s does not fade (%.2f to %.2f)" % [id, a.up, b.up])
	for id: String in _was:
		if not now.has(id) and _was[id].seen > FASTEST * dt and not now.has(id + " that goes") and not id.ends_with(" that goes"):
			_fault(where, "%s is gone all at once" % id)
	_was = now

func _fault(where: String, what: String) -> void:
	faults.append("%s: %s" % [where, what])

## All there is.
func _all() -> Dictionary:
	var t := hud.touch
	var m := hud.marks
	var s := hud._status
	var card := hud._card.modulate.a
	var out := {
		"the astronaut": Thing.new(game.hero.there),
		"the lever": Thing.new(t._lever_a),
		"the ring for the left thumb": Thing.new(t._home_a),
		"what stands below": Thing.new(s.seen, Vector2.ZERO, s.what),
		"the name of the place": Thing.new(s.seen * s.name_seen if s.what == "drive" else 0.0, Vector2.ZERO, s.words[0] if s.words else ""),
		"the compass": Thing.new(m._compass_a),
		"the sight": Thing.new(m._sight_a),
		"the word on the ground": Thing.new(m._word_a),
		"the goal": Thing.new(hud._goal.modulate.a * card, Vector2.ZERO, hud._digits.sub(hud._goal.text, "", true)),
		"the line below the goal": Thing.new(hud._sub.modulate.a * card, Vector2.ZERO, hud._digits.sub(hud._sub.text, "", true)),
	}
	for p: TouchLayer.Pad in t.pads.values():
		out["the button " + p.id] = Thing.new(p.alpha, p.c, p.text if p.id != "jump" else "")
	if hud._comms.visible:
		out["the radio"] = Thing.new(hud._comms.modulate.a, hud._comms.position, hud._line.text)
	for n in hud._messages:
		out["the message %d" % n.get_instance_id()] = Thing.new(n.a, Vector2(0.0, n.y))
	for p in m._spots:
		if p.mark.key != "":
			out["the mark " + p.mark.key] = Thing.new(m._seen[p.mark.key])
			out["the mark " + p.mark.key].seen *= p.a
	for p in m._gone:
		out["the mark %s that goes" % p.mark.key] = Thing.new(0.0)
	return out

## Which of the buttons that can be seen lie on each other, with their words.
func overlaps() -> Array[String]:
	var t := hud.touch
	var k := t._scale
	var rooms := {}
	for p: TouchLayer.Pad in t.pads.values():
		if p.alpha <= SEEN:
			continue
		if p.wide > 0.0:
			rooms[p.id] = [Rect2(p.c - Vector2(p.wide * 0.5, p.r * k), Vector2(p.wide, p.r * k * 2.0))]
			continue
		rooms[p.id] = [p.c, (p.r + (5.0 if p.ring >= 0.0 else 0.0)) * k]
		if p.text != "":
			var w := Look.width(p.text, roundi(14 * k))
			rooms["the word of " + p.id] = [Rect2(p.c + Vector2(-w * 0.5, (p.r + 10.0) * k), Vector2(w, 11.0 * k))]
	if t._lever_a > SEEN:
		rooms["the lever"] = [t.lever_rect()]
	var out: Array[String] = []
	var ids := rooms.keys()
	for i in ids.size():
		for j in i:
			if _touch(rooms[ids[i]], rooms[ids[j]]):
				out.append("%s lies on %s" % [ids[i], ids[j]])
	return out

## A room is a rectangle, or a circle: its middle and its radius.
func _touch(a: Array, b: Array) -> bool:
	if a.size() == 1 and b.size() == 1:
		return a[0].intersects(b[0])
	if a.size() == 2 and b.size() == 2:
		return a[0].distance_to(b[0]) < a[1] + b[1]
	var c := a if a.size() == 2 else b
	var r: Rect2 = b[0] if a.size() == 2 else a[0]
	return (c[0] as Vector2).distance_to((c[0] as Vector2).clamp(r.position, r.end)) < c[1]
