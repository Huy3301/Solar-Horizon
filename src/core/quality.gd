class_name Quality
## Graphics level, and a governor that keeps the phone cool and the frame rate steady.
##
## Resolution scale is the first thing to give: it follows a slow average of frame time and
## Android's thermal headroom forecast, so quality drifts down gently instead of the phone
## throttling hard a few minutes in. If a phone cannot keep up even then, "auto" moves one level
## down and remembers it: the name of the GPU is only a first guess.

const LEVELS := ["low", "medium", "high", "ultra"]
## msaa: 4x costs a phone little, because it is worked out in the memory of the graphics chip and never leaves it. It is
## what keeps struts, masts and blades of grass from crawling, above all at a low resolution scale.
const SET := {
	"low":    {"scale": 0.60, "msaa": 1, "shadow": 1024, "soft": 1, "quads": 64, "haze": 4, "tshadow": 3, "shade": 48, "scatter": 0.35, "clouds": 1, "lod": 1.4},
	"medium": {"scale": 0.72, "msaa": 2, "shadow": 2048, "soft": 2, "quads": 80, "haze": 5, "tshadow": 5, "shade": 64, "scatter": 0.65, "clouds": 2, "lod": 1.0},
	"high":   {"scale": 0.85, "msaa": 2, "shadow": 4096, "soft": 2, "quads": 96, "haze": 6, "tshadow": 6, "shade": 64, "scatter": 1.0, "clouds": 3, "lod": 1.0},
	"ultra":  {"scale": 1.00, "msaa": 2, "shadow": 4096, "soft": 3, "quads": 128, "haze": 8, "tshadow": 8, "shade": 96, "scatter": 1.35, "clouds": 4, "lod": 0.8}}

static var level := "high"
static var scale := 0.85               ## what the governor currently allows
static var _slow := 0.0
static var _good := 0.0
static var _avg := 0.0
static var _therm := 0.0
static var _pm: Object
static var _pm_tried := false
static var headroom := 0.0
static var _built := ""                ## what the shaders on the graphics chip were built for
static var note := ""                  ## what the title screen has to say about a step back
static var _trial := 0.0
const TRIAL := 12.0                    ## seconds of pictures after which a level counts as survived
static var plain_shadows := mixes_up_samplers(RenderingServer.get_video_adapter_name())

static func opt(k: String) -> Variant:
	return SET[level][k]

static func detect() -> String:
	if Settings.tuned in LEVELS:
		return Settings.tuned
	if not OS.has_feature("mobile"):
		return "high"
	var gpu := RenderingServer.get_video_adapter_name().to_lower()
	var ram := int(OS.get_memory_info().get("physical", 0)) / 1073741824.0
	var digits := RegEx.create_from_string("[0-9]{3,4}").search(gpu)
	var n := digits.get_string().to_int() if digits else 0
	if gpu.contains("adreno"):
		if n >= 740 and ram > 7.0:
			return "high"
		return "medium" if n >= 640 else "low"
	if gpu.contains("xclipse"):
		return "high" if n >= 940 else "medium"
	if gpu.contains("immortalis"):
		return "high"
	if gpu.contains("mali"):
		return "medium" if n >= 710 or (n >= 76 and n < 100) else "low"
	return "medium" if ram > 5.5 else "low"

## The driver of Adreno 8xx now and then reads a shadow map with the sampler of a picture, and blocks of ground flicker.
## There World asks for shadows that are read like pictures. tools/patch_engine.py has the story.
static func mixes_up_samplers(gpu: String) -> bool:
	var m := RegEx.create_from_string("(?i)adreno\\D*(\\d+)").search(gpu)
	return m != null and m.get_string(1).to_int() >= 800

## A driver can choke on a level, and the level is remembered: the game would then die at every start, and nobody could
## get to the settings. So what is being tried is written down before anything is drawn, and crossed out when it went
## well. If two starts in a row die, or one right after a new choice in the settings, the game steps back by itself.
static func begin() -> void:
	if Settings.trying != "":
		Settings.tries += 1
		if Settings.tries >= 2:
			_step_back()
	if Settings.no_plain:
		plain_shadows = false
	refresh()
	_try(level + (" plain" if plain_shadows else ""), Settings.tries)

static func _try(what: String, strikes: int) -> void:
	Settings.trying = what
	Settings.tries = strikes
	Settings.save()
	_trial = TRIAL

## Every frame. A very long one does not say more than a short one.
static func survive(dt: float) -> void:
	if _trial > 0.0:
		_trial -= minf(dt, 0.5)
		if _trial <= 0.0:
			survived()

## Also when the player leaves in the usual way: whoever can do that has seen something.
static func survived() -> void:
	_trial = 0.0
	if Settings.trying != "" or Settings.tries != 0:
		Settings.trying = ""
		Settings.tries = 0
		Settings.save()

static func _step_back() -> void:
	var was := LEVELS.find(Settings.trying.get_slice(" ", 0))
	if Settings.trying.ends_with(" plain"):        # hardly any phone reads shadows that way, so this is a suspect, too
		Settings.no_plain = true
	Settings.tuned = LEVELS[maxi(mini(was - 1, LEVELS.find(detect())), 0)]
	Settings.quality = "auto"
	Settings.tries = 0
	note = "The game stopped too early last time, so its graphics are on %s now. You can change that in the settings." % Settings.tuned.capitalize()

static func refresh() -> void:
	level = Settings.quality if Settings.quality in LEVELS else detect()
	scale = SET[level]["scale"]

static func apply_world(w: World) -> void:
	refresh()
	_world_opts(w)

static func _world_opts(w: World) -> void:
	w.quality["terrain_quads"] = opt("quads")
	w.quality["haze_steps"] = opt("haze")
	w.quality["terrain_shadow_steps"] = opt("tshadow")
	w.quality["shade_pixels"] = opt("shade")
	w.quality["cloud_layers"] = opt("clouds")

## After a change in the settings screen, or, with in_play, when the governor steps down.
static func apply_all(w: World, v: Viewport, in_play := false) -> void:
	var was := level
	var before := scale
	refresh()
	if in_play or level == was:            # what the phone could do so far still holds: more has to be earned (see watch)
		scale = minf(before, scale)
	if level != was and not in_play:
		note = ""
		Settings.no_plain = false
		_try(level, 1)
	var fresh := apply_view(v, in_play)
	if level != was:
		_world_opts(w)
		w.rebuild_terrain()
		w.quality_changed.emit()
	if fresh:
		Warmup.start(w)

## True when every shader has to be built anew. Smoothing of edges and shadows does that, and it stops a phone for a
## moment, so in play they stay as they are until the next start.
static func apply_view(v: Viewport, in_play := false) -> bool:
	v.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	v.scaling_3d_scale = scale
	v.mesh_lod_threshold = opt("lod")
	RenderingServer.directional_shadow_atlas_set_size(opt("shadow"), true)
	Engine.max_fps = Settings.fps
	var want := "%d %d" % [opt("msaa"), opt("soft")]
	if in_play or want == _built:
		return false
	_built = want
	v.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][opt("msaa")]
	RenderingServer.directional_soft_shadow_filter_set_quality(opt("soft"))
	return true

## Call every frame with the real, unclamped frame time.
static func govern(v: Viewport, dt: float, w: World) -> void:
	if not OS.has_feature("mobile") or dt > 0.4:
		return
	if watch(dt):
		v.scaling_3d_scale = scale
	elif _slow > 9.0 and not _hot() and Settings.quality == "auto" and level != "low":
		_slow = 0.0
		Settings.tuned = LEVELS[LEVELS.find(level) - 1]
		Settings.save()
		apply_all(w, v, true)

static func _hot() -> bool:
	return headroom > 0.92

## Follows the frame time; true when the resolution scale should change.
static func watch(dt: float) -> bool:
	var goal := 1.0 / Settings.fps
	_avg = lerpf(_avg if _avg > 0.0 else dt, dt, 0.03)
	_therm -= dt
	if _therm <= 0.0:
		_therm = 10.0
		headroom = _thermal()
	if _avg > goal * 1.16 or _hot():
		_slow += dt
		_good = 0.0
	elif _avg < goal * 1.05 and headroom < 0.80:
		_good += dt
		_slow = maxf(_slow - dt, 0.0)
	var top: float = SET[level]["scale"]
	if _slow > 3.0 and scale > 0.5:
		scale = maxf(scale - 0.08, 0.5)
		_slow = 0.0
		return true
	elif _good > 25.0 and scale < top:
		scale = minf(scale + 0.05, top)
		_good = 0.0
		return true
	return false

## 0 = cool, 1 = about to throttle severely; forecast for 10 s from now.
static func _thermal() -> float:
	if not _pm_tried:
		_pm_tried = true
		if Engine.has_singleton("AndroidRuntime"):
			var rt := Engine.get_singleton("AndroidRuntime")
			var ctx: Object = rt.call("getApplicationContext")
			if ctx:
				_pm = ctx.call("getSystemService", "power")
	if _pm == null:
		return 0.0
	var h: Variant = _pm.call("getThermalHeadroom", 10)
	return float(h) if (h is float or h is int) and is_finite(float(h)) else 0.0
