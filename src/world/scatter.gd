class_name Scatter
extends Node3D
## Rocks and plants around the player.
##
## The surface is divided into cells on a cube-sphere grid. Whatever grows or lies in a cell is a
## pure function of its address, so nothing has to be stored and the same boulder is there when
## you come back. Cells are filled on worker threads, several at a time and the big things first,
## and drawn as multimeshes. The ship asks here what lies where it wants to land.

class Layer:
	var meshes: Array = []             ## [Mesh, low-detail Mesh]
	var mats: Array = []
	var shapes: Array = []             ## for each mesh what data/outcrops.json says of it, or null
	var d: Dictionary
	var cell := 10.0
	var reach := 50.0
	var count := 10
	var small := false                 ## gravel: only the fine shadow map close by can show its shadow
	var lean := 0.0                    ## metres: something as tall as TALL may stand out of its cell this far, 0 if there is nothing
	var want: Dictionary = {}          ## cells in reach -> square of the distance
	var at := PackedFloat64Array()     ## where the camera was when they were found

class Cell:
	var node: MultiMeshInstance3D
	var bp: PackedFloat64Array
	var axes: PackedFloat64Array
	var solids: Colliders
	var tall: Array = []               ## what a ship has to fly over: x, z, radius, and which of the solids it is made of
	var layer := 0
	var near := true
	var mesh: Array
	var buf := PackedFloat32Array()    ## of gravel, for its shadow
	var shade: MultiMeshInstance3D     ## the same with the plainer mesh, and only the shadow map sees it
	var count := 0                     ## how many places were tried when it was filled

const MAX_JOBS := 3
const BATCH := 5                       ## cells one worker fills before it is asked for more
const UPLOADS := 12                    ## new cells that appear in one frame, at most
const PLACES := 200                    ## how many places around the camera are looked at in one frame
const SHADE := 22.0                    ## so far around the camera even gravel has a shadow
const TALL := 2.5                      ## metres: what stands out higher than that is in the way of a ship
const LANE := 2.2                      ## metres to either side of the way from the pad to whatever there is, free of boulders

var world: World
var solids: Array = []                 ## [Transform3D, Colliders, Cell] of cells close to the player
var active := true
var amount := 1.0
var body := ""

var _layers: Array[Layer] = []
var _cells: Dictionary = {}            # key -> Cell
var _jobs: Dictionary = {}             # key -> task id
var _tasks: Dictionary = {}            # task id -> cells it still has to hand in
var _hard: Dictionary = {}             # those of the cells with something solid in them
var _known: Dictionary = {}            # key -> [bp, axes, solids] of cells only the ship has asked about
var _asked: Dictionary = {}            # keys on their way there
var _done: Array = []
var _lock := Mutex.new()
var _gen := 0
var _clock := 0.0
var _li := 0                           # the search for cells in reach goes on here in the next frame: layer, row,
var _row := 0                          # and what was found in it so far
var _found: Dictionary = {}
var _todo: Array = []                  # cells still to be filled, the most urgent last
var _was := PackedFloat64Array()       # where the camera was when that list was made, and how long ago
var _since := 0.0
var _avoid: Array[PackedFloat64Array] = []   # x y z radius (body space)
var _fine_shadows := true
var _keep: Keep                        # what else has to stay clear at the landing site
static var _lib: Dictionary = {}
static var _clumps: Image              # where stones lie together (tools/pipeline/noise.py)

## The landing site as seen from here: ways that people walk, and ground that lies bare. Read by the worker threads.
class Keep:
	var mid: PackedFloat64Array            ## its centre and axes, in body space
	var axes: PackedFloat64Array
	var bare: Image                        ## white: nothing lies here
	var at := Vector2.ZERO                 ## what the picture shows: its middle, and its size, in metres
	var size := 1.0
	var reach := 0.0                       ## nothing further out matters
	var ways: Array[Vector4] = []          ## from x, z to x, z

	func put(p: PackedFloat64Array) -> Vector2:
		var q := D3.xform_inv(axes, D3.sub(p, mid))
		return Vector2(q[0], q[2])

	## Whether something so wide may lie there. luck: 0 to 1, so that the edge of a bare patch is not a line.
	func clear(q: Vector2, wide: float, big: bool, luck: float) -> bool:
		if bare:
			var uv := (q - at) / size + Vector2(0.5, 0.5)
			var n := bare.get_width()
			var x := int(uv.x * n)
			var y := int(uv.y * n)
			if x >= 0 and y >= 0 and x < n and y < n and bare.get_pixel(x, y).r > luck * 0.8 + 0.1:
				return false
		if big:
			for w in ways:
				var a := Vector2(w.x, w.y)
				var b := Vector2(w.z, w.w)
				if q.distance_to(Geometry2D.get_closest_point_to_segment(q, a, b)) < wide + LANE:
					return false
		return true

func _exit_tree() -> void:
	_finish_jobs()

func _finish_jobs() -> void:
	for t: int in _tasks:
		WorkerThreadPool.wait_for_task_completion(t)
	_tasks.clear()
	_jobs.clear()
	_asked.clear()
	_done.clear()

func clear() -> void:
	_gen += 1
	_finish_jobs()
	for k: Vector4i in _cells:
		(_cells[k] as Cell).node.queue_free()
	_cells.clear()
	_hard.clear()
	_known.clear()
	_layers.clear()
	_todo.clear()
	_li = 0
	_row = 0
	solids.clear()
	body = ""

static func library() -> Dictionary:
	if _lib.is_empty():
		for f: String in ["rocks", "plants", "outcrops"]:
			var p := "res://assets/scatter/%s.glb" % f
			if not ResourceLoader.exists(p):
				continue
			var n: Node3D = (load(p) as PackedScene).instantiate()
			for mi in Props.meshes(n):
				_lib[str(mi.name)] = mi.mesh
			n.free()
	return _lib

func set_body(id: String, site: Site) -> void:
	clear()
	var all := Db.table("scatter")
	if not all.has(id):
		return
	body = id
	var d: Dictionary = all[id]
	amount = float(Quality.opt("scatter"))
	_fine_shadows = int(Quality.opt("shadow")) >= 2048
	var lib := library()
	var known := Db.table("outcrops")
	if _clumps == null:
		_clumps = load("res://assets/noise/patch.webp")
	for l: Dictionary in d["layers"]:
		var y := Layer.new()
		y.d = l
		y.cell = l["cell"]
		y.reach = l["range"]
		y.count = _how_many(l)
		y.small = not l["m"][0] is String and not l.get("shadow", false)
		for m: Variant in l["m"]:
			var name_: String = str(m) if m is String else "rock%d" % int(m)
			if not lib.has(name_):
				continue
			var mesh: Mesh = lib[name_]
			var distant: Mesh = lib.get(name_ + "_lo", mesh)
			y.meshes.append([mesh, distant])
			y.shapes.append(known.get(name_))
			if known.has(name_):
				y.lean = maxf(y.lean, Vector2(known[name_]["size"][0], known[name_]["size"][2]).length() * 0.5 * float(l["s"][1]))
			elif float(l.get("solid", 0.0)) > 0.0 and not l.get("tree", false) and float(l["s"][1]) * 0.48 > TALL:
				y.lean = maxf(y.lean, float(l["solid"]) * float(l["s"][1]))
			if known.has(name_):
				y.mats.append(world.stone_mat)
			elif m is String:
				for s in mesh.get_surface_count():
					var bark: bool = l.get("tree", false) and s == 0
					var material := _plant_material(bark, y.reach, "tree" if l.get("tree", false) else "tuft" if m.begins_with("tuft") else "bush")
					mesh.surface_set_material(s, material)
					if distant != mesh:
						distant.surface_set_material(s, material)
				y.mats.append(null)
			else:
				y.mats.append(world.rock_mat)
		_layers.append(y)
	_avoid.clear()
	if site:
		var c := D3.mul(D3.normalized(site.bp), D3.length(site.bp))
		var add := func(p: Vector3, r: float) -> void:
			var q := D3.add(c, D3.xform(site.axes, D3.from3(p)))
			_avoid.append(PackedFloat64Array([q[0], q[1], q[2], r]))
		add.call(site.pad, 21.0)
		for s in site.solids.shapes:
			add.call(s.xf.origin, Vector2(s.half.x, s.half.z).length() + 1.4)
		if site.relay:
			add.call(site.relay.position, 10.0)
		if site.lava_radius > 0.0:
			add.call(site.lava, site.lava_radius + 2.0)
		if site.gate:
			add.call(site.gate.position, 40.0)
	_keep = _clear_ways(site) if site else null

func _clear_ways(site: Site) -> Keep:
	var k := Keep.new()
	k.mid = site.bp
	k.axes = site.axes
	var pad := Vector2(site.pad.x, site.pad.z)
	var to: Array[Vector3] = []
	for t in site.things:
		to.append(t.pos)
	if site.data.has("expedition"):
		var pair: Array = site.data["expedition"]["sites"]
		var a: Vector3 = site.tags[pair[0]]
		var b: Vector3 = site.tags[pair[1]]
		k.ways.append(Vector4(a.x, a.z, b.x, b.z))
	if site.relay:
		to.append(site.relay.position)
	for p in to:
		k.ways.append(Vector4(pad.x, pad.y, p.x, p.z))
		k.reach = maxf(k.reach, Vector2(p.x, p.z).length() + 20.0)
	var f := "res://assets/sites/%s_m.webp" % body
	if site.data.has("paint") and ResourceLoader.exists(f):
		var p: Dictionary = site.data["paint"]
		k.bare = load(f)
		k.at = Vector2(p["at"][0], p["at"][1])
		k.size = float(p["size"])
		k.reach = maxf(k.reach, k.at.length() + k.size * 0.71)
	return k

## How many places are tried in a cell. A phone that cannot draw so much goes without the gravel first, and keeps the few
## big shapes that make the place.
func _how_many(l: Dictionary) -> int:
	var thin := float(l.get("thin", 1.0 if float(l["range"]) > 100.0 else 1.5))
	return maxi(roundi(float(l["n"]) * pow(amount, thin)), 1)

## The graphics level has changed: every cell is filled again, one after the other, the nearest first.
func retune() -> void:
	var a := float(Quality.opt("scatter"))
	_fine_shadows = int(Quality.opt("shadow")) >= 2048
	if body == "" or a == amount:
		return
	amount = a
	_known.clear()
	for y in _layers:
		y.count = _how_many(y.d)

func _plant_material(bark: bool, reach: float, kind: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/bark.gdshader" if bark else "res://shaders/foliage.gdshader")
	m.set_shader_parameter("reach", reach)
	if bark:
		m.set_shader_parameter("tex_noise", load("res://assets/noise/cloud.png"))
	else:
		m.set_shader_parameter("tex", load("res://assets/scatter/plants_c.png"))
		m.set_shader_parameter("flutter", 0.05 if kind == "tree" else 0.16)
		if kind == "tuft":                                              # green at the foot, straw at the tips
			m.set_shader_parameter("tone", Vector3(0.70, 0.79, 0.66))
			m.set_shader_parameter("root", Vector3(0.38, 0.47, 0.30))
			m.set_shader_parameter("tip", Vector3(1.16, 1.02, 0.82))
			m.set_shader_parameter("saturation", 0.85)
		elif kind == "bush":                                            # saltbush is a cool grey green
			m.set_shader_parameter("tone", Vector3(0.62, 0.78, 0.80))
			m.set_shader_parameter("root", Vector3(0.40, 0.46, 0.42))
			m.set_shader_parameter("saturation", 0.80)
	return m

func refresh() -> void:
	for k: Vector4i in _cells:
		_pose(_cells[k])
	for s: Array in solids:
		s[0] = (s[2] as Cell).node.transform

func _pose(c: Cell) -> void:
	c.node.transform = Transform3D(World._relative(world.frame, c.axes), world.from_body(c.bp))

# cube-sphere address of a direction: metres along the face
static func _address(d: PackedFloat64Array, r: float) -> Array:
	var x := d[0]
	var y := d[1]
	var z := d[2]
	var ax := absf(x)
	var ay := absf(y)
	var az := absf(z)
	if ax >= ay and ax >= az:
		return [0 if x > 0.0 else 1, atan(y / ax) * r, atan(z / ax) * r]
	if ay >= az:
		return [2 if y > 0.0 else 3, atan(x / ay) * r, atan(z / ay) * r]
	return [4 if z > 0.0 else 5, atan(x / az) * r, atan(y / az) * r]

static func _direction(face: int, u: float, v: float, r: float) -> PackedFloat64Array:
	var a := tan(u / r)
	var b := tan(v / r)
	var l := 1.0 / sqrt(1.0 + a * a + b * b)
	match face:
		0: return PackedFloat64Array([l, a * l, b * l])
		1: return PackedFloat64Array([-l, a * l, b * l])
		2: return PackedFloat64Array([a * l, l, b * l])
		3: return PackedFloat64Array([a * l, -l, b * l])
		4: return PackedFloat64Array([a * l, b * l, l])
	return PackedFloat64Array([a * l, b * l, -l])

func update(cam: Vector3, dt: float) -> void:
	_collect()
	_clock -= dt
	_since += dt
	if body == "" or world.field == null or body != world.ref.id:
		return
	if _li < _layers.size():
		_look_around(cam)
	elif _clock <= 0.0:
		_clock = 0.2
		_li = 0
		_tend(cam)
	_fill_next(MAX_JOBS)

## Finds the cells in reach, a few rows at a time: all at once would be felt on a phone, five times a second.
func _look_around(cam: Vector3) -> void:
	var over := world.camera_alt - world.camera_ground
	var r := world.ref.radius
	var left := PLACES
	while _li < _layers.size() and left > 0:
		var y := _layers[_li]
		if _row == 0:
			if over > y.reach * 0.85:
				y.want = {}
				y.at = PackedFloat64Array()
				_li += 1
				continue
			var here := world.to_body(cam)
			if not y.at.is_empty() and D3.length(D3.sub(here, y.at)) < y.cell * 0.1:       # still the same ones
				_li += 1
				continue
			y.at = here
			_found = {}
		var dirc := D3.normalized(y.at)
		var fr := D3.tangent_frame(dirc)
		var mid := D3.mul(dirc, r)
		var st := y.cell * 0.72
		var k := ceili(y.reach / st)
		var px := (_row - k) * st
		for j in range(-k, k + 1):
			var pz := j * st
			var d2 := px * px + pz * pz
			if d2 > y.reach * y.reach * 1.1:
				continue
			left -= 1
			var a := _address(D3.normalized(D3.add(mid, D3.xform(fr, PackedFloat64Array([px, 0.0, pz])))), r)
			var key := Vector4i(_li * 8 + int(a[0]), floori(a[1] / y.cell), floori(a[2] / y.cell), 0)
			if not _found.has(key):
				_found[key] = d2
		_row += 1
		if _row > 2 * k:
			y.want = _found
			_row = 0
			_li += 1

## Clears away what is out of reach, picks the meshes for the distance, and notes what is missing.
func _tend(cam: Vector3) -> void:
	var over := world.camera_alt - world.camera_ground
	solids = []
	var fine := lerpf(0.32, 0.45, clampf((amount - 0.35) / 0.65, 0.0, 1.0))
	for key: Vector4i in _cells.keys():
		var c: Cell = _cells[key]
		var y := _layers[c.layer]
		if not y.want.has(key):
			c.node.queue_free()
			_cells.erase(key)
			_hard.erase(key)
			continue
		if c.node.multimesh == null:
			continue
		var dist := c.node.position.distance_to(cam)
		# Hysteresis keeps a whole cell from swapping meshes back and forth as
		# the camera sways. Lower settings favour the simpler meshes earlier.
		var near := dist < y.reach * (fine + (0.04 if c.near else -0.04))
		if near != c.near:
			c.near = near
			c.node.multimesh.mesh = c.mesh[0 if near else 1]
		if y.d.get("tree", false):
			var tree_shadows := dist < (270.0 if _fine_shadows else 140.0)
			c.node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if tree_shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif y.small:
			_shade(c, dist < SHADE and _fine_shadows)
		if c.solids and dist < y.cell * 1.2 + 12.0 and over < 40.0:
			solids.append([c.node.transform, c.solids, c])
	var here := world.to_body(cam)
	var pace := D3.length(D3.sub(here, _was)) / _since if _since > 0.0 and not _was.is_empty() else 0.0
	_was = here
	_since = 0.0
	_todo.clear()
	for y in _layers:
		if pace > y.reach:                         # gone again within a second; the big ones need the time
			continue
		var first := (0.35 if float(y.d.get("solid", 0.0)) > 0.0 else 1.0) / (y.reach * y.reach)       # one can run into those
		for key: Vector4i in y.want:
			if _missing(key):
				_todo.append([y.want[key] * first + (2.0 if _cells.has(key) else 0.0), key])
	_todo.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])

func _shade(c: Cell, on: bool) -> void:
	if on == (c.shade != null):
		return
	if not on:
		c.shade.queue_free()
		c.shade = null
		return
	c.shade = MultiMeshInstance3D.new()
	c.shade.multimesh = _many(c.mesh[1], c.buf)
	c.shade.material_override = c.node.material_override
	c.shade.custom_aabb = c.node.custom_aabb
	c.shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	c.node.add_child(c.shade)

static func _many(mesh: Mesh, buf: PackedFloat32Array) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = buf.size() / 16
	mm.buffer = buf
	return mm

## Not there yet, or filled for another graphics level.
func _missing(key: Vector4i) -> bool:
	return not _jobs.has(key) and (not _cells.has(key) or (_cells[key] as Cell).count != _layers[key.x / 8].count)

func _fill_next(jobs: int) -> void:
	while _tasks.size() < jobs and not _todo.is_empty():
		var keys: Array[Vector4i] = []
		while keys.size() < BATCH and not _todo.is_empty():
			var key: Vector4i = _todo.pop_back()[1]
			if _missing(key):
				keys.append(key)
		if not keys.is_empty():
			_start(keys)

# ---------------------------------------------------------------- for the ship

## Whether everything solid within r of p is known. If not, it is looked into, and the answer is there a moment later,
## or, with at_once, now.
func survey(p: Vector3, r: float, at_once := false) -> bool:
	if body == "" or world.field == null or body != world.ref.id:
		return true
	var keys: Array[Vector4i] = []
	var known := true
	for li in _layers.size():
		var y := _layers[li]
		if float(y.d.get("solid", 0.0)) <= 0.0:
			continue
		var n := ceili(r / (y.cell * 0.7))
		var seen := {}
		var fr := D3.tangent_frame(world.dir_at(p))
		var mid := D3.mul(world.dir_at(p), world.ref.radius)
		for i in range(-n, n + 1):
			for j in range(-n, n + 1):
				var q := D3.normalized(D3.add(mid, D3.xform(fr, PackedFloat64Array([r * i / n, 0.0, r * j / n]))))
				var a := _address(q, world.ref.radius)
				var key := Vector4i(li * 8 + int(a[0]), floori(a[1] / y.cell), floori(a[2] / y.cell), 0)
				if seen.has(key) or _cells.has(key) or _known.has(key):
					continue
				seen[key] = true
				known = false
				if not _asked.has(key):
					_asked[key] = true
					if not _jobs.has(key):
						keys.append(key)
	if not keys.is_empty():
		_start(keys)
	if at_once and not known:
		for t: int in _tasks:
			WorkerThreadPool.wait_for_task_completion(t)
		_tasks.clear()
		_collect(1 << 30)
		return true
	return known

## What is solid within r of p, as [Transform3D, Colliders].
func around(p: Vector3, r: float) -> Array:
	var out: Array = []
	for key: Vector4i in _hard:
		var c: Cell = _cells[key]
		if c.node.position.distance_to(p) < _layers[c.layer].cell + r:
			out.append([c.node.transform, c.solids])
	for key: Vector4i in _known:
		var k: Array = _known[key]
		if k[2] == null or _cells.has(key):
			continue
		var at := world.from_body(k[0])
		if at.distance_to(p) < _layers[key.x / 8].cell + r:
			out.append([Transform3D(World._relative(world.frame, k[1]), at), k[2]])
	return out

## How high the tallest rock around p reaches, over the datum, or -INF. Whoever flies past must be above it.
func roof(p: Vector3, margin: float) -> float:
	var top := -INF
	if body == "" or body != world.ref.id:
		return top
	var a := _address(world.dir_at(p), world.ref.radius)
	for li in _layers.size():
		var y := _layers[li]
		if y.lean == 0.0:
			continue
		var m := (margin + y.lean) * 1.4                # metres along the face are not quite metres on the ground
		for u in range(floori((a[1] - m) / y.cell), floori((a[1] + m) / y.cell) + 1):
			for v in range(floori((a[2] - m) / y.cell), floori((a[2] + m) / y.cell) + 1):
				var c: Cell = _cells.get(Vector4i(li * 8 + int(a[0]), u, v, 0))
				if c == null or c.tall.is_empty():
					continue
				var q := c.node.transform.affine_inverse() * p
				for t: Array in c.tall:
					var r: float = t[2] + margin
					if (t[0] - q.x) * (t[0] - q.x) + (t[1] - q.z) * (t[1] - q.z) > r * r:
						continue
					for i in range(t[3], t[4]):
						var s := c.solids.shapes[i]
						var o := s.xf.origin
						var w := s.half.x + margin
						if (o.x - q.x) * (o.x - q.x) + (o.z - q.z) * (o.z - q.z) < w * w:
							top = maxf(top, o.y + s.half.y - q.y)
	return top + world.altitude(p) if top > -INF else top

## Middle of the closest trunk, or INF.
func nearest_tree(p: Vector3, limit: float) -> Vector3:
	var best := Vector3.INF
	for key: Vector4i in _hard:
		var c: Cell = _cells[key]
		if not _layers[c.layer].d.get("tree", false):
			continue
		for s in c.solids.shapes:
			var at := c.node.transform * s.xf.origin
			if at.distance_to(p) < limit:
				limit = at.distance_to(p)
				best = at
	return best

func _start(keys: Array[Vector4i]) -> void:
	var f := world.field
	var r := world.ref.radius
	var g := _gen
	var avoid := _avoid
	var keep := _keep
	var what: Array = []
	for key in keys:
		what.append([key, key.x / 8, _layers[key.x / 8], _layers[key.x / 8].count])
	var id := WorkerThreadPool.add_task(func() -> void:
		for w: Array in what:
			var res := _fill(w[0], f, r, w[2], avoid, keep, w[3])
			_lock.lock()
			_done.append([g, w[0], w[1], res, w[3]])
			_lock.unlock(), false, "scatter")
	_tasks[id] = keys.size()
	for key in keys:
		_jobs[key] = id

## Fills everything around the camera before the first frame is shown.
func fill_now(cam: Vector3) -> void:
	if body == "" or world.field == null or body != world.ref.id:
		return
	_li = 0
	_row = 0
	for y in _layers:
		y.at = PackedFloat64Array()                # a search that was under way does not count
	while _li < _layers.size():
		_look_around(cam)
	_since = 0.0
	_tend(cam)
	while not _todo.is_empty() or not _jobs.is_empty():
		_fill_next(16)
		for t: int in _tasks:
			WorkerThreadPool.wait_for_task_completion(t)
		_tasks.clear()
		_collect(1 << 30)
	_tend(cam)

func _collect(most := UPLOADS) -> void:
	if _done.is_empty():
		return
	_lock.lock()
	var got := _done
	if got.size() > most:
		_done = got.slice(most)
		got = got.slice(0, most)
	else:
		_done = []
	_lock.unlock()
	for q: Array in got:
		var key: Vector4i = q[1]
		if _jobs.has(key):
			var t: int = _jobs[key]
			_jobs.erase(key)
			if _tasks.has(t):
				_tasks[t] -= 1
				if _tasks[t] <= 0:
					WorkerThreadPool.wait_for_task_completion(t)
					_tasks.erase(t)
		if q[0] != _gen:
			continue
		var res: Dictionary = q[3]
		if _asked.erase(key):
			if _known.size() > 60:
				_known.clear()
			_known[key] = [res["bp"], res["axes"], res["solids"]]
			if not _layers[q[2]].want.has(key):
				continue
		if _cells.has(key):
			var old: Cell = _cells[key]
			if old.count == q[4]:
				continue
			old.node.queue_free()
			_hard.erase(key)
		var c := Cell.new()
		c.layer = q[2]
		c.count = q[4]
		c.node = MultiMeshInstance3D.new()
		c.bp = res["bp"]
		c.axes = res["axes"]
		var n: int = res["n"]
		if n > 0:
			var y := _layers[c.layer]
			c.mesh = y.meshes[res["mesh"]]
			c.node.multimesh = _many(c.mesh[0], res["buf"])
			if y.small:
				c.buf = res["buf"]
			c.node.material_override = y.mats[res["mesh"]]
			c.node.custom_aabb = res["aabb"]
			c.node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if y.d.get("shadow", false) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			c.solids = res["solids"]
			c.tall = res["tall"]
			if c.solids:
				_hard[key] = true
		add_child(c.node)
		_pose(c)
		_cells[key] = c

static func _hash2(x: int, y: int) -> float:
	var h := (x * 374761393 + y * 668265263) & 0x7fffffff
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff
	return float((h ^ (h >> 16)) & 0xffff) / 65535.0

static func _patch(u: float, v: float) -> float:
	var x := floori(u)
	var y := floori(v)
	var fx := u - x
	var fy := v - y
	fx = fx * fx * (3.0 - 2.0 * fx)
	fy = fy * fy * (3.0 - 2.0 * fy)
	return lerpf(lerpf(_hash2(x, y), _hash2(x + 1, y), fx), lerpf(_hash2(x, y + 1), _hash2(x + 1, y + 1), fx), fy)

## The same for stones, from 0 to 1 and every value equally common. The minerals on the ground are sorted by it too, so
## stones lie where the other colour is. u and v as in _address().
static func _clump(face: int, u: float, v: float) -> float:
	var x := (u if face < 2 else -v if face > 3 else v * (1.0 if face == 2 else -1.0)) / 410.0        # upright on the picture
	var y := (v * (-1.0 if face == 0 else 1.0) if face < 2 else u * (-1.0 if face == 5 else 1.0)) / 410.0
	if face < 2:
		x = -x
	var n := _clumps.get_width()
	var a := fposmod(x, 1.0) * n - 0.5
	var b := fposmod(y, 1.0) * n - 0.5
	var i := floori(a)
	var j := floori(b)
	var i0 := posmod(i, n)
	var i1 := posmod(i + 1, n)
	var j0 := posmod(j, n)
	var j1 := posmod(j + 1, n)
	return lerpf(lerpf(_clumps.get_pixel(i0, j0).r, _clumps.get_pixel(i1, j0).r, a - i),
			lerpf(_clumps.get_pixel(i0, j1).r, _clumps.get_pixel(i1, j1).r, a - i), b - j)

static func _fill(key: Vector4i, f: HeightField, r: float, y: Layer, avoid: Array[PackedFloat64Array], keep: Keep, count: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(key) * 7919 + 17
	var face := key.x % 8
	var c := y.cell
	var cu := (key.y + 0.5) * c
	var cv := (key.z + 0.5) * c
	var lim := r * PI * 0.25
	var d0 := _direction(face, clampf(cu, -lim, lim), clampf(cv, -lim, lim), r)
	var h0 := f.height(d0[0], d0[1], d0[2])
	var bp := D3.mul(d0, r + h0)
	var axes := D3.tangent_frame(d0)
	var res := {"bp": bp, "axes": axes, "n": 0, "mesh": rng.randi() % maxi(y.meshes.size(), 1), "solids": null, "tall": []}
	if y.meshes.is_empty():
		return res
	var smin := float(y.d["s"][0])
	var smax := float(y.d["s"][1])
	var pk := float(y.d["k"])
	var upmin := float(y.d.get("up", 0.45))
	var hr: Array = y.d.get("h", [-1e9, 1e9])
	var patch := float(y.d.get("patch", 0.0))
	var align := float(y.d.get("align", 0.5))
	var solid := float(y.d.get("solid", 0.0))
	var tree: bool = y.d.get("tree", false)
	var plant: bool = y.d["m"][0] is String
	var shape: Variant = y.shapes[res["mesh"]]             # stands out of the ground, in metres: how big, and what is solid
	var wide := 1.2                                        # the slope is measured so far from the middle
	var clumps: bool = shape != null or not plant
	var wind := deg_to_rad(90.0 - float(y.d.get("wind", 0.0)))
	var stray := deg_to_rad(float(y.d.get("stray", 180.0)))
	if shape != null:
		plant = false
		wide = maxf(shape["size"][0], shape["size"][2]) * 0.34
	var close: Keep = null
	if keep and D3.length(D3.sub(bp, keep.mid)) < keep.reach + c:
		close = keep
	var buf := PackedFloat32Array()
	var n := 0
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	var col: Colliders = null
	var sea_cut := 0.35 if f.sea else -1e9
	for i in count:
		var u := cu + (rng.randf() - 0.5) * c
		var v := cv + (rng.randf() - 0.5) * c
		var rs := rng.randf()
		var yaw := wind + (rng.randf() * 2.0 - 1.0) * stray
		var tilt := rng.randf()
		var tone := rng.randf()
		if absf(u) > lim or absf(v) > lim:
			continue
		if patch > 0.0:
			var here := _clump(face, u, v) if clumps else _patch(u / 37.0 + 91.0 * face, v / 37.0)
			if here * 0.65 + _patch(u / 9.0, v / 9.0 + 13.0) * 0.35 < patch * (0.75 + 0.5 * tone):
				continue
		var d := _direction(face, u, v, r)
		var h := f.height(d[0], d[1], d[2])
		if h < sea_cut or h < float(hr[0]) or h > float(hr[1]):
			continue
		var p := D3.mul(d, r + h)
		var s := smin * pow(smax / smin, pow(rs, pk))
		var room := wide * 1.5 * s if shape != null else 0.0
		var skip := false
		for a in avoid:
			var ex := p[0] - a[0]
			var ey := p[1] - a[1]
			var ez := p[2] - a[2]
			var l := a[3] + room
			if ex * ex + ey * ey + ez * ez < l * l:
				skip = true
				break
		if skip or (close and not close.clear(close.put(p), room if shape != null else s, solid > 0.0 and s > 0.65, tilt)):
			continue
		# slope from two neighbours
		var away := wide * (s if shape != null else 1.0)
		var e := away / r
		var fr := D3.tangent_frame(d)
		var dx := D3.normalized(PackedFloat64Array([d[0] + fr[0] * e, d[1] + fr[1] * e, d[2] + fr[2] * e]))
		var dz := D3.normalized(PackedFloat64Array([d[0] + fr[6] * e, d[1] + fr[7] * e, d[2] + fr[8] * e]))
		var east := f.height(dx[0], dx[1], dx[2]) - h
		var south := f.height(dz[0], dz[1], dz[2]) - h
		var sunk := 0.0
		if shape != null:                           # so big that it matters how the ground bends below it
			var wx := D3.normalized(PackedFloat64Array([d[0] - fr[0] * e, d[1] - fr[1] * e, d[2] - fr[2] * e]))
			var wz := D3.normalized(PackedFloat64Array([d[0] - fr[6] * e, d[1] - fr[7] * e, d[2] - fr[8] * e]))
			var west := f.height(wx[0], wx[1], wx[2]) - h
			var north := f.height(wz[0], wz[1], wz[2]) - h
			sunk = maxf(-minf(east + west, north + south) * 0.5, 0.0)
			if sunk > 0.5 * s:
				continue
			east = (east - west) * 0.5
			south = (south - north) * 0.5
		var nl := Vector3(-east / away, 1.0, -south / away).normalized()
		if nl.y < upmin:
			continue
		var up := Vector3.UP.lerp(nl, align).normalized()
		var b := Basis(Quaternion(Vector3.UP, up)) * Basis(Vector3.UP, yaw)
		if align > 0.0 and not plant and shape == null:
			b = b * Basis(Vector3.RIGHT, (tilt - 0.5) * 0.5)
		var loc := D3.to3(D3.xform_inv(axes, D3.sub(p, bp)))
		var sink := sunk if shape != null else 0.02 * s if plant else 0.16 * s
		loc -= up * sink
		if solid > 0.0 and (s > 0.65 or tree):
			if col == null:
				col = Colliders.new()
			var first := col.shapes.size()
			if shape != null:
				for k: Array in shape["solid"]:
					col.box(Transform3D(b, loc + b * Vector3(k[0], k[1], k[2]) * s), Vector3(k[3], k[4], k[5]) * s).natural = true
				if shape["size"][1] * s > TALL:
					(res["tall"] as Array).append([loc.x, loc.z, Vector2(shape["size"][0], shape["size"][2]).length() * 0.5 * s, first, col.shapes.size()])
			elif tree:
				col.drum(Transform3D(Basis.IDENTITY, loc), solid * s, 5.0).natural = true
			else:
				col.drum(Transform3D(Basis(Quaternion(Vector3.UP, up)), loc - up * 0.3 * s), solid * s, 0.78 * s).natural = true
				if 0.48 * s > TALL:
					(res["tall"] as Array).append([loc.x, loc.z, solid * s, first, first + 1])
		var sb := b * Basis.from_scale(Vector3(s, s * (1.0 if shape != null else lerpf(0.8, 1.15, tone)), s))
		buf.append_array([sb.x.x, sb.y.x, sb.z.x, loc.x, sb.x.y, sb.y.y, sb.z.y, loc.y, sb.x.z, sb.y.z, sb.z.z, loc.z, rs, tone, y.reach, s])
		n += 1
		var e2 := Vector3.ONE * s * (11.0 if tree else wide * 2.0 if shape != null else 1.2)
		lo = lo.min(loc - e2)
		hi = hi.max(loc + e2)
	res["n"] = n
	res["buf"] = buf
	res["solids"] = col
	res["aabb"] = AABB(lo, hi - lo) if n > 0 else AABB()
	return res
