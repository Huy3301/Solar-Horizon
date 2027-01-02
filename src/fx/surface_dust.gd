class_name SurfaceDust
extends Node3D
## Drifting banks close to the ground and small ballistic sprays under the boots.
## All emitters are reused. Far from the surface they stay off.

var bank := MeshInstance3D.new()
var _bank_mat := ShaderMaterial.new()
var wind: GPUParticles3D
var _sprays: Array[GPUParticles3D] = []
var _next := 0
var _body := ""

func _ready() -> void:
	var sheet := PlaneMesh.new()
	sheet.subdivide_width = 1
	sheet.subdivide_depth = 19
	_bank_mat.shader = load("res://shaders/dust_bank.gdshader")
	_bank_mat.set_shader_parameter("tex_noise", load("res://assets/noise/cloud.png"))
	sheet.material = _bank_mat
	bank.mesh = sheet
	bank.custom_aabb = AABB(Vector3(-3300, -265, -1900), Vector3(6600, 800, 2100))
	bank.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bank.visible = false
	add_child(bank)
	wind = Fx.puffs(38, 3.6, 7.5)
	wind.emitting = false
	wind.visible = false
	var m := wind.process_material as ParticleProcessMaterial
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	m.emission_box_extents = Vector3(17, 0.65, 25)
	m.direction = Vector3(1.0, 0.045, 0.0)
	m.spread = 4.0
	m.initial_velocity_min = 4.0
	m.initial_velocity_max = 7.0
	m.angular_velocity_min = -9.0
	m.angular_velocity_max = 9.0
	add_child(wind)
	for i in 3:
		var p := Fx.puffs(9, 0.72, 0.18)
		p.emitting = false
		p.one_shot = true
		p.explosiveness = 0.95
		p.local_coords = true
		var shot := p.process_material as ParticleProcessMaterial
		shot.direction = Vector3(0.0, 0.7, 0.9)
		shot.spread = 33.0
		shot.initial_velocity_min = 0.45
		shot.initial_velocity_max = 1.0
		shot.scale_curve = Fx.curve([[0.0, 0.6], [0.55, 1.0], [1.0, 0.35]])
		var mat := p.draw_pass_1.surface_get_material(0) as ShaderMaterial
		mat.set_shader_parameter("dense", 0.78)
		mat.set_shader_parameter("near_fade", Vector2(0.25, 1.6))
		add_child(p)
		_sprays.append(p)

func boot(world: World, at: Vector3, face: Vector3, side: float) -> void:
	if world.ref.id not in ["moon", "mars", "mercury", "pluto"] or Quality.level == "low":
		return
	var up := world.up_at(at)
	var p := _sprays[_next]
	_next = (_next + 1) % _sprays.size()
	p.transform = Transform3D(Basis.looking_at(face.rotated(up, side * 0.24), up), at + up * 0.035)
	var m := p.process_material as ParticleProcessMaterial
	m.gravity = Vector3.DOWN * world.ref.gravity
	var mat := p.draw_pass_1.surface_get_material(0) as ShaderMaterial
	mat.set_shader_parameter("color", world.dust_color() * 1.7)
	p.restart()

func reset() -> void:
	wind.emitting = false
	wind.visible = false
	_body = ""
	for p in _sprays:
		p.emitting = false
		p.visible = false

func tick(world: World, eye: Vector3) -> void:
	var id := world.ref.id
	if _body != id:
		reset()
		_body = id
		for p in _sprays:
			p.visible = true
	var over := world.camera_alt - world.camera_ground
	_bank(world, eye, over)
	var active := world.gust > 0.0 and over < 55.0 and Quality.level != "low"
	if not active:
		if wind.visible:
			wind.visible = false
			wind.emitting = false
		return
	var up := world.up_at(eye)
	var dir := world.front.wind if world.front.active else world.north_at(eye).rotated(up, -0.8)
	var ground := eye - up * over
	wind.transform = Transform3D(Basis(dir, up, dir.cross(up)).orthonormalized(), ground + up * 1.12 - dir * 11.0)
	var mat := wind.draw_pass_1.surface_get_material(0) as ShaderMaterial
	mat.set_shader_parameter("ground", Vector4(up.x, up.y, up.z, -ground.dot(up)))
	mat.set_shader_parameter("dense", world.gust * (0.36 if id == "mars" else 0.23) * (1.0 - smoothstep(18.0, 55.0, over)))
	wind.amount_ratio = 0.5 if Quality.level == "medium" else 1.0
	if not wind.visible:
		mat.set_shader_parameter("color", world.dust_color() * (1.4 if id == "mars" else 1.8))
		wind.visible = true
		wind.restart()

func _bank(w: World, eye: Vector3, over: float) -> void:
	var f := w.front
	bank.visible = false
	if not f.active or Quality.level == "low":
		return
	var opacity := f.strength * (1.0 - smoothstep(1950.0, 2750.0, absf(f.distance)))
	opacity *= (1.0 - smoothstep(1200.0, 2400.0, over)) * (1.0 - smoothstep(0.0, 0.62, f.intensity))
	if opacity < 0.01:
		return
	var up := w.up_at(eye)
	var across := up.cross(f.wind)
	var at := eye + f.wind * (f.distance / f.projection)
	bank.transform = Transform3D(Basis(across, up, f.wind), w.surface_point(at))
	# The material follows the terrain when the camera strafes and the origin changes.
	_bank_mat.set_shader_parameter("light", w.bank_light)
	_bank_mat.set_shader_parameter("across", f.across)
	_bank_mat.set_shader_parameter("roll", fposmod(w.sol.time / 68.0, 1.0))
	_bank_mat.set_shader_parameter("opacity", opacity)
	bank.visible = true
