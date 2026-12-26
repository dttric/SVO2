extends RefCounted

## Правила и константы дезматча (подключается через preload).
## Используется картой, DeathmatchScene и OnlineManager.

const KILL_LIMIT: int = 25
const RESPAWN_DELAY: float = 3.0
const START_MONEY: int = 1200
const BUY_TIME: float = 20.0
const BUY_ZONE_RADIUS: float = 10.0

# Дебаффы из ТЗ (нательная схема):
## Каждый инстанс урона: фиксированное замедление передвижения 10% на 0.5 секунды.
const HIT_SLOW: float = 0.10
const HIT_SLOW_DURATION: float = 0.5
## Урон по ногам: замедление передвижения 10-30% (складывается с общим).
const LEG_SLOW_MIN: float = 0.10
const LEG_SLOW_MAX: float = 0.30
## Урон по торсу: замедление перезарядки 10-40%.
const TORSO_RELOAD_MIN: float = 0.10
const TORSO_RELOAD_MAX: float = 0.40
## Масштаб накопленного урона по части тела для расчёта процента дебаффа.
const PART_DAMAGE_SCALE: float = 100.0

## Точки респавна на карте дезматча (8 шт., совпадают с геометрией карты).
const SPAWN_POINTS: Array[Vector3] = [
	Vector3(0.0, 0.0, 11.5),
	Vector3(0.0, 0.0, -11.5),
	Vector3(11.5, 0.0, 0.0),
	Vector3(-11.5, 0.0, 0.0),
	Vector3(8.5, 0.0, 8.5),
	Vector3(-8.5, 0.0, 8.5),
	Vector3(8.5, 0.0, -8.5),
	Vector3(-8.5, 0.0, -8.5),
]


static func get_spawn_point(index: int) -> Vector3:
	return SPAWN_POINTS[posmod(index, SPAWN_POINTS.size())]
