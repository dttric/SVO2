extends SceneTree

## Инструмент владельца для ключа подписи и манифеста сборок.
##
## Запуск через Godot (из папки проекта):
##   godot --headless --path . --script tools/release_tool.gd -- init-key
##   godot --headless --path . --script tools/release_tool.gd -- sign [build_id] [--ttl-days=365]
##   godot --headless --path . --script tools/release_tool.gd -- refresh [--ttl-days=365]
##   godot --headless --path . --script tools/release_tool.gd -- show
##
## Приватный ключ: user://owner_signing_key.pem (Windows:
## %APPDATA%\Godot\app_userdata\SVO2\owner_signing_key.pem) — НЕ коммитить.
## Публичный ключ: res://scripts/build_guard_public_key.gd — коммитить.
## Манифест: res://allowed_builds.json — коммитить и пушить в main, откуда его
## скачивают релизные сборки.

const BuildGuard := preload("res://scripts/build_guard.gd")
const PUBLIC_KEY_SCRIPT := "res://scripts/build_guard_public_key.gd"
const MANIFEST_PATH := "res://allowed_builds.json"


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var args: Array = Array(OS.get_cmdline_user_args())
	if args.is_empty():
		for a in OS.get_cmdline_args():
			var s := str(a)
			if s in ["init-key", "sign", "refresh", "show"] or s.begins_with("--") or s.begins_with("rel-") or s.begins_with("dev-"):
				args.append(s)
	if args.is_empty():
		_print_usage()
		quit(1)
		return
	var cmd := str(args[0])
	match cmd:
		"init-key":
			quit(0 if _cmd_init_key(args) else 1)
		"sign":
			quit(0 if _cmd_sign(args) else 1)
		"refresh":
			quit(0 if _cmd_refresh(args) else 1)
		"show":
			quit(0 if _cmd_show() else 1)
		_:
			_print_usage()
			quit(1)


func _print_usage() -> void:
	print("Использование: godot --headless --path . --script tools/release_tool.gd -- <команда>")
	print("  init-key [--force]                         — создать ключ владельца (приватный в user://, публичный в scripts/)")
	print("  sign [build_id] [--ttl-days=N]             — подписать манифест для релизной сборки (по умолчанию берёт последний экспорт)")
	print("  refresh [--ttl-days=N]                     — переподписать текущий allowed_builds.json с новым сроком")
	print("  show                                       — показать ключи, последний экспорт и манифест")


func _has_flag(args: Array, flag: String) -> bool:
	return args.has(flag)


func _opt_value(args: Array, prefix: String, default_value: String) -> String:
	for a in args:
		var s := str(a)
		if s.begins_with(prefix):
			return s.substr(prefix.length())
	return default_value


func _cmd_init_key(args: Array) -> bool:
	var force := _has_flag(args, "--force")
	var private_path := BuildGuard.private_key_path()
	if not force and FileAccess.file_exists(private_path):
		print("Ключ владельца уже существует: ", private_path)
		print("Публичный ключ: ", PUBLIC_KEY_SCRIPT)
		print("Для пересоздания используйте: init-key --force")
		return true
	var crypto := Crypto.new()
	var key: CryptoKey = crypto.generate_rsa(3072)
	if key == null:
		push_error("Не удалось сгенерировать RSA-ключ")
		return false
	var private_pem := key.save_to_string()
	var public_pem := key.save_to_string(true)
	if private_pem.strip_edges() == "" or public_pem.strip_edges() == "":
		push_error("Не удалось сериализовать ключ")
		return false
	if not BuildGuard.write_private_key(private_pem):
		push_error("Не удалось сохранить приватный ключ: " + private_path)
		return false
	var script_text := "extends RefCounted\n## Публичный ключ владельца для проверки подписанного манифеста сборок.\n## Сгенерирован tools/release_tool.gd — коммитить, приватный ключ в репозиторий не попадает.\n\nconst PEM := %s\n" % JSON.stringify(public_pem)
	var file := FileAccess.open(PUBLIC_KEY_SCRIPT, FileAccess.WRITE)
	if file == null:
		push_error("Не удалось записать публичный ключ: " + PUBLIC_KEY_SCRIPT)
		return false
	file.store_string(script_text)
	print("Ключ владельца создан.")
	print("  Приватный (только у вас, НЕ коммитить): ", private_path)
	print("  Публичный (закоммитить): ", PUBLIC_KEY_SCRIPT)
	print("Теперь можно экспортировать Release-сборку — манифест подпишется автоматически.")
	return true


func _cmd_sign(args: Array) -> bool:
	var private_pem := BuildGuard.read_private_key()
	if private_pem == "":
		push_error("Нет приватного ключа (%s). Сначала выполните: init-key" % BuildGuard.private_key_path())
		return false
	var build_id := ""
	var ttl_days := BuildGuard.MANIFEST_TTL_DAYS_DEFAULT
	var version := ""
	for a in args:
		var s := str(a)
		if s == "sign":
			continue
		if s.begins_with("--ttl-days="):
			ttl_days = int(s.substr("--ttl-days=".length()))
			continue
		if s.begins_with("--version="):
			version = s.substr("--version=".length())
			continue
		if not s.begins_with("--") and build_id == "":
			build_id = s
	var last := _read_last_export()
	if build_id == "":
		build_id = str(last.get("build_id", ""))
	if version == "":
		version = str(last.get("version", ProjectSettings.get_setting("application/config/version", "0.0.0")))
	if build_id == "":
		push_error("Не указан build_id и нет user://last_export.json. Укажите: sign rel-...")
		return false
	if not build_id.begins_with("rel-"):
		print("Внимание: build_id не начинается с 'rel-' (dev-сборки в релизный манифест обычно не добавляют).")
	var payload := BuildGuard.make_manifest_payload([build_id], version, BuildGuard.PROTOCOL_VERSION, ttl_days)
	var manifest := BuildGuard.sign_manifest_payload(payload, private_pem)
	if manifest.is_empty():
		push_error("Не удалось подписать манифест (проверьте приватный ключ)")
		return false
	if not _write_manifest(manifest):
		return false
	print("Манифест подписан: ", MANIFEST_PATH)
	print("  build_id: ", build_id)
	print("  version:  ", version)
	print("  protocol: ", BuildGuard.PROTOCOL_VERSION)
	print("  expires:  ", Time.get_datetime_string_from_unix_time(int(payload["expires_at"]), true), " UTC")
	print("Теперь закоммитьте и запушьте allowed_builds.json в main:")
	print("  git add allowed_builds.json && git commit -m \"Release manifest " + short_id(build_id) + "\" && git push origin main")
	return true


func _cmd_refresh(args: Array) -> bool:
	var private_pem := BuildGuard.read_private_key()
	if private_pem == "":
		push_error("Нет приватного ключа (%s). Сначала выполните: init-key" % BuildGuard.private_key_path())
		return false
	if not FileAccess.file_exists(MANIFEST_PATH):
		push_error("Нет " + MANIFEST_PATH + ". Сначала подпишите сборку: sign <build_id>")
		return false
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH))
	if not (parsed is Dictionary) or not (parsed.get("payload") is Dictionary):
		push_error("Текущий манифест повреждён")
		return false
	var old_payload: Dictionary = parsed["payload"]
	var ttl_days := BuildGuard.MANIFEST_TTL_DAYS_DEFAULT
	for a in args:
		var s := str(a)
		if s.begins_with("--ttl-days="):
			ttl_days = int(s.substr("--ttl-days=".length()))
	var allowed: Array = old_payload.get("allowed", [])
	var version := str(old_payload.get("latest_version", ProjectSettings.get_setting("application/config/version", "0.0.0")))
	var payload := BuildGuard.make_manifest_payload(allowed, version, BuildGuard.PROTOCOL_VERSION, ttl_days)
	var manifest := BuildGuard.sign_manifest_payload(payload, private_pem)
	if manifest.is_empty() or not _write_manifest(manifest):
		push_error("Не удалось переподписать манифест")
		return false
	print("Манифест переподписан до ", Time.get_datetime_string_from_unix_time(int(payload["expires_at"]), true), " UTC")
	print("Закоммитьте и запушьте allowed_builds.json в main.")
	return true


func _cmd_show() -> bool:
	var private_path := BuildGuard.private_key_path()
	print("Приватный ключ: ", private_path, " — ", "есть" if FileAccess.file_exists(private_path) else "НЕТ")
	print("Публичный ключ: ", PUBLIC_KEY_SCRIPT)
	print("Версия проекта: ", ProjectSettings.get_setting("application/config/version", "0.0.0"), ", протокол: ", BuildGuard.PROTOCOL_VERSION)
	var last := _read_last_export()
	if last.is_empty():
		print("Последний экспорт: нет данных в ", BuildGuard.LAST_EXPORT_PATH)
	else:
		print("Последний экспорт: channel=%s build_id=%s version=%s" % [str(last.get("channel", "?")), str(last.get("build_id", "?")), str(last.get("version", "?"))])
	if FileAccess.file_exists(MANIFEST_PATH):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH))
		if parsed is Dictionary and parsed.get("payload") is Dictionary:
			var p: Dictionary = parsed["payload"]
			var ok := BuildGuard.verify_payload(p, str(parsed.get("signature", "")), load("res://scripts/build_guard_public_key.gd").PEM)
			print("Манифест: ", MANIFEST_PATH, " · подпись ", "OK" if ok else "НЕВЕРНА")
			print("  allowed: ", p.get("allowed", []))
			print("  expires: ", Time.get_datetime_string_from_unix_time(int(p.get("expires_at", 0)), true), " UTC")
		else:
			print("Манифест повреждён: ", MANIFEST_PATH)
	else:
		print("Манифеста ещё нет: ", MANIFEST_PATH)
	return true


func _read_last_export() -> Dictionary:
	if not FileAccess.file_exists(BuildGuard.LAST_EXPORT_PATH):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(BuildGuard.LAST_EXPORT_PATH))
	return parsed if parsed is Dictionary else {}


func _write_manifest(manifest: Dictionary) -> bool:
	var file := FileAccess.open(MANIFEST_PATH, FileAccess.WRITE)
	if file == null:
		push_error("Не удалось записать " + MANIFEST_PATH)
		return false
	file.store_string(JSON.stringify(manifest, "  ", true) + "\n")
	return true


func short_id(id: String) -> String:
	return id.substr(0, 12)
