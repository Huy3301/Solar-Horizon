class_name Settings
## Player preferences, kept in user://settings.cfg.


static var quality := "auto"           ## auto, low, medium, high, ultra
static var fps := 60
static var music := 0.7
static var sfx := 0.9
static var voice_blips := true
static var look := 1.0
static var invert_fly := false         ## true: push forward to dive
static var invert_look := false
static var haptics := true
static var shake := true
static var ui_scale := 1.0
static var auto_level := true
static var cockpit := false
static var tuned := ""                 ## the level "auto" settled on, once this phone has been measured
# The three below belong to Quality.begin(): what it is trying, how often that went wrong, and what it gave up.
static var trying := ""
static var tries := 0
static var no_plain := false
static var _loaded := false

const KEYS := ["quality", "fps", "music", "sfx", "voice_blips", "look", "invert_fly", "invert_look", "haptics", "shake", "ui_scale", "auto_level", "cockpit", "tuned", "trying", "tries", "no_plain"]

static func get_value(k: String) -> Variant:
	match k:
		"quality": return quality
		"fps": return fps
		"music": return music
		"sfx": return sfx
		"voice_blips": return voice_blips
		"look": return look
		"invert_fly": return invert_fly
		"invert_look": return invert_look
		"haptics": return haptics
		"shake": return shake
		"ui_scale": return ui_scale
		"auto_level": return auto_level
		"cockpit": return cockpit
		"tuned": return tuned
		"trying": return trying
		"tries": return tries
		"no_plain": return no_plain
	return null

static func set_value(k: String, v: Variant) -> void:
	match k:
		"quality": quality = str(v)
		"fps": fps = int(v)
		"music": music = float(v)
		"sfx": sfx = float(v)
		"voice_blips": voice_blips = bool(v)
		"look": look = float(v)
		"invert_fly": invert_fly = bool(v)
		"invert_look": invert_look = bool(v)
		"haptics": haptics = bool(v)
		"shake": shake = bool(v)
		"ui_scale": ui_scale = float(v)
		"auto_level": auto_level = bool(v)
		"cockpit": cockpit = bool(v)
		"tuned": tuned = str(v)
		"trying": trying = str(v)
		"tries": tries = int(v)
		"no_plain": no_plain = bool(v)

static func load_all() -> void:
	if _loaded:
		return
	_loaded = true
	var c := ConfigFile.new()
	if c.load(GameState.folder + "settings.cfg") != OK:
		return
	for k: String in KEYS:
		if c.has_section_key("s", k):
			var v: Variant = c.get_value("s", k)
			if typeof(v) == typeof(get_value(k)):
				set_value(k, v)
	if quality not in ["auto", "low", "medium", "high", "ultra"]:
		quality = "auto"
	fps = 30 if fps < 45 else (60 if fps < 100 else 120)

static func save() -> void:
	var c := ConfigFile.new()
	for k: String in KEYS:
		c.set_value("s", k, get_value(k))
	c.save(GameState.folder + "settings.cfg")

## One short tap, if the player likes that.
static func buzz(ms: int, strength := 0.5) -> void:
	if haptics and OS.has_feature("mobile"):
		Input.vibrate_handheld(ms, strength)
