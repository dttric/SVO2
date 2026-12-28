extends Node

## Сетевой менеджер игры (autoload "Online").
##
## Работает поверх EOSG (Epic Online Services for Godot):
##  - EOS P2P + EOS-лобби через HMultiplayer / EOSGMultiplayerPeer (транспорт по умолчанию);
##  - ENet-транспорт HMultiplayer для локальной разработки и автотестов (--eosg-transport=enet).
##
## Сетевая модель — звезда (клиент-сервер) с хостом-авторитетом:
##  - хост симулирует мишени, валидирует выстрелы и ведёт счёт;
##  - клиенты присылают хосту только свой ввод/состояние и запросы выстрела;
##  - хост рассылает снимки мишеней (20 Гц), состояния игроков (20 Гц), ростер и счёт.
##
## Учётные данные EOS не хранятся в репозитории: project settings eosg/credentials/*,
## eos.cfg (res:// или user://), переменные окружения EOS_*.

signal status_changed(text: String, code: String)
signal lobby_changed(lobby_id: String, is_host: bool)
signal players_changed(players: Array)
signal roster_changed(roster: Array)
signal scores_changed(scores: Dictionary)
signal session_ended(reason: String)
signal lobby_mode_changed(mode: int)

# Дезматч: события от хоста (всем пирам, включая хоста через call_local).
signal dm_damage(victim_id: int, part: String, final_damage: float, new_hp: float, attacker_id: int, killed: bool)
signal dm_kill(killer_id: int, victim_id: int, weapon_id: String)
signal dm_respawn(peer_id: int, spawn_index: int)
signal dm_stats_changed(stats: Dictionary)
signal dm_match_ended(winner_id: int)

const REMOTE_PLAYER_SCRIPT := preload("res://scripts/remote_player.gd")
const CREDENTIALS_SCRIPT := preload("res://addons/epic-online-services-godot/heos/hcredentials.gd")
const EOS_API := preload("res://addons/epic-online-services-godot/eos.gd")
const WEAPON_DATA := preload("res://scripts/weapon_data.gd")
const DM_RULES := preload("res://scripts/deathmatch_rules.gd")
const DISCORD_PRESENCE_SCRIPT := preload("res://addons/discord_rich_presence/discord_rich_presence.gd")
const EOS_SECRETS := preload("res://scripts/eos_secrets.gd")

const MAX_PLAYERS := 4
const EOS_BUCKET := "SVO2RANGE"
const TARGET_SYNC_RATE := 20.0
const PLAYER_SYNC_RATE := 20.0
const HANDSHAKE_TIMEOUT: float = 6.0
const EOS_TASK_TIMEOUT_SECONDS: float = 10.0
const EOS_LOGIN_TIMEOUT_SECONDS: float = 18.0

## Режимы игры.
const MODE_RANGE: int = 0
const MODE_DEATHMATCH: int = 1

## Точки респавна для слотов 0..3 (в пределах тира, вдали от укрытий).
const SPAWN_POINTS: Array[Vector3] = [
	Vector3(0.0, 0.0, 15.5),
	Vector3(-2.4, 0.0, 15.5),
	Vector3(2.4, 0.0, 15.5),
	Vector3(-4.8, 0.0, 15.5),
]

const CRED_KEYS: Array[String] = [
	"product_name", "product_version", "product_id", "sandbox_id",
	"deployment_id", "client_id", "client_secret", "encryption_key",
]
const REQUIRED_CRED_KEYS: Array[String] = [
	"product_id", "sandbox_id", "deployment_id", "client_id", "client_secret",
]

# --- Публичное состояние ---
var display_name: String = ""
var status_code: String = "offline"          # offline / connecting / ready / no_credentials / error
var status_text: String = "СЕТЬ НЕ АКТИВНА"
var in_lobby: bool = false
var is_hosting: bool = false
var lobby_id: String = ""
var roster: Array = []                        # [{peer_id, name, index}]
var scores: Dictionary = {}                   # peer_id -> int (тир)
var last_notice: String = ""
## Выбранный в лобби режим (синхронизируется хостом) и режим текущего матча.
var game_mode: int = MODE_RANGE
var current_mode: int = MODE_RANGE

var local_peer_id: int = 1
var _in_game: bool = false
var _leaving: bool = false
var _eos_busy: bool = false
var _eos_attempt: int = 0
var _game_scene: Node = null
var _avatars: Dictionary = {}                 # peer_id -> remote avatar Node3D
var _avatars_root: Node3D = null
var _local_spawn_applied: bool = false
var _target_send_timer: float = 0.0
var _player_send_timer: float = 0.0

# --- Защита от старых/чужих сборок (BuildGuard) ---
var version_ok: bool = false
var _handshake_deadline: float = 0.0
var _pending_peers: Dictionary = {}           # peer_id -> оставшееся время рукопожатия
var _pending_names: Dictionary = {}           # peer_id -> ник из рукопожатия
var _peer_builds: Dictionary = {}             # peer_id -> build_info

# --- Дезматч (авторитетно на хосте) ---
var _dm_states: Dictionary = {}               # peer_id -> {hp, alive, respawn}
var _dm_stats: Dictionary = {}                # peer_id -> {kills, deaths}
var _dm_ended: bool = false

# --- Хост-авторитетное оружие/патроны (защита от Cheat Engine) ---
# peer_id -> {weapon_id, ammo, reloading_until, last_shot_msec, slots}
var _weapon_states: Dictionary = {}

# --- Discord Rich Presence (чистый GDScript, локальный IPC Discord) ---
var _discord_presence: Node = null
var _discord_app_id: String = ""
var _presence_started_at: int = 0
var _last_discord_activity: Dictionary = {}
var _solo_activity: String = ""
var _presence_phrase_index: int = 0
var _presence_phrase_timer: float = 0.0
var _range_score: int = 0
var _local_dm_kills: int = 0
var _local_dm_deaths: int = 0

const DISCORD_PHRASE_ROTATE_SECONDS := 25.0
const DISCORD_MENU_PHRASES: Array[String] = [
	"Выбирает режим",
	"Разминается перед матчем",
	"Скучает по стрельбе",
	"Настраивает прицел",
]
const DISCORD_RANGE_PHRASES: Array[String] = [
	"Учится стрелять",
	"Не нашёл AimLabs",
	"Тренирует прицел",
	"Стреляет по мишеням",
	"Осваивает тир",
]


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	display_name = _load_display_name()
	_presence_started_at = int(Time.get_unix_time_from_system())
	_init_discord_presence()
	var hm = get_node_or_null("/root/HMultiplayer")
	if hm != null:
		hm.hosted.connect(_on_hosted)
		hm.joined.connect(_on_joined)
		hm.peer_joined.connect(_on_peer_joined)
		hm.peer_left.connect(_on_peer_left)
		hm.ended.connect(_on_ended)
		hm.join_failed.connect(_on_join_failed)
	_set_status("offline", "СЕТЬ НЕ АКТИВНА · ОТКРОЙТЕ «СЕТЕВАЯ ИГРА»")
	_update_discord_presence()


# ===========================================================================
# Публичный интерфейс
# ===========================================================================

func is_online() -> bool:
	return in_lobby


func is_in_game() -> bool:
	return _in_game and in_lobby


func is_eos_transport() -> bool:
	var hm = get_node_or_null("/root/HMultiplayer")
	return hm != null and int(hm.transport) == 1


func get_local_peer_id() -> int:
	return local_peer_id


func get_roster() -> Array:
	return roster.duplicate(true)


func get_score(peer_id: int) -> int:
	return int(scores.get(peer_id, 0))


func get_join_target() -> String:
	var hm = get_node_or_null("/root/HMultiplayer")
	if hm == null:
		return ""
	if is_eos_transport():
		if hm.lobby != null:
			return str(hm.lobby.lobby_id)
		return lobby_id
	return "127.0.0.1:%d" % int(hm.enet_port)


func _clean_display_name(new_name: String) -> String:
	var clean := new_name.strip_edges()
	clean = clean.replace("\n", " ").replace("\r", " ").replace("\t", " ")
	while clean.contains("  "):
		clean = clean.replace("  ", " ")
	if clean.length() > 20:
		clean = clean.substr(0, 20).strip_edges()
	if clean == "":
		clean = "Player"
	return clean


## Задаёт имя игрока (сохраняется в user://online.cfg).
## В лобби имя сразу обновляется в ростере (у хоста — локально и рассылкой,
## у клиента — запросом хосту).
func set_display_name(new_name: String) -> void:
	var clean := _clean_display_name(new_name)
	var changed := clean != display_name
	display_name = clean
	var cfg := ConfigFile.new()
	cfg.set_value("player", "name", display_name)
	cfg.save("user://online.cfg")
	if in_lobby and version_ok and changed:
		if is_hosting:
			_apply_local_roster_name()
		else:
			_rpc_request_name.rpc_id(1, display_name)
	_update_discord_presence()


func _set_roster_name(peer_id: int, new_name: String) -> bool:
	var clean := _clean_display_name(new_name)
	for i in roster.size():
		var entry: Dictionary = roster[i]
		if int(entry.get("peer_id", 0)) == peer_id:
			if str(entry.get("name", "")) == clean:
				return false
			entry["name"] = clean
			roster[i] = entry
			return true
	return false


func _apply_local_roster_name() -> void:
	if not is_hosting:
		return
	if not _set_roster_name(local_peer_id, display_name):
		return
	rpc("_rpc_roster", roster.duplicate(true))
	_sync_avatars()
	players_changed.emit(roster.duplicate(true))
	roster_changed.emit(roster.duplicate(true))


## Инициализация EOS (платформа + анонимный вход) или проверка ENet-режима.
func ensure_ready_async(force_version_check: bool = false) -> bool:
	var hm = get_node_or_null("/root/HMultiplayer")
	if hm == null:
		_set_status("error", "СЕТЕВОЙ МОДУЛЬ EOSG НЕДОСТУПЕН")
		return false

	# Проверка сборки/манифеста до входа в сеть (release — только из манифеста,
	# dev — только с точно такой же dev-сборкой).
	if not in_lobby:
		var bg := get_node_or_null("/root/BuildGuard")
		if bg != null:
			_set_status("connecting", "ПРОВЕРКА ВЕРСИИ СБОРКИ...")
			var version_allowed: bool = await bg.ensure_online_allowed_async(force_version_check)
			if not is_inside_tree():
				return false
			if not version_allowed:
				_set_status("obsolete", str(bg.manifest_error))
				return false

	# ENet — только для локальной разработки/тестов, EOS не требуется.
	if not is_eos_transport():
		if not in_lobby:
			_set_status("ready", "ТРАНСПОРТ: ENET · ПОРТ %d (РЕЖИМ РАЗРАБОТКИ)" % int(hm.enet_port))
		return true

	var hplatform = get_node_or_null("/root/HPlatform")
	var hauth = get_node_or_null("/root/HAuth")
	if hplatform == null or hauth == null:
		_set_status("error", "МОДУЛИ EOSG (HPlatform/HAuth) НЕ ЗАГРУЖЕНЫ")
		return false

	if hplatform.is_ready() and hauth.is_logged_in():
		_set_status("ready", "EOS: ВХОД ВЫПОЛНЕН · %s" % display_name)
		return true
	if _eos_busy:
		return false

	var creds := _load_credentials()
	var missing: Array[String] = []
	for key in REQUIRED_CRED_KEYS:
		if str(creds.get(key, "")).strip_edges() == "":
			missing.append(key)
	if not missing.is_empty():
		var message := "EOS НЕ НАСТРОЕН: ЗАПОЛНИТЕ eos.cfg (%s)" % ", ".join(missing)
		if FileAccess.file_exists("res://eos.cfg") or FileAccess.file_exists("user://eos.cfg"):
			message += " · eos.cfg найден: проверьте, что комментарии начинаются с ';', а ключи лежат в секции [eos]"
		_set_status("no_credentials", message)
		return false

	# Вход в EOS идёт в отдельной корутине, а здесь ждём его завершения с жёстким
	# таймаутом: если EOS SDK завис или пропала сеть до Epic, игрок получит
	# ошибку и сможет повторить вход, а не бесконечное «EOS: ВХОД...».
	_eos_busy = true
	_eos_attempt += 1
	var attempt := _eos_attempt
	var state := {"done": false, "ok": false}
	_eos_login_attempt(attempt, creds, state)
	var deadline_msec := Time.get_ticks_msec() + int(EOS_LOGIN_TIMEOUT_SECONDS * 1000.0)
	while not bool(state.get("done", false)):
		if Time.get_ticks_msec() >= deadline_msec:
			if attempt == _eos_attempt:
				_eos_attempt += 1
				_eos_busy = false
				var hauth_now = get_node_or_null("/root/HAuth")
				if hauth_now != null and hauth_now.has_method("cancel_login_async"):
					hauth_now.cancel_login_async()
				_set_status("eos_error", "EOS: ТАЙМАУТ ВХОДА · ПРОВЕРЬТЕ ИНТЕРНЕТ/VPN И НАЖМИТЕ «ПОВТОРИТЬ ВХОД»")
			return false
		await get_tree().process_frame
	if attempt != _eos_attempt:
		return false
	return bool(state.get("ok", false))


func _eos_login_attempt(attempt: int, creds: Dictionary, state: Dictionary) -> void:
	var hplatform = get_node_or_null("/root/HPlatform")
	var hauth = get_node_or_null("/root/HAuth")
	if hplatform == null or hauth == null:
		if attempt == _eos_attempt:
			_eos_busy = false
			_set_status("error", "МОДУЛИ EOSG (HPlatform/HAuth) НЕ ЗАГРУЖЕНЫ")
		state["done"] = true
		state["ok"] = false
		return

	if not hplatform.is_ready():
		_set_status("connecting", "EOS: ИНИЦИАЛИЗАЦИЯ ПЛАТФОРМЫ...")
		hplatform.set("task_network_timeout_seconds", EOS_TASK_TIMEOUT_SECONDS)
		var credentials = CREDENTIALS_SCRIPT.new()
		for key in CRED_KEYS:
			credentials.set(key, str(creds.get(key, "")))
		var setup_ok: bool = await hplatform.setup_eos_async(credentials)
		if attempt != _eos_attempt:
			return
		if not setup_ok:
			_eos_busy = false
			_set_status("eos_error", "EOS: ОШИБКА ЗАПУСКА ПЛАТФОРМЫ: " + _eos_error_text(hplatform.last_result))
			state["done"] = true
			state["ok"] = false
			return

	_set_status("connecting", "EOS: ВХОД...")
	var logged: bool = false
	var devtool_credential := _devtool_credential()
	if devtool_credential != "":
		# Тест двух копий на одном ПК: Epic Dev Auth Tool (localhost:4545).
		var devtool_host := OS.get_environment("EOS_DEVTOOL_HOST")
		if devtool_host.strip_edges() == "":
			devtool_host = "localhost:4545"
		logged = await hauth.login_devtool_async(devtool_host, devtool_credential)
	else:
		logged = await hauth.login_anonymous_async(display_name)
	if attempt != _eos_attempt:
		return
	_eos_busy = false
	state["done"] = true
	state["ok"] = logged
	if not logged:
		_set_status("eos_error", "EOS: ОШИБКА ВХОДА: " + _eos_error_text(hauth.last_result))
		return
	_set_status("ready", "EOS: ВХОД ВЫПОЛНЕН · %s" % display_name)


func _eos_error_text(result) -> String:
	var raw := _result_text(result)
	var lower := raw.to_lower()
	if lower.contains("noconnection") or lower.contains("timedout") or lower.contains("timeout") or lower.contains("no connection"):
		return "НЕТ СВЯЗИ С EPIC GAMES · ПРОВЕРЬТЕ ИНТЕРНЕТ/VPN/ФАЕРВОЛ"
	return raw


## Создать лобби и стать хостом (EOS-лобби + P2P или ENet-сервер).
func host_game() -> bool:
	var hm = get_node_or_null("/root/HMultiplayer")
	if hm == null:
		return false
	if in_lobby:
		await leave_session()
	if not await ensure_ready_async():
		return false
	_leaving = false
	hm.display_name = display_name
	var settings := {"max_players": MAX_PLAYERS}
	if is_eos_transport():
		settings["bucket_id"] = EOS_BUCKET
	_set_status("connecting", "СОЗДАНИЕ ЛОББИ...")
	var ok: bool = await hm.host_async(settings)
	if not ok:
		_set_status("error", "НЕ УДАЛОСЬ СОЗДАТЬ ЛОББИ: %s" % _result_text(hm.last_result))
		return false
	if not in_lobby:
		_on_hosted()
	return true


## Быстрый поиск: зайти в чужое лобби или создать своё.
func quick_play() -> bool:
	var hm = get_node_or_null("/root/HMultiplayer")
	if hm == null:
		return false
	if in_lobby:
		await leave_session()
	if not await ensure_ready_async():
		return false
	_leaving = false
	hm.display_name = display_name
	var settings := {"max_players": MAX_PLAYERS}
	if is_eos_transport():
		settings["bucket_id"] = EOS_BUCKET
	_set_status("connecting", "ПОИСК ИГРЫ...")
	var ok: bool = await hm.quick_join_async(settings)
	if not ok:
		_set_status("error", "ИГРА НЕ НАЙДЕНА: %s" % _result_text(hm.last_result))
		return false
	return true


## Подключиться по ID лобби (EOS) или по адресу (ENet-режим разработки).
func join_game(target: String) -> bool:
	var hm = get_node_or_null("/root/HMultiplayer")
	if hm == null:
		return false
	target = target.strip_edges()
	if target == "":
		_set_status("error", "ВВЕДИТЕ ID ЛОББИ")
		return false
	if in_lobby:
		await leave_session()
	if not await ensure_ready_async():
		return false
	_leaving = false
	hm.display_name = display_name
	_set_status("connecting", "ПОДКЛЮЧЕНИЕ...")
	var ok: bool = await hm.join_async(target)
	if not ok:
		_set_status("error", "НЕ УДАЛОСЬ ПОДКЛЮЧИТЬСЯ: %s" % _result_text(hm.last_result))
		return false
	if not in_lobby:
		_on_joined()
	return true


## Хост запускает матч в выбранном режиме (Тир или Дезматч).
func start_match() -> void:
	if not is_hosting or not in_lobby:
		return
	rpc("_rpc_start_match", game_mode)


## Выбор режима лобби (только хост; клиенты получают его по RPC).
func set_lobby_mode(mode: int) -> void:
	mode = MODE_DEATHMATCH if mode == MODE_DEATHMATCH else MODE_RANGE
	if in_lobby and not is_hosting:
		return
	if game_mode == mode:
		return
	game_mode = mode
	lobby_mode_changed.emit(game_mode)
	if in_lobby and is_hosting:
		rpc("_rpc_lobby_mode", game_mode)
	_update_discord_presence()


func get_game_mode() -> int:
	return game_mode


func is_deathmatch() -> bool:
	return current_mode == MODE_DEATHMATCH


func get_dm_stats() -> Dictionary:
	return _dm_stats.duplicate(true)


## Принудительно покинуть лобби/игру (вызывается из меню и паузы).
func leave_session() -> void:
	_leaving = true
	var hm = get_node_or_null("/root/HMultiplayer")
	if hm != null and (in_lobby or hm.is_active()):
		await hm.leave_async()
	_leaving = false
	_cleanup_session()


## Вызывается игровой сценой при входе в Main (тир) или Deathmatch.
func on_game_scene_ready(scene: Node) -> void:
	if not in_lobby:
		return
	_in_game = true
	_game_scene = scene
	_local_spawn_applied = false
	_avatars.clear()
	_avatars_root = null
	_target_send_timer = 0.0
	_player_send_timer = 0.0
	local_peer_id = multiplayer.get_unique_id()
	var deathmatch := current_mode == MODE_DEATHMATCH

	var player = scene.get_node_or_null("Player")
	if player != null and player.has_method("set_combat_enabled"):
		player.set_combat_enabled(deathmatch, local_peer_id)

	if not deathmatch:
		var targets_root = scene.get_node_or_null("Targets")
		if targets_root != null:
			for child in targets_root.get_children():
				if child.get("network_replica") != null:
					child.set("network_replica", not is_hosting)

	if is_hosting:
		if _find_roster_entry(local_peer_id).is_empty():
			roster.append({"peer_id": local_peer_id, "name": display_name, "index": 0})
		else:
			_set_roster_name(local_peer_id, display_name)
		if not scores.has(local_peer_id):
			scores[local_peer_id] = 0
		rpc("_rpc_lobby_mode", current_mode)
		rpc("_rpc_roster", roster.duplicate(true))
		rpc("_rpc_scores", scores.duplicate(true))
		if deathmatch:
			_init_dm_match()

	_sync_avatars()
	_apply_local_spawn()
	_init_local_weapon_state(scene)
	roster_changed.emit(roster.duplicate(true))
	scores_changed.emit(scores.duplicate(true))
	_set_status("ready", "%s: В ИГРЕ" % ("EOS" if is_eos_transport() else "ENET"))
	_update_discord_presence()


func _init_local_weapon_state(scene: Node) -> void:
	if scene == null:
		return
	var player = scene.get_node_or_null("Player")
	var weapon = player.get("weapon") if player != null else null
	if weapon == null:
		return
	var wid := str(weapon.current_weapon_id)
	if is_hosting:
		_weapon_states[local_peer_id] = _new_weapon_state(wid, int(weapon.current_ammo))
	else:
		notify_local_weapon(wid)


func on_game_scene_exit(scene: Node) -> void:
	if scene != _game_scene:
		return
	_in_game = false
	_game_scene = null
	_avatars.clear()
	_avatars_root = null
	_local_spawn_applied = false
	_weapon_states.clear()
	_range_score = 0
	_local_dm_kills = 0
	_local_dm_deaths = 0
	_update_discord_presence()


## Вызывается оружием игрока при каждом выстреле в сетевой игре.
## origin/direction — физический ствол (Muzzle Forward), end_point — для трассера,
## weapon_id — идентификатор оружия из каталога (для урона в дезматче),
## shot_seed — seed разброса дроби/от бедра (хост считает те же направления),
## spread_bonus_deg — добавка к конусу разброса (штраф за стрельбу от бедра).
func submit_shot(origin: Vector3, direction: Vector3, end_point: Vector3, weapon_id: String = "rifle", shot_seed: int = 0, spread_bonus_deg: float = 0.0) -> void:
	if not is_in_game():
		return
	var dir := direction.normalized()
	if is_hosting:
		_update_host_local_weapon_after_shot(weapon_id)
		_resolve_shot(local_peer_id, origin, dir, weapon_id, shot_seed, spread_bonus_deg)
		_broadcast_shot_fx(local_peer_id, origin, end_point, weapon_id)
	else:
		_rpc_request_shot.rpc_id(1, origin, dir, end_point, weapon_id, shot_seed, spread_bonus_deg)


# ===========================================================================
# Хост-авторитетные патроны/перезарядка/оружие (анти-Cheat Engine)
# ===========================================================================

func _weapon_capacity(weapon_id: String) -> int:
	var data: Dictionary = WEAPON_DATA.get_weapon(weapon_id)
	var mag := maxi(int(data.get("magazine", 30)), 0)
	return mag + (1 if bool(data.get("chamber", true)) else 0)


func _new_weapon_state(weapon_id: String, ammo: int = -1) -> Dictionary:
	if not WEAPON_DATA.has_weapon(weapon_id):
		return {}
	var cap := _weapon_capacity(weapon_id)
	return {
		"weapon_id": weapon_id,
		"ammo": clampi(ammo if ammo >= 0 else cap, 0, cap),
		"reloading_until": 0,
		"last_shot_msec": -1000000,
		"slots": {},
	}


func _refresh_state_reload(state: Dictionary, now_msec: int) -> void:
	var until := int(state.get("reloading_until", 0))
	if until > 0 and now_msec >= until:
		state["ammo"] = _weapon_capacity(str(state.get("weapon_id", "")))
		state["reloading_until"] = 0


## Оружие применилось локально (старт, смена слота/оружия, респавн).
func notify_local_weapon(weapon_id: String) -> void:
	if not is_in_game() or not WEAPON_DATA.has_weapon(weapon_id):
		return
	if is_hosting:
		var scene := _active_scene()
		var player = scene.get_node_or_null("Player") if scene != null else null
		var weapon = player.get("weapon") if player != null else null
		var ammo := int(weapon.current_ammo) if weapon != null else _weapon_capacity(weapon_id)
		var state := _new_weapon_state(weapon_id, ammo)
		_weapon_states[local_peer_id] = state
		return
	_rpc_request_weapon.rpc_id(1, weapon_id)


## Перезарядка начата локально.
func notify_local_reload(weapon_id: String, total_time: float) -> void:
	if not is_in_game():
		return
	if is_hosting:
		var state: Dictionary = _weapon_states.get(local_peer_id, {})
		if not state.is_empty() and str(state.get("weapon_id", "")) == weapon_id:
			state["reloading_until"] = Time.get_ticks_msec() + int(maxf(total_time, 0.05) * 1000.0)
			_weapon_states[local_peer_id] = state
		return
	_rpc_request_reload.rpc_id(1, weapon_id)


func _update_host_local_weapon_after_shot(weapon_id: String) -> void:
	var scene := _active_scene()
	var player = scene.get_node_or_null("Player") if scene != null else null
	var weapon = player.get("weapon") if player != null else null
	var state: Dictionary = _weapon_states.get(local_peer_id, {})
	if state.is_empty():
		state = _new_weapon_state(weapon_id, int(weapon.current_ammo) if weapon != null else 0)
	else:
		state["weapon_id"] = weapon_id
		if weapon != null:
			state["ammo"] = clampi(int(weapon.current_ammo), 0, _weapon_capacity(weapon_id))
		state["reloading_until"] = 0
	state["last_shot_msec"] = Time.get_ticks_msec()
	_weapon_states[local_peer_id] = state


func _sync_peer_weapon(peer_id: int) -> void:
	if not is_hosting or peer_id == local_peer_id:
		return
	var state: Dictionary = _weapon_states.get(peer_id, {})
	if state.is_empty():
		return
	rpc_id(peer_id, "_rpc_weapon_sync", str(state.get("weapon_id", "")), int(state.get("ammo", 0)))


func _validate_remote_shot(peer_id: int, weapon_id: String) -> bool:
	if not is_hosting or not WEAPON_DATA.has_weapon(weapon_id):
		return false
	var state: Dictionary = _weapon_states.get(peer_id, {})
	if state.is_empty():
		return false
	if str(state.get("weapon_id", "")) != weapon_id:
		return false
	if current_mode == MODE_DEATHMATCH:
		var vstate: Dictionary = _dm_states.get(peer_id, {})
		if vstate.is_empty() or not bool(vstate.get("alive", true)):
			return false
	var now := Time.get_ticks_msec()
	_refresh_state_reload(state, now)
	var data: Dictionary = WEAPON_DATA.get_weapon(weapon_id)
	var fire_rate := maxf(float(data.get("fire_rate", 1.0)), 0.05)
	var min_interval := maxf(1000.0 / fire_rate - 35.0, 5.0)
	var last_shot := int(state.get("last_shot_msec", -1000000))
	if now - last_shot < int(min_interval):
		_weapon_states[peer_id] = state
		return false
	var ammo := int(state.get("ammo", 0))
	if ammo <= 0:
		_weapon_states[peer_id] = state
		return false
	state["ammo"] = ammo - 1
	state["last_shot_msec"] = now
	_weapon_states[peer_id] = state
	return true


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_weapon(weapon_id: String) -> void:
	if not is_hosting or _leaving:
		return
	var sender := multiplayer.get_remote_sender_id()
	if _find_roster_entry(sender).is_empty() or not WEAPON_DATA.has_weapon(weapon_id):
		return
	var cap := _weapon_capacity(weapon_id)
	var state: Dictionary = _weapon_states.get(sender, {})
	if state.is_empty():
		state = _new_weapon_state(weapon_id)
		_weapon_states[sender] = state
	else:
		var old_id := str(state.get("weapon_id", ""))
		if old_id == weapon_id:
			# Повторный запрос того же оружия не даёт бесплатной дозарядки.
			_weapon_states[sender] = state
			_sync_peer_weapon(sender)
			return
		var slots: Dictionary = state.get("slots", {})
		if old_id != "":
			slots[old_id] = clampi(int(state.get("ammo", 0)), 0, _weapon_capacity(old_id))
		var next_ammo := int(slots.get(weapon_id, cap))
		state["slots"] = slots
		state["weapon_id"] = weapon_id
		state["ammo"] = clampi(next_ammo, 0, cap)
		state["reloading_until"] = 0
		_weapon_states[sender] = state
	_sync_peer_weapon(sender)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_reload(weapon_id: String) -> void:
	if not is_hosting or _leaving:
		return
	var sender := multiplayer.get_remote_sender_id()
	if _find_roster_entry(sender).is_empty():
		return
	var state: Dictionary = _weapon_states.get(sender, {})
	if state.is_empty() or str(state.get("weapon_id", "")) != weapon_id:
		return
	var now := Time.get_ticks_msec()
	_refresh_state_reload(state, now)
	var cap := _weapon_capacity(weapon_id)
	if int(state.get("ammo", 0)) >= cap:
		_weapon_states[sender] = state
		return
	var data: Dictionary = WEAPON_DATA.get_weapon(weapon_id)
	var duration := maxf(float(data.get("reload_time", 2.0)), 0.05)
	state["reloading_until"] = now + int(duration * 1000.0)
	_weapon_states[sender] = state


@rpc("authority", "call_remote", "reliable")
func _rpc_weapon_sync(weapon_id: String, ammo: int) -> void:
	if is_hosting:
		return
	var scene := _active_scene()
	if scene == null:
		return
	var player = scene.get_node_or_null("Player")
	var weapon = player.get("weapon") if player != null else null
	if weapon == null or str(weapon.current_weapon_id) != weapon_id:
		return
	if weapon.has_method("set_ammo_from_server"):
		weapon.set_ammo_from_server(ammo)


func _physics_process(delta: float) -> void:
	_update_version_handshake(delta)
	if not is_in_game():
		return
	# На паузе не шлём обновления и не нагружаем сеть; RPC-обработчики при этом работают.
	if get_tree() != null and get_tree().paused:
		return
	var scene := _active_scene()
	if scene == null:
		return
	var player = scene.get_node_or_null("Player")
	if player == null:
		return

	if is_hosting:
		if current_mode == MODE_DEATHMATCH:
			_dm_update_respawns(delta)
		else:
			_target_send_timer += delta
			if _target_send_timer >= 1.0 / TARGET_SYNC_RATE:
				_target_send_timer = 0.0
				_send_target_snapshot(scene)

	_player_send_timer += delta
	if _player_send_timer >= 1.0 / PLAYER_SYNC_RATE:
		_player_send_timer = 0.0
		var flags := 0
		if player.weapon != null:
			flags |= player.weapon.presentation_flags()
			if player.weapon.ads_blend > 0.5:
				flags |= 1
			if player.weapon.aim_mode == 1:
				flags |= 2
		if player.is_sprinting:
			flags |= 4
		if player.crouch_blend > 0.5:
			flags |= 8
		if not player.is_on_floor():
			flags |= 16
		if is_hosting:
			_rpc_player_down.rpc(local_peer_id, player.global_position, player.cam_yaw, player.aim_yaw, player.aim_pitch, player.cam_pitch, flags)
		else:
			_rpc_player_up.rpc_id(1, local_peer_id, player.global_position, player.cam_yaw, player.aim_yaw, player.aim_pitch, player.cam_pitch, flags)


# ===========================================================================
# Защита версий: рукопожатие и допуск пиров
# ===========================================================================

func _get_build_guard() -> Node:
	return get_node_or_null("/root/BuildGuard")


func is_version_ok() -> bool:
	return version_ok


func _local_identity() -> Dictionary:
	var bg := _get_build_guard()
	if bg == null:
		return {}
	return bg.get_identity()


func _disconnect_peer(peer_id: int) -> void:
	var peer := multiplayer.multiplayer_peer
	if peer != null and peer.has_method("disconnect_peer"):
		peer.call("disconnect_peer", peer_id, true)


func _update_version_handshake(delta: float) -> void:
	if not in_lobby or _leaving:
		return
	if is_hosting:
		if _pending_peers.is_empty():
			return
		for pid_key in _pending_peers.keys().duplicate():
			var pid := int(pid_key)
			if not _find_roster_entry(pid).is_empty():
				_pending_peers.erase(pid_key)
				continue
			var left := float(_pending_peers[pid_key]) - delta
			if left <= 0.0:
				_pending_peers.erase(pid_key)
				rpc_id(pid, "_rpc_version_reject", "ХОСТ НЕ ПОЛУЧИЛ ПОДТВЕРЖДЕНИЕ ВЕРСИИ · ОБНОВИТЕ ИГРУ")
				_disconnect_peer(pid)
			else:
				_pending_peers[pid_key] = left
	elif not version_ok and _handshake_deadline > 0.0:
		_handshake_deadline -= delta
		if _handshake_deadline <= 0.0:
			_handshake_deadline = 0.0
			_fail_version("ХОСТ ИСПОЛЬЗУЕТ СТАРУЮ ИЛИ НЕСОВМЕСТИМУЮ ВЕРСИЮ")


func _fail_version(reason: String) -> void:
	if _leaving:
		return
	_leaving = true
	last_notice = reason
	version_ok = false
	_handshake_deadline = 0.0
	_pending_peers.clear()
	var hm = get_node_or_null("/root/HMultiplayer")
	if hm != null and (in_lobby or hm.is_active()):
		await hm.leave_async()
	else:
		_cleanup_session()
	_leaving = false
	version_ok = false
	_set_status("obsolete", reason)
	session_ended.emit(reason)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_name(new_name: String) -> void:
	if not is_hosting or _leaving:
		return
	var sender := multiplayer.get_remote_sender_id()
	if _find_roster_entry(sender).is_empty():
		return
	if not _set_roster_name(sender, new_name):
		return
	rpc("_rpc_roster", roster.duplicate(true))
	_sync_avatars()
	players_changed.emit(roster.duplicate(true))
	roster_changed.emit(roster.duplicate(true))
	_update_discord_presence()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_version_hello(identity: Dictionary, player_name: String = "") -> void:
	if not is_hosting or _leaving or not version_ok:
		return
	var sender := multiplayer.get_remote_sender_id()
	if not _find_roster_entry(sender).is_empty():
		return
	_pending_peers.erase(sender)
	var bg := _get_build_guard()
	var allowed: bool = bg != null and bool(bg.is_peer_allowed(identity))
	if not allowed:
		rpc_id(sender, "_rpc_version_reject", "ВАША СБОРКА УСТАРЕЛА ИЛИ НЕ ПОДПИСАНА · СКАЧАЙТЕ НОВУЮ ВЕРСИЮ")
		_disconnect_peer(sender)
		_set_status("ready", "ЛОББИ СОЗДАНО · ИГРОК ОТКЛОНЁН (НЕСОВМЕСТИМАЯ ВЕРСИЯ)")
		return
	_peer_builds[sender] = identity.duplicate(true)
	_pending_names[sender] = _clean_display_name(player_name)
	rpc_id(sender, "_rpc_version_accept", _local_identity())
	_admit_peer(sender)


@rpc("authority", "call_remote", "reliable")
func _rpc_version_accept(host_identity: Dictionary) -> void:
	if is_hosting or _leaving or not in_lobby:
		return
	var bg := _get_build_guard()
	if bg == null or not bool(bg.is_peer_allowed(host_identity)):
		_fail_version("ХОСТ ИСПОЛЬЗУЕТ НЕСОВМЕСТИМУЮ ВЕРСИЮ")
		return
	_handshake_deadline = 0.0
	version_ok = true
	_set_status("ready", "ПОДКЛЮЧЕНО К ЛОББИ · ОЖИДАНИЕ ХОЗЯИНА")
	lobby_changed.emit(lobby_id, false)
	lobby_mode_changed.emit(game_mode)
	players_changed.emit(roster.duplicate(true))
	_update_discord_presence()


@rpc("authority", "call_remote", "reliable")
func _rpc_version_reject(reason: String) -> void:
	if is_hosting or _leaving:
		return
	_fail_version(reason)


# ===========================================================================
# Дезматч: логика хоста, урон по частям тела, респавн, счёт
# ===========================================================================

func _init_dm_match() -> void:
	_dm_states = {}
	_dm_stats = {}
	_dm_ended = false
	for entry in roster:
		var pid := int(entry.get("peer_id", 0))
		_dm_states[pid] = {"hp": 100.0, "alive": true, "respawn": 0.0}
		_dm_stats[pid] = {"kills": 0, "deaths": 0}
	rpc("_rpc_dm_stats", _dm_stats.duplicate(true))
	dm_stats_changed.emit(_dm_stats.duplicate(true))


func _dm_update_respawns(delta: float) -> void:
	if _dm_ended:
		return
	for pid in _dm_states.keys():
		var state: Dictionary = _dm_states[pid]
		if bool(state.get("alive", true)):
			continue
		state["respawn"] = float(state.get("respawn", 0.0)) - delta
		if float(state["respawn"]) <= 0.0:
			_dm_respawn_peer(int(pid))


func _dm_respawn_peer(pid: int) -> void:
	if not _dm_states.has(pid) or _dm_ended:
		return
	var state: Dictionary = _dm_states[pid]
	state["alive"] = true
	state["hp"] = 100.0
	state["respawn"] = 0.0
	# Респавн даёт полный боезапас (клиент заново пришлёт выбранное оружие).
	_weapon_states.erase(pid)
	var spawn_index := randi() % DM_RULES.SPAWN_POINTS.size()
	rpc("_rpc_dm_respawn", pid, spawn_index)


## Хост применяет попадание по игроку (часть тела уже определена по хитбоксу).
func _dm_apply_hit(shooter_id: int, victim_id: int, part: String, weapon_id: String) -> void:
	if _dm_ended or shooter_id == victim_id:
		return
	if not _dm_states.has(victim_id) or not _dm_states.has(shooter_id):
		return
	var victim_state: Dictionary = _dm_states[victim_id]
	if not bool(victim_state.get("alive", true)):
		return
	var weapon := WEAPON_DATA.get_weapon(weapon_id)
	var mult := WEAPON_DATA.part_multiplier(part, float(weapon.get("head_multiplier", 1.5)))
	var final_damage := float(weapon.get("damage", 25.0)) * mult
	victim_state["hp"] = maxf(float(victim_state.get("hp", 100.0)) - final_damage, 0.0)
	var killed: bool = float(victim_state["hp"]) <= 0.0
	if killed:
		victim_state["alive"] = false
		victim_state["respawn"] = DM_RULES.RESPAWN_DELAY
		_dm_stats[victim_id]["deaths"] = int(_dm_stats[victim_id].get("deaths", 0)) + 1
		_dm_stats[shooter_id]["kills"] = int(_dm_stats[shooter_id].get("kills", 0)) + 1
		rpc("_rpc_dm_stats", _dm_stats.duplicate(true))
	rpc("_rpc_dm_damage", victim_id, part, final_damage, float(victim_state["hp"]), shooter_id, killed)
	if killed:
		rpc("_rpc_dm_kill", shooter_id, victim_id, weapon_id)
		if int(_dm_stats[shooter_id].get("kills", 0)) >= DM_RULES.KILL_LIMIT:
			_dm_finish_match(shooter_id)


func _dm_finish_match(winner_id: int) -> void:
	if _dm_ended:
		return
	_dm_ended = true
	rpc("_rpc_dm_match_ended", winner_id)


@rpc("authority", "call_local", "reliable")
func _rpc_dm_stats(stats: Dictionary) -> void:
	_dm_stats = stats.duplicate(true)
	dm_stats_changed.emit(_dm_stats.duplicate(true))


@rpc("authority", "call_local", "reliable")
func _rpc_dm_damage(victim_id: int, part: String, final_damage: float, new_hp: float, attacker_id: int, killed: bool) -> void:
	var scene := _active_scene()
	if scene != null and scene.has_method("handle_dm_damage"):
		scene.handle_dm_damage(victim_id, part, final_damage, new_hp, attacker_id, killed)
	dm_damage.emit(victim_id, part, final_damage, new_hp, attacker_id, killed)
	# Скрываем/показываем удалённого убитого до респавна.
	if victim_id != local_peer_id:
		var avatar = _avatars.get(victim_id)
		if avatar != null and is_instance_valid(avatar) and avatar.has_method("set_alive_visual"):
			avatar.set_alive_visual(not killed)


@rpc("authority", "call_local", "reliable")
func _rpc_dm_kill(killer_id: int, victim_id: int, weapon_id: String) -> void:
	dm_kill.emit(killer_id, victim_id, weapon_id)


@rpc("authority", "call_local", "reliable")
func _rpc_dm_respawn(peer_id: int, spawn_index: int) -> void:
	var pos: Vector3 = DM_RULES.get_spawn_point(spawn_index)
	if peer_id != local_peer_id:
		var avatar = _avatars.get(peer_id)
		if avatar != null and is_instance_valid(avatar):
			if avatar.has_method("force_position"):
				avatar.force_position(pos, 0.0)
			if avatar.has_method("set_alive_visual"):
				avatar.set_alive_visual(true)
	dm_respawn.emit(peer_id, spawn_index)


@rpc("authority", "call_local", "reliable")
func _rpc_dm_match_ended(winner_id: int) -> void:
	_dm_ended = true
	dm_match_ended.emit(winner_id)


# ===========================================================================
# EOS / HMultiplayer события
# ===========================================================================

func _on_hosted() -> void:
	if _leaving:
		return
	var hm = get_node_or_null("/root/HMultiplayer")
	in_lobby = true
	is_hosting = true
	version_ok = true
	_handshake_deadline = 0.0
	_pending_peers.clear()
	_pending_names.clear()
	_peer_builds.clear()
	local_peer_id = multiplayer.get_unique_id()
	lobby_id = str(hm.lobby.lobby_id) if hm.lobby != null else ""
	roster = [{"peer_id": local_peer_id, "name": display_name, "index": 0}]
	scores = {local_peer_id: 0}
	current_mode = MODE_RANGE
	_set_status("ready", "ЛОББИ СОЗДАНО · ОЖИДАНИЕ ИГРОКОВ")
	lobby_changed.emit(lobby_id, true)
	lobby_mode_changed.emit(game_mode)
	players_changed.emit(roster.duplicate(true))
	roster_changed.emit(roster.duplicate(true))
	scores_changed.emit(scores.duplicate(true))
	_update_discord_presence()


func _on_joined() -> void:
	if _leaving:
		return
	var hm = get_node_or_null("/root/HMultiplayer")
	in_lobby = true
	is_hosting = false
	version_ok = false
	_handshake_deadline = HANDSHAKE_TIMEOUT
	_pending_peers.clear()
	_pending_names.clear()
	_peer_builds.clear()
	local_peer_id = multiplayer.get_unique_id()
	lobby_id = str(hm.lobby.lobby_id) if hm.lobby != null else ""
	roster = []
	scores = {}
	_dm_states = {}
	_dm_stats = {}
	current_mode = MODE_RANGE
	game_mode = MODE_RANGE
	_set_status("connecting", "ПРОВЕРКА ВЕРСИИ...")
	players_changed.emit(roster.duplicate(true))
	_rpc_version_hello.rpc_id(1, _local_identity(), display_name)


func _on_peer_joined(peer_id: int) -> void:
	if not is_hosting or _leaving or not version_ok:
		return
	if not _find_roster_entry(peer_id).is_empty():
		return
	# Не пускаем в лобби до рукопожатия версии: ждём _rpc_version_hello.
	_pending_peers[peer_id] = HANDSHAKE_TIMEOUT


func _admit_peer(peer_id: int) -> void:
	if not is_hosting or _leaving:
		return
	if not _find_roster_entry(peer_id).is_empty():
		return
	var hm = get_node_or_null("/root/HMultiplayer")
	var index := _next_free_spawn_index()
	if index < 0:
		# Лобби заполнено — вежливо отклоняем.
		return
	var peer_name := str(_pending_names.get(peer_id, ""))
	if peer_name.strip_edges() == "":
		peer_name = str(hm.get_peer_display_name(peer_id)) if hm != null else "Player"
		if peer_name.strip_edges() == "":
			peer_name = "Player %d" % peer_id
	peer_name = _clean_display_name(peer_name)
	_pending_names.erase(peer_id)
	roster.append({"peer_id": peer_id, "name": peer_name, "index": index})
	scores[peer_id] = 0
	rpc("_rpc_roster", roster.duplicate(true))
	rpc("_rpc_scores", scores.duplicate(true))
	rpc_id(peer_id, "_rpc_lobby_mode", current_mode if _in_game else game_mode)
	players_changed.emit(roster.duplicate(true))
	roster_changed.emit(roster.duplicate(true))
	scores_changed.emit(scores.duplicate(true))
	if _in_game:
		if current_mode == MODE_DEATHMATCH:
			_dm_states[peer_id] = {"hp": 100.0, "alive": true, "respawn": 0.0}
			_dm_stats[peer_id] = {"kills": 0, "deaths": 0}
			rpc("_rpc_dm_stats", _dm_stats.duplicate(true))
			dm_stats_changed.emit(_dm_stats.duplicate(true))
		_sync_avatars()
		# Подключившийся во время матча сразу попадает в игру (в том же режиме).
		rpc_id(peer_id, "_rpc_join_game_scene", current_mode)
	_update_discord_presence()


func _on_peer_left(peer_id: int) -> void:
	if not is_hosting or _leaving:
		return
	_pending_peers.erase(peer_id)
	_pending_names.erase(peer_id)
	_peer_builds.erase(peer_id)
	_weapon_states.erase(peer_id)
	_remove_from_roster(peer_id)
	_dm_states.erase(peer_id)
	_dm_stats.erase(peer_id)
	rpc("_rpc_roster", roster.duplicate(true))
	rpc("_rpc_scores", scores.duplicate(true))
	if _in_game and current_mode == MODE_DEATHMATCH:
		rpc("_rpc_dm_stats", _dm_stats.duplicate(true))
		dm_stats_changed.emit(_dm_stats.duplicate(true))
	players_changed.emit(roster.duplicate(true))
	roster_changed.emit(roster.duplicate(true))
	scores_changed.emit(scores.duplicate(true))
	if _in_game:
		_sync_avatars()
	_update_discord_presence()


func _on_ended(reason) -> void:
	var was_leaving := _leaving
	var reason_text := _end_reason_text(int(reason))
	_cleanup_session()
	_set_status(_idle_status_code(), _idle_status_text())
	if not was_leaving:
		last_notice = reason_text
		session_ended.emit(reason_text)


func _on_join_failed() -> void:
	if _leaving:
		return
	_set_status("error", "НЕ УДАЛОСЬ ПОДКЛЮЧИТЬСЯ")


# ===========================================================================
# RPC: ростер, счёт, старт матча
# ===========================================================================

@rpc("authority", "call_local", "reliable")
func _rpc_start_match(mode: int) -> void:
	current_mode = MODE_DEATHMATCH if mode == MODE_DEATHMATCH else MODE_RANGE
	game_mode = current_mode
	get_tree().paused = false
	get_tree().change_scene_to_file(_scene_for_mode(current_mode))


@rpc("authority", "call_remote", "reliable")
func _rpc_join_game_scene(mode: int) -> void:
	current_mode = MODE_DEATHMATCH if mode == MODE_DEATHMATCH else MODE_RANGE
	game_mode = current_mode
	get_tree().paused = false
	get_tree().change_scene_to_file(_scene_for_mode(current_mode))


@rpc("authority", "call_remote", "reliable")
func _rpc_lobby_mode(mode: int) -> void:
	game_mode = MODE_DEATHMATCH if mode == MODE_DEATHMATCH else MODE_RANGE
	if not _in_game:
		current_mode = game_mode
	lobby_mode_changed.emit(game_mode)
	_update_discord_presence()


func _scene_for_mode(mode: int) -> String:
	return "res://scenes/deathmatch.tscn" if mode == MODE_DEATHMATCH else "res://scenes/main.tscn"


@rpc("authority", "call_remote", "reliable")
func _rpc_roster(new_roster: Array) -> void:
	roster = new_roster.duplicate(true)
	_apply_local_spawn()
	_sync_avatars()
	players_changed.emit(roster.duplicate(true))
	roster_changed.emit(roster.duplicate(true))


@rpc("authority", "call_remote", "reliable")
func _rpc_scores(new_scores: Dictionary) -> void:
	scores = new_scores.duplicate(true)
	scores_changed.emit(scores.duplicate(true))


# ===========================================================================
# RPC: синхронизация игроков
# ===========================================================================

@rpc("any_peer", "call_remote", "unreliable")
func _rpc_player_up(peer_id: int, pos: Vector3, cam_yaw: float, aim_yaw: float, aim_pitch: float, cam_pitch: float, flags: int) -> void:
	if not is_hosting:
		return
	if multiplayer.get_remote_sender_id() != peer_id:
		return
	if _find_roster_entry(peer_id).is_empty():
		return
	_apply_remote_player_state(peer_id, pos, cam_yaw, aim_yaw, aim_pitch, cam_pitch, flags)
	_rpc_player_down.rpc(peer_id, pos, cam_yaw, aim_yaw, aim_pitch, cam_pitch, flags)


@rpc("authority", "call_remote", "unreliable")
func _rpc_player_down(peer_id: int, pos: Vector3, cam_yaw: float, aim_yaw: float, aim_pitch: float, cam_pitch: float, flags: int) -> void:
	if peer_id == local_peer_id:
		return
	_apply_remote_player_state(peer_id, pos, cam_yaw, aim_yaw, aim_pitch, cam_pitch, flags)


func _apply_remote_player_state(peer_id: int, pos: Vector3, cam_yaw: float, aim_yaw: float, aim_pitch: float, cam_pitch: float, flags: int) -> void:
	if peer_id == local_peer_id:
		return
	var avatar = _avatars.get(peer_id)
	if avatar != null and is_instance_valid(avatar):
		avatar.apply_network_state(pos, cam_yaw, aim_yaw, aim_pitch, cam_pitch, flags)


# ===========================================================================
# RPC: выстрелы, урон, счёт
# ===========================================================================

@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_shot(origin: Vector3, direction: Vector3, end_point: Vector3, weapon_id: String = "rifle", shot_seed: int = 0, spread_bonus_deg: float = 0.0) -> void:
	if not is_hosting:
		return
	var sender := multiplayer.get_remote_sender_id()
	if _find_roster_entry(sender).is_empty():
		return
	# Хост проверяет оружие, магазин, перезарядку и темп стрельбы сам:
	# подмена патронов/скорострельности/weapon_id в памяти клиента не пройдёт.
	if not _validate_remote_shot(sender, weapon_id):
		_sync_peer_weapon(sender)
		return
	_resolve_shot(sender, origin, direction.normalized(), weapon_id, shot_seed, spread_bonus_deg)
	_broadcast_shot_fx(sender, origin, end_point, weapon_id)
	_sync_peer_weapon(sender)


@rpc("authority", "call_remote", "unreliable")
func _rpc_shot_fx(shooter_peer_id: int, origin: Vector3, end_point: Vector3, weapon_id: String = "rifle") -> void:
	_play_remote_shot_fx(shooter_peer_id, origin, end_point, weapon_id)


## Хост-авторитет: луч(и) по физическому стволу.
## В тире — урон мишени и очки; в дезматче — урон игроку по части тела с учётом
## множителя оружия. Для дробовика пускается несколько лучей (дробь) с тем же
## разбросом, что и на клиенте (WEAPON_DATA.get_pellet_directions).
## В дезматче выстрелы мёртвого стрелка игнорируются.
func _resolve_shot(shooter_peer_id: int, origin: Vector3, direction: Vector3, weapon_id: String = "rifle", shot_seed: int = 0, spread_bonus_deg: float = 0.0) -> void:
	var scene := _active_scene()
	if scene == null:
		return
	if current_mode == MODE_DEATHMATCH:
		var shooter_state: Dictionary = _dm_states.get(shooter_peer_id, {})
		if not shooter_state.is_empty() and not bool(shooter_state.get("alive", true)):
			return
	var player = scene.get_node_or_null("Player")
	var max_range := 100.0
	if player != null and player.weapon != null:
		max_range = player.weapon.max_range

	var exclude_rids: Array[RID] = []
	if player != null and shooter_peer_id == local_peer_id:
		exclude_rids.append(player.get_rid())
		if player.has_method("get_hitbox_rids"):
			exclude_rids.append_array(player.get_hitbox_rids())
	if current_mode == MODE_DEATHMATCH:
		# У локального игрока капсула CharacterBody3D больше хитбоксов и
		# перехватила бы луч раньше Area3D-хитбоксов. В дезматче попадания
		# считаются только по хитбоксам частей тела, поэтому капсулу
		# локального игрока исключаем всегда (даже когда стреляет клиент,
		# а хост является целью).
		if player != null and not exclude_rids.has(player.get_rid()):
			exclude_rids.append(player.get_rid())
	if shooter_peer_id != local_peer_id:
		var shooter_avatar = _avatars.get(shooter_peer_id)
		if shooter_avatar != null and is_instance_valid(shooter_avatar) and shooter_avatar.has_method("get_hitbox_rids"):
			exclude_rids.append_array(shooter_avatar.get_hitbox_rids())

	var pellet_dirs: Array[Vector3] = WEAPON_DATA.get_pellet_directions(direction, weapon_id, shot_seed, spread_bonus_deg)
	for pellet_dir in pellet_dirs:
		var query := PhysicsRayQueryParameters3D.create(origin, origin + pellet_dir * max_range)
		query.exclude = exclude_rids
		query.collide_with_areas = true
		var hit: Dictionary = scene.get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty():
			continue
		var collider := hit["collider"] as Object
		if collider == null:
			continue

		if current_mode == MODE_DEATHMATCH:
			# Хитбокс части тела — Area3D с метаданными body_part и owner_peer_id.
			if collider.has_meta("body_part"):
				var victim_id := int(collider.get_meta("owner_peer_id", 0))
				_dm_apply_hit(shooter_peer_id, victim_id, str(collider.get_meta("body_part")), weapon_id)
			continue

		# Режим тира: обычные мишени. Урон — как у оружия, из которого стреляли
		# (у дробовика несколько лучей — по дробине на луч).
		if not collider.has_method("take_damage") or not collider.has_method("get_score_value"):
			continue
		if bool(collider.get("network_replica")):
			continue
		var pellet_damage := float(WEAPON_DATA.get_weapon(weapon_id).get("damage", 25.0))
		var applied: bool = bool(collider.call("take_damage", pellet_damage, hit["position"], hit["normal"]))
		if not applied:
			continue
		var points := int(collider.call("get_score_value"))
		_award_points.rpc(shooter_peer_id, points)


@rpc("authority", "call_local", "reliable")
func _award_points(peer_id: int, points: int) -> void:
	scores[peer_id] = int(scores.get(peer_id, 0)) + points
	scores_changed.emit(scores.duplicate(true))
	if peer_id == local_peer_id:
		var scene := _active_scene()
		if scene != null:
			var player = scene.get_node_or_null("Player")
			if player != null and player.has_method("report_target_hit"):
				player.report_target_hit(points)


func _broadcast_shot_fx(shooter_peer_id: int, origin: Vector3, end_point: Vector3, weapon_id: String = "rifle") -> void:
	_rpc_shot_fx.rpc(shooter_peer_id, origin, end_point, weapon_id)
	_play_remote_shot_fx(shooter_peer_id, origin, end_point, weapon_id)


func _play_remote_shot_fx(shooter_peer_id: int, origin: Vector3, end_point: Vector3, weapon_id: String = "rifle") -> void:
	if shooter_peer_id == local_peer_id:
		return
	var avatar = _avatars.get(shooter_peer_id)
	if avatar != null and is_instance_valid(avatar):
		avatar.play_fire_fx(origin, end_point, weapon_id)


# ===========================================================================
# RPC: синхронизация мишеней (хост -> клиенты)
# ===========================================================================

func _send_target_snapshot(scene: Node) -> void:
	var targets_root = scene.get_node_or_null("Targets")
	if targets_root == null:
		return
	var names := PackedStringArray()
	var data := PackedFloat32Array()
	for child in targets_root.get_children():
		if not (child is ShootingTarget):
			continue
		var target := child as ShootingTarget
		names.append(String(target.name))
		var pos := target.global_position
		data.append(pos.x)
		data.append(pos.y)
		data.append(pos.z)
		data.append(target.get_health())
		data.append(1.0 if target.is_dead() else 0.0)
	if names.size() > 0:
		_rpc_target_snapshot.rpc(names, data)


@rpc("authority", "call_remote", "unreliable")
func _rpc_target_snapshot(names: PackedStringArray, data: PackedFloat32Array) -> void:
	var scene := _active_scene()
	if scene == null:
		return
	var targets_root = scene.get_node_or_null("Targets")
	if targets_root == null:
		return
	for i in names.size():
		var target = targets_root.get_node_or_null(NodePath(names[i]))
		if target == null or not target.has_method("apply_network_state"):
			continue
		var offset := i * 5
		if offset + 4 >= data.size():
			break
		target.apply_network_state(
			Vector3(data[offset], data[offset + 1], data[offset + 2]),
			data[offset + 3],
			data[offset + 4] > 0.5
		)


# ===========================================================================
# Аватары, спавн, служебные функции
# ===========================================================================

func _sync_avatars() -> void:
	if not _in_game or _game_scene == null or not is_instance_valid(_game_scene):
		return
	if _avatars_root == null or not is_instance_valid(_avatars_root):
		_avatars_root = _game_scene.get_node_or_null("RemotePlayers") as Node3D
		if _avatars_root == null:
			_avatars_root = Node3D.new()
			_avatars_root.name = "RemotePlayers"
			_game_scene.add_child(_avatars_root)

	var seen: Dictionary = {}
	for entry in roster:
		var pid := int(entry.get("peer_id", 0))
		if pid == local_peer_id:
			continue
		seen[pid] = true
		var avatar = _avatars.get(pid)
		if avatar == null or not is_instance_valid(avatar):
			avatar = REMOTE_PLAYER_SCRIPT.new()
			var index := clampi(int(entry.get("index", 0)), 0, SPAWN_POINTS.size() - 1)
			var combat := current_mode == MODE_DEATHMATCH
			avatar.setup(pid, str(entry.get("name", "Player")), _game_spawn_position(index), combat)
			_avatars_root.add_child(avatar)
			_avatars[pid] = avatar
		else:
			avatar.set_display_name(str(entry.get("name", "Player")))

	for pid in _avatars.keys():
		if not seen.has(pid):
			var old_avatar = _avatars[pid]
			if is_instance_valid(old_avatar):
				old_avatar.queue_free()
			_avatars.erase(pid)


func _apply_local_spawn() -> void:
	if _local_spawn_applied or not _in_game or _game_scene == null or not is_instance_valid(_game_scene):
		return
	var entry := _find_roster_entry(local_peer_id)
	if entry.is_empty():
		return
	var player = _game_scene.get_node_or_null("Player")
	if player == null:
		return
	var index := clampi(int(entry.get("index", 0)), 0, SPAWN_POINTS.size() - 1)
	player.global_position = _game_spawn_position(index)
	player.velocity = Vector3.ZERO
	player.rotation.y = 0.0
	player.cam_yaw = 0.0
	player.aim_yaw = 0.0
	player.cam_pitch = 0.0
	player.aim_pitch = 0.0
	_local_spawn_applied = true


func _game_spawn_position(index: int) -> Vector3:
	if current_mode == MODE_DEATHMATCH:
		return DM_RULES.get_spawn_point(index)
	return SPAWN_POINTS[clampi(index, 0, SPAWN_POINTS.size() - 1)]


func _find_roster_entry(peer_id: int) -> Dictionary:
	for entry in roster:
		if int(entry.get("peer_id", 0)) == peer_id:
			return entry
	return {}


func _next_free_spawn_index() -> int:
	var used: Array[int] = []
	for entry in roster:
		used.append(int(entry.get("index", 0)))
	for i in SPAWN_POINTS.size():
		if not used.has(i):
			return i
	return -1


func _remove_from_roster(peer_id: int) -> void:
	roster = roster.filter(func(entry) -> bool: return int(entry.get("peer_id", 0)) != peer_id)
	scores.erase(peer_id)


func _active_scene() -> Node:
	if _game_scene != null and is_instance_valid(_game_scene):
		return _game_scene
	return get_tree().current_scene


func _cleanup_session() -> void:
	in_lobby = false
	is_hosting = false
	_in_game = false
	version_ok = false
	_handshake_deadline = 0.0
	_pending_peers.clear()
	_pending_names.clear()
	_peer_builds.clear()
	_weapon_states.clear()
	lobby_id = ""
	roster = []
	scores = {}
	_dm_states = {}
	_dm_stats = {}
	_dm_ended = false
	_range_score = 0
	_local_dm_kills = 0
	_local_dm_deaths = 0
	current_mode = MODE_RANGE
	game_mode = MODE_RANGE
	_target_send_timer = 0.0
	_player_send_timer = 0.0
	_local_spawn_applied = false
	for pid in _avatars.keys():
		var avatar = _avatars[pid]
		if is_instance_valid(avatar):
			avatar.queue_free()
	_avatars.clear()
	_avatars_root = null
	_game_scene = null
	lobby_changed.emit("", false)
	lobby_mode_changed.emit(game_mode)
	players_changed.emit([])
	roster_changed.emit([])
	scores_changed.emit({})
	dm_stats_changed.emit({})
	_update_discord_presence()


func _set_status(code: String, text: String) -> void:
	status_code = code
	status_text = text
	status_changed.emit(text, code)


func _idle_status_code() -> String:
	if not is_eos_transport():
		return "ready"
	var hplatform = get_node_or_null("/root/HPlatform")
	var hauth = get_node_or_null("/root/HAuth")
	if hplatform != null and hauth != null and hplatform.is_ready() and hauth.is_logged_in():
		return "ready"
	return "offline"


func _idle_status_text() -> String:
	if not is_eos_transport():
		var hm = get_node_or_null("/root/HMultiplayer")
		return "ТРАНСПОРТ: ENET · ПОРТ %d (РЕЖИМ РАЗРАБОТКИ)" % (int(hm.enet_port) if hm != null else 7777)
	if _idle_status_code() == "ready":
		return "EOS: ВХОД ВЫПОЛНЕН · %s" % display_name
	return "EOS: ВХОД НЕ ВЫПОЛНЕН"


func _end_reason_text(reason: int) -> String:
	match reason:
		0:
			return "ВЫ ПОКИНУЛИ СЕССИЮ"
		1:
			return "ХОЗЯИН ПОКИНУЛ ИГРУ"
		2:
			return "ВАС ИСКЛЮЧИЛИ ИЗ ЛОББИ"
		3:
			return "ПОТЕРЯНО СОЕДИНЕНИЕ С СЕТЬЮ"
		_:
			return "СЕССИЯ ЗАВЕРШЕНА"


func _result_text(result) -> String:
	if result == null:
		return "неизвестно"
	return EOS_API.result_str(result)


func _load_credentials() -> Dictionary:
	var result: Dictionary = {}
	for key in CRED_KEYS:
		result[key] = str(ProjectSettings.get_setting("eosg/credentials/" + key, "")).strip_edges()
	if result["product_name"] == "":
		result["product_name"] = str(ProjectSettings.get_setting("application/config/name", "SVO2"))
	if result["product_version"] == "":
		result["product_version"] = "0.1"
	# Локальные файлы (не коммитятся): res://eos.cfg (разработка) или
	# зашифрованный res://eos.dat (экспортная сборка, см. addons/eos_export),
	# затем пользовательские user://eos.cfg и user://eos.dat.
	_merge_credentials_file(result, "res://eos.cfg")
	_merge_encrypted_credentials(result, "res://eos.dat")
	_merge_credentials_file(result, "user://eos.cfg")
	_merge_encrypted_credentials(result, "user://eos.dat")
	# Переменные окружения имеют наивысший приоритет.
	for key in CRED_KEYS:
		var env_value := OS.get_environment("EOS_" + key.to_upper()).strip_edges()
		if env_value != "":
			result[key] = env_value
	return result


func _merge_credentials_file(result: Dictionary, path: String) -> void:
	if not FileAccess.file_exists(path):
		return
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return
	for key in CRED_KEYS:
		var value := str(cfg.get_value("eos", key, "")).strip_edges()
		if value != "":
			result[key] = value


func _merge_encrypted_credentials(result: Dictionary, path: String) -> void:
	if not FileAccess.file_exists(path):
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return
	var payload := file.get_buffer(file.get_length())
	var text: String = EOS_SECRETS.decrypt_payload(payload)
	if text == "":
		return
	var parsed: Dictionary = EOS_SECRETS.parse_credentials(text)
	for key in CRED_KEYS:
		var value := str(parsed.get(key, "")).strip_edges()
		if value != "":
			result[key] = value


func _devtool_credential() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--eos-devtool="):
			return arg.trim_prefix("--eos-devtool=")
	return OS.get_environment("EOS_DEVTOOL_CREDENTIAL").strip_edges()


func _load_display_name() -> String:
	var cfg := ConfigFile.new()
	if cfg.load("user://online.cfg") == OK:
		var saved := str(cfg.get_value("player", "name", "")).strip_edges()
		if saved != "":
			return saved
	return "Player-%03d" % (randi() % 1000)


# ===========================================================================
# Discord Rich Presence (чистый GDScript, локальный IPC Discord; app_id из discord.cfg)
# ===========================================================================

func _init_discord_presence() -> void:
	_discord_app_id = _load_discord_app_id()
	if _discord_app_id == "":
		return
	var presence = DISCORD_PRESENCE_SCRIPT.new()
	presence.name = "DiscordRichPresence"
	presence.app_id = _discord_app_id
	add_child(presence)
	_discord_presence = presence
	if presence.has_signal("presence_connected"):
		presence.presence_connected.connect(_on_discord_connected)
	_update_discord_presence()


func _on_discord_connected(_user: Dictionary) -> void:
	_last_discord_activity = {}
	_update_discord_presence()


func _load_discord_app_id() -> String:
	var env_id := OS.get_environment("DISCORD_APP_ID").strip_edges()
	if env_id != "":
		return env_id
	var result := str(ProjectSettings.get_setting("discord/app_id", "")).strip_edges()
	for path in ["res://discord.cfg", "user://discord.cfg"]:
		var cfg := ConfigFile.new()
		if cfg.load(path) == OK:
			var value := str(cfg.get_value("discord", "app_id", "")).strip_edges()
			if value != "":
				result = value
	return result


func get_discord_app_id() -> String:
	return _discord_app_id


func has_discord_presence() -> bool:
	return _discord_presence != null and is_instance_valid(_discord_presence)


func _process(delta: float) -> void:
	# Периодическая смена фразы во второй строке Rich Presence (меню/тир).
	_presence_phrase_timer += delta
	if _presence_phrase_timer >= DISCORD_PHRASE_ROTATE_SECONDS:
		_presence_phrase_timer = 0.0
		_presence_phrase_index += 1
		_update_discord_presence()


## Одиночная активность для Rich Presence («Стрельбище» / «Дезматч» / пусто).
## В сетевой игре не используется — там показывается лобби и режим.
func set_solo_activity(title: String) -> void:
	if _solo_activity == title:
		return
	_solo_activity = title
	_update_discord_presence()


## Текущий счёт стрельбища для динамичной второй строки Rich Presence.
func set_range_score(score: int) -> void:
	var clean := maxi(score, 0)
	if _range_score == clean:
		return
	_range_score = clean
	_update_discord_presence()


## Счёт локального игрока в дезматче (убийства/смерти) для Rich Presence.
func set_local_dm_score(kills: int, deaths: int) -> void:
	var k := maxi(kills, 0)
	var d := maxi(deaths, 0)
	if _local_dm_kills == k and _local_dm_deaths == d:
		return
	_local_dm_kills = k
	_local_dm_deaths = d
	_update_discord_presence()


func _presence_phrase(phrases: Array[String]) -> String:
	if phrases.is_empty():
		return ""
	return phrases[posmod(_presence_phrase_index, phrases.size())]


func _range_state_line(score: int) -> String:
	var phrase := _presence_phrase(DISCORD_RANGE_PHRASES)
	if score > 0:
		return "Счёт: %d · %s" % [score, phrase]
	return phrase


func _dm_state_line() -> String:
	return "Убийств: %d · Смертей: %d" % [_local_dm_kills, _local_dm_deaths]


## Activity для Discord Rich Presence.
## Первая строка (details) — где/режим, вторая (state) — динамичная:
##  - меню: весёлые фразы (меняются каждые 25 с);
##  - стрельбище: «Учится стрелять», «Не нашёл AimLabs», ... (+ счёт после попаданий);
##  - дезматч: счёт игрока (убийства/смерти);
##  - лобби: количество игроков в лобби.
func get_discord_activity() -> Dictionary:
	var activity := {
		"details": "В главном меню",
		"state": _presence_phrase(DISCORD_MENU_PHRASES),
		"timestamps": {"start": _presence_started_at},
	}
	if in_lobby:
		var players_count := maxi(roster.size(), 1)
		var active_mode := current_mode if _in_game else game_mode
		var mode_title := "Дезматч" if active_mode == MODE_DEATHMATCH else "Стрельбище"
		if _in_game:
			activity["details"] = mode_title
			if active_mode == MODE_DEATHMATCH:
				activity["state"] = _dm_state_line()
			else:
				var local_score := maxi(_range_score, int(scores.get(local_peer_id, 0)))
				activity["state"] = _range_state_line(local_score)
		else:
			activity["details"] = "Лобби · " + mode_title
			activity["state"] = "Игроков: %d / %d" % [players_count, MAX_PLAYERS]
		activity["party"] = {
			"id": lobby_id if lobby_id != "" else "svo2-solo",
			"size": [players_count, MAX_PLAYERS],
		}
	elif _solo_activity != "":
		if _solo_activity == "Дезматч":
			activity["details"] = "Одиночная игра · Дезматч"
			activity["state"] = _dm_state_line()
		else:
			activity["details"] = "Одиночная игра · " + _solo_activity
			activity["state"] = _range_state_line(_range_score)
	return activity


func _update_discord_presence() -> void:
	if _discord_presence == null or not is_instance_valid(_discord_presence):
		return
	var activity := get_discord_activity()
	if activity == _last_discord_activity:
		return
	_last_discord_activity = activity.duplicate(true)
	if _discord_presence.has_method("set_activity"):
		_discord_presence.set_activity(activity)
