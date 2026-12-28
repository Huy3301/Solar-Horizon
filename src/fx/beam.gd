class_name Beam
extends Node3D
## The mining beam: a bright core, sparks where it bites, and a light.

var _core: MeshInstance3D
var _mat: ShaderMaterial
var _sparks: GPUParticles3D
var _dust: GPUParticles3D
var _light: OmniLight3D
var _on := 0.0

func _ready() -> void:
	top_level = true
	_core = MeshInstance3D.new()
	var cy := CylinderMesh.new()
	cy.top_radius = 0.05
	cy.bottom_radius = 0.05
	cy.height = 1.0
	cy.radial_segments = 10
	cy.rings = 0
	cy.cap_top = false
	cy.cap_bottom = false
	_core.mesh = cy
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://shaders/beam.gdshader")
	_core.material_override = _mat
	_core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_core)
	_sparks = Fx.sparks(40, 0.6, 0.11, Color(1.0, 0.72, 0.35))
	var pm := _sparks.process_material as ParticleProcessMaterial
	pm.spread = 75.0
	pm.initial_velocity_min = 2.0
	pm.initial_velocity_max = 6.5
	add_child(_sparks)
	_dust = Fx.puffs(18, 1.3, 1.1)
	var pd := _dust.process_material as ParticleProcessMaterial
	pd.spread = 60.0
	pd.initial_velocity_min = 0.6
	pd.initial_velocity_max = 1.8
	add_child(_dust)
	_light = OmniLight3D.new()
	_light.omni_range = 7.0
	_light.light_color = Color(1.0, 0.72, 0.4)
	add_child(_light)
	visible = false

func show_beam(a: Vector3, b: Vector3, up: Vector3, gravity: float, color: Color, dust: Vector3, dt: float) -> void:
	visible = true
	_on = minf(_on + dt * 8.0, 1.0)
	var d := b - a
	var l := maxf(d.length(), 0.05)
	var y := d / l
	var x := y.cross(up if absf(y.dot(up)) < 0.95 else Vector3(0.3, 0.1, 0.9)).normalized()
	_core.global_transform = Transform3D(Basis(x, y * l, x.cross(y)), a + d * 0.5)
	_mat.set_shader_parameter("tint", Vector3(color.r, color.g, color.b))
	_mat.set_shader_parameter("len", l)
	var hit := b - y * 0.25
	_sparks.global_position = hit
	_dust.global_position = hit
	_light.global_position = hit - y * 0.6 + up * 0.3
	_light.light_energy = _on * (3.0 + randf() * 1.6)
	var pm := _sparks.process_material as ParticleProcessMaterial
	pm.direction = (up * 0.8 - y).normalized()
	pm.gravity = -up * gravity
	(_dust.process_material as ParticleProcessMaterial).direction = up
	((_dust.draw_pass_1 as QuadMesh).material as ShaderMaterial).set_shader_parameter("color", dust)
	_sparks.emitting = true
	_dust.emitting = true
	_core.visible = true

func hide_beam() -> void:
	_on = 0.0
	_core.visible = false
	_light.light_energy = 0.0
	_sparks.emitting = false
	_dust.emitting = false
