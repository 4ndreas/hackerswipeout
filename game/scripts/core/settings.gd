extends Node
## Einstellungen, die zur Laufzeit umschaltbar sind und in user://settings.cfg landen.

signal changed

const PATH := "user://settings.cfg"

## Röhrenmonitor-Filter über dem ganzen Bild (F2).
var crt_filter := false
## Stege einer 3 x 3 Videowand einblenden (F3). Aus, wenn eine echte Wand benutzt wird.
var wall_grid := false
## Steuerknüppel-Logik: zurückziehen heißt Nase hoch (F4).
var invert_y := false
## 90er-Look in 3D: Vertex-Snapping und affine Texturen (F5).
var retro_3d := true
## Interne Bildhöhe in Pixeln (F6 schaltet durch). 360 ist die grobe Urfassung, 540 der Standard.
var render_height := 540
const RENDER_HEIGHTS := [360, 480, 540, 720]
var master_volume := 0.8
var music_volume := 0.6
var last_name := "DADE"
## Bei Testläufen mit Entwicklerschaltern wird nichts gespeichert.
var persist := true


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	load_settings()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_crt"):
		crt_filter = not crt_filter
		_commit()
	elif event.is_action_pressed("toggle_wall_grid"):
		wall_grid = not wall_grid
		_commit()
	elif event.is_action_pressed("toggle_invert_y"):
		invert_y = not invert_y
		_commit()
	elif event.is_action_pressed("toggle_retro"):
		retro_3d = not retro_3d
		_commit()
	elif event.is_action_pressed("cycle_resolution"):
		var i := RENDER_HEIGHTS.find(render_height)
		render_height = RENDER_HEIGHTS[(i + 1) % RENDER_HEIGHTS.size()]
		_commit()
	elif event.is_action_pressed("toggle_fullscreen"):
		var win := get_window()
		if win.mode == Window.MODE_FULLSCREEN:
			win.mode = Window.MODE_WINDOWED
		else:
			win.mode = Window.MODE_FULLSCREEN


func _commit() -> void:
	save_settings()
	changed.emit()


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	crt_filter = cfg.get_value("video", "crt_filter", crt_filter)
	wall_grid = cfg.get_value("video", "wall_grid", wall_grid)
	retro_3d = cfg.get_value("video", "retro_3d", retro_3d)
	render_height = int(cfg.get_value("video", "render_height", render_height))
	if not RENDER_HEIGHTS.has(render_height):
		render_height = 540
	invert_y = cfg.get_value("input", "invert_y", invert_y)
	master_volume = cfg.get_value("audio", "master_volume", master_volume)
	music_volume = cfg.get_value("audio", "music_volume", music_volume)
	last_name = cfg.get_value("player", "last_name", last_name)


func save_settings() -> void:
	if not persist:
		return
	var cfg := ConfigFile.new()
	cfg.set_value("video", "crt_filter", crt_filter)
	cfg.set_value("video", "wall_grid", wall_grid)
	cfg.set_value("video", "retro_3d", retro_3d)
	cfg.set_value("video", "render_height", render_height)
	cfg.set_value("input", "invert_y", invert_y)
	cfg.set_value("audio", "master_volume", master_volume)
	cfg.set_value("audio", "music_volume", music_volume)
	cfg.set_value("player", "last_name", last_name)
	cfg.save(PATH)
