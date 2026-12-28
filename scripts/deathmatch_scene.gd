extends Node3D

## Сцена дезматча: сетевой (через Online/EOS) и локальный (для тестов).
##
##  - карта deathmatch_map.gd, игрок FPSPlayer с хитбоксами по частям тела;
##  - здоровье и дебаффы в CombatHealth (голова/торс/руки/ноги);
##  - всё оружие бесплатное: по B открывается колесо выбора оружия (WeaponWheel),
##    выбор бесплатно выдаёт ствол и скрывает колесо; слоты 1/2/3;
##  - респавн через 3 секунды (таймер ведёт хост), лимит убийств 25;
##  - HUD dm_hud.gd (HP, части тела, дебаффы, патроны, таблица, килл-фид).

const DM_RULES = preload("res://scripts/deathmatch_rules.gd")
const WEAPON_DATA = preload("res://scripts/weapon_data.gd")

@onready var player: FPSPlayer = $Player
@onready var lens_rect: ColorRect = $Lens/BodycamLens
@onready var hud = $DMHUD

var _settings: Node
var _online: Node
var _online_match: bool = false
var _local_id: int = 1

# --- Состояние матча (локальное) ---
var _alive: bool = true
var _respawn_left: float = 0.0
var _match_ended: bool = false
var _winner_id: int = -1
var _buy_time_left: float = DM_RULES.BUY_TIME
var _loadout: Dictionary = {"primary": "", "secondary": "pistol", "third": ""}
var _current_slot: String = "secondary"
var _slot_states: Dictionary = {}
var _shop_open: bool = false
var _stats: Dictionary = {}
var _roster: Array = []


func _ready() -> void:
	preload("res://scripts/facility.gd").setup(self, false)
	var sfx := get_node_or_null("/root/SoundFX")
	if sfx != null and sfx.has_method("set_environment"):
		sfx.set_environment("deathmatch")
	_settings = get_node_or_null("/root/Settings")
	if _settings != null and _settings.has_signal("changed"):
		_settings.changed.connect(_on_setting_changed)
	_apply_settings()

	_online = get_node_or_null("/root/Online")
	_online_match = _online != null and _online.has_method("is_online") and _online.is_online()
	_local_id = int(_online.get_local_peer_id()) if _online_match else 1

	if _online != null:
		if _online.has_signal("dm_kill"):
			_online.dm_kill.connect(_on_dm_kill)
		if _online.has_signal("dm_respawn"):
			_online.dm_respawn.connect(_on_dm_respawn)
		if _online.has_signal("dm_match_ended"):
			_online.dm_match_ended.connect(_on_dm_match_ended)
		if _online.has_signal("dm_stats_changed"):
			_online.dm_stats_changed.connect(_on_dm_stats_changed)
		if _online.has_signal("roster_changed"):
			_online.roster_changed.connect(_on_roster_changed)
		if _online.has_signal("session_ended"):
			_online.session_ended.connect(_on_session_ended)
		if _online.has_method("set_solo_activity") and not _online_match:
			_online.set_solo_activity("Дезматч")
		if _online.has_method("set_local_dm_score"):
			_online.set_local_dm_score(0, 0)

	if hud != null:
		hud.buy_requested.connect(_on_buy_requested)
		hud.close_shop_requested.connect(_close_shop)
		hud.leave_requested.connect(_leave_to_menu)

	# Игрок: здоровье, хитбоксы частей тела, стартовый пистолет.
	if player != null:
		player.set_combat_enabled(true, _local_id)
		player.reset_health()
		if player.weapon != null:
			player.weapon.apply_weapon_data(WEAPON_DATA.get_weapon("pistol"), true)
	_current_slot = "secondary"
	_loadout = {"primary": "", "secondary": "pistol", "third": ""}
	_slot_states.clear()

	# Ростер и статистика (могли прийти до готовности сцены).
	if _online != null:
		if _online.has_method("get_roster"):
			_roster = _online.get_roster()
		if _online.has_method("get_dm_stats"):
			_stats = _online.get_dm_stats()
	if _roster.is_empty() and not _online_match:
		var solo_name := "Игрок"
		if _online != null and str(_online.display_name).strip_edges() != "":
			solo_name = str(_online.display_name)
		_roster = [{"peer_id": _local_id, "name": solo_name, "index": 0}]
		_stats = {_local_id: {"kills": 0, "deaths": 0}}

	if _online != null and _online.has_method("on_game_scene_ready"):
		_online.on_game_scene_ready(self)
		# Хост мог инициализировать дезматч внутри on_game_scene_ready.
		if _online.has_method("get_dm_stats"):
			var latest: Dictionary = _online.get_dm_stats()
			if not latest.is_empty():
				_stats = latest
		if _online.has_method("get_roster"):
			var latest_roster: Array = _online.get_roster()
			if not latest_roster.is_empty():
				_roster = latest_roster

	# Позиция локального игрока в дезматче — по слоту из ростера (если Online
	# не применял спавн, например в локальном режиме).
	if not _online_match and player != null:
		player.global_position = DM_RULES.get_spawn_point(0)
		player.velocity = Vector3.ZERO
		player.cam_yaw = 0.0
		player.aim_yaw = 0.0
		player.cam_pitch = 0.0
		player.aim_pitch = 0.0
		player.lean_input = 0.0
		player.lean_blend = 0.0

	if player != null and player.weapon != null:
		player.weapon.refill_ammo()
	_update_hud()


func _exit_tree() -> void:
	var sound := get_node_or_null("/root/SoundFX")
	if sound:
		sound.set_environment("menu")
	if _online != null:
		if _online.has_method("set_local_dm_score"):
			_online.set_local_dm_score(0, 0)
		if _online.has_method("set_solo_activity"):
			_online.set_solo_activity("")
		if _online.has_method("on_game_scene_exit"):
			_online.on_game_scene_exit(self)
	if get_tree() != null and not get_tree().paused:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


const DM_WEAPON_ACTIONS: Array[String] = ["slot_primary", "slot_secondary", "slot_third", "weapon_4", "weapon_5"]
## Через сколько секунд после последней прокрутки мыши панель-колесо скрывается.
const WHEEL_SCROLL_CLOSE_DELAY: float = 0.8

var _wheel_auto_close_left: float = 0.0


func _input(event: InputEvent) -> void:
	if get_tree() == null or get_tree().paused:
		return
	if event.is_action_pressed("buy_menu"):
		if _match_ended:
			return
		if _shop_open:
			_close_shop()
		elif _alive:
			_open_shop()
		get_viewport().set_input_as_handled()
		return
	var wheel_step := 0
	if event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			wheel_step = 1
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			wheel_step = -1
	if _shop_open:
		# Выбор оружия — только через панель по B: пока она открыта, Esc/B
		# закрывают её, 1–5, клик или прокрутка мыши выбирают оружие (бесплатно);
		# после выбора панель скрывается.
		if event.is_action_pressed("ui_cancel"):
			_close_shop()
			get_viewport().set_input_as_handled()
			return
		if wheel_step != 0:
			_cycle_dm_weapon(wheel_step, false)
			get_viewport().set_input_as_handled()
			return
		var order: Array[String] = WEAPON_DATA.get_order()
		for i in mini(DM_WEAPON_ACTIONS.size(), order.size()):
			if event.is_action_pressed(DM_WEAPON_ACTIONS[i]):
				_on_buy_requested(order[i])
				get_viewport().set_input_as_handled()
				return
		return
	# В обычной игре (панель закрыта) 1–5 и колесо мыши ничего не делают.


func _process(delta: float) -> void:
	# Панель, открытая по B: после выбора прокруткой мыши скрывается через паузу.
	if _shop_open and _wheel_auto_close_left > 0.0:
		_wheel_auto_close_left -= delta
		if _wheel_auto_close_left <= 0.0:
			_close_shop()
	if not _match_ended:
		if _alive:
			_buy_time_left = maxf(_buy_time_left - delta, 0.0)
		else:
			_respawn_left = maxf(_respawn_left - delta, 0.0)
			# В локальном режиме (без хоста) возрождаемся сами.
			if not _online_match and _respawn_left <= 0.0:
				_respawn_local(randi() % DM_RULES.SPAWN_POINTS.size())
	_update_hud()


func _unhandled_input(event: InputEvent) -> void:
	# Страховка: если сцена не получила _input (например, из-за порядка узлов),
	# Esc всё равно закрывает магазин, не открывая паузу.
	if event.is_action_pressed("ui_cancel") and _shop_open and not get_tree().paused:
		_close_shop()
		get_viewport().set_input_as_handled()


# ---------------------------------------------------------------------------
# Магазин (в стиле CS2)
# ---------------------------------------------------------------------------

func _open_shop() -> void:
	if _shop_open or not _alive or _match_ended:
		return
	_shop_open = true
	_wheel_auto_close_left = 0.0
	if player != null:
		player.set_input_enabled(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_update_hud()


func _close_shop() -> void:
	if not _shop_open:
		return
	_shop_open = false
	_wheel_auto_close_left = 0.0
	if player != null and _alive and not _match_ended and get_tree() != null and not get_tree().paused:
		player.set_input_enabled(true)
	if get_tree() != null and not get_tree().paused and not _match_ended:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_update_hud()


## Выбор оружия из панели (B): всё оружие бесплатное — без цен, денег,
## зоны и таймера закупки. close_panel = true — после выбора панель скрывается
## (клик, 1–5, прокрутка при закрытой панели); false — панель остаётся открытой
## до паузы после прокрутки мыши.
func _on_buy_requested(weapon_id: String, close_panel: bool = true) -> void:
	if not WEAPON_DATA.has_weapon(weapon_id) or not _alive or _match_ended:
		return
	if player == null or player.weapon == null:
		return
	var data: Dictionary = WEAPON_DATA.get_weapon(weapon_id)
	var natural_slot := str(data.get("slot", "primary"))
	var target_slot := "secondary"
	var already_owned := natural_slot == "secondary"
	if natural_slot != "secondary":
		for slot in ["primary", "third"]:
			if str(_loadout.get(slot, "")) == weapon_id:
				target_slot = slot
				already_owned = true
				break
		if not already_owned:
			# Первое основное оружие — в слот 1, второе — в слот 3; если оба заняты,
			# заменяем текущий основной слот (или слот 1).
			if str(_loadout.get("primary", "")) == "":
				target_slot = "primary"
			elif str(_loadout.get("third", "")) == "":
				target_slot = "third"
			elif _current_slot == "primary" or _current_slot == "third":
				target_slot = _current_slot
			else:
				target_slot = "primary"
	# Это оружие уже в руках — просто закрываем панель (если нужно).
	if target_slot == _current_slot and str(_loadout.get(target_slot, "")) == weapon_id:
		if close_panel:
			_close_shop()
		return
	_loadout[target_slot] = weapon_id
	if not already_owned:
		_slot_states.erase(target_slot)
	if target_slot == _current_slot:
		_equip_slot(target_slot, true)
	else:
		_equip_slot(target_slot)
	if close_panel:
		_close_shop()


## Прокрутка мыши при открытой панели: перебирает всё оружие по кругу (бесплатно),
## оставляет панель открытой и обновляет подсветку; панель закрывается через паузу
## после последней прокрутки.
func _cycle_dm_weapon(step: int, close_panel: bool) -> void:
	if player == null or player.weapon == null or not _alive or _match_ended:
		return
	var order: Array[String] = WEAPON_DATA.get_order()
	if order.is_empty():
		return
	var idx := order.find(str(player.weapon.current_weapon_id))
	if idx < 0:
		idx = 0
	idx = posmod(idx + step, order.size())
	_on_buy_requested(order[idx], close_panel)
	if not close_panel and _shop_open:
		_wheel_auto_close_left = WHEEL_SCROLL_CLOSE_DELAY


## Переключение слота 1/2/3: сохраняет патроны текущего оружия и восстанавливает
## патроны выбранного (новое оружие из колеса приходит с полным боезапасом).
func _equip_slot(slot: String, force: bool = false) -> void:
	if player == null or player.weapon == null:
		return
	if not force and slot == _current_slot:
		return
	var weapon_id := str(_loadout.get(slot, ""))
	if weapon_id == "":
		return
	var weapon = player.weapon
	if not force:
		_slot_states[_current_slot] = weapon.get_weapon_state()
		weapon.cancel_reload()
	var saved: Dictionary = _slot_states.get(slot, {})
	weapon.apply_weapon_data(WEAPON_DATA.get_weapon(weapon_id), true, saved)
	_current_slot = slot
	var sfx := get_node_or_null("/root/SoundFX")
	if sfx != null and sfx.has_method("play_2d_named"):
		sfx.play_2d_named("weapon_switch", -7.0, randf_range(0.96, 1.04))


# ---------------------------------------------------------------------------
# Урон, смерть, респавн, конец матча (события Online)
# ---------------------------------------------------------------------------

## Вызывается Online по RPC _rpc_dm_damage на всех пирах.
func handle_dm_damage(victim_id: int, part: String, final_damage: float, new_hp: float, attacker_id: int, killed: bool) -> void:
	if victim_id == _local_id:
		var hp_before := 100.0
		if player != null and player.health != null:
			hp_before = float(player.health.hp)
		if player != null and player.has_method("apply_server_damage"):
			player.apply_server_damage(part, final_damage, new_hp)
		var hp_after := new_hp
		if player != null and player.health != null:
			hp_after = float(player.health.hp)
		var lost := maxf(hp_before - hp_after, 0.0)
		# Визуальный импакт: вспышка/виньетка, низкое HP/смерть и реакция HUD.
		if (lost > 0.0 or killed) and hud != null and hud.has_method("trigger_damage_feedback"):
			hud.trigger_damage_feedback(lost, killed)
		if killed:
			_on_local_death()
	if attacker_id == _local_id and victim_id != _local_id and hud != null:
		hud.flash_hit_marker()


func _on_local_death() -> void:
	if not _alive:
		return
	_alive = false
	_respawn_left = DM_RULES.RESPAWN_DELAY
	if _shop_open:
		_shop_open = false
		if get_tree() != null and not get_tree().paused:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if player != null:
		player.set_input_enabled(false)
		if player.weapon != null:
			player.weapon.cancel_reload()


func _on_dm_respawn(peer_id: int, spawn_index: int) -> void:
	if peer_id != _local_id:
		return
	_respawn_local(spawn_index)


func _respawn_local(spawn_index: int) -> void:
	if _match_ended:
		return
	_alive = true
	_respawn_left = 0.0
	_buy_time_left = DM_RULES.BUY_TIME
	_slot_states.clear()
	_shop_open = false
	if player != null:
		var pos := DM_RULES.get_spawn_point(spawn_index)
		player.global_position = pos
		player.velocity = Vector3.ZERO
		player.rotation.y = 0.0
		player.cam_yaw = 0.0
		player.aim_yaw = 0.0
		player.cam_pitch = 0.0
		player.aim_pitch = 0.0
		player.lean_input = 0.0
		player.lean_blend = 0.0
		if player.has_method("reset_health"):
			player.reset_health()
		if player.weapon != null:
			player.weapon.cancel_reload()
		_equip_slot(_current_slot, true)
		player.set_input_enabled(not get_tree().paused)
	if get_tree() != null and not get_tree().paused:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _on_dm_kill(killer_id: int, victim_id: int, weapon_id: String) -> void:
	var killer_name := _name_for(killer_id)
	var victim_name := _name_for(victim_id)
	var weapon_name := str(WEAPON_DATA.get_weapon(weapon_id).get("name", weapon_id))
	var text := "%s  [%s]  %s" % [killer_name, weapon_name, victim_name]
	if killer_id == _local_id:
		text = "ВЫ УБИЛИ: %s  [%s]" % [victim_name, weapon_name]
	if hud != null:
		hud.push_killfeed(text)


func _on_dm_stats_changed(stats: Dictionary) -> void:
	_stats = stats.duplicate(true)


func _on_roster_changed(roster: Array) -> void:
	_roster = roster.duplicate(true)


func _on_dm_match_ended(winner_id: int) -> void:
	if _match_ended:
		return
	_match_ended = true
	_winner_id = winner_id
	_shop_open = false
	_alive = true
	if player != null:
		if player.weapon != null:
			player.weapon.cancel_reload()
		player.set_input_enabled(false)
	if get_tree() != null:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _on_session_ended(_reason: String) -> void:
	if get_tree() == null:
		return
	get_tree().paused = false
	if get_tree().current_scene == self:
		get_tree().change_scene_to_file("res://scenes/main_menu.tscn")


func _leave_to_menu() -> void:
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if _online != null and _online.has_method("is_online") and _online.is_online():
		await _online.leave_session()
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")


# ---------------------------------------------------------------------------
# HUD
# ---------------------------------------------------------------------------

func _update_hud() -> void:
	_sync_discord_dm_score()
	if hud == null:
		return
	hud.set_scene_state(_build_hud_state())


func _sync_discord_dm_score() -> void:
	if _online == null or not _online.has_method("set_local_dm_score"):
		return
	var st: Dictionary = _stats.get(_local_id, {})
	_online.set_local_dm_score(int(st.get("kills", 0)), int(st.get("deaths", 0)))


func _build_hud_state() -> Dictionary:
	var hp := 100.0
	var max_hp := 100.0
	var parts: Dictionary = {"head": 0.0, "torso": 0.0, "arm_left": 0.0, "arm_right": 0.0, "leg_left": 0.0, "leg_right": 0.0}
	var hit_slow := 0.0
	var hit_slow_left := 0.0
	var leg_slow := 0.0
	var reload_slow := 0.0
	var head_trauma := 0.0
	if player != null and player.health != null:
		var health = player.health
		hp = float(health.hp)
		max_hp = float(health.max_hp)
		parts = health.part_damage
		hit_slow = float(health.get_hit_slow())
		hit_slow_left = float(health.general_slow_time_left)
		leg_slow = float(health.get_leg_slow())
		reload_slow = float(health.get_reload_time_increase())
		head_trauma = float(health.get_head_trauma_fraction())

	var weapon = player.weapon if player != null else null
	return {
		"alive": _alive,
		"match_ended": _match_ended,
		"shop_open": _shop_open,
		"online": _online_match,
		"hp": hp,
		"max_hp": max_hp,
		"part_damage": parts,
		"hit_slow": hit_slow,
		"hit_slow_left": hit_slow_left,
		"leg_slow": leg_slow,
		"reload_slow": reload_slow,
		"head_trauma": head_trauma,
		"weapon_name": str(weapon.current_weapon_name) if weapon != null else "",
		"weapon_id": str(weapon.current_weapon_id) if weapon != null else "pistol",
		"ammo": int(weapon.current_ammo) if weapon != null else 0,
		"reserve_text": str(weapon.get_reserve_display()) if weapon != null else "0",
		"reloading": bool(weapon.is_reloading) if weapon != null else false,
		"stats": _stats,
		"roster": _roster,
		"local_peer_id": _local_id,
		"respawn_time_left": _respawn_left,
		"winner_name": _name_for(_winner_id) if _winner_id >= 0 else "",
		# Всё оружие в дезматче бесплатное: колесо доступно, пока игрок жив.
		"can_buy": _alive and not _match_ended,
		"buy_time_left": 0.0,
		"in_buy_zone": true,
		"loadout": _loadout.duplicate(true),
		"current_slot": _current_slot,
	}


func _name_for(peer_id: int) -> String:
	for entry in _roster:
		if int(entry.get("peer_id", 0)) == peer_id:
			return str(entry.get("name", "?"))
	return "Игрок %d" % peer_id


# ---------------------------------------------------------------------------
# Настройки (как в game_scene.gd: чувствительность, FOV, параметры линзы)
# ---------------------------------------------------------------------------

func _on_setting_changed(_key: String, _value) -> void:
	_apply_settings()


func _apply_settings() -> void:
	var sensitivity := 0.0022
	var fov := 105.0
	var distortion := 0.16
	var chromatic := 0.00055
	var vignette := 0.7
	var grain := 0.012
	var auto_reload := false

	if _settings != null:
		sensitivity = float(_settings.get_value("mouse_sensitivity"))
		fov = float(_settings.get_value("fov"))
		distortion = float(_settings.get_value("lens_distortion"))
		chromatic = float(_settings.get_value("chromatic_aberration"))
		vignette = float(_settings.get_value("vignette"))
		grain = float(_settings.get_value("film_grain"))
		auto_reload = bool(_settings.get_value("auto_reload"))

	if player != null:
		if player.weapon != null:
			player.weapon.mouse_sensitivity = sensitivity
			player.weapon.auto_reload_on_empty = auto_reload
		if player.camera != null:
			player.camera.base_fov = fov
			var attributes := player.camera.attributes as CameraAttributesPractical
			if attributes != null:
				attributes.auto_exposure_enabled = false
				attributes.exposure_multiplier = 2.4

	if lens_rect != null:
		var material := lens_rect.material as ShaderMaterial
		if material != null:
			material.set_shader_parameter("distortion", distortion)
			material.set_shader_parameter("chromatic_aberration", chromatic)
			material.set_shader_parameter("vignette_strength", vignette)
			material.set_shader_parameter("grain_amount", grain)
