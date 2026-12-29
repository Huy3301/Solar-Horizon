class_name Relay
extends Node3D
## An alien standing stone. Touch it and lights appear around it; catch them all before they
## fade and it gives up its shard. Its smaller cousins, the waystones, only remember something.

signal started
signal node_caught(left: int)
signal failed
signal solved
signal taken

enum State { ASLEEP, RUNNING, OPEN, DONE }

const CATCH := 1.75
const PULL := 4.4                      ## closer than this, a light comes to meet you

var body_id := ""
var state := State.ASLEEP
var count := 3
var time_left := 0.0
var time_total := 1.0
var gravity := 1.6
var caught := 0
var stone: Node3D
var nodes: Array[Node3D] = []
var shard: Node3D
var waystone := false                  ## a small one

var _mat: ShaderMaterial
var _base: Array[Vector3] = []
var _drawn: Array[Vector3] = []        ## how far each has been pulled from its place
var _lamp := 0.35
var _light: OmniLight3D
var _t := 0.0
var _orb_mat: ShaderMaterial
var _burst: GPUParticles3D
var _moving := 0.0

func setup(id: String, n: int, g: float, dust: Vector3, small := false) -> void:
	waystone = small
	body_id = id
	count = n
	gravity = g
	_moving = 1.0 if id in ["io", "titan"] else 0.0
	_mat = Props.own(Props.material(0.0, dust, {"grime": 0.15, "pulse": 1.0, "lamp": 0.35}))
	stone = Props.spawn("monolith", _mat)
	stone.scale = Vector3.ONE * size()
	add_child(stone)
	_light = OmniLight3D.new()
	_light.position = Vector3(0, 4.0, -2.6) * size()
	_light.omni_range = 16.0
	_light.light_color = Color(0.35, 0.85, 1.0)
	_light.light_energy = 0.0
	add_child(_light)
	_orb_mat = ShaderMaterial.new()
	_orb_mat.shader = load("res://shaders/orb.gdshader")
	_orb_mat.set_shader_parameter("tex_noise", load("res://assets/noise/cloud.png"))
	_burst = Fx.sparks(60, 1.1, 0.22, Color(0.45, 0.9, 1.0))
	_burst.one_shot = true
	_burst.emitting = false
	_burst.explosiveness = 0.95
	var pm := _burst.process_material as ParticleProcessMaterial
	pm.spread = 180.0
	pm.initial_velocity_min = 2.0
	pm.initial_velocity_max = 7.0
	pm.damping_min = 3.0
	pm.damping_max = 5.0
	add_child(_burst)

func size() -> float:
	return 0.58 if waystone else 1.0

func mark_done() -> void:
	state = State.DONE

## How high a jump plus jetpack comfortably reaches decides where the lights hang.
func begin() -> void:
	if state == State.RUNNING or state == State.DONE:
		return
	state = State.RUNNING
	caught = 0
	_clear_nodes()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(body_id) + 5
	var a := rng.randf() * TAU
	for i in count:
		a += TAU / count + rng.randf_range(-0.25, 0.25)
		var r := rng.randf_range(8.0, 13.0) * (1.5 if body_id == "titan" else 1.0)
		var y := lerpf(2.2, 7.5, float(i) / maxf(count - 1, 1)) * (1.25 if body_id == "titan" else 1.0)
		var p := Vector3(cos(a) * r, y, sin(a) * r)
		var ob := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.95
		sm.height = 1.9
		sm.radial_segments = 24
		sm.rings = 12
		ob.mesh = sm
		ob.material_override = _orb_mat
		ob.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ob.position = p
		ob.scale = Vector3.ONE * 0.01
		add_child(ob)
		nodes.append(ob)
		_base.append(p)
		_drawn.append(Vector3.ZERO)
	time_total = 20.0 + count * 13.0
	time_left = time_total
	started.emit()

func _clear_nodes() -> void:
	for n in nodes:
		n.queue_free()
	nodes.clear()
	_base.clear()
	_drawn.clear()

func animate(dt: float) -> void:
	_t += dt
	var goal := 0.35
	match state:
		State.RUNNING:
			goal = 0.8 + 0.3 * sin(_t * 6.0)
			for i in nodes.size():
				var b := _base[i]
				var w := _moving * 2.2
				nodes[i].position = b + _drawn[i] + Vector3(sin(_t * 0.7 + i) * w, sin(_t * 1.6 + i * 2.0) * 0.25, cos(_t * 0.6 + i * 1.7) * w)
				nodes[i].scale = nodes[i].scale.lerp(Vector3.ONE, 1.0 - exp(-dt * 5.0))
		State.OPEN:
			goal = 1.6
			if shard:
				shard.rotate_y(dt * 1.4)
				shard.position.y = lerpf(shard.position.y, 1.5 + sin(_t * 1.8) * 0.12, 1.0 - exp(-dt * 1.6))
		State.DONE:
			goal = 0.75 + 0.15 * sin(_t * 1.1)
	_lamp = lerpf(_lamp, goal, 1.0 - exp(-dt * 3.0))
	_mat.set_shader_parameter("lamp", _lamp)
	_light.light_energy = maxf(_lamp - 0.35, 0.0) * 5.0

## p: the player's chest in this node's space.
func tick(p: Vector3, dt: float) -> void:
	if state == State.RUNNING:
		time_left -= dt
		for i in range(nodes.size() - 1, -1, -1):
			var to := p - nodes[i].position
			var d := to.length()
			if d < PULL:
				_drawn[i] += to / maxf(d, 0.1) * minf(dt * (2.0 + 7.0 * (1.0 - d / PULL)), d)
			else:
				_drawn[i] = _drawn[i].move_toward(Vector3.ZERO, dt * 1.5)
			if d < CATCH:
				_burst.position = nodes[i].position
				_burst.restart()
				nodes[i].queue_free()
				nodes.remove_at(i)
				_base.remove_at(i)
				_drawn.remove_at(i)
				caught += 1
				time_left += 3.0
				node_caught.emit(nodes.size())
		if nodes.is_empty():
			_open()
		elif time_left <= 0.0:
			_clear_nodes()
			state = State.ASLEEP
			failed.emit()
	elif state == State.OPEN and shard and Vector2(p.x - shard.position.x, p.z - shard.position.z).length() < 1.7 and absf(p.y - shard.position.y) < 2.2:
		_burst.position = shard.position
		_burst.restart()
		shard.queue_free()
		shard = null
		state = State.DONE
		taken.emit()

func _open() -> void:
	state = State.OPEN
	shard = _make_echo() if waystone else make_shard()
	shard.position = Vector3(0, 6.5, -4.6)
	add_child(shard)
	solved.emit()

## What a waystone has kept: a light that wants to be touched.
func _make_echo() -> Node3D:
	var n := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.55
	sm.height = 1.1
	sm.radial_segments = 24
	sm.rings = 12
	n.mesh = sm
	n.material_override = _orb_mat
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return n

static func make_shard() -> Node3D:
	var m := Props.own(Props.material(0.0, Vector3.ZERO, {"grime": 0.0, "pulse": 1.0, "lamp": 1.3}))
	var n := Props.spawn("shard", m)
	n.scale = Vector3.ONE * 0.62
	return n

## The nearest light still hanging, for the marker.
func nearest(p: Vector3) -> Vector3:
	var best := Vector3.INF
	var bd := INF
	for n in nodes:
		var d := n.position.distance_to(p)
		if d < bd:
			bd = d
			best = n.position
	return best
