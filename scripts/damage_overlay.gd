extends ColorRect

## Экранные эффекты потери здоровья в дезматче (шейдер res://shaders/damage_overlay.gdshader):
##  - мгновенная вспышка/кровавая виньетка при попадании;
##  - постоянная пульсирующая виньетка, обесцвечивание и «туннель» при низком HP;
##  - затемнение кадра при смерти и плавное восстановление после респавна.
## Живёт в DMHUD самым нижним слоем (под прицелом, виджетом HP и панелями),
## параметры шейдера обновляются в _process; при полном HP слой не рисуется.

const OVERLAY_SHADER := preload("res://shaders/damage_overlay.gdshader")

## Скорость экспоненциального затухания вспышки попадания (1/с).
@export var flash_decay: float = 4.6
## Минимальная сила вспышки за любое попадание (0..1).
@export_range(0.0, 1.0) var hit_flash_min: float = 0.38
## Сколько HP потери соответствует максимальной вспышке.
@export var hit_flash_damage_scale: float = 80.0
## Как быстро постоянный эффект низкого HP догоняет целевое значение (1/с).
@export var low_health_smoothing: float = 5.0
## Скорость нарастания эффекта смерти и его угасания после респавна (1/с).
@export var death_fade_speed: float = 3.2
@export var respawn_recover_speed: float = 2.2

var _material: ShaderMaterial
var _flash: float = 0.0
var _low: float = 0.0
var _low_target: float = 0.0
var _death: float = 0.0
var _death_target: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_material = ShaderMaterial.new()
	_material.shader = OVERLAY_SHADER
	material = _material
	visible = false


## Импульс от попадания: amount — реально потерянные HP, killed — смертельный удар.
func apply_damage(amount: float, killed: bool = false) -> void:
	if amount <= 0.0 and not killed:
		return
	var strength := clampf(hit_flash_min + maxf(amount, 0.0) / maxf(hit_flash_damage_scale, 0.01), 0.0, 1.0)
	if killed:
		strength = 1.0
		_death_target = 1.0
	if _flash > 0.0:
		_flash = clampf(maxf(_flash, strength) + strength * 0.35, 0.0, 1.0)
	else:
		_flash = strength
	_sync()


## Текущее состояние здоровья: постоянный эффект растёт квадратично к нулю HP,
## смерть включает затемнение; после респавна (alive и полное HP) всё плавно гаснет.
func set_health_state(hp: float, max_hp: float, alive: bool) -> void:
	var safe_max := maxf(max_hp, 1.0)
	var frac := clampf(hp / safe_max, 0.0, 1.0)
	var dead := (not alive) or hp <= 0.001
	_low_target = 1.0 if dead else pow(1.0 - frac, 1.8)
	_death_target = 1.0 if dead else 0.0


func _process(delta: float) -> void:
	if delta > 0.0:
		_flash *= exp(-flash_decay * delta)
		if _flash < 0.004:
			_flash = 0.0
		_low = lerpf(_low, _low_target, 1.0 - exp(-low_health_smoothing * delta))
		if absf(_low - _low_target) < 0.001:
			_low = _low_target
		var death_speed := death_fade_speed if _death_target > _death else respawn_recover_speed
		_death = move_toward(_death, _death_target, death_speed * delta)
	_sync()


func _sync() -> void:
	var active := _flash > 0.002 or _low > 0.002 or _death > 0.002
	visible = active
	if not active or _material == null:
		return
	_material.set_shader_parameter("damage_flash", _flash)
	_material.set_shader_parameter("low_health", _low)
	_material.set_shader_parameter("death", _death)
	_material.set_shader_parameter("pulse_rate", 0.80 + _low * 0.75)
