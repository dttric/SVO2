extends RefCounted

## Правила и константы дезматча (подключается через preload).
## Используется картой, DeathmatchScene и OnlineManager.

const KILL_LIMIT: int = 25
const RESPAWN_DELAY: float = 3.0
const START_MONEY: int = 1200
const BUY_TIME: float = 20.0
const BUY_ZONE_RADIUS: float = 10.0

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
