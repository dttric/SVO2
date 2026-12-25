extends CanvasLayer

## HUD: счёт за попадания, режим прицеливания, хит-маркер и подсказки.
## Слушает сигналы игрока: target_hit(points) и aim_mode_changed(mode).

@export var player_path: NodePath = ^"../Player"

@onready var _score_label: Label = $ScoreLabel
@onready var _mode_label: Label = $ModeLabel
@onready var _net_label: Label = get_node_or_null("NetLabel")
@onready var _crosshair: Control = $Crosshair

var _score: int = 0
var _online: Node


func _ready() -> void:
	var player := get_node_or_null(player_path)
	if player != null:
		if player.has_signal("target_hit"):
			player.target_hit.connect(_on_target_hit)
		if player.has_signal("aim_mode_changed"):
			player.aim_mode_changed.connect(_on_aim_mode_changed)
		if player.has_method("get_aim_mode"):
			_on_aim_mode_changed(player.get_aim_mode())
	_score_label.text = _format_score()

	_online = get_node_or_null("/root/Online")
	if _online != null:
		if _online.has_signal("roster_changed"):
			_online.roster_changed.connect(_on_network_event)
		if _online.has_signal("scores_changed"):
			_online.scores_changed.connect(_on_network_event)
		if _online.has_signal("session_ended"):
			_online.session_ended.connect(_on_network_event)
	_refresh_network()


func _on_network_event(_arg = null) -> void:
	_refresh_network()


func _refresh_network() -> void:
	if _net_label == null:
		return
	if _online == null or not _online.has_method("is_in_game") or not _online.is_in_game():
		_net_label.text = ""
		return
	var lines: Array[String] = []
	lines.append("СЕТЬ · " + ("EOS" if _online.is_eos_transport() else "ENET"))
	var local_id: int = int(_online.get_local_peer_id())
	for entry in _online.get_roster():
		var pid := int(entry.get("peer_id", 0))
		var name_str := str(entry.get("name", "?"))
		if pid == local_id:
			name_str = "> " + name_str
		lines.append("%s  ·  %d" % [name_str, int(_online.get_score(pid))])
	_net_label.text = "\n".join(lines)


func _on_target_hit(points: int) -> void:
	_score += points
	_score_label.text = _format_score()

	# Подсвечиваем счёт тёплым цветом и плавно возвращаем белый.
	_score_label.modulate = Color(1.0, 0.82, 0.4)
	var tween := create_tween()
	tween.tween_property(_score_label, "modulate", Color.WHITE, 0.25)

	if _crosshair.has_method("show_hit_marker"):
		_crosshair.show_hit_marker()


func _on_aim_mode_changed(mode: int) -> void:
	if _mode_label == null:
		return
	if mode == 1:
		_mode_label.text = "ПРИЦЕЛ · НАКЛОН + ЛЦУ"
		_mode_label.modulate = Color(0.82, 0.7, 0.46)
	else:
		_mode_label.text = "ПРИЦЕЛ · КОЛЛИМАТОР"
		_mode_label.modulate = Color(0.85, 0.83, 0.78)


func _format_score() -> String:
	return "СЧЁТ  %04d" % _score
