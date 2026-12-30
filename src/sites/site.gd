class_name Site
extends Anchor
## One landing site: buildings, history, deposits and the relay, all described in data/sites.json.

const DECK := 43.4                     ## radius of the floating stations (tools/models/props.py)

class Thing:                           ## something the scanner can recognise
	var codex := ""
	var tag := ""
	var item := ""
	var pos: Vector3 = Vector3.ZERO:    ## local
		get:
			return (node as Deposit).target() if node is Deposit else pos
	var radius := 1.0
	var node: Node3D

var data: Dictionary
var solids := Colliders.new()
var things: Array[Thing] = []
var deposits: Array[Deposit] = []
var relay: Relay
var pad := Vector3.ZERO
var pad_radius := 15.0
var pad_height := 0.0
var lava := Vector3.ZERO
var lava_radius := 0.0
var gate: Gate
var dish: Node3D
var tags: Dictionary = {}              ## tag -> local position
var _lava_mat: ShaderMaterial
var _t := 0.0

## Levels the ground for buildings. Must run before anything reads heights at the site.
static func level_ground(w: World) -> void:
	var d := Db.site(w.ref.id)
	if d.is_empty() or w.field == null or not w.field.flats.is_empty():
		return
	var a := Anchor.new()
	a.world = w
	a.body_id = w.ref.id
	var c := SolarSystem.dir_from_lonlat(w.ref, d["lon"], d["lat"])
	a.bp = D3.mul(c, w.ref.radius)
	a.axes = D3.tangent_frame(c)
	if d.has("float"):
		_hang_deck(w, a, d["float"])
		a.free()
		w.refresh_flats()
		return
	var todo: Array = (d["flats"] as Array).duplicate()
	if d.has("lava"):
		var l: Array = d["lava"]
		todo.append([l[0], l[1], l[2] + 3.0, l[2] + 24.0, -2.2])
	var made: Array = []
	for f: Array in todo:
		var sum := 0.0
		for i in 9:
			var r := 0.0 if i == 0 else float(f[2]) * 0.8
			var dir := a.dir_of(f[0] + cos(i * TAU / 8.0) * r, f[1] + sin(i * TAU / 8.0) * r)
			sum += w.field.height(dir[0], dir[1], dir[2])
		var h := sum / 9.0 + (float(f[4]) if f.size() > 4 else 0.0)
		if w.field.sea:
			h = maxf(h, 5.0)
		made.append([a.dir_of(f[0], f[1]), f[2], f[3], h])
	for m: Array in made:
		w.field.add_flat(m[0], m[1], m[2], m[3])
	a.free()
	w.refresh_flats()

## Where there is no ground the site is a deck that floats over the clouds, and under it they lie calm.
static func _hang_deck(w: World, a: Anchor, over: float) -> void:
	var sum := 0.0
	for i in 25:
		var r := [0.0, 110.0, 220.0, 330.0][ceili(i / 8.0)] as float
		var dir := a.dir_of(cos(i * TAU / 8.0) * r, sin(i * TAU / 8.0) * r)
		sum += w.field.height(dir[0], dir[1], dir[2])
	var c := a.dir_of(0.0, 0.0)
	w.field.add_flat(c, 120.0, 620.0, sum / 25.0)
	w.field.decks.append(PackedFloat64Array([c[0] * w.ref.radius, c[1] * w.ref.radius, c[2] * w.ref.radius, DECK, sum / 25.0 + over]))

func build(w: World, state: GameState) -> void:
	data = Db.site(w.ref.id)
	name = "Site_" + w.ref.id
	level_ground(w)
	var c := SolarSystem.dir_from_lonlat(w.ref, data["lon"], data["lat"])
	pin(w, c, w.field.height(c[0], c[1], c[2]))
	var dust := w.dust_color()
	pad = on_ground(data["pad"][0], data["pad"][1])
	tags["pad"] = pad
	for p: Dictionary in data["props"]:
		_prop(p, dust)
	for p: Dictionary in data.get("rocks", []):
		_outcrop(p)
	for i in (data["deposits"] as Array).size():
		var q: Array = data["deposits"][i]
		_deposit(q, "%s:%d" % [w.ref.id, i], state, dust)
	if data.has("relay"):
		var r: Array = data["relay"]
		relay = Relay.new()
		relay.name = "Relay"
		add_child(relay)
		relay.setup(w.ref.id, int(data["nodes"]), w.ref.gravity, dust, data.has("echo"))
		relay.position = on_ground(r[0], r[1])
		relay.basis = Basis(Vector3.UP, atan2(r[0], r[1]) )
		solids.drum(Transform3D(Basis.IDENTITY, relay.position - Vector3.UP), 1.5 * relay.size(), 1.0 + 8.0 * relay.size())
		tags["relay"] = relay.position
		_thing("waystone" if relay.waystone else "relay", "relay", relay.position + Vector3(0, 2, 0), 4.0, relay.stone)
		if w.ref.id in state.shards or w.ref.id in state.echoes:
			relay.mark_done()
	if data.has("lava"):
		_make_lava(data["lava"])
	for p: Array in data.get("plumes", []):
		_make_plume(p)

func refresh() -> void:
	super()
	if not data.is_empty():
		world.paint_site(self)

func _face(x: float, z: float, deg: float) -> Basis:
	return Basis(Quaternion(Vector3.UP, up_of(x, z))) * Basis(Vector3.UP, -deg_to_rad(deg))

func _prop(p: Dictionary, dust: Vector3) -> void:
	var m: String = p["m"]
	var x := float(p["x"])
	var z := float(p["z"])
	var s := float(p.get("s", 1.0))
	var xf := Transform3D(_face(x, z, p.get("r", 0.0)), on_ground(x, z))
	if p.has("tilt_z"):
		xf.basis = xf.basis.rotated(xf.basis.z, deg_to_rad(p["tilt_z"]))
	if m == "gate":
		gate = Gate.new()
		add_child(gate)
		gate.setup(dust)
		gate.transform = xf
	else:
		var n := Props.spawn(m, Props.material(p.get("dust", 0.12), dust, {"edge": p["edge"]} if p.has("edge") else {}))
		if m == "base_pad":
			xf.origin += xf.basis.y * 0.22
			pad_height = 0.22
			solids.drum(xf.translated_local(Vector3(0, -1.0, 0)), 16.0, 1.0)
		if m == "station":
			_fence(xf)
		n.transform = xf.scaled_local(Vector3.ONE * s)
		add_child(n)
		if m == "base_dish":
			dish = n.find_child("DishHead")
			if dish:
				dish.rotation.x = deg_to_rad(float(p.get("tilt", 30.0)))
	Props.add_solids(solids, m, xf, s)
	if m.begins_with("crystal_"):
		solids.drum(xf, 0.8 * s, 1.4 * s).natural = true
	elif m == "canister":
		solids.drum(xf, 0.55 * s, 1.3 * s)
	if p.has("tag"):
		tags[p["tag"]] = xf.origin
	if p.has("codex"):
		var h := {"base_dish": 8.0, "gate": 6.0}.get(m, 1.2) as float
		if m.begins_with("crystal_"):
			h = 0.7 * s
		_thing(p["codex"], p.get("tag", ""), xf.origin + xf.basis.y * h, {"base_dish": 16.0, "gate": 30.0, "apollo": 6.0}.get(m, 3.0), get_child(-1))

## Rock or ice that stands here for good, from tools/models/outcrops.py. r: where its long side points, in degrees.
func _outcrop(p: Dictionary) -> void:
	var it: Dictionary = Db.table("outcrops")[p["m"]]
	var s := float(p.get("s", 1.0))
	var n := normal_of(p["x"], p["z"], maxf(it["size"][0], it["size"][2]) * 0.34 * s)
	var b := Basis(Quaternion(Vector3.UP, n)) * Basis(Vector3.UP, deg_to_rad(90.0 - float(p.get("r", 0.0))))
	var at := on_ground(p["x"], p["z"], -0.12 * s)
	var mi := MeshInstance3D.new()
	mi.name = "Outcrop"
	mi.mesh = Scatter.library()[p["m"]]
	mi.material_override = world.stone_mat
	mi.transform = Transform3D(b.scaled_local(Vector3.ONE * s), at)
	add_child(mi)
	for k: Array in it["solid"]:
		solids.box(Transform3D(b, at + b * Vector3(k[0], k[1], k[2]) * s), Vector3(k[3], k[4], k[5]) * s).natural = true

## The rail around the deck.
func _fence(xf: Transform3D) -> void:
	var n := 40
	for i in n:
		var b := Basis(Vector3.UP, i * TAU / n)
		solids.box(xf * Transform3D(b, b * Vector3(0, 0.65, 43.7)), Vector3(43.8 * tan(PI / n), 0.70, 0.12))

func _thing(codex: String, tag: String, pos: Vector3, radius: float, node: Node3D, item := "") -> void:
	var t := Thing.new()
	t.codex = codex
	t.tag = tag
	t.pos = pos
	t.radius = radius
	t.node = node
	t.item = item
	things.append(t)

func _deposit(q: Array, key: String, state: GameState, dust: Vector3) -> void:
	var d := Deposit.new()
	var s := 1.25 + 0.35 * sin(float(key.hash() % 100))
	var made: String = q[3] if q.size() > 3 else ""              # by people, so it stands straight
	d.setup(q[0], key, s if made == "" else 1.0, dust, made)
	d.position = on_ground(q[1], q[2], -0.06 if made == "" else 0.0)
	d.basis = Basis(Quaternion(Vector3.UP, normal_of(q[1], q[2]))) * Basis(Vector3.UP, float(key.hash() % 628) * 0.01)
	add_child(d)
	d.solids = solids
	deposits.append(d)
	var gone: Variant = state.mined.get(key)
	if gone != null and state.play_time - float(gone) < Deposit.REGROW:
		d.vanish()
	else:
		_harden(d)
	_thing(Db.item(q[0])["codex"], "", d.position, 1.2, d, q[0])

func closest_deposit(item: String, from: Vector3) -> Deposit:
	var best: Deposit
	var distance := INF
	for d in deposits:
		if d.item != item or not d.alive():
			continue
		var l := from.distance_squared_to(transform * d.target())
		if l < distance:
			best = d
			distance = l
	return best

func _harden(d: Deposit) -> void:
	d.shape = solids.drum(Transform3D(Basis.IDENTITY, d.position - Vector3(0, 0.5, 0)), 0.75 * d.size, 1.1 * d.size)
	d.shape.natural = d.natural

## Emptied deposits fill up again, though never under the player's feet. What the story needs is there
## again soon: whoever spends it on something else must not be left waiting.
func regrow(state: GameState, needed: Array, me: Vector3) -> void:
	var here := {}
	for d in deposits:
		if d.alive():
			here[d.item] = true
	for d in deposits:
		if d.alive() or (transform * d.position).distance_to(me) < 5.0:
			continue
		var gone := state.play_time - float(state.mined.get(d.key, -INF))
		if gone > Deposit.REGROW or (gone > Deposit.SOON and d.item in needed and not here.has(d.item)):
			state.mined.erase(d.key)
			d.refill()
			_harden(d)

func _make_lava(l: Array) -> void:
	lava = on_ground(l[0], l[1], 0.55)
	lava_radius = l[2]
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(l[2], l[2]) * 2.5
	pm.subdivide_width = 24
	pm.subdivide_depth = 24
	mi.mesh = pm
	_lava_mat = ShaderMaterial.new()
	_lava_mat.shader = load("res://shaders/lava.gdshader")
	_lava_mat.set_shader_parameter("tex_noise", load("res://assets/noise/cloud.png"))
	_lava_mat.set_shader_parameter("radius", l[2])
	mi.material_override = _lava_mat
	mi.position = lava
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	for i in 3:
		var o := OmniLight3D.new()
		o.position = lava + Vector3(cos(i * 2.1) * l[2] * 0.55, 3.0, sin(i * 2.1) * l[2] * 0.55)
		o.omni_range = 34.0
		o.light_color = Color(1.0, 0.42, 0.12)
		o.light_energy = 5.0
		add_child(o)
	tags["lava"] = lava + Vector3(0, 0.5, 0)
	_thing("loki", "lava", lava, l[2], mi)

func tick(dt: float) -> void:
	_t += dt
	for d in deposits:
		d.animate(dt)
	if relay:
		relay.animate(dt)
	if gate:
		gate.animate(dt)
	if dish:
		dish.rotation.y = sin(_t * 0.05) * 0.5

func point(tag: String) -> Vector3:
	return transform * (tags.get(tag, Vector3.ZERO) as Vector3)

## Where to go to see it. A marker in the middle of the lava would lead right in, so there it is the nearest shore.
func way_to(tag: String, from: Vector3) -> Vector3:
	if tag != "lava":
		for t in things:
			if t.tag == tag:
				return transform * t.pos
		return point(tag)
	var l := transform.affine_inverse() * from - lava
	var out := Vector2(l.x, l.z).normalized() * (lava_radius + 3.0)
	return transform * on_ground(lava.x + out.x, lava.z + out.y, 1.0)

## A volcano over the horizon or a crack in the ice nearby: what it is, east, south, its height, and where the wind blows.
func _make_plume(l: Array) -> void:
	var kind := ["volcano", "jet", "geyser"].find(l[0])
	var tall := float(l[3])
	var q := QuadMesh.new()
	q.size = [Vector2(3.5, 1.1), Vector2(0.5, 1.1), Vector2(25.0, 1.9)][kind]
	q.center_offset = Vector3(0.0, q.size.y * 0.5, 0.0)
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/plume.gdshader")
	m.set_shader_parameter("tex_plume", load("res://assets/fx/plume.png"))
	m.set_shader_parameter("tex_noise", load("res://assets/noise/cloud.png"))
	m.set_shader_parameter("height", tall)
	m.set_shader_parameter("kind", kind)
	m.set_shader_parameter("seed", fposmod(float(l[1]) * 0.0137, 1.0))
	if l.size() > 5:
		m.set_shader_parameter("wind", Vector3(l[4], 0, l[5]).normalized())
	m.render_priority = -30                 # behind every other effect, in front of the sky
	var mi := MeshInstance3D.new()
	mi.name = "Plume"
	mi.mesh = q
	mi.material_override = m
	mi.position = on_ground(l[1], l[2])
	mi.basis = Basis(Quaternion(Vector3.UP, up_of(l[1], l[2])))
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var side := q.size.x * 0.5 * tall
	mi.custom_aabb = AABB(Vector3(-side, 0.0, -side), Vector3(side * 2.0, q.size.y * tall, side * 2.0))
	add_child(mi)
