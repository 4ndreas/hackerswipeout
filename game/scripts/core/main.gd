extends Control
## Einstiegspunkt. Baut die Low-Res-Bildfläche auf und schaltet zwischen Titel, Spiel und Highscore um.
##
## Bildaufbau: Alles (3D, HUD, Highscore) wird in einen SubViewport mit niedriger Auflösung gezeichnet
## und grob vergrößert. Die Bildhöhe ist umschaltbar (F6: 360, 480, 540, 720), Standard 540.
## Das HUD-Layout bleibt dabei immer 640 x 360. Der zuschaltbare Röhrenfilter liegt als Shader auf dem Bild.
##
## Entwicklerschalter (hinter "--" auf der Kommandozeile):
##   --autoplay        startet sofort, Autopilot fliegt und schießt
##   --shots=ORDNER    speichert alle 2 Sekunden ein Bild dorthin
##   --quit-after=SEK  beendet nach so vielen Sekunden
##   --start-s=METER   setzt das Schiff an diese Streckenposition
##   --god             kein Schaden
##   --nofire          Autopilot schießt nicht (Aufgaben schlagen fehl)
##   --ball            Autopilot schießt gesperrte Tore mit dem Ball auf, --ball=miss verschießt ihn
##   --res=HÖHE        interne Bildhöhe für diesen Lauf (360, 480, 540, 720)
##   --time-scale=X    Zeitraffer
##   --crt, --grid     Bildschirmfilter an
##   --stage=highscore springt direkt in die Highscore-Szene (mit --score=ZAHL)

## Logische Größe für alles Zweidimensionale (HUD, Titel)
const LAYOUT_SIZE := Vector2i(640, 360)
const HUD_SCENE := "res://scenes/hud.tscn"
const HIGHSCORE_SCENE := "res://scenes/highscore.tscn"

var _screen: TextureRect
var _viewport: SubViewport
var _crt: ShaderMaterial
var _stage: Node = null
var _stage_name := ""
var _world: World = null
var _pause_label: Label

var _dev_autoplay := false
var _dev_shot_dir := ""
var _dev_quit_after := -1.0
var _dev_shot_interval := 2.0
var _dev_time := 0.0
var _dev_next_shot := 0.5
var _dev_shot_index := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var bg := ColorRect.new()
	bg.color = Color.BLACK
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	# Das Spiel zeichnet in einen SubViewport, ein TextureRect zeigt ihn bildschirmfüllend und ungefiltert.
	_viewport = SubViewport.new()
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_viewport.audio_listener_enable_3d = false
	_viewport.msaa_3d = Viewport.MSAA_DISABLED
	_viewport.process_mode = Node.PROCESS_MODE_PAUSABLE
	# HUD, Titel und Highscore rechnen immer in 640 x 360 und werden auf die Bildgröße gestreckt
	_viewport.size_2d_override = LAYOUT_SIZE
	_viewport.size_2d_override_stretch = true
	add_child(_viewport)

	_screen = TextureRect.new()
	_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_screen.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_screen.stretch_mode = TextureRect.STRETCH_SCALE
	_screen.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_screen.texture = _viewport.get_texture()
	_crt = ShaderMaterial.new()
	_crt.shader = load("res://shaders/crt.gdshader")
	_screen.material = _crt
	add_child(_screen)

	_pause_label = Label.new()
	_pause_label.text = "PAUSE"
	_pause_label.add_theme_font_override("font", load("res://assets/fonts/anton.ttf"))
	_pause_label.add_theme_font_size_override("font_size", 96)
	_pause_label.add_theme_color_override("font_color", Color(0.3, 1.0, 0.4))
	_pause_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_pause_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_pause_label.grow_vertical = Control.GROW_DIRECTION_BOTH
	_pause_label.visible = false
	add_child(_pause_label)

	Settings.changed.connect(_apply_settings)
	_apply_settings()
	_parse_dev_args()

	var stage_arg := _arg("--stage")
	if stage_arg == "highscore":
		Game.player_name = Settings.last_name
		Game.score = int(_arg("--score", "1013700"))
		_show_highscore()
	elif _dev_autoplay:
		_start_game(Settings.last_name)
	else:
		_show_title()


func _apply_settings() -> void:
	var h := Settings.render_height
	var res := Vector2i(int(round(h * 16.0 / 9.0 / 2.0)) * 2, h)
	if _viewport.size != res:
		_viewport.size = res
	_crt.set_shader_parameter("crt_strength", 1.0 if Settings.crt_filter else 0.0)
	_crt.set_shader_parameter("grid_strength", 1.0 if Settings.wall_grid else 0.0)
	RenderingServer.global_shader_parameter_set("retro_snap", 1.0 if Settings.retro_3d else 0.0)
	RenderingServer.global_shader_parameter_set("retro_affine", 0.0)


# --- Bühnenwechsel ------------------------------------------------------

func _clear_stage() -> void:
	get_tree().paused = false
	_pause_label.visible = false
	Audio.stop_all_loops()
	if _stage != null:
		_viewport.remove_child(_stage)
		_stage.queue_free()
	_stage = null
	_world = null


func _show_title() -> void:
	_clear_stage()
	_stage_name = "title"
	Game.back_to_title()
	_stage = Node.new()
	_stage.name = "TitleStage"
	_world = World.new()
	_world.attract = true
	_stage.add_child(_world)
	var layer := CanvasLayer.new()
	_stage.add_child(layer)
	var title := Title.new()
	title.start_requested.connect(_start_game)
	layer.add_child(title)
	_viewport.add_child(_stage)
	Audio.music("music_title")


func _start_game(pilot: String) -> void:
	_clear_stage()
	_stage_name = "play"
	Settings.last_name = Scores.clean_name(pilot)
	Settings.save_settings()
	_stage = Node.new()
	_stage.name = "PlayStage"
	_world = World.new()
	_stage.add_child(_world)
	var layer := CanvasLayer.new()
	_stage.add_child(layer)
	if ResourceLoader.exists(HUD_SCENE):
		layer.add_child((load(HUD_SCENE) as PackedScene).instantiate())
	else:
		layer.add_child(DebugHud.new())
	_viewport.add_child(_stage)
	_world.run_over.connect(_on_run_over)
	Game.start_run(Settings.last_name)
	if _dev_autoplay:
		_world.ship.autopilot = true
		_world.ship.autopilot_fire = _arg("--nofire") == ""
		_world.ship.autopilot_ball = _arg("--ball")
		if _world.ship.autopilot_ball == "1":
			_world.ship.autopilot_ball = "hit"
	Audio.music("music_game")


func _on_run_over(_reason: String) -> void:
	_show_highscore()


func _show_highscore() -> void:
	var pilot := Game.player_name
	var score := Game.score
	var before: Array = Scores.entries.duplicate(true)
	var rank := Scores.submit(pilot, score)
	_clear_stage()
	_stage_name = "highscore"
	if not ResourceLoader.exists(HIGHSCORE_SCENE):
		_show_title()
		return
	_stage = (load(HIGHSCORE_SCENE) as PackedScene).instantiate()
	_viewport.add_child(_stage)
	_stage.connect("finished", _show_title)
	_stage.call("present", before, pilot, score, rank)
	Audio.music("music_highscore")


## Tastatur und Gamepad an die Spielfläche weiterreichen (dort sitzen Titel und Highscore).
func _input(event: InputEvent) -> void:
	if event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion:
		_viewport.push_input(event)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause") and _stage_name == "play" and Game.state == Game.State.PLAYING:
		get_tree().paused = not get_tree().paused
		_pause_label.visible = get_tree().paused


# --- Entwicklerschalter -------------------------------------------------

func _arg(key: String, fallback: String = "") -> String:
	for a in OS.get_cmdline_user_args():
		if a == key:
			return "1"
		if a.begins_with(key + "="):
			return a.substr(key.length() + 1)
	return fallback


func _parse_dev_args() -> void:
	if not OS.get_cmdline_user_args().is_empty():
		Settings.persist = false
	_dev_autoplay = _arg("--autoplay") != ""
	Game.god_mode = _arg("--god") != ""
	if _arg("--time-scale") != "":
		Engine.time_scale = float(_arg("--time-scale"))
	_dev_shot_dir = _arg("--shots")
	_dev_quit_after = float(_arg("--quit-after", "-1"))
	_dev_shot_interval = float(_arg("--shot-interval", "2"))
	if _arg("--res") != "":
		Settings.render_height = int(_arg("--res"))
		_apply_settings()
	if _arg("--crt") != "":
		Settings.crt_filter = true
		Settings.wall_grid = _arg("--grid") != ""
		_apply_settings()
	var start_s := _arg("--start-s")
	if start_s != "":
		set_meta("dev_start_s", float(start_s))
	if _dev_shot_dir != "":
		DirAccess.make_dir_recursive_absolute(_dev_shot_dir)


func _process(delta: float) -> void:
	if has_meta("dev_start_s") and _world != null and _stage_name == "play":
		_world.ship.place(float(get_meta("dev_start_s")))
		_world.checkpoint_s = _world.ship.s
		remove_meta("dev_start_s")
	if _dev_shot_dir == "" and _dev_quit_after < 0.0:
		return
	_dev_time += delta
	if _dev_shot_dir != "" and _dev_time >= _dev_next_shot:
		_dev_next_shot += _dev_shot_interval
		_save_shot()
	if _dev_quit_after > 0.0 and _dev_time >= _dev_quit_after:
		print("DEV time=", snappedf(Game.run_time, 0.1), " shield=", Game.shield, " boost=", snappedf(Game.boost, 1.0))
		print("DEV score=", Game.score, " lives=", Game.lives, " s=", snappedf(Game.track_s, 1.0), " state=", Game.state,
			" kills=", Game.stat_kills, " tasks=", Game.stat_tasks_done, "/", Game.stat_tasks_total, " stage=", _stage_name)
		get_tree().quit()


func _save_shot() -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := "%s/shot_%03d_s%05d.png" % [_dev_shot_dir, _dev_shot_index, int(Game.track_s)]
	img.save_png(path)
	_dev_shot_index += 1
