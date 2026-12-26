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

	func _get_name() -> String:
		return "SVO2EosExportEncryption"

	func _export_begin(_features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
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
		# Никогда не отдаём открытый eos.cfg и не дублируем eos.dat из файловой системы.
		var normalized := path.replace("\\", "/")
		if normalized == "res://eos.cfg" or normalized.ends_with("/eos.cfg") or normalized == ENCRYPTED_PATH:
			skip()

	func _find_eos_config() -> String:
		for path in ["res://eos.cfg", "user://eos.cfg"]:
			if FileAccess.file_exists(path):
				return path
		return ""
