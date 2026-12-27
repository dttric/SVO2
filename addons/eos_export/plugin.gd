@tool
extends EditorPlugin

## Плагин экспорта: при каждой экспортной сборке шифрует eos.cfg (или user://eos.cfg)
## в бинарный res://eos.dat (AES-256-CBC + HMAC-SHA256, ключ генерируется заново
## на каждый экспорт и обфусцируется внутри eos.dat). Исходный eos.cfg в PCK не
## попадает. В рантайме Online читает res://eos.dat и расшифровывает его
## (scripts/eos_secrets.gd).

var _exporter: EosExportPlugin


func _enter_tree() -> void:
	_exporter = EosExportPlugin.new()
	add_export_plugin(_exporter)


func _exit_tree() -> void:
	if _exporter != null:
		remove_export_plugin(_exporter)
		_exporter = null


class EosExportPlugin extends EditorExportPlugin:
	const SECRETS_SCRIPT := "res://scripts/eos_secrets.gd"
	const ENCRYPTED_PATH := "res://eos.dat"
	const BUILD_GUARD_SCRIPT := "res://scripts/build_guard.gd"
	const BUILD_INFO_PATH := "res://build_info.dat"
	const MANIFEST_PATH := "res://allowed_builds.json"

	func _get_name() -> String:
		return "SVO2EosExportEncryption"

	func _export_begin(features: PackedStringArray, is_debug: bool, _path: String, _flags: int) -> void:
		_prepare_build_info(features, is_debug)
		var source := _find_eos_config()
		if source == "":
			return
		var file := FileAccess.open(source, FileAccess.READ)
		if file == null:
			return
		var text := file.get_as_text()
		if text.strip_edges() == "":
			return
		var secrets = load(SECRETS_SCRIPT)
		if secrets == null:
			push_warning("SVO2EosExportEncryption: не найден " + SECRETS_SCRIPT)
			return
		var payload: PackedByteArray = secrets.make_payload(text)
		if payload.is_empty():
			push_warning("SVO2EosExportEncryption: не удалось зашифровать eos.cfg")
			return
		add_file(ENCRYPTED_PATH, payload, false)

	func _export_file(path: String, _type: String, _features: PackedStringArray) -> void:
		# Никогда не отдаём открытый eos.cfg и не дублируем eos.dat из файловой системы;
		# build_info.dat и allowed_builds.json подкладываются/не нужны в PCK.
		var normalized := path.replace("\\", "/")
		if normalized == "res://eos.cfg" or normalized.ends_with("/eos.cfg") or normalized == ENCRYPTED_PATH or normalized == BUILD_INFO_PATH or normalized == MANIFEST_PATH or normalized.begins_with("res://tools/"):
			skip()

	func _prepare_build_info(features: PackedStringArray, is_debug: bool) -> void:
		var guard = load(BUILD_GUARD_SCRIPT)
		if guard == null:
			push_warning("SVO2 BuildGuard: не найден " + BUILD_GUARD_SCRIPT)
			return
		# Канал определяется только пресетом: dev — если включена фича "dev",
		# иначе всегда release. Флаг is_debug (какой шаблон выбрал редактор)
		# на канал не влияет, чтобы основной релиз-пресет нельзя было случайно
		# выпустить как dev-сборку.
		var channel := "dev" if features.has("dev") else "release"
		var version := str(ProjectSettings.get_setting("application/config/version", "0.0.0"))
		var source_hash: String = guard.compute_source_hash()
		var build_id: String = guard.make_build_id(source_hash, channel)
		var built_at := int(Time.get_unix_time_from_system())
		var payload := {
			"schema": 1,
			"channel": channel,
			"build_id": build_id,
			"version": version,
			"protocol": int(guard.PROTOCOL_VERSION),
			"built_at": built_at,
		}
		var signature := ""
		var private_pem := ""
		if channel == "release":
			private_pem = str(guard.read_private_key())
			if private_pem.strip_edges() == "":
				push_warning("SVO2 BuildGuard: нет приватного ключа владельца (%s). Release-сборка будет отклонена в мультиплеере; создайте ключ: tools/release_tool.gd init-key" % str(guard.private_key_path()))
			else:
				signature = str(guard.sign_payload(payload, private_pem))
				if signature == "":
					push_warning("SVO2 BuildGuard: не удалось подписать build_info приватным ключом")
		var info := {"schema": 1, "payload": payload, "signature": signature}
		add_file(BUILD_INFO_PATH, JSON.stringify(info, "  ", true).to_utf8_buffer(), false)
		var last := {
			"channel": channel,
			"build_id": build_id,
			"version": version,
			"protocol": int(guard.PROTOCOL_VERSION),
			"built_at": built_at,
			"signed": signature != "",
		}
		var last_file := FileAccess.open(str(guard.LAST_EXPORT_PATH), FileAccess.WRITE)
		if last_file != null:
			last_file.store_string(JSON.stringify(last, "  ", true))
		if channel == "release":
			if signature != "":
				var manifest_payload: Dictionary = guard.make_manifest_payload([build_id], version, int(guard.PROTOCOL_VERSION))
				var manifest: Dictionary = guard.sign_manifest_payload(manifest_payload, private_pem)
				if not manifest.is_empty():
					var manifest_file := FileAccess.open(MANIFEST_PATH, FileAccess.WRITE)
					if manifest_file != null:
						manifest_file.store_string(JSON.stringify(manifest, "  ", true) + "\n")
						print("SVO2 BuildGuard: release %s (%s) подписан; обновлён %s — закоммитьте и запушьте его в main" % [build_id, version, MANIFEST_PATH])
					else:
						push_warning("SVO2 BuildGuard: не удалось записать " + MANIFEST_PATH)
				else:
					push_warning("SVO2 BuildGuard: не удалось подписать манифест")
			else:
				push_warning("SVO2 BuildGuard: release-сборка без подписи (%s); в мультиплеер она не попадёт" % build_id)
		else:
			print("SVO2 BuildGuard: dev %s (%s) — только для тестов, в релизный манифест не входит" % [build_id, version])

	func _find_eos_config() -> String:
		for path in ["res://eos.cfg", "user://eos.cfg"]:
			if FileAccess.file_exists(path):
				return path
		return ""
