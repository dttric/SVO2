extends Node

## Защита мультиплеера от старых/чужих сборок.
##
##  - Экспортный плагин зашивает в PCK res://build_info.dat:
##      * channel = "release" (экспорт Release) или "dev" (Debug / запуск из редактора);
##      * build_id = "rel-"/"dev-" + хэш исходников проекта;
##      * version, protocol;
##      * для release — подпись владельца (RSA-3072, приватный ключ только у владельца).
##  - Владелец подписывает allowed_builds.json (список разрешённых release-сборок,
##    protocol, expires_at). Игра скачивает манифест по URL, проверяет подпись
##    публичным ключом и срок действия.
##  - Release-сборка допускается в сеть только если она есть в актуальном манифесте;
##    dev-сборки не входят в манифест и могут играть только с точно такой же dev-сборкой.
##  - При рукопожатии хост и клиент обмениваются build_info и проверяют друг друга.

signal manifest_changed

const PROTOCOL_VERSION: int = 2
const BUILD_INFO_PATH: String = "res://build_info.dat"
const CACHE_PATH: String = "user://allowed_builds.cache.json"
const LAST_EXPORT_PATH: String = "user://last_export.json"
const PRIVATE_KEY_PATH: String = "user://owner_signing_key.pem"
const MANIFEST_URL_DEFAULT: String = "https://raw.githubusercontent.com/dttric/SVO2/main/allowed_builds.json"
const MANIFEST_SCHEMA: int = 1
const MANIFEST_TTL_DAYS_DEFAULT: int = 365
const CACHE_MAX_AGE_SECONDS: int = 86400
const ENSURE_CACHE_SECONDS: float = 30.0
const PUBLIC_KEY_DATA := preload("res://scripts/build_guard_public_key.gd")

var public_key_pem: String = PUBLIC_KEY_DATA.PEM

# --- Локальная сборка ---
var channel: String = "dev"
var build_id: String = ""
var version: String = "0.0.0"
var protocol: int = PROTOCOL_VERSION
var trusted: bool = true
var build_info_payload: Dictionary = {}
var build_info_signature: String = ""
var build_source: String = "editor"

# --- Манифест ---
var manifest_payload: Dictionary = {}
var manifest_signature: String = ""
var manifest_ok: bool = false
var manifest_source: String = ""
var manifest_error: String = ""
var online_allowed: bool = false
var manifest_fetched_at: int = 0

var _last_ensure_time: float = -1000.0
var _checked_once: bool = false
var _ensure_running: bool = false


func _ready() -> void:
	load_local_build()


# ===========================================================================
# Локальная сборка
# ===========================================================================

func load_local_build() -> void:
	if FileAccess.file_exists(BUILD_INFO_PATH):
		var text := FileAccess.get_file_as_string(BUILD_INFO_PATH)
		var parsed = JSON.parse_string(text)
		if parsed is Dictionary and parsed.get("payload") is Dictionary:
			apply_build_info(parsed)
			build_source = "export"
			return
	_make_editor_dev_info()
	build_source = "editor"


func apply_build_info(data: Dictionary) -> void:
	var payload = data.get("payload", {})
	var signature := str(data.get("signature", ""))
	if not (payload is Dictionary) or str(payload.get("build_id", "")) == "":
		_make_editor_dev_info()
		return
	build_info_payload = (payload as Dictionary).duplicate(true)
	build_info_signature = signature
	channel = str(build_info_payload.get("channel", "dev"))
	build_id = str(build_info_payload.get("build_id", ""))
	version = str(build_info_payload.get("version", "0.0.0"))
	protocol = int(build_info_payload.get("protocol", PROTOCOL_VERSION))
	if channel == "release":
		trusted = verify_payload(build_info_payload, build_info_signature, public_key_pem)
		online_allowed = false
		if not trusted:
			manifest_error = "СБОРКА НЕ ПОДПИСАНА ВЛАДЕЛЬЦЕМ"
		elif protocol != PROTOCOL_VERSION:
			trusted = false
			manifest_error = "НЕСОВМЕСТИМЫЙ ПРОТОКОЛ СБОРКИ"
	else:
		trusted = true
		manifest_ok = true
		online_allowed = true
		manifest_source = "dev"
		manifest_error = ""


func _make_editor_dev_info() -> void:
	channel = "dev"
	version = str(ProjectSettings.get_setting("application/config/version", "0.0.0"))
	protocol = PROTOCOL_VERSION
	build_id = "dev-editor-v%s-p%d" % [version, protocol]
	trusted = true
	manifest_ok = true
	online_allowed = true
	manifest_source = "dev"
	manifest_error = ""
	build_info_payload = {
		"schema": MANIFEST_SCHEMA,
		"channel": channel,
		"build_id": build_id,
		"version": version,
		"protocol": protocol,
		"built_at": 0,
	}
	build_info_signature = ""


func is_dev() -> bool:
	return channel != "release"


func short_build_id() -> String:
	return build_id.substr(0, 16)


func get_identity() -> Dictionary:
	return {
		"payload": build_info_payload.duplicate(true),
		"signature": build_info_signature,
	}


func get_status_line() -> String:
	var kind := "РЕЛИЗ" if channel == "release" else "ДЕВ-СБОРКА"
	var base := "СБОРКА: v%s · %s · %s" % [version, kind, short_build_id()]
	if channel == "dev":
		return base + " · только с такой же dev-сборкой"
	if not trusted:
		return base + " · НЕ ПОДПИСАНА ВЛАДЕЛЬЦЕМ"
	if not _checked_once:
		return base + " · проверка манифеста..."
	if online_allowed:
		return base + " · манифест OK"
	return base + " · " + manifest_error


# ===========================================================================
# Проверка своей сборки и манифеста
# ===========================================================================

## Вызывается перед входом в сеть (host/join/quick и при открытии панели).
func ensure_online_allowed_async(force: bool = false) -> bool:
	var now := Time.get_unix_time_from_system()
	if not force and _checked_once and now - _last_ensure_time < ENSURE_CACHE_SECONDS:
		return online_allowed
	if _ensure_running:
		if is_inside_tree():
			var wait_frames := 0
			while _ensure_running and wait_frames < 600:
				await get_tree().process_frame
				wait_frames += 1
		return online_allowed
	_ensure_running = true
	_checked_once = true
	_last_ensure_time = now
	if channel == "dev":
		manifest_payload = {}
		manifest_signature = ""
		manifest_source = "dev"
		manifest_ok = true
		online_allowed = true
		manifest_error = ""
		_ensure_running = false
		manifest_changed.emit()
		return true
	if not trusted:
		manifest_ok = false
		online_allowed = false
		manifest_source = ""
		manifest_error = "СБОРКА НЕ ПОДПИСАНА ВЛАДЕЛЬЦЕМ"
		_ensure_running = false
		manifest_changed.emit()
		return false

	var fetched := await _fetch_manifest_text()
	var raw := ""
	var source := ""
	if bool(fetched.get("ok", false)):
		raw = str(fetched.get("text", ""))
		source = "network"
	else:
		var cached := _read_cache()
		if not cached.is_empty():
			raw = str(cached.get("raw", ""))
			source = "cache"
	if raw == "":
		manifest_ok = false
		online_allowed = false
		manifest_source = ""
		manifest_payload = {}
		manifest_signature = ""
		manifest_error = "НЕ УДАЛОСЬ ПОЛУЧИТЬ МАНИФЕСТ СБОРОК · ПРОВЕРЬТЕ ИНТЕРНЕТ"
		_ensure_running = false
		manifest_changed.emit()
		return false
	if not _apply_manifest_text(raw, source):
		manifest_ok = false
		online_allowed = false
		if manifest_error == "":
			manifest_error = "МАНИФЕСТ СБОРОК НЕДЕЙСТВИТЕЛЕН"
		_ensure_running = false
		manifest_changed.emit()
		return false
	manifest_ok = true
	manifest_fetched_at = int(now)
	if source == "network":
		_write_cache(raw)
	if not manifest_allows_self():
		online_allowed = false
		manifest_error = "СБОРКА УСТАРЕЛА · СКАЧАЙТЕ НОВУЮ ВЕРСИЮ"
		_ensure_running = false
		manifest_changed.emit()
		return false
	online_allowed = true
	manifest_error = ""
	_ensure_running = false
	manifest_changed.emit()
	return true


func _apply_manifest_text(raw: String, source: String) -> bool:
	var parsed = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		manifest_error = "МАНИФЕСТ СБОРОК ПОВРЕЖДЁН"
		return false
	var data: Dictionary = parsed
	var payload = data.get("payload", {})
	var signature := str(data.get("signature", ""))
	if not (payload is Dictionary):
		manifest_error = "МАНИФЕСТ СБОРОК ПОВРЕЖДЁН"
		return false
	var p: Dictionary = payload
	if not verify_payload(p, signature, public_key_pem):
		manifest_error = "ПОДПИСЬ МАНИФЕСТА НЕВЕРНА"
		return false
	if int(p.get("schema", 0)) != MANIFEST_SCHEMA:
		manifest_error = "НЕПОДДЕРЖИВАЕМЫЙ ФОРМАТ МАНИФЕСТА"
		return false
	if int(p.get("protocol", -1)) != PROTOCOL_VERSION or int(p.get("protocol", -1)) != protocol:
		manifest_error = "МАНИФЕСТ ДЛЯ ДРУГОГО ПРОТОКОЛА"
		return false
	var now := int(Time.get_unix_time_from_system())
	if int(p.get("expires_at", 0)) <= now:
		manifest_error = "СРОК ДЕЙСТВИЯ МАНИФЕСТА ИСТЁК · ВЛАДЕЛЕЦ ДОЛЖЕН ОБНОВИТЬ МАНИФЕСТ"
		return false
	if not (p.get("allowed", []) is Array):
		manifest_error = "МАНИФЕСТ СБОРОК ПОВРЕЖДЁН"
		return false
	manifest_payload = p.duplicate(true)
	manifest_signature = signature
	manifest_source = source
	manifest_error = ""
	return true


func manifest_allows_self() -> bool:
	if channel == "dev":
		return true
	return _manifest_allows_build(build_id, protocol, "release")


func _manifest_allows_build(peer_build_id: String, peer_protocol: int, peer_channel: String) -> bool:
	if not manifest_ok:
		return false
	if peer_channel != "release":
		return false
	if peer_protocol != protocol or int(manifest_payload.get("protocol", -1)) != protocol:
		return false
	var allowed = manifest_payload.get("allowed", [])
	return allowed is Array and (allowed as Array).has(peer_build_id)


## Разрешён ли пир с данным build_info (используется в рукопожатии обеими сторонами).
func is_peer_allowed(identity) -> bool:
	if not (identity is Dictionary):
		return false
	var data: Dictionary = identity
	var payload = data.get("payload", {})
	if not (payload is Dictionary):
		return false
	var p: Dictionary = payload
	if str(p.get("build_id", "")) == "":
		return false
	var peer_channel := str(p.get("channel", ""))
	var peer_build_id := str(p.get("build_id", ""))
	var peer_protocol := int(p.get("protocol", -1))
	if channel == "dev":
		# dev-сборка совместима только с точно такой же dev-сборкой;
		# в релизные лобби dev-сборки не попадают (там проверяется манифест).
		return peer_channel == "dev" and peer_build_id == build_id and peer_protocol == protocol
	if not trusted or not manifest_ok:
		return false
	if peer_channel != "release":
		return false
	if peer_protocol != protocol:
		return false
	var signature := str(data.get("signature", ""))
	if not verify_payload(p, signature, public_key_pem):
		return false
	return _manifest_allows_build(peer_build_id, peer_protocol, peer_channel)


func get_allowed_builds() -> Array:
	var allowed = manifest_payload.get("allowed", [])
	return (allowed as Array).duplicate() if allowed is Array else []


# ===========================================================================
# Загрузка манифеста (HTTP / локальный путь через SVO2_MANIFEST_URL)
# ===========================================================================

func _manifest_url() -> String:
	var env_url := OS.get_environment("SVO2_MANIFEST_URL").strip_edges()
	if env_url != "":
		return env_url
	var setting := str(ProjectSettings.get_setting("build_guard/manifest_url", "")).strip_edges()
	if setting != "":
		return setting
	return MANIFEST_URL_DEFAULT


func _fetch_manifest_text() -> Dictionary:
	var url := _manifest_url()
	if url.begins_with("res://") or url.begins_with("user://") or _looks_like_local_path(url):
		var local_path := _local_path(url)
		if FileAccess.file_exists(local_path):
			return {"ok": true, "text": FileAccess.get_file_as_string(local_path)}
		return {"ok": false, "text": ""}
	if not (url.begins_with("http://") or url.begins_with("https://")):
		return {"ok": false, "text": ""}
	var http := HTTPRequest.new()
	http.timeout = 8.0
	add_child(http)
	var err := http.request(url, ["Cache-Control: no-cache"], HTTPClient.METHOD_GET)
	if err != OK:
		http.queue_free()
		return {"ok": false, "text": ""}
	var result = await http.request_completed
	http.queue_free()
	if not (result is Array) or result.size() < 4:
		return {"ok": false, "text": ""}
	var result_code := int(result[0])
	var response_code := int(result[1])
	if result_code != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		return {"ok": false, "text": ""}
	var body: PackedByteArray = result[3]
	return {"ok": true, "text": body.get_string_from_utf8()}


static func _looks_like_local_path(url: String) -> bool:
	if url.begins_with("file://"):
		return true
	if url.length() >= 2 and url[1] == ":":
		return true
	return url.begins_with("/")


static func _local_path(url: String) -> String:
	var p := url
	if p.begins_with("file://"):
		p = p.substr(7)
	if p.length() >= 3 and p[0] == "/" and p[2] == ":":
		p = p.substr(1)
	return p


func _read_cache() -> Dictionary:
	if not FileAccess.file_exists(CACHE_PATH):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(CACHE_PATH))
	if not (parsed is Dictionary):
		return {}
	var data: Dictionary = parsed
	var fetched_at := int(data.get("fetched_at", 0))
	var now := int(Time.get_unix_time_from_system())
	if now - fetched_at > CACHE_MAX_AGE_SECONDS:
		return {}
	var raw := str(data.get("raw", ""))
	if raw == "":
		return {}
	return {"raw": raw, "fetched_at": fetched_at}


func _write_cache(raw: String) -> void:
	var file := FileAccess.open(CACHE_PATH, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(JSON.stringify({"fetched_at": int(Time.get_unix_time_from_system()), "raw": raw}))


# ===========================================================================
# Подпись / проверка (RSA-3072, SHA-256, Godot CryptoKey)
# ===========================================================================

static func canonical_bytes(payload: Dictionary) -> PackedByteArray:
	return _canonical_value(payload).to_utf8_buffer()


static func _canonical_value(value) -> String:
	if value is Dictionary:
		var d: Dictionary = value
		var keys: Array = d.keys()
		keys.sort()
		var parts: Array[String] = []
		for k in keys:
			parts.append(JSON.stringify(str(k)) + ":" + _canonical_value(d[k]))
		return "{" + ",".join(parts) + "}"
	if value is Array:
		var arr: Array = value
		var items: Array[String] = []
		for item in arr:
			items.append(_canonical_value(item))
		return "[" + ",".join(items) + "]"
	if value is String:
		return JSON.stringify(value)
	if value is bool:
		return "true" if value else "false"
	if value is int:
		return str(value)
	if value is float:
		var f: float = value
		if absf(f) < 9.0e15 and is_equal_approx(f, floorf(f)):
			return str(int(f))
		return String.num(f, 17)
	if value == null:
		return "null"
	return JSON.stringify(value)


static func _sha256_bytes(data: PackedByteArray) -> PackedByteArray:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(data)
	return ctx.finish()


static func sign_payload(payload: Dictionary, private_key_pem: String) -> String:
	if private_key_pem.strip_edges() == "":
		return ""
	var key := CryptoKey.new()
	if key.load_from_string(private_key_pem, false) != OK:
		return ""
	var crypto := Crypto.new()
	var digest: PackedByteArray = _sha256_bytes(canonical_bytes(payload))
	var signature: PackedByteArray = crypto.sign(HashingContext.HASH_SHA256, digest, key)
	if signature.is_empty():
		return ""
	return Marshalls.raw_to_base64(signature)


static func verify_payload(payload: Dictionary, signature_b64: String, pub_key_pem: String) -> bool:
	if signature_b64.strip_edges() == "" or pub_key_pem.strip_edges() == "":
		return false
	var key := CryptoKey.new()
	if key.load_from_string(pub_key_pem, true) != OK:
		return false
	var signature: PackedByteArray = Marshalls.base64_to_raw(signature_b64)
	if signature.is_empty():
		return false
	var crypto := Crypto.new()
	var digest: PackedByteArray = _sha256_bytes(canonical_bytes(payload))
	return crypto.verify(HashingContext.HASH_SHA256, digest, signature, key)


static func make_manifest_payload(allowed_ids: Array, p_version: String, p_protocol: int = PROTOCOL_VERSION, ttl_days: int = MANIFEST_TTL_DAYS_DEFAULT) -> Dictionary:
	var ids: Array[String] = []
	for id in allowed_ids:
		var s := str(id).strip_edges()
		if s != "" and not ids.has(s):
			ids.append(s)
	var now := int(Time.get_unix_time_from_system())
	return {
		"schema": MANIFEST_SCHEMA,
		"protocol": p_protocol,
		"generated_at": now,
		"expires_at": now + maxi(ttl_days, 1) * 86400,
		"latest_build_id": ids[ids.size() - 1] if not ids.is_empty() else "",
		"latest_version": p_version,
		"allowed": ids,
	}


static func sign_manifest_payload(payload: Dictionary, private_key_pem: String) -> Dictionary:
	var signature := sign_payload(payload, private_key_pem)
	if signature == "":
		return {}
	return {"schema": MANIFEST_SCHEMA, "payload": payload, "signature": signature}


static func private_key_path() -> String:
	var env_path := OS.get_environment("SVO2_OWNER_KEY_PATH").strip_edges()
	if env_path != "":
		return env_path
	return PRIVATE_KEY_PATH


static func read_private_key() -> String:
	var path := private_key_path()
	if not FileAccess.file_exists(path):
		return ""
	return FileAccess.get_file_as_string(path).strip_edges()


static func write_private_key(pem: String) -> bool:
	var path := private_key_path()
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(pem)
	return true


static func make_build_id(p_source_hash: String, p_channel: String) -> String:
	var prefix := "rel-" if p_channel == "release" else "dev-"
	return prefix + p_source_hash.substr(0, 32)


static func compute_source_hash() -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	var files: Array[String] = []
	for dir in ["addons", "data", "map", "models", "scenes", "scripts", "shaders", "sounds"]:
		_collect_files("res://" + dir, files)
	for extra in ["res://project.godot", "res://icon.svg"]:
		if FileAccess.file_exists(extra):
			files.append(extra)
	files.sort()
	for path in files:
		if path.ends_with(".tmp") or path.contains("/.godot/"):
			continue
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null:
			continue
		ctx.update((path + "\n").to_utf8_buffer())
		ctx.update(file.get_buffer(file.get_length()))
	return ctx.finish().hex_encode()


static func _collect_files(path: String, out: Array[String]) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if not name.begins_with("."):
			var full := path.path_join(name)
			if dir.current_is_dir():
				_collect_files(full, out)
			else:
				out.append(full)
		name = dir.get_next()
	dir.list_dir_end()
