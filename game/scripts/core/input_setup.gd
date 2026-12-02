extends Node
## Legt alle Eingabe-Aktionen beim Start per Code an (Tastatur, Gamepad, Flightstick).
## Vorteil: project.godot bleibt lesbar. Wer Tasten ändern will, ändert die Tabelle unten.

const KEYS := {
	"steer_left": [KEY_A, KEY_LEFT],
	"steer_right": [KEY_D, KEY_RIGHT],
	"steer_up": [KEY_W, KEY_UP],
	"steer_down": [KEY_S, KEY_DOWN],
	"fire": [KEY_SPACE, KEY_J],
	"rocket": [KEY_ALT, KEY_K],
	"special": [KEY_E, KEY_M],
	"boost": [KEY_SHIFT, KEY_L],
	"brake": [KEY_CTRL, KEY_I],
	"start": [KEY_ENTER, KEY_KP_ENTER],
	"pause": [KEY_ESCAPE, KEY_P],
	"toggle_crt": [KEY_F2],
	"toggle_wall_grid": [KEY_F3],
	"toggle_invert_y": [KEY_F4],
	"toggle_retro": [KEY_F5],
	"cycle_resolution": [KEY_F6],
	"toggle_fullscreen": [KEY_F11],
}

const PAD_BUTTONS := {
	"fire": [JOY_BUTTON_A, JOY_BUTTON_RIGHT_SHOULDER],
	"rocket": [JOY_BUTTON_X, JOY_BUTTON_LEFT_SHOULDER],
	"boost": [JOY_BUTTON_B],
	"special": [JOY_BUTTON_Y],
	"start": [JOY_BUTTON_START],
	"pause": [JOY_BUTTON_BACK],
	"steer_left": [JOY_BUTTON_DPAD_LEFT],
	"steer_right": [JOY_BUTTON_DPAD_RIGHT],
	"steer_up": [JOY_BUTTON_DPAD_UP],
	"steer_down": [JOY_BUTTON_DPAD_DOWN],
}

# [Achse, Richtung]. Linker Stick steuert, Trigger sind Boost (rechts) und Bremse (links).
const PAD_AXES := {
	"steer_left": [[JOY_AXIS_LEFT_X, -1.0]],
	"steer_right": [[JOY_AXIS_LEFT_X, 1.0]],
	"steer_up": [[JOY_AXIS_LEFT_Y, -1.0]],
	"steer_down": [[JOY_AXIS_LEFT_Y, 1.0]],
	"boost": [[JOY_AXIS_TRIGGER_RIGHT, 1.0]],
	"brake": [[JOY_AXIS_TRIGGER_LEFT, 1.0]],
}


func _enter_tree() -> void:
	for action: String in KEYS:
		_ensure(action)
		for key: int in KEYS[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = key as Key
			InputMap.action_add_event(action, ev)
	for action: String in PAD_BUTTONS:
		_ensure(action)
		for button: int in PAD_BUTTONS[action]:
			var ev := InputEventJoypadButton.new()
			ev.button_index = button as JoyButton
			InputMap.action_add_event(action, ev)
	for action: String in PAD_AXES:
		_ensure(action)
		for pair: Array in PAD_AXES[action]:
			var ev := InputEventJoypadMotion.new()
			ev.axis = pair[0] as JoyAxis
			ev.axis_value = pair[1]
			InputMap.action_add_event(action, ev)


func _ensure(action: String) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.2)
