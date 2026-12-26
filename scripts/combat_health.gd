extends Node

## Здоровье бойца в дезматче + дебаффы по частям тела.
## Все численные параметры (замедления, длительности, множители частей тела)
## берутся из res://data/debuffs.json (scripts/debuff_data.gd).

const DEBUFFS := preload("res://scripts/debuff_data.gd")

signal health_changed(hp: float, max_hp: float)
signal parts_changed(part_damage: Dictionary, general_slow_left: float)

var max_hp: float = 100.0
var hp: float = 100.0
var alive: bool = true
var part_damage: Dictionary = {"head": 0.0, "torso": 0.0, "arms": 0.0, "legs": 0.0}
var general_slow_time_left: float = 0.0


func _physics_process(delta: float) -> void:
	if general_slow_time_left > 0.0:
		general_slow_time_left = maxf(general_slow_time_left - delta, 0.0)


## Применяет урон, уже умноженный на модификатор части тела.
## new_hp — авторитетное значение HP от хоста (для клиента).
func apply_damage(part: String, final_damage: float, new_hp: float) -> void:
	hp = clampf(new_hp, 0.0, max_hp)
	alive = hp > 0.0
	var key := _normalize_part(part)
	part_damage[key] = minf(float(part_damage.get(key, 0.0)) + maxf(final_damage, 0.0), DEBUFFS.part_damage_scale())
	# Общее замедление за каждый инстанс урона (обновляет таймер).
	general_slow_time_left = DEBUFFS.hit_slow_duration()
	health_changed.emit(hp, max_hp)
	parts_changed.emit(part_damage.duplicate(), general_slow_time_left)


func reset() -> void:
	hp = max_hp
	alive = true
	part_damage = {"head": 0.0, "torso": 0.0, "arms": 0.0, "legs": 0.0}
	general_slow_time_left = 0.0
	health_changed.emit(hp, max_hp)
	parts_changed.emit(part_damage.duplicate(), general_slow_time_left)


func _normalize_part(part: String) -> String:
	match part:
		"head", "torso", "arms", "legs":
			return part
		_:
			return "torso"


## Доля накопленного урона по части тела (0..1).
func get_part_fraction(part: String) -> float:
	return clampf(float(part_damage.get(_normalize_part(part), 0.0)) / DEBUFFS.part_damage_scale(), 0.0, 1.0)


## Общее замедление от последнего попадания.
func get_hit_slow() -> float:
	return DEBUFFS.hit_slow() if general_slow_time_left > 0.0 else 0.0


## Замедление от урона по ногам (0, если ноги не повреждены).
func get_leg_slow() -> float:
	if float(part_damage.get("legs", 0.0)) <= 0.0:
		return 0.0
	return lerpf(DEBUFFS.leg_slow_min(), DEBUFFS.leg_slow_max(), get_part_fraction("legs"))


## Замедление перезарядки от урона по торсу (0, если торс не повреждён).
func get_torso_reload_slow() -> float:
	if float(part_damage.get("torso", 0.0)) <= 0.0:
		return 0.0
	return lerpf(DEBUFFS.torso_reload_min(), DEBUFFS.torso_reload_max(), get_part_fraction("torso"))


## Итоговый множитель скорости передвижения: общее замедление + ноги (складываются).
func get_move_speed_multiplier() -> float:
	var total_slow := get_hit_slow() + get_leg_slow()
	return clampf(1.0 - total_slow, 0.3, 1.0)


## Множитель скорости перезарядки (1.0 — без штрафа).
func get_reload_speed_multiplier() -> float:
	return clampf(1.0 - get_torso_reload_slow(), 0.4, 1.0)
