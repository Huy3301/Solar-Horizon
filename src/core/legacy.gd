class_name Legacy
extends RefCounted
## What the first version of the game (0.1) has left behind in save_data.json. That journey cannot go on: the story, the
## places and the ship are all new. But the ore, the equipment there still is, and what had been discovered come along
## when a new journey begins. Once.

const ORE := {"iron_ore": ["iron", 1], "steel_plate": ["iron", 2], "carbon": ["carbon", 1], "ice": ["ice", 1], "he3": ["helium", 1]}
const GEAR := {"mining_speed": "laser", "suit_o2_tank": "oxygen", "ship_fuel_tank": "engine"}
const MOST := 99                       ## of each ore

static func _files() -> Array[String]:
	return [GameState.folder + "save_data.json", GameState.folder + "save_data.json.bak"]

static func _read() -> Dictionary:
	for p in _files():
		if not FileAccess.file_exists(p):
			continue
		var j := JSON.new()
		if j.parse(FileAccess.get_file_as_string(p)) == OK and j.data is Dictionary:
			return j.data
	return {}

static func there() -> bool:
	return not _read().is_empty()

static func _part(d: Dictionary, k: String) -> Dictionary:
	return d[k] if d.get(k) is Dictionary else {}

static func _whole(v: Variant) -> int:
	return maxi(int(v), 0) if v is float or v is int else 0

## Puts it aboard. Says what came along, or nothing if there was nothing.
static func hand_over(s: GameState) -> String:
	var d := _read()
	if d.is_empty():
		return ""
	var old := _part(d, "player")                      # an older shape of the same file
	var got: Array[String] = []
	var hold := _part(d, "inventory") if not _part(d, "inventory").is_empty() else _part(old, "inventory")
	hold = _part(hold, "items") if hold.has("items") else hold
	for k: String in ORE:
		var n := mini(_whole(hold.get(k)) * int(ORE[k][1]), MOST - s.count(ORE[k][0]))
		if n > 0:
			s.items[ORE[k][0]] = s.count(ORE[k][0]) + n
	for id: String in s.items:
		if s.count(id) > 0:
			got.append("%d %s" % [s.count(id), Db.item(id)["name"]])
			s.codex[id] = true
	var gear := _part(d, "unlocked_upgrades") if not _part(d, "unlocked_upgrades").is_empty() else _part(old, "upgrades")
	for k: String in GEAR:
		var id: String = GEAR[k]
		var t := mini(_whole(gear.get(k)), (Db.upgrade(id)["tiers"] as Array).size() - 1)
		if t > s.tier(id):
			s.tiers[id] = t
			got.append(str(Db.upgrade(id)["name"]).to_lower())
	var seen := _part(d, "discoveries") if not _part(d, "discoveries").is_empty() else _part(old, "discoveries")
	for k: String in seen:
		var where: String = str((seen[k] as Dictionary).get("planet_id", "")).to_lower() if seen[k] is Dictionary else ""
		if Db.table("worlds").has(where) and not Db.codex(where).is_empty():
			s.codex[where] = true
	for p in _files():
		if FileAccess.file_exists(p):
			DirAccess.rename_absolute(ProjectSettings.globalize_path(p), ProjectSettings.globalize_path(p + ".done"))
	return ", ".join(got)
