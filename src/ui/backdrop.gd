class_name Backdrop
extends ColorRect
## What lay on the screen when a menu opened, soft and dark, as if seen through frosted glass. It is taken once: as long
## as the menu is open the world behind it is not drawn at all, and the phone stays cool.

const WIDE := 320                      ## pixels: soft pictures need no more

var _view: SubViewport
var _blur: ShaderMaterial
var _mat: ShaderMaterial

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view = SubViewport.new()
	_view.size = Vector2i(WIDE, 144)
	_view.disable_3d = true
	_view.gui_disable_input = true
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var r := ColorRect.new()
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_blur = ShaderMaterial.new()
	_blur.shader = load("res://shaders/blur.gdshader")
	r.material = _blur
	_view.add_child(r)
	add_child(_view)
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://shaders/menu_bg.gdshader")
	material = _mat

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_mat.set_shader_parameter("picture", _view.get_texture())

func take() -> void:
	var from := get_viewport()
	var s := from.get_visible_rect().size
	_view.size = Vector2i(WIDE, clampi(roundi(WIDE * s.y / maxf(s.x, 1.0)), 90, WIDE))
	_blur.set_shader_parameter("screen", from.get_texture())
	_blur.set_shader_parameter("aspect", s.x / maxf(s.y, 1.0))
	_view.render_target_update_mode = SubViewport.UPDATE_ONCE
