extends Node

## Здоровье бойца в дезматче + дебаффы по частям тела (схема из ТЗ).
##
##  - Общее HP (100). Урон по части тела умножается на модификатор:
##      голова ×1.5–3 (задаётся оружием), торс ×1.0, руки ×0.7, ноги ×0.5.
##  - Каждый инстанс урона даёт фиксированное замедление передвижения 10%
##    на 0.5 секунды.
##  - Урон по ногам добавляет замедление передвижения 10–30% в зависимости
##    от накопленного урона (складывается с общим замедлением).
##  - Урон по торсу даёт замедление перезарядки 10–40% в зависимости от урона.

const DM_RULES := preload("res://scripts/deathmatch_rules.gd")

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
	part_damage[key] = minf(float(part_damage.get(key, 0.0)) + maxf(final_damage, 0.0), DM_RULES.PART_DAMAGE_SCALE)
	# Общее замедление 10% на 0.5 с за каждый инстанс урона (обновляет таймер).
	general_slow_time_left = DM_RULES.HIT_SLOW_DURATION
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
	return clampf(float(part_damage.get(_normalize_part(part), 0.0)) / DM_RULES.PART_DAMAGE_SCALE, 0.0, 1.0)


## Общее замедление от последнего попадания: 10% пока активен таймер 0.5 с.
func get_hit_slow() -> float:
	return DM_RULES.HIT_SLOW if general_slow_time_left > 0.0 else 0.0


## Замедление от урона по ногам: 10–30% (0, если ноги не повреждены).
func get_leg_slow() -> float:
	if float(part_damage.get("legs", 0.0)) <= 0.0:
		return 0.0
	return lerpf(DM_RULES.LEG_SLOW_MIN, DM_RULES.LEG_SLOW_MAX, get_part_fraction("legs"))


## Замедление перезарядки от урона по торсу: 10–40% (0, если торс не повреждён).
func get_torso_reload_slow() -> float:
	if float(part_damage.get("torso", 0.0)) <= 0.0:
		return 0.0
	return lerpf(DM_RULES.TORSO_RELOAD_MIN, DM_RULES.TORSO_RELOAD_MAX, get_part_fraction("torso"))


## Итоговый множитель скорости передвижения: общее замедление + ноги (складываются).
func get_move_speed_multiplier() -> float:
	var total_slow := get_hit_slow() + get_leg_slow()
	return clampf(1.0 - total_slow, 0.3, 1.0)


## Множитель скорости перезарядки (1.0 — без штрафа, 0.6–0.9 при уроне по торсу).
func get_reload_speed_multiplier() -> float:
	return clampf(1.0 - get_torso_reload_slow(), 0.4, 1.0)
