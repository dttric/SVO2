extends RefCounted

## Каталог оружия для магазина в стиле CS2 и дезматча (подключается через preload).
## Множители урона по частям тела: голова 1.5–3 (зависит от оружия),
## торс 1.0, руки 0.7, ноги 0.5.

const MULT_TORSO: float = 1.0
const MULT_ARMS: float = 0.7
const MULT_LEGS: float = 0.5
const HEAD_MULT_MIN: float = 1.5
const HEAD_MULT_MAX: float = 3.0

const CATEGORY_ORDER: Array[String] = [
	"ПИСТОЛЕТЫ",
	"ПИСТОЛЕТЫ-ПУЛЕМЁТЫ",
	"ДРОБОВИКИ",
	"ВИНТОВКИ",
	"СНАЙПЕРСКИЕ ВИНТОВКИ",
]

const ORDER: Array[String] = ["pistol", "smg", "shotgun", "rifle", "sniper"]

const WEAPONS := {
	"pistol": {
		"id": "pistol",
		"name": "Пистолет P-9",
		"category": "ПИСТОЛЕТЫ",
		"slot": "secondary",
		"price": 0,
		"damage": 18.0,
		"head_multiplier": 3.0,
		"fire_rate": 5.5,
		"magazine": 12,
		"reserve": 36,
		"reload_time": 1.4,
		"chamber": true,
		"recoil_pitch": 0.55,
		"recoil_yaw": 0.16,
		"recoil_back": 0.6,
		"camera_recoil": 0.20,
		"kill_reward": 300,
		"description": "Стартовый пистолет. Точен в голову (×3).",
	},
	"smg": {
		"id": "smg",
		"name": "ПП «Вектор»",
		"category": "ПИСТОЛЕТЫ-ПУЛЕМЁТЫ",
		"slot": "primary",
		"price": 800,
		"damage": 16.0,
		"head_multiplier": 1.7,
		"fire_rate": 11.0,
		"magazine": 25,
		"reserve": 75,
		"reload_time": 2.2,
		"chamber": true,
		"recoil_pitch": 0.55,
		"recoil_yaw": 0.20,
		"recoil_back": 0.65,
		"camera_recoil": 0.22,
		"kill_reward": 300,
		"description": "Скорострельный, небольшой урон, дёшевый.",
	},
	"shotgun": {
		"id": "shotgun",
		"name": "Дробовик «Кулак»",
		"category": "ДРОБОВИКИ",
		"slot": "primary",
		"price": 1000,
		"damage": 65.0,
		"head_multiplier": 1.5,
		"fire_rate": 1.3,
		"magazine": 6,
		"reserve": 24,
		"reload_time": 2.6,
		"chamber": false,
		"recoil_pitch": 1.6,
		"recoil_yaw": 0.35,
		"recoil_back": 1.4,
		"camera_recoil": 0.55,
		"kill_reward": 600,
		"description": "Огромный урон в упор, медленная перезарядка.",
	},
	"rifle": {
		"id": "rifle",
		"name": "Винтовка АК",
		"category": "ВИНТОВКИ",
		"slot": "primary",
		"price": 1600,
		"damage": 30.0,
		"head_multiplier": 2.5,
		"fire_rate": 8.0,
		"magazine": 30,
		"reserve": 90,
		"reload_time": 2.0,
		"chamber": true,
		"recoil_pitch": 0.85,
		"recoil_yaw": 0.22,
		"recoil_back": 0.9,
		"camera_recoil": 0.28,
		"kill_reward": 300,
		"description": "Универсальная штурмовая винтовка.",
	},
	"sniper": {
		"id": "sniper",
		"name": "Снайперка СВ",
		"category": "СНАЙПЕРСКИЕ ВИНТОВКИ",
		"slot": "primary",
		"price": 2400,
		"damage": 80.0,
		"head_multiplier": 3.0,
		"fire_rate": 0.9,
		"magazine": 5,
		"reserve": 20,
		"reload_time": 2.8,
		"chamber": true,
		"recoil_pitch": 2.4,
		"recoil_yaw": 0.4,
		"recoil_back": 1.9,
		"camera_recoil": 0.85,
		"kill_reward": 300,
		"description": "80 урона в корпус, 240 в голову — почти ваншот.",
	},
}


static func get_weapon(id: String) -> Dictionary:
	if WEAPONS.has(id):
		return WEAPONS[id]
	return WEAPONS["pistol"]


static func has_weapon(id: String) -> bool:
	return WEAPONS.has(id)


static func part_multiplier(part: String, head_multiplier: float) -> float:
	match part:
		"head":
			return clampf(head_multiplier, HEAD_MULT_MIN, HEAD_MULT_MAX)
		"arms":
			return MULT_ARMS
		"legs":
			return MULT_LEGS
		_:
			return MULT_TORSO


static func get_part_title(part: String) -> String:
	match part:
		"head":
			return "ГОЛОВА"
		"arms":
			return "РУКИ"
		"legs":
			return "НОГИ"
		_:
			return "ТОРС"


static func format_stats(data: Dictionary) -> String:
	return "УРОН %d  ·  ГОЛОВА ×%.1f  ·  %d ВЫСТР/С  ·  МАГ %d  ·  ПЕРЕЗАРЯДКА %.1f с" % [
		int(round(float(data.get("damage", 0.0)))),
		float(data.get("head_multiplier", 1.5)),
		int(round(float(data.get("fire_rate", 1.0)))),
		int(data.get("magazine", 0)),
		float(data.get("reload_time", 2.0)),
	]
