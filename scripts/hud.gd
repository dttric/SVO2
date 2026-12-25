extends CanvasLayer

## HUD: счёт за попадания по мишеням и хит-маркер на прицеле.
## Слушает сигнал target_hit(points) у игрока.

@export var player_path: NodePath = ^"../Player"

@onready var _score_label: Label = $ScoreLabel
@onready var _crosshair: Control = $Crosshair

var _score: int = 0


func _ready() -> void:
	var player := get_node_or_null(player_path)
	if player != null and player.has_signal("target_hit"):
		player.target_hit.connect(_on_target_hit)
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


func _format_score() -> String:
	return "СЧЁТ  %04d" % _score
