extends RefCounted

## Загрузчик баланса дебаффов и множителей урона из res://data/debuffs.json.
## Редактируйте data/debuffs.json, чтобы менять замедления/множители без правки кода.

const PATH := "res://data/debuffs.json"

const DEFAULTS := {
	"hit_slow": 0.10,
	"hit_slow_duration": 0.5,
	"leg_slow_min": 0.10,
	"leg_slow_max": 0.30,
	"torso_reload_min": 0.10,
	"torso_reload_max": 0.40,
	"part_damage_scale": 100.0,
	"head_mult_min": 1.5,
	"head_mult_max": 3.0,
	"mult_torso": 1.0,
	"mult_arms": 0.7,
	"mult_legs": 0.5,
}

static var _data: Dictionary = {}


static func reload() -> void:
	_data = {}


static func _load() -> Dictionary:
	if not _data.is_empty():
		return _data
	_data = DEFAULTS.duplicate(true)
	if FileAccess.file_exists(PATH):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		if parsed is Dictionary:
			for key in DEFAULTS.keys():
				if parsed.has(key):
					_data[key] = float(parsed[key])
	return _data


static func value(key: String) -> float:
	var data := _load()
	if data.has(key):
		return float(data[key])
	return float(DEFAULTS.get(key, 0.0))


static func hit_slow() -> float:
	return value("hit_slow")


static func hit_slow_duration() -> float:
	return value("hit_slow_duration")


static func leg_slow_min() -> float:
	return value("leg_slow_min")


static func leg_slow_max() -> float:
	return value("leg_slow_max")


static func torso_reload_min() -> float:
	return value("torso_reload_min")


static func torso_reload_max() -> float:
	return value("torso_reload_max")


static func part_damage_scale() -> float:
	return maxf(value("part_damage_scale"), 0.001)


static func head_mult_min() -> float:
	return value("head_mult_min")


static func head_mult_max() -> float:
	return value("head_mult_max")


static func mult_torso() -> float:
	return value("mult_torso")


static func mult_arms() -> float:
	return value("mult_arms")


static func mult_legs() -> float:
	return value("mult_legs")


## Множитель урона по части тела: голова — из оружия (clamp head_mult_min..head_mult_max),
## торс / руки / ноги — из data/debuffs.json.
static func part_multiplier(part: String, head_multiplier: float) -> float:
	match part:
		"head":
			return clampf(head_multiplier, head_mult_min(), head_mult_max())
		"arms":
			return mult_arms()
		"legs":
			return mult_legs()
		_:
			return mult_torso()
