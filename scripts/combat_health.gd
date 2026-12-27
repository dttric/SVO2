extends Node

## Здоровье бойца в дезматче + независимые травмы и дебаффы по 6 частям тела.
## Все численные параметры (замедления, длительности, множители) —
## в res://data/debuffs.json (scripts/debuff_data.gd).
##
##  - HP общий (100), смерть при HP <= 0.
##  - Травма копится независимо: голова/торс — 1:1 к урону (100% = смерть),
##    каждая рука/нога отдельно — урон × limb_trauma_multiplier (1.5), кап 100%.
##  - Удар: общее замедление передвижения hit_slow на hit_slow_duration за попадание.
##  - Ноги: каждая отдельно замедляет передвижение (leg_slow_min..max), суммы
##    складываются с ударом.
##  - Перезарядка: торс даёт torso_reload_min..max, каждая рука 0..arm_reload_max;
##    сумма — процентное увеличение времени перезарядки с капом reload_slow_max.
##  - Голова: get_head_trauma_fraction() используется для виньетки и штрафа аима.

const DEBUFFS := preload("res://scripts/debuff_data.gd")

const PART_KEYS: Array[String] = ["head", "torso", "arm_left", "arm_right", "leg_left", "leg_right"]
const LIMB_KEYS: Array[String] = ["arm_left", "arm_right", "leg_left", "leg_right"]

signal health_changed(hp: float, max_hp: float)
signal parts_changed(part_damage: Dictionary, general_slow_left: float)

var max_hp: float = 100.0
var hp: float = 100.0
var alive: bool = true
var part_damage: Dictionary = _empty_parts()
var general_slow_time_left: float = 0.0


static func _empty_parts() -> Dictionary:
	return {
		"head": 0.0,
		"torso": 0.0,
		"arm_left": 0.0,
		"arm_right": 0.0,
		"leg_left": 0.0,
		"leg_right": 0.0,
	}


func _physics_process(delta: float) -> void:
	if general_slow_time_left > 0.0:
		general_slow_time_left = maxf(general_slow_time_left - delta, 0.0)


## Применяет урон, уже умноженный на модификатор части тела.
## new_hp — авторитетное значение HP от хоста (для клиента).
func apply_damage(part: String, final_damage: float, new_hp: float) -> void:
	hp = clampf(new_hp, 0.0, max_hp)
	alive = hp > 0.0
	var key := _normalize_part(part)
	var gain := maxf(final_damage, 0.0)
	if LIMB_KEYS.has(key):
		# Каждая рука/нога копит травму отдельно с коэффициентом (вместо деления на две).
		gain *= DEBUFFS.limb_trauma_multiplier()
	part_damage[key] = minf(float(part_damage.get(key, 0.0)) + gain, DEBUFFS.part_damage_scale())
	# Общее замедление за каждый инстанс урона (обновляет таймер).
	general_slow_time_left = DEBUFFS.hit_slow_duration()
	health_changed.emit(hp, max_hp)
	parts_changed.emit(part_damage.duplicate(), general_slow_time_left)


func reset() -> void:
	hp = max_hp
	alive = true
	part_damage = _empty_parts()
	general_slow_time_left = 0.0
	health_changed.emit(hp, max_hp)
	parts_changed.emit(part_damage.duplicate(), general_slow_time_left)


func _normalize_part(part: String) -> String:
	match part:
		"head", "torso", "arm_left", "arm_right", "leg_left", "leg_right":
			return part
		_:
			return "torso"


## Доля накопленной травмы части тела (0..1).
func get_part_fraction(part: String) -> float:
	return clampf(float(part_damage.get(_normalize_part(part), 0.0)) / DEBUFFS.part_damage_scale(), 0.0, 1.0)


## Общее замедление от последнего попадания.
func get_hit_slow() -> float:
	return DEBUFFS.hit_slow() if general_slow_time_left > 0.0 else 0.0


## Замедление передвижения от одной конкретной ноги (0, если нога не травмирована).
func get_leg_slow_part(leg_key: String) -> float:
	var key := _normalize_part(leg_key)
	if not (key == "leg_left" or key == "leg_right"):
		return 0.0
	if float(part_damage.get(key, 0.0)) <= 0.0:
		return 0.0
	return lerpf(DEBUFFS.leg_slow_min(), DEBUFFS.leg_slow_max(), get_part_fraction(key))


## Суммарное замедление передвижения от обеих ног (левая + правая независимо).
func get_leg_slow() -> float:
	return get_leg_slow_part("leg_left") + get_leg_slow_part("leg_right")


## Процентное увеличение времени перезарядки от одной руки (0..arm_reload_max).
func get_arm_reload_slow_part(arm_key: String) -> float:
	var key := _normalize_part(arm_key)
	if not (key == "arm_left" or key == "arm_right"):
		return 0.0
	if float(part_damage.get(key, 0.0)) <= 0.0:
		return 0.0
	return DEBUFFS.arm_reload_max() * get_part_fraction(key)


## Суммарное увеличение времени перезарядки от обеих рук (до 2 * 45% = 90%).
func get_arms_reload_slow() -> float:
	return get_arm_reload_slow_part("arm_left") + get_arm_reload_slow_part("arm_right")


## Увеличение времени перезарядки от урона по торсу (0 или torso_reload_min..max).
func get_torso_reload_slow() -> float:
	if float(part_damage.get("torso", 0.0)) <= 0.0:
		return 0.0
	return lerpf(DEBUFFS.torso_reload_min(), DEBUFFS.torso_reload_max(), get_part_fraction("torso"))


## Итоговое процентное увеличение времени перезарядки (торс + руки, кап reload_slow_max).
func get_reload_time_increase() -> float:
	var total := get_torso_reload_slow() + get_arms_reload_slow()
	return clampf(total, 0.0, DEBUFFS.reload_slow_max())


## Множитель времени перезарядки: 1.0 — без штрафа, до 1.9 при +90%.
func get_reload_time_multiplier() -> float:
	return 1.0 + get_reload_time_increase()


## Множитель скорости перезарядки (1.0 — без штрафа, 1/1.9 при +90% времени).
func get_reload_speed_multiplier() -> float:
	return 1.0 / get_reload_time_multiplier()


## Итоговый множитель скорости передвижения: удар + обе ноги (складываются).
func get_move_speed_multiplier() -> float:
	var total_slow := get_hit_slow() + get_leg_slow()
	return clampf(1.0 - total_slow, 0.3, 1.0)


## Доля травмы головы (0..1) — для виньетки и штрафа прицеливания.
func get_head_trauma_fraction() -> float:
	return get_part_fraction("head")
