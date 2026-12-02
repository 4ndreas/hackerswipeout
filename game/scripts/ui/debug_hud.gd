class_name DebugHud
extends Control
## Notbehelf, falls die HUD-Szene fehlt: Zahlen als Text, Fadenkreuz als Kreis.

var _font: Font
var _msg := ""
var _msg_time := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_font = load("res://assets/fonts/share_tech_mono.ttf")
	Game.message.connect(func(text: String, _kind: String, duration: float) -> void:
		_msg = text
		_msg_time = duration)


func _process(delta: float) -> void:
	_msg_time -= delta
	queue_redraw()


func _draw() -> void:
	var green := Color(0.3, 1.0, 0.4)
	var c := size * 0.5
	draw_arc(c, 14.0, 0.0, TAU, 24, green, 1.0)
	if Game.lock_target != null:
		draw_arc(c, 20.0, 0.0, TAU, 24, Color(1, 1, 0.3), 2.0)
	draw_string(_font, Vector2(12, 22), Game.player_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, green)
	draw_string(_font, Vector2(size.x * 0.5 - 30, 22), "ARM_%d" % Game.rockets, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, green)
	draw_string(_font, Vector2(size.x - 110, 22), "%07d" % Game.score, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, green)
	draw_string(_font, Vector2(12, size.y - 12), "SPD %3d  SHD %3d  LIVES %d" % [int(Game.speed), int(Game.shield), Game.lives], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, green)
	if Game.task_active:
		draw_string(_font, Vector2(12, 44), "%s  %d/%d  %dm" % [Game.task_title, Game.task_total - Game.task_remaining, Game.task_total, int(Game.task_distance)], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, green)
	if _msg_time > 0.0:
		draw_string(_font, Vector2(0, size.y * 0.3), _msg, HORIZONTAL_ALIGNMENT_CENTER, size.x, 20, Color(1, 1, 0.5))
