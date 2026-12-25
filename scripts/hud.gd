extends CanvasLayer

## HUD: счёт за попадания, режим прицеливания, хит-маркер и подсказки.
## Слушает сигналы игрока: target_hit(points) и aim_mode_changed(mode).

@export var player_path: NodePath = ^"../Player"

@onready var _score_label: Label = $ScoreLabel
@onready var _mode_label: Label = $ModeLabel
@onready var _crosshair: Control = $Crosshair

var _score: int = 0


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
