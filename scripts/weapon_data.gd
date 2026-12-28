extends RefCounted

## Каталог оружия. Все характеристики берутся из res://data/weapons.json
## (редактируется без изменения кода). Множители урона по частям тела —
## в res://data/debuffs.json (scripts/debuff_data.gd).

const DEBUFFS := preload("res://scripts/debuff_data.gd")
const PATH := "res://data/weapons.json"

const DEFAULT_ORDER: Array[String] = ["pistol", "smg", "shotgun", "rifle", "sniper"]

## Резервная копия на случай, если data/weapons.json отсутствует или повреждён.
const FALLBACK_WEAPONS := {
	"pistol": {
		"name": "Пистолет P-9", "category": "ПИСТОЛЕТЫ", "slot": "secondary",
		"weight": 0.95, "ads_fov": 90.0,
		"damage": 18.0, "pellets": 1, "spread_deg": 0.0,
		"hip_spread_deg": 0.85, "move_spread_deg": 0.9, "air_spread_deg": 2.4, "automatic": false,
		"head_multiplier": 3.0, "fire_rate": 5.5, "magazine": 12, "reserve": 36,
		"reload_time": 1.4, "chamber": true, "recoil_pitch": 0.55, "recoil_yaw": 0.16,
		"recoil_back": 0.6, "camera_recoil": 0.32, "aim_recoil_pitch_deg": 0.8, "aim_recoil_yaw_deg": 0.25,
		"description": "Стартовый пистолет. Точен в голову (×3).",
		"sound": {"profile": "pistol", "shell": "pistol", "loudness_db": -3.0, "pitch": 1.0},
	},
	"smg": {
		"name": "ПП «Вектор»", "category": "ПИСТОЛЕТЫ-ПУЛЕМЁТЫ", "slot": "primary",
		"weight": 2.5, "ads_fov": 86.0,
		"damage": 16.0, "pellets": 1, "spread_deg": 0.0,
		"hip_spread_deg": 1.15, "move_spread_deg": 1.2, "air_spread_deg": 2.8, "automatic": true,
		"head_multiplier": 1.7, "fire_rate": 11.0, "magazine": 25, "reserve": 75,
		"reload_time": 2.2, "chamber": true, "recoil_pitch": 0.55, "recoil_yaw": 0.2,
		"recoil_back": 0.65, "camera_recoil": 0.36, "aim_recoil_pitch_deg": 0.4, "aim_recoil_yaw_deg": 0.28,
		"description": "Скорострельный, небольшой урон, дёшевый.",
		"sound": {"profile": "smg", "shell": "smg", "loudness_db": -7.0, "pitch": 1.0},
	},
	"shotgun": {
		"name": "Дробовик «Кулак»", "category": "ДРОБОВИКИ", "slot": "primary",
		"weight": 3.3, "ads_fov": 84.0,
		"damage": 12.0, "pellets": 8, "spread_deg": 3.4,
		"hip_spread_deg": 0.55, "move_spread_deg": 0.8, "air_spread_deg": 2.0, "automatic": true,
		"head_multiplier": 1.5, "fire_rate": 1.3, "magazine": 6, "reserve": 24,
		"reload_time": 2.6, "chamber": false, "recoil_pitch": 1.6, "recoil_yaw": 0.35,
		"recoil_back": 1.4, "camera_recoil": 0.9, "aim_recoil_pitch_deg": 3.0, "aim_recoil_yaw_deg": 0.6,
		"description": "Дробь 8×12 в упор, разброс, медленная перезарядка.",
		"sound": {"profile": "shotgun", "shell": "shotgun", "loudness_db": 1.5, "pitch": 1.0},
	},
	"rifle": {
		"name": "Винтовка АК", "category": "ВИНТОВКИ", "slot": "primary",
		"weight": 3.7, "ads_fov": 80.0,
		"damage": 30.0, "pellets": 1, "spread_deg": 0.0,
		"hip_spread_deg": 1.05, "move_spread_deg": 1.1, "air_spread_deg": 2.9, "automatic": true,
		"head_multiplier": 2.5, "fire_rate": 8.0, "magazine": 30, "reserve": 90,
		"reload_time": 2.0, "chamber": true, "recoil_pitch": 0.85, "recoil_yaw": 0.22,
		"recoil_back": 0.9, "camera_recoil": 0.55, "aim_recoil_pitch_deg": 0.65, "aim_recoil_yaw_deg": 0.28,
		"description": "Универсальная штурмовая винтовка.",
		"sound": {"profile": "rifle", "shell": "rifle", "loudness_db": 0.5, "pitch": 1.0},
	},
	"sniper": {
		"name": "Снайперка СВ", "category": "СНАЙПЕРСКИЕ ВИНТОВКИ", "slot": "primary",
		"weight": 4.4, "ads_fov": 82.0, "scope_zoom": 3.0, "scope_zoom_steps": [1.5, 2.0, 3.0],
		"damage": 80.0, "pellets": 1, "spread_deg": 0.0,
		"hip_spread_deg": 2.3, "move_spread_deg": 1.8, "air_spread_deg": 4.5, "automatic": true,
		"head_multiplier": 3.0, "fire_rate": 0.9, "magazine": 5, "reserve": 20,
		"reload_time": 2.8, "chamber": true, "recoil_pitch": 2.4, "recoil_yaw": 0.4,
		"recoil_back": 1.9, "camera_recoil": 1.3, "aim_recoil_pitch_deg": 3.2, "aim_recoil_yaw_deg": 0.5,
		"description": "80 урона в корпус, 240 в голову — почти ваншот.",
		"sound": {"profile": "sniper", "shell": "sniper", "loudness_db": 2.0, "pitch": 1.0},
	},
}

static var _weapons: Dictionary = {}
static var _order: Array[String] = []


## Сбросить кэш и перечитать data/weapons.json (например, после правки баланса).
static func reload() -> void:
	_weapons = {}
	_order = []


static func _ensure_loaded() -> void:
	if not _weapons.is_empty():
		return
	var raw: Dictionary = {}
	var raw_order: Array = []
	if FileAccess.file_exists(PATH):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		if parsed is Dictionary and parsed.get("weapons") is Dictionary:
			raw = parsed["weapons"]
			if parsed.get("order") is Array:
				raw_order = parsed["order"]
	if raw.is_empty():
		raw = FALLBACK_WEAPONS
		raw_order = DEFAULT_ORDER
	for item in raw_order:
		var id := str(item)
		if raw.has(id) and not _order.has(id):
			_order.append(id)
	for id in raw.keys():
		if raw[id] is Dictionary:
			var key := str(id)
			_weapons[key] = _normalize(key, raw[id])
			if not _order.has(key):
				_order.append(key)
	if _weapons.is_empty():
		# Совсем крайний случай — не оставить игру без оружия.
		for id in FALLBACK_WEAPONS.keys():
			_weapons[id] = _normalize(id, FALLBACK_WEAPONS[id])
			_order.append(id)


static func _normalize(id: String, entry: Dictionary) -> Dictionary:
	var w: Dictionary = entry.duplicate(true)
	w["id"] = str(w.get("id", id))
	w["name"] = str(w.get("name", id))
	w["category"] = str(w.get("category", "ОРУЖИЕ"))
	w["slot"] = str(w.get("slot", "primary"))
	w["weight"] = maxf(float(w.get("weight", 3.0)), 0.05)
	w["ads_fov"] = clampf(float(w.get("ads_fov", 82.0)), 20.0, 120.0)
	var scope_zoom := maxf(float(w.get("scope_zoom", 0.0)), 0.0)
	var steps: Array = []
	var raw_steps = w.get("scope_zoom_steps", [])
	if raw_steps is Array:
		for z in raw_steps:
			var zv := float(z)
			if zv > 0.0 and not steps.has(zv):
				steps.append(zv)
	if scope_zoom > 0.0 and not steps.has(scope_zoom):
		steps.append(scope_zoom)
	steps.sort()
	if scope_zoom <= 0.0 and not steps.is_empty():
		scope_zoom = float(steps[steps.size() - 1])
	w["scope_zoom"] = scope_zoom
	w["scope_zoom_steps"] = steps
	w["damage"] = float(w.get("damage", 20.0))
	w["pellets"] = maxi(1, int(w.get("pellets", 1)))
	w["spread_deg"] = maxf(float(w.get("spread_deg", 0.0)), 0.0)
	w["hip_spread_deg"] = maxf(float(w.get("hip_spread_deg", 0.0)), 0.0)
	w["move_spread_deg"] = maxf(float(w.get("move_spread_deg", 0.0)), 0.0)
	w["air_spread_deg"] = maxf(float(w.get("air_spread_deg", 0.0)), 0.0)
	w["automatic"] = bool(w.get("automatic", true))
	w["head_multiplier"] = float(w.get("head_multiplier", 1.5))
	w["fire_rate"] = maxf(float(w.get("fire_rate", 1.0)), 0.01)
	w["magazine"] = maxi(0, int(w.get("magazine", 12)))
	w["reserve"] = maxi(0, int(w.get("reserve", 24)))
	w["reload_time"] = maxf(float(w.get("reload_time", 2.0)), 0.05)
	w["chamber"] = bool(w.get("chamber", true))
	w["recoil_pitch"] = float(w.get("recoil_pitch", 0.85))
	w["recoil_yaw"] = float(w.get("recoil_yaw", 0.22))
	w["recoil_back"] = float(w.get("recoil_back", 0.9))
	w["camera_recoil"] = float(w.get("camera_recoil", 0.28))
	w["aim_recoil_pitch_deg"] = maxf(float(w.get("aim_recoil_pitch_deg", 0.6)), 0.0)
	w["aim_recoil_yaw_deg"] = maxf(float(w.get("aim_recoil_yaw_deg", 0.25)), 0.0)
	w["description"] = str(w.get("description", ""))
	var sound = w.get("sound", {})
	w["sound"] = sound.duplicate(true) if sound is Dictionary else {}
	return w


static func get_order() -> Array[String]:
	_ensure_loaded()
	return _order.duplicate()


static func get_weapon_ids() -> Array[String]:
	return get_order()


static func get_weapon(id: String) -> Dictionary:
	_ensure_loaded()
	if _weapons.has(id):
		return _weapons[id]
	if _weapons.has("pistol"):
		return _weapons["pistol"]
	return _weapons[_weapons.keys()[0]]


static func has_weapon(id: String) -> bool:
	_ensure_loaded()
	return _weapons.has(id)


static func part_multiplier(part: String, head_multiplier: float) -> float:
	return DEBUFFS.part_multiplier(part, head_multiplier)


static func get_part_title(part: String) -> String:
	match part:
		"head":
			return "ГОЛОВА"
		"arm_left":
			return "ЛЕВАЯ РУКА"
		"arm_right":
			return "ПРАВАЯ РУКА"
		"leg_left":
			return "ЛЕВАЯ НОГА"
		"leg_right":
			return "ПРАВАЯ НОГА"
		_:
			return "ТОРС"


static func get_pellets(data: Dictionary) -> int:
	return maxi(1, int(data.get("pellets", 1)))


## Направления дробин/пуль для одного выстрела. Детерминированы по seed,
## чтобы клиент и хост-авторитет считали одинаковый разброс дроби/от бедра.
## spread_bonus_deg — добавка к конусу разброса (например, штраф за стрельбу от бедра).
static func get_pellet_directions(direction: Vector3, weapon_id: String, shot_seed: int, spread_bonus_deg: float = 0.0) -> Array[Vector3]:
	var dir := direction.normalized()
	var data := get_weapon(weapon_id)
	var count := get_pellets(data)
	var base_spread := float(data.get("spread_deg", 0.0))
	var total_spread := deg_to_rad(maxf(base_spread + maxf(spread_bonus_deg, 0.0), 0.0))
	if count <= 1 and total_spread <= 0.00001:
		return [dir]
	var up_ref := Vector3.UP if absf(dir.y) < 0.99 else Vector3.RIGHT
	var right := dir.cross(up_ref).normalized()
	var up := right.cross(dir).normalized()
	var rng := RandomNumberGenerator.new()
	rng.seed = shot_seed
	var result: Array[Vector3] = []
	for i in count:
		var angle := total_spread * sqrt(rng.randf())
		var phi := rng.randf() * TAU
		var tangent := right * cos(phi) + up * sin(phi)
		result.append((dir * cos(angle) + tangent * sin(angle)).normalized())
	return result


static func format_stats(data: Dictionary) -> String:
	var pellets := get_pellets(data)
	if pellets > 1:
		return "УРОН %d×%d (%d)  ·  ГОЛОВА ×%.1f  ·  %d ВЫСТР/С  ·  МАГ %d  ·  ПЕРЕЗАРЯДКА %.1f с  ·  ВЕС %.1f КГ" % [
			int(round(float(data.get("damage", 0.0)))),
			pellets,
			int(round(float(data.get("damage", 0.0)) * pellets)),
			float(data.get("head_multiplier", 1.5)),
			int(round(float(data.get("fire_rate", 1.0)))),
			int(data.get("magazine", 0)),
			float(data.get("reload_time", 2.0)),
			float(data.get("weight", 3.0)),
		]
	return "УРОН %d  ·  ГОЛОВА ×%.1f  ·  %d ВЫСТР/С  ·  МАГ %d  ·  ПЕРЕЗАРЯДКА %.1f с  ·  ВЕС %.1f КГ" % [
		int(round(float(data.get("damage", 0.0)))),
		float(data.get("head_multiplier", 1.5)),
		int(round(float(data.get("fire_rate", 1.0)))),
		int(data.get("magazine", 0)),
		float(data.get("reload_time", 2.0)),
		float(data.get("weight", 3.0)),
	]
