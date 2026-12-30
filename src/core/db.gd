class_name Db
## Read-only game data from res://data.

static var _cache: Dictionary = {}

static func table(name: String) -> Dictionary:
	if not _cache.has(name):
		_cache[name] = JSON.parse_string(FileAccess.get_file_as_string("res://data/%s.json" % name))
	return _cache[name]

static func item(id: String) -> Dictionary:
	return table("items")[id]

static func item_color(id: String) -> Color:
	return Color(item(id)["color"])

static func upgrade(id: String) -> Dictionary:
	return table("upgrades")[id]

static func codex(id: String) -> Dictionary:
	return table("codex").get(id, {})

static func site(body: String) -> Dictionary:
	return table("sites").get(body, {})

## Worlds with a place to land, and among them those with a survey run or with a waystone.
static func landings() -> Array:
	return table("sites").keys()

static func expeditions() -> Array:
	return landings().filter(func(b: String) -> bool: return site(b).has("expedition"))

static func runs() -> Array:
	return landings().filter(func(b: String) -> bool: return site(b).has("run"))

static func waystones() -> Array:
	return landings().filter(func(b: String) -> bool: return site(b).has("echo"))

static func shards() -> int:
	return steps().filter(func(s: Dictionary) -> bool: return s["kind"] == "relay").size()

static func steps() -> Array:
	return table("story")["steps"]

static func step_index(id: String) -> int:
	var s := steps()
	for i in s.size():
		if s[i]["id"] == id:
			return i
	return -1

## Drive tier needed to reach a world.
static func drive_tier(body: String) -> int:
	match body:
		"earth", "moon":
			return 0
		"mercury", "venus", "mars", "sun":
			return 1
		"jupiter", "io", "europa", "ganymede", "callisto":
			return 2
		"saturn", "titan", "enceladus", "uranus":
			return 3
	return 4

## 12400 -> "12.4 km"; game metres are shown as real ones near the ground and as true
## astronomical distances (x50) once in space.
static func distance_text(m: float, space := false) -> String:
	if space:
		var km := m / SolarSystem.KM
		if km > 0.1 * SolarSystem.AU_KM:
			return "%.1f AU" % (km / SolarSystem.AU_KM)
		if km > 1.0e6:
			return "%.1f M km" % (km / 1.0e6)
		return "%s km" % group_digits(roundi(km))
	if m >= 10000.0:
		return "%.0f km" % (m / 1000.0)
	if m >= 1000.0:
		return "%.1f km" % (m / 1000.0)
	return "%d m" % roundi(m)

static func eta_text(seconds: float) -> String:
	var left := maxi(1, ceili(seconds))
	return "%d:%02d" % [left / 60, left % 60]

static func group_digits(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(s.length() - 3)
	return ("-" if n < 0 else "") + s + out
