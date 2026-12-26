extends RefCounted

## Шифрование EOS-учётных данных для экспортной сборки.
##
## Формат eos.dat:
##   MAGIC (8) + обфусцированный ключ (32) + IV (16) + AES-256-CBC шифртекст + HMAC-SHA256 (32).
## Ключ генерируется заново на каждый экспорт (плагин addons/eos_export/plugin.gd),
## обфусцируется XOR-маской с перестановкой и кладётся в тот же файл.
## Это защищает от утечки ключей при распространении сборки / извлечении PCK,
## но не является криптостойкой защитой от целенаправленного реверса клиента:
## для продакшена не храните client_secret в клиентской сборке (нужен бэкенд).

const MAGIC := "SVO2EOS1"
const MAGIC_SIZE := 8
const KEY_SIZE := 32
const IV_SIZE := 16
const HMAC_SIZE := 32
const HEADER_SIZE := MAGIC_SIZE + KEY_SIZE + IV_SIZE
const CRED_KEYS: Array[String] = [
	"product_name", "product_version", "product_id", "sandbox_id",
	"deployment_id", "client_id", "client_secret", "encryption_key",
]


static func _mask_byte(i: int) -> int:
	return (0x5D + i * 0x37 + ((i * i * 13) & 0xFF) + 0x11) & 0xFF


static func _perm_index(i: int) -> int:
	# 7 взаимно просто с 32 — перестановка покрывает все байты ключа.
	return (i * 7 + 3) % KEY_SIZE


static func obfuscate_key(key: PackedByteArray) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(KEY_SIZE)
	if key.size() != KEY_SIZE:
		return out
	for i in KEY_SIZE:
		out[_perm_index(i)] = key[i] ^ _mask_byte(i)
	return out


static func deobfuscate_key(data: PackedByteArray) -> PackedByteArray:
	var key := PackedByteArray()
	if data.size() != KEY_SIZE:
		return key
	key.resize(KEY_SIZE)
	for i in KEY_SIZE:
		key[i] = data[_perm_index(i)] ^ _mask_byte(i)
	return key


## Шифрует текст (содержимое eos.cfg) в payload формата eos.dat.
## Если key не передан, генерируется случайный 256-битный ключ.
static func make_payload(text: String, key: PackedByteArray = PackedByteArray()) -> PackedByteArray:
	var crypto := Crypto.new()
	if key.size() != KEY_SIZE:
		key = crypto.generate_random_bytes(KEY_SIZE)
	if key.size() != KEY_SIZE:
		return PackedByteArray()
	var iv := crypto.generate_random_bytes(IV_SIZE)
	if iv.size() != IV_SIZE:
		return PackedByteArray()
	var plain := text.to_utf8_buffer()
	var pad := 16 - (plain.size() % 16)
	var padded := plain.duplicate()
	padded.resize(plain.size() + pad)
	for i in pad:
		padded[plain.size() + i] = pad
	var ctx := AESContext.new()
	if ctx.start(AESContext.MODE_CBC_ENCRYPT, key, iv) != OK:
		return PackedByteArray()
	var cipher := ctx.update(padded)
	ctx.finish()
	if cipher.is_empty() or cipher.size() % 16 != 0:
		return PackedByteArray()
	var payload := PackedByteArray()
	payload.append_array(MAGIC.to_ascii_buffer())
	payload.append_array(obfuscate_key(key))
	payload.append_array(iv)
	payload.append_array(cipher)
	var mac := crypto.hmac_digest(HashingContext.HASH_SHA256, key, payload)
	payload.append_array(mac)
	return payload


## Расшифровывает payload eos.dat. Возвращает пустую строку при ошибке/подмене.
static func decrypt_payload(payload: PackedByteArray) -> String:
	if payload.size() < HEADER_SIZE + 16 + HMAC_SIZE:
		return ""
	if payload.slice(0, MAGIC_SIZE).get_string_from_ascii() != MAGIC:
		return ""
	var key := deobfuscate_key(payload.slice(MAGIC_SIZE, MAGIC_SIZE + KEY_SIZE))
	if key.size() != KEY_SIZE:
		return ""
	var iv := payload.slice(MAGIC_SIZE + KEY_SIZE, HEADER_SIZE)
	var body_end := payload.size() - HMAC_SIZE
	var body := payload.slice(0, body_end)
	var mac := payload.slice(body_end)
	var crypto := Crypto.new()
	var calc := crypto.hmac_digest(HashingContext.HASH_SHA256, key, body)
	if not crypto.constant_time_compare(mac, calc):
		return ""
	var cipher := payload.slice(HEADER_SIZE, body_end)
	if cipher.is_empty() or cipher.size() % 16 != 0:
		return ""
	var ctx := AESContext.new()
	if ctx.start(AESContext.MODE_CBC_DECRYPT, key, iv) != OK:
		return ""
	var padded := ctx.update(cipher)
	ctx.finish()
	if padded.is_empty():
		return ""
	var pad := int(padded[padded.size() - 1])
	if pad < 1 or pad > 16 or pad > padded.size():
		return ""
	padded.resize(padded.size() - pad)
	return padded.get_string_from_utf8()


## Разбирает текст eos.cfg (секция [eos]) в словарь непустых значений.
static func parse_credentials(text: String) -> Dictionary:
	var result: Dictionary = {}
	var cfg := ConfigFile.new()
	if cfg.parse(text) != OK:
		return result
	for key in CRED_KEYS:
		var value := str(cfg.get_value("eos", key, "")).strip_edges()
		if value != "":
			result[key] = value
	return result
