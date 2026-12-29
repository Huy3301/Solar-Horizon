class_name Wordmark
extends Control
## The name of the game over a thin horizon, with the first light on it.

var px := 46
var centred := false
var progress := -1.0                   ## 0..1: the light has come so far along the line

func _init(px_ := 46, centred_ := false) -> void:
	px = px_
	centred = centred_
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(wide(), px * 1.75)

func wide() -> float:
	return _font().get_string_size("SOLAR HORIZON", HORIZONTAL_ALIGNMENT_LEFT, -1, px).x - _gap()

func _gap() -> int:
	return roundi(px * 0.30)

func _font() -> Font:
	return Look.spaced("light", _gap())

func _draw() -> void:
	var w := wide()
	var x := (size.x - w) * 0.5 if centred else 0.0
	var top := (size.y - px * 1.75) * 0.5 if centred else 0.0
	draw_string(_font(), Vector2(x, top + px * 0.98), "SOLAR HORIZON", HORIZONTAL_ALIGNMENT_LEFT, -1, px, Look.INK)
	# the limb of a world: so big that it is almost straight
	var y := top + px * 1.42
	var bow := px * 0.16
	var line := PackedVector2Array()
	var cols := PackedColorArray()
	var lit := progress if progress >= 0.0 else 0.76
	for i in 97:
		var t := i / 96.0
		var u := t * 2.0 - 1.0
		line.append(Vector2(x + w * t, y + bow * u * u))
		var near := exp(-pow((t - lit) * 5.0, 2.0))
		cols.append(Color(Look.INK.lerp(Look.ORANGE, near), (0.22 + 0.78 * near) * smoothstep(0.0, 0.10, t) * smoothstep(1.0, 0.90, t)))
	draw_polyline_colors(line, cols, 1.8, true)
	var u := lit * 2.0 - 1.0
	var sun := Vector2(x + w * lit, y + bow * u * u)
	Look.disc(self, "halo", sun, px * 0.10, Color(Look.ORANGE, 0.9))
	Look.disc(self, "disc", sun, px * 0.075, Color(1.0, 0.90, 0.76))
