class_name Title
extends Control
## Titelbild: Schriftzug, Pilotenname eintippen, Start. Im Hintergrund fliegt der Autopilot.

signal start_requested(pilot: String)

const GREEN := Color(0.3, 1.0, 0.4)
const ORANGE := Color(1.0, 0.55, 0.15)

var _name := "DADE"
var _blink := 0.0
var _anton: Font
var _mono: Font
var _fresh := true
var _reset_note := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_anton = load("res://assets/fonts/anton.ttf")
	_mono = load("res://assets/fonts/share_tech_mono.ttf")
	_name = Settings.last_name


func _process(delta: float) -> void:
	_blink += delta
	_reset_note = maxf(0.0, _reset_note - delta)
	queue_redraw()
	if _blink > 0.4 and (Input.is_action_just_pressed("start") or _pad_fire()):
		_start()


func _pad_fire() -> bool:
	for pad in Input.get_connected_joypads():
		if Input.is_joy_button_pressed(pad, JOY_BUTTON_A) or Input.is_joy_button_pressed(pad, JOY_BUTTON_START):
			return true
	return false


func _start() -> void:
	Audio.play("ui_ok")
	start_requested.emit(_name)
	set_process(false)


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.keycode == KEY_F9:
		# Rangliste auf die Startwerte aus dem Film zurücksetzen
		Scores.reset_to_defaults()
		_reset_note = 2.5
		Audio.play("ui_ok")
	elif key.keycode == KEY_BACKSPACE:
		_name = _name.substr(0, maxi(0, _name.length() - 1))
		_fresh = false
		Audio.play("ui_move", -6.0)
	elif key.unicode > 0:
		var ch := char(key.unicode).to_upper()
		if (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9"):
			if _fresh:
				_name = ""
				_fresh = false
			if _name.length() < Scores.NAME_MAX_LENGTH:
				_name += ch
				Audio.play("ui_move", -6.0)


func _draw() -> void:
	var w := size.x
	var h := size.y
	draw_rect(Rect2(0, 0, w, h), Color(0, 0, 0, 0.45))
	draw_string(_anton, Vector2(0, h * 0.27), "HACKERS", HORIZONTAL_ALIGNMENT_CENTER, w, 72, ORANGE)
	draw_string(_anton, Vector2(0, h * 0.27 + 44), "WIPEOUT", HORIZONTAL_ALIGNMENT_CENTER, w, 40, Color(1.0, 0.9, 0.75))
	var cursor := "_" if fmod(_blink, 0.8) < 0.4 else " "
	draw_string(_mono, Vector2(0, h * 0.56), "PILOT: %s%s" % [_name, cursor], HORIZONTAL_ALIGNMENT_CENTER, w, 20, GREEN)
	if fmod(_blink, 1.2) < 0.8:
		draw_string(_mono, Vector2(0, h * 0.64), "PRESS ENTER TO START", HORIZONTAL_ALIGNMENT_CENTER, w, 16, GREEN)
	var y := h * 0.73
	for i in mini(3, Scores.entries.size()):
		var e: Dictionary = Scores.entries[i]
		draw_string(_mono, Vector2(0, y), "%d  %-6s %9s" % [i + 1, e.name, Game.format_score(int(e.score))], HORIZONTAL_ALIGNMENT_CENTER, w, 12, Color(1, 1, 1, 0.8))
		y += 14.0
	if _reset_note > 0.0:
		draw_string(_mono, Vector2(0, h * 0.86), "RANGLISTE ZURUECKGESETZT", HORIZONTAL_ALIGNMENT_CENTER, w, 12, ORANGE)
	draw_rect(Rect2(0, h - 42, w, 42), Color(0, 0, 0, 0.6))
	var legend := Color(1, 1, 1, 0.75)
	draw_string(_mono, Vector2(0, h - 30), "WASD / PFEILE: STEUERN   LEERTASTE: LASER   ALT: RAKETE   E: BALL   SHIFT: BOOST   STRG: BREMSE", HORIZONTAL_ALIGNMENT_CENTER, w, 9, legend)
	draw_string(_mono, Vector2(0, h - 18), "ESC: PAUSE   F2: ROEHRENFILTER   F3: WANDRASTER   F4: Y UMKEHREN   F5: RETRO-3D   F6: AUFLOESUNG", HORIZONTAL_ALIGNMENT_CENTER, w, 9, legend)
	draw_string(_mono, Vector2(0, h - 6), "F9: RANGLISTE ZURUECKSETZEN   F11: VOLLBILD", HORIZONTAL_ALIGNMENT_CENTER, w, 9, legend)
