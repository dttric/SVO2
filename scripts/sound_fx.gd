extends Node

## Звуковая система SVO2 (autoload SoundFX).
##
## Все звуки — готовые сэмплы из папки res://sounds/ (CC0-записи из интернета,
## список источников — в sounds/README.md), без синтеза в рантайме:
##  - выстрелы для каждого оружия (реальные записи пистолета, подавленного ПП,
##    дробовика, АК и снайперской винтовки, по 3 варианта на ствол);
##  - перезарядка и механика (магазин, затвор/затворная рама, помпа, дозарядка
##    дробовика по одному патрону, сухой щелчок, защёлка последнего патрона);
##  - гильзы (реальные записи падения латунных гильз на бетон), шаги и приземление,
##    короткий хитмаркер при попадании по мишени или игроку;
##  - эхо: реверберация шины SFX (своя для тира, дезматча и меню) + дискретные
##    затухающие повторы выстрела с задержкой из профиля оружия.
##
## Шины: Master <- SFX (AudioEffectReverb; громкость из Settings "sfx_volume"
## с общим понижением MASTER_TRIM_DB).
## Плееры: пул 2D (оружие и шаги игрока) и пул 3D (удалённые выстрелы, гильзы,
## попадания).

const WEAPON_DATA := preload("res://scripts/weapon_data.gd")

const BUS_SFX: String = "SFX"
const POOL_2D_SIZE: int = 16
const POOL_3D_SIZE: int = 24

## Общее понижение громкости SFX относительно прежней версии, дБ.
const MASTER_TRIM_DB: float = -3.5

## Настройки реверберации шины SFX для разных сцен (эхо/гул помещения).
const ENVIRONMENTS := {
	"menu": {
		"room_size": 0.45, "damping": 0.5, "wet": 0.0, "dry": 1.0,
		"predelay_msec": 0.0, "predelay_feedback": 0.0, "hipass": 0.3, "spread": 1.0,
	},
	"range": {
		"room_size": 0.84, "damping": 0.4, "wet": 0.22, "dry": 1.0,
		"predelay_msec": 42.0, "predelay_feedback": 0.32, "hipass": 0.2, "spread": 1.0,
	},
	"deathmatch": {
		"room_size": 0.72, "damping": 0.5, "wet": 0.16, "dry": 1.0,
		"predelay_msec": 20.0, "predelay_feedback": 0.24, "hipass": 0.28, "spread": 1.0,
	},
}

## Профили оружия (ключ — профиль из блока "sound" в data/weapons.json).
## Любое поле можно переопределить в "sound" конкретного оружия в data/weapons.json.
const SHOT_PROFILES := {
	"pistol": {
		"loudness_db": -3.0, "pitch": 1.0, "shell": "pistol",
		"pump": false, "bolt": false, "last_round": true,
		"echo": 0.32, "echo_spacing": 0.085, "echo_count": 2,
		"mech_sound": "", "mech_delay": 0.0, "mech_db": 0.0,
	},
	"smg": {
		"loudness_db": -7.0, "pitch": 1.0, "shell": "smg",
		"pump": false, "bolt": false, "last_round": true,
		"echo": 0.1, "echo_spacing": 0.065, "echo_count": 1,
		"mech_sound": "smg_action", "mech_delay": 0.04, "mech_db": -9.0,
	},
	"shotgun": {
		"loudness_db": 1.5, "pitch": 1.0, "shell": "shotgun",
		"pump": true, "bolt": false, "last_round": false,
		"echo": 0.58, "echo_spacing": 0.13, "echo_count": 3,
		"mech_sound": "", "mech_delay": 0.0, "mech_db": 0.0,
	},
	"rifle": {
		"loudness_db": 0.5, "pitch": 1.0, "shell": "rifle",
		"pump": false, "bolt": false, "last_round": false,
		"echo": 0.56, "echo_spacing": 0.11, "echo_count": 3,
		"mech_sound": "", "mech_delay": 0.0, "mech_db": 0.0,
	},
	"sniper": {
		"loudness_db": 2.0, "pitch": 1.0, "shell": "sniper",
		"pump": false, "bolt": true, "last_round": false,
		"echo": 0.85, "echo_spacing": 0.185, "echo_count": 4,
		"mech_sound": "", "mech_delay": 0.0, "mech_db": 0.0,
	},
}

var _profile_cache: Dictionary = {}
var _room: AudioStreamPlayer
var _last_index: Dictionary = {}
var _sample_sets: Dictionary = {}
var _samples_loaded: bool = false

var _sfx_bus: int = -1
var _reverb: AudioEffectReverb
var _environment: String = "menu"

var _pool_2d: Array[AudioStreamPlayer] = []
var _pool_3d: Array[AudioStreamPlayer3D] = []
var _next_2d: int = 0
var _next_3d: int = 0

## Очередь отложенных эхо-повторов выстрелов.
var _echo_events: Array[Dictionary] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_buses()
	_build_pools()
	_ensure_samples_loaded()
	var settings := get_node_or_null("/root/Settings")
	if settings != null and settings.has_signal("changed"):
		settings.changed.connect(_on_setting_changed)
	_apply_volume()
	set_environment("menu")


func _physics_process(delta: float) -> void:
	if _echo_events.is_empty():
		return
	var i := 0
	while i < _echo_events.size():
		var event: Dictionary = _echo_events[i]
		event["left"] = float(event.get("left", 0.0)) - delta
		if float(event["left"]) <= 0.0:
			_echo_events.remove_at(i)
			if bool(event.get("is_3d", false)):
				_play_on_3d(event["stream"], event["pos"], float(event["vol"]), float(event["pitch"]), 7.0, float(event.get("range",85.0)))
			else:
				_play_on_2d(event["stream"], float(event["vol"]), float(event["pitch"]))
		else:
			i += 1


func _exit_tree() -> void:
	# Останавливаем пулы при выходе, чтобы не оставалось активных плейбеков.
	for player in _pool_2d:
		if is_instance_valid(player):
			player.stop()
			player.stream = null
	for player in _pool_3d:
		if is_instance_valid(player):
			player.stop()
			player.stream = null
	_echo_events.clear()
	if _room:
		_room.stop()
		_room.stream = null


func _on_setting_changed(key: String, _value) -> void:
	if key == "sfx_volume":
		_apply_volume()


# ---------------------------------------------------------------------------
# Шины, громкость, окружение (эхо)
# ---------------------------------------------------------------------------

func _ensure_buses() -> void:
	_sfx_bus = AudioServer.get_bus_index(BUS_SFX)
	if _sfx_bus < 0:
		AudioServer.add_bus()
		_sfx_bus = AudioServer.get_bus_count() - 1
		AudioServer.set_bus_name(_sfx_bus, BUS_SFX)
	AudioServer.set_bus_send(_sfx_bus, "Master")
	_reverb = null
	for i in AudioServer.get_bus_effect_count(_sfx_bus):
		var effect := AudioServer.get_bus_effect(_sfx_bus, i)
		if effect is AudioEffectReverb:
			_reverb = effect as AudioEffectReverb
			break
	if _reverb == null:
		_reverb = AudioEffectReverb.new()
		AudioServer.add_bus_effect(_sfx_bus, _reverb)
		var limiter := AudioEffectHardLimiter.new()
		limiter.ceiling_db = -1.5
		AudioServer.add_bus_effect(_sfx_bus, limiter)


func _apply_volume() -> void:
	var volume := 0.8
	var settings := get_node_or_null("/root/Settings")
	if settings != null and settings.has_method("get_value"):
		volume = clampf(float(settings.get_value("sfx_volume")), 0.0, 1.0)
	var idx := AudioServer.get_bus_index(BUS_SFX)
	if idx < 0:
		return
	AudioServer.set_bus_mute(idx, volume <= 0.001)
	# Громкость из настроек минус общий запас, чтобы звук не был слишком громким.
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(volume, 0.001)) + MASTER_TRIM_DB)


## Профиль эха/реверберации: "menu", "range" (тир) или "deathmatch".
func set_environment(environment: String) -> void:
	_environment = environment
	_echo_events.clear()
	if _room == null:
		_room = AudioStreamPlayer.new()
		_room.bus = BUS_SFX
		var air := load("res://sounds/foley/air.ogg") as AudioStreamOggVorbis
		air.loop = true
		_room.stream = air
		add_child(_room)
	if environment == "menu":
		_room.stop()
	else:
		_room.volume_db = -26.0 if environment == "range" else -29.0
		if not _room.playing:
			_room.play()
	if _reverb == null:
		return
	var config: Dictionary = ENVIRONMENTS.get(environment, ENVIRONMENTS["menu"])
	_reverb.room_size = float(config.get("room_size", 0.6))
	_reverb.damping = float(config.get("damping", 0.5))
	_reverb.wet = float(config.get("wet", 0.0))
	_reverb.dry = float(config.get("dry", 1.0))
	_reverb.predelay_msec = float(config.get("predelay_msec", 20.0))
	_reverb.predelay_feedback = float(config.get("predelay_feedback", 0.2))
	_reverb.hipass = float(config.get("hipass", 0.2))
	_reverb.spread = float(config.get("spread", 1.0))


func get_environment() -> String:
	return _environment


# ---------------------------------------------------------------------------
# Публичный API воспроизведения
# ---------------------------------------------------------------------------

## Профиль выстрела оружия: базовый профиль + переопределения из data/weapons.json ("sound").
func get_profile(weapon_id: String) -> Dictionary:
	if _profile_cache.has(weapon_id):
		return _profile_cache[weapon_id]
	var overrides: Dictionary = {}
	if WEAPON_DATA.has_weapon(weapon_id):
		var raw_sound = WEAPON_DATA.get_weapon(weapon_id).get("sound", {})
		if raw_sound is Dictionary:
			overrides = raw_sound
	var base_id := str(overrides.get("profile", weapon_id))
	if not SHOT_PROFILES.has(base_id):
		base_id = "rifle"
	var profile: Dictionary = SHOT_PROFILES[base_id].duplicate(true)
	for key in overrides.keys():
		if str(key) == "profile":
			continue
		profile[key] = overrides[key]
	profile["id"] = weapon_id
	_profile_cache[weapon_id] = profile
	return profile


## Совместимость с прежним API: сэмплы загружаются один раз при старте.
func prepare_weapon(_weapon_id: String) -> void:
	_ensure_samples_loaded()


## Выстрел игрока (2D): случайный вариант сэмпла + громкость/питч профиля + эхо.
func _pick(key: String, variants: Array) -> Dictionary:
	var last := int(_last_index.get(key, -1))
	var index := randi_range(0, variants.size() - 1)
	if index == last and variants.size() > 1:
		index = (last + randi_range(1, variants.size() - 1)) % variants.size()
	_last_index[key] = index
	return variants[index]


func play_gunshot(weapon_id: String, volume_db_offset: float = 0.0) -> void:
	var variants: Array = _sample_sets.get("shot_" + weapon_id, [])
	if variants.is_empty():
		return
	var profile := get_profile(weapon_id)
	var variant := _pick("shot_" + weapon_id, variants)
	var volume := float(profile.get("loudness_db", -3.0)) + volume_db_offset + randf_range(-0.6, 0.6)
	var pitch := float(profile.get("pitch", 1.0)) * randf_range(0.985, 1.015)
	_play_on_2d(variant["stream"], volume, pitch)
	_schedule_echoes(variant["stream"], volume, pitch, profile, false, Vector3.ZERO)


## Выстрел удалённого игрока (3D-позиционирование в точке дула) + 3D-эхо.
func play_gunshot_3d(weapon_id: String, position: Vector3, volume_db_offset: float = 0.0) -> void:
	var variants: Array = _sample_sets.get("shot_" + weapon_id, [])
	if variants.is_empty():
		return
	var profile := get_profile(weapon_id)
	var variant := _pick("shot_" + weapon_id, variants)
	var volume := float(profile.get("loudness_db", -3.0)) + volume_db_offset - 4.0 + randf_range(-0.6, 0.6)
	var pitch := float(profile.get("pitch", 1.0)) * randf_range(0.985, 1.015)
	var loudness := float(profile.get("loudness_db", -3.0))
	var max_distance := clampf(60.0 + loudness * 3.0, 35.0, 90.0)
	var listener := get_viewport().get_camera_3d()
	var delay := position.distance_to(listener.global_position) / 343.0 if listener else 0.0
	_echo_events.append({"left": delay, "stream": variant.stream, "vol": volume, "pitch": pitch, "is_3d": true, "pos": position, "range": max_distance})
	_schedule_echoes(variant["stream"], volume, pitch, profile, true, position, delay)


## Ставит в очередь затухающие эхо-повторы выстрела (эхо помещения + раскат).
func _schedule_echoes(_stream: AudioStream, volume_db: float, pitch: float, profile: Dictionary, is_3d: bool, position: Vector3, delay := 0.0) -> void:
	var echo := float(profile.get("echo", 0.0))
	var count := int(profile.get("echo_count", 0))
	if echo <= 0.01 or count <= 0 or _environment == "menu":
		return
	var stream := get_stream_by_name("tail_" + str(profile.id))
	if stream == null:
		return
	var room_gain := 1.0 if _environment == "range" else 0.68
	_echo_events.append({
		"left": delay + (randf_range(0.026, 0.044) if _environment == "range" else randf_range(0.018, 0.029)),
		"stream": stream,
		"vol": volume_db + linear_to_db(echo * room_gain) - 6.0,
		"pitch": pitch * randf_range(0.94,1.02),
		"is_3d": is_3d,
		"pos": position,
	})


## Именованный звук из 2D-пула (механика, перезарядка, смена оружия и т.п.).
func play_2d_named(stream_name: String, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	var variants: Array = _sample_sets.get(stream_name, [])
	if variants.is_empty():
		return
	var variant := _pick(stream_name, variants)
	_play_on_2d(variant["stream"], volume_db + float(variant.get("vol", 0.0)), pitch * float(variant.get("pitch", 1.0)))


## Именованный звук из 3D-пула (попадания, удалённые выстрелы и т.п.).
func play_3d_named(stream_name: String, position: Vector3, volume_db: float = 0.0, pitch: float = 1.0, unit_size: float = 4.0, max_distance: float = 45.0) -> void:
	var variants: Array = _sample_sets.get(stream_name, [])
	if variants.is_empty():
		return
	var variant := _pick(stream_name, variants)
	_play_on_3d(variant["stream"], position, volume_db + float(variant.get("vol", 0.0)), pitch * float(variant.get("pitch", 1.0)), unit_size, max_distance)


func play_dry_fire(pitch: float = 1.0, weapon_id: String = "") -> void:
	var key := "dry_fire_pistol"
	if weapon_id != "" and _sample_sets.has("dry_fire_" + weapon_id):
		key = "dry_fire_" + weapon_id
	play_2d_named(key, -3.5, pitch)


## Шаги игрока по бетону/плитке: темп и громкость зависят от бега и приседа.
func floor_key(body: Object) -> String:
	if body == null:
		return "boot"
	var surface := str(body.get_meta("surface", "concrete"))
	return "boot" if surface == "concrete" else "step_" + surface


func play_footstep(sprinting := false, crouch_blend := 0.0, body: Object = null) -> void:
	var volume := lerpf(-5.0 if sprinting else -9.0, -17.0, crouch_blend)
	var pitch := randf_range(0.94,1.05) * (1.09 if sprinting else 1.0)
	play_2d_named(floor_key(body), volume + randf_range(-1,1), pitch)
	play_2d_named("gear", volume - (9.0 if sprinting else 14.0), randf_range(0.88,1.17))


func play_landing(fall_speed: float, body: Object = null) -> void:
	var volume := clampf(-12.0 + fall_speed, -11.0, -2.0)
	play_2d_named(floor_key(body), volume, randf_range(0.78,0.88))
	play_2d_named("gear", volume - 6.0, 0.82)


## Короткий хитмаркер при попадании по мишени или игроку (щелчок + звонкий тик).
func play_hitmarker(pitch: float = 1.0) -> void:
	play_2d_named("hitmarker_tick", -7.0, pitch * randf_range(0.98, 1.04))
	play_2d_named("hitmarker", -7.0, pitch * randf_range(0.96, 1.04))


## Поток по имени (для гильз: "casing_brass_0..2", "casing_hull_0..2").
func get_stream_by_name(stream_name: String) -> AudioStream:
	var variants: Array = _sample_sets.get(stream_name, [])
	if variants.is_empty():
		return null
	return variants[0].get("stream")


## Базовый питч сэмпла по имени (гильзы поднимают тон металлических попаданий).
func get_stream_pitch(stream_name: String) -> float:
	var variants: Array = _sample_sets.get(stream_name, [])
	if variants.is_empty():
		return 1.0
	return float(variants[0].get("pitch", 1.0))


# ---------------------------------------------------------------------------
# Загрузка сэмплов
# ---------------------------------------------------------------------------

func _ensure_samples_loaded() -> void:
	if _samples_loaded:
		return
	_samples_loaded = true
	for key in ["gear", "boot", "step_metal", "step_wood", "hit_metal", "hit_concrete", "hit_wood"]:
		var paths := []
		for i in (5 if key == "gear" else (4 if key == "boot" else 3)):
			paths.append("res://sounds/foley/%s%d.ogg" % [key, i])
		_register_set(key, paths)
	for id in ["pistol", "smg", "shotgun", "rifle", "sniper"]:
		_register_set("tail_" + id, ["res://sounds/foley/tail_%s.ogg" % id])
		_register_set("shot_" + id, [
			"res://sounds/guns/shot_%s_1.wav" % id,
			"res://sounds/guns/shot_%s_2.wav" % id,
			"res://sounds/guns/shot_%s_3.wav" % id,
		])
	# --- Механика и перезарядка (реальные записи) ---
	_register_set("pistol_mag_release", ["res://sounds/mech/mag_release_pistol.wav"])
	_register_set("pistol_mag_out", ["res://sounds/mech/mag_out_pistol.wav"])
	_register_set("pistol_mag_in", ["res://sounds/mech/mag_in_pistol.wav"])
	_register_set("pistol_slide_rack", ["res://sounds/mech/slide_rack_pistol.wav"])
	_register_set("pistol_slide_release", ["res://sounds/mech/slide_release_pistol.wav"])
	_register_set("last_round_pistol", ["res://sounds/mech/last_round_pistol.wav"])
	_register_set("dry_fire_pistol", ["res://sounds/mech/dry_fire_pistol.wav"])

	_register_set("smg_mag_out", ["res://sounds/mech/mag_out_smg.wav"])
	_register_set("smg_mag_in", ["res://sounds/mech/mag_in_smg.wav"])
	_register_set("smg_bolt_release", ["res://sounds/mech/bolt_release_smg.wav"])
	_register_set("last_round_smg", ["res://sounds/mech/last_round_smg.wav"])
	_register_set("dry_fire_smg", ["res://sounds/mech/dry_fire_smg.wav"])
	_register_set("smg_action", ["res://sounds/mech/bolt_release_smg.wav"])

	_register_set("pump_shotgun", ["res://sounds/mech/pump_shotgun.wav"])
	_register_set("shell_insert_shotgun", ["res://sounds/mech/shell_insert_shotgun.wav"])
	_register_set("dry_fire_shotgun", ["res://sounds/mech/dry_fire_shotgun.wav"])

	_register_set("rifle_mag_out", ["res://sounds/mech/mag_out_rifle.wav"])
	_register_set("rifle_mag_in", ["res://sounds/mech/mag_in_rifle.wav"])
	_register_set("rifle_bolt_rack", ["res://sounds/mech/bolt_rack_rifle.wav"])
	_register_set("rifle_bolt_release", ["res://sounds/mech/bolt_release_rifle.wav"])
	_register_set("dry_fire_rifle", ["res://sounds/mech/dry_fire_rifle.wav"])

	_register_set("sniper_mag_out", ["res://sounds/mech/mag_out_sniper.wav"])
	_register_set("sniper_mag_in", ["res://sounds/mech/mag_in_sniper.wav"])
	_register_set("sniper_bolt_cycle", ["res://sounds/mech/bolt_cycle_sniper.wav"])
	_register_set("dry_fire_sniper", ["res://sounds/mech/dry_fire_sniper.wav"])

	_register_set("weapon_switch", ["res://sounds/mech/mag_release_pistol.wav"], 1.05, 2.0)

	# --- Хитмаркер (Kenney Impact Sounds + Interface Sounds, CC0) ---
	_register_set("hitmarker", ["res://sounds/ui/hitmarker.ogg"], 1.15)
	_register_set("hitmarker_tick", ["res://sounds/ui/hitmarker_tick.ogg"])

	# --- Гильзы: реальные записи падения гильз на бетон (Oculus Audio Pack 01, CC BY 4.0) ---
	# Пластиковые гильзы дробовика — те же записи с пониженным тоном.
	_register_set("casing_brass_0", ["res://sounds/casings/casing_concrete_1.ogg"])
	_register_set("casing_brass_1", ["res://sounds/casings/casing_concrete_2.ogg"])
	_register_set("casing_brass_2", ["res://sounds/casings/casing_concrete_3.ogg"])
	_register_set("casing_hull_0", ["res://sounds/casings/casing_concrete_1.ogg"], 0.86)
	_register_set("casing_hull_1", ["res://sounds/casings/casing_concrete_2.ogg"], 0.86)
	_register_set("casing_hull_2", ["res://sounds/casings/casing_concrete_3.ogg"], 0.86)

	# --- Шаги по бетону (Kenney Impact Sounds, CC0) ---
	_register_set("footstep", [
		"res://sounds/footsteps/footstep_concrete_000.ogg",
		"res://sounds/footsteps/footstep_concrete_001.ogg",
		"res://sounds/footsteps/footstep_concrete_002.ogg",
		"res://sounds/footsteps/footstep_concrete_003.ogg",
		"res://sounds/footsteps/footstep_concrete_004.ogg",
	])


func _register_set(key: String, paths: Array, pitch: float = 1.0, volume_db: float = 0.0) -> void:
	var variants: Array = []
	for path in paths:
		var path_str := str(path)
		if not ResourceLoader.exists(path_str):
			push_warning("SoundFX: файл не найден — " + path_str)
			continue
		var stream := load(path_str) as AudioStream
		if stream == null:
			push_warning("SoundFX: не удалось загрузить — " + path_str)
			continue
		variants.append({"stream": stream, "pitch": pitch, "vol": volume_db})
	if not variants.is_empty():
		_sample_sets[key] = variants


# ---------------------------------------------------------------------------
# Пулы плееров
# ---------------------------------------------------------------------------

func _build_pools() -> void:
	for i in POOL_2D_SIZE:
		var player := AudioStreamPlayer.new()
		player.name = "Voice2D_%02d" % i
		player.bus = BUS_SFX
		player.max_polyphony = 4
		add_child(player)
		_pool_2d.append(player)
	for i in POOL_3D_SIZE:
		var player := AudioStreamPlayer3D.new()
		player.name = "Voice3D_%02d" % i
		player.bus = BUS_SFX
		player.max_polyphony = 2
		player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		player.panning_strength = 0.8
		player.unit_size = 4.0
		player.max_distance = 45.0
		add_child(player)
		_pool_3d.append(player)


func _play_on_2d(stream: AudioStream, volume_db: float, pitch: float) -> void:
	if stream == null or _pool_2d.is_empty():
		return
	var player := _pool_2d[_next_2d]
	_next_2d = (_next_2d + 1) % _pool_2d.size()
	player.stream = stream
	player.volume_db = clampf(volume_db, -60.0, 12.0)
	player.pitch_scale = clampf(pitch, 0.3, 3.0)
	player.play()


func _play_on_3d(stream: AudioStream, position: Vector3, volume_db: float, pitch: float, unit_size: float, max_distance: float) -> void:
	if stream == null or _pool_3d.is_empty():
		return
	var player := _pool_3d[_next_3d]
	_next_3d = (_next_3d + 1) % _pool_3d.size()
	player.stop()
	player.stream = stream
	player.volume_db = clampf(volume_db, -60.0, 12.0)
	player.pitch_scale = clampf(pitch, 0.3, 3.0)
	player.unit_size = unit_size
	player.max_distance = max_distance
	player.global_position = position
	var camera := get_viewport().get_camera_3d()
	if camera:
		var ear := camera.global_position
		var distance := ear.distance_to(position)
		var blocked := false
		if distance > 1.5 and Engine.is_in_physics_frame():
			var ray := PhysicsRayQueryParameters3D.create(ear, position.move_toward(ear, 0.12), 1)
			if camera.get_parent() is CollisionObject3D:
				ray.exclude = [camera.get_parent().get_rid()]
			blocked = not camera.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()
		player.attenuation_filter_cutoff_hz = 1300.0 if blocked else clampf(17800.0 - distance * 240.0, 4100.0, 17800.0)
		player.attenuation_filter_db = -35.0 if blocked else -15.0
		if blocked:
			player.volume_db -= 9.0
	player.play()
