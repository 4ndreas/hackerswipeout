class_name World
extends Node3D
## Die Spielwelt: lädt ein Level, setzt Schiff und Himmel hinein und führt die Aufgaben.
##
## Regel für verfehlte Aufgaben (vorläufig, siehe docs/DESIGN.md): Das Tor bleibt zu.
## Wer hineinfliegt, verliert ein Leben und startet vor der Aufgabe neu. Die Ziele sind dann wieder da.

signal run_over(reason: String)

const START_S := 24.0
const RESPAWN_DELAY := 1.9
const GATE_WARN_DISTANCE := 260.0
const SURVIVE_OPEN_DISTANCE := 130.0
const ZONE_RUNUP := 70.0
const FINAL_STEPS := 6                ## Kästchen der Fortschrittsanzeige beim Zieltor

@export_file("*.tscn") var level_path := "res://levels/demo_level.tscn"
## Hintergrund für das Titelbild: Schiff fliegt per Autopilot, es wird nicht gespielt.
@export var attract := false

var level: Node3D
var track: Track
var ship: Ship
var projectiles: Projectiles
var weapons: Weapons
var zones: Array[TaskZone] = []
var current_zone: TaskZone = null
var checkpoint_s := START_S
var finish: FinishLine = null
var final_gate: FinalGate = null

var _respawn_timer := -1.0
var _end_timer := -1.0
var _end_reason := ""
var _gate_warned := false
var _finished := false
var _final_active := false
var _final_warned := false
var _summary: Array = []            ## Meldungen der Schlussabrechnung: [Zeitpunkt, Text]
var _summary_time := 0.0


func _ready() -> void:
	add_to_group("world")
	_build_environment()
	var scene: PackedScene = load(level_path)
	level = scene.instantiate() as Node3D
	add_child(level)
	track = _find_track(level)
	assert(track != null, "Level ohne Track")

	projectiles = Projectiles.new()
	projectiles.name = "Projectiles"
	add_child(projectiles)

	ship = Ship.new()
	ship.name = "Ship"
	ship.track = track
	add_child(ship)
	projectiles.ship = ship

	weapons = Weapons.new()
	weapons.name = "Weapons"
	weapons.ship = ship
	weapons.projectiles = projectiles
	ship.add_child(weapons)

	var cockpit := Kit.model("cockpit") if not attract else null
	if cockpit != null:
		cockpit.name = "Cockpit"
		ship.get_node("CameraRig").add_child(cockpit)
		for key: String in ["retro_mat", "glow_mat"]:
			(cockpit.get_meta(key) as ShaderMaterial).set_shader_parameter("fog_amount", 0.0)

	for node in get_tree().get_nodes_in_group("track_entity"):
		if node is TaskZone:
			zones.append(node as TaskZone)
		elif node is FinishLine:
			finish = node as FinishLine
		elif node is FinalGate:
			final_gate = node as FinalGate
	zones.sort_custom(func(a: TaskZone, b: TaskZone) -> bool: return a.track_s < b.track_s)
	for z in zones:
		z.collect()

	ship.place(START_S)
	if attract:
		ship.autopilot = true
		ship.autopilot_fire = false
	else:
		Game.player_destroyed.connect(_on_player_destroyed)
		Game.run_started.connect(func() -> void: Game.stat_tasks_total = zones.size())


func _find_track(node: Node) -> Track:
	if node is Track:
		return node as Track
	for c in node.get_children():
		var t := _find_track(c)
		if t != null:
			return t
	return null


func _build_environment() -> void:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.012
	noise.fractal_octaves = 4
	noise.seed = 1995
	var noise_tex := NoiseTexture2D.new()
	noise_tex.width = 256
	noise_tex.height = 256
	noise_tex.seamless = true
	noise_tex.noise = noise
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = load("res://shaders/sky.gdshader")
	sky_mat.set_shader_parameter("noise_tex", noise_tex)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var we := WorldEnvironment.new()
	we.name = "Environment"
	we.environment = env
	add_child(we)


# --- Durchreiche für Objekte im Level -----------------------------------

func explode(at: Vector3, size: float = 6.0, color: Color = Color(1.0, 0.8, 0.45)) -> void:
	projectiles.explode(at, size, color)
	if ship != null and at.distance_to(ship.global_position) < 90.0:
		ship.add_shake(0.25)
		if size >= 9.0:
			Game.flash(Color(1.0, 0.95, 0.8), 0.35)


func fire_enemy(origin: Vector3, velocity: Vector3, damage: float = 20.0) -> void:
	projectiles.fire_enemy(origin, velocity, damage)


# --- Ablauf -------------------------------------------------------------

func _process(delta: float) -> void:
	if attract:
		if ship.s >= track.length() - 60.0:
			ship.place(START_S)
		return
	if _respawn_timer >= 0.0:
		_respawn_timer -= delta
		if _respawn_timer < 0.0:
			_after_death()
	if _end_timer >= 0.0:
		_end_timer -= delta
		if _end_timer < 0.0:
			run_over.emit(_end_reason)
	if _finished:
		_update_summary(delta)
	if Game.state != Game.State.PLAYING:
		return
	_update_tasks()
	_update_final()
	_update_engine_sound()
	if _finished:
		return
	# Level ohne Zieltor: Ziellinie oder Streckenende
	if final_gate == null and ((finish != null and ship.s >= finish.track_s) or ship.s >= track.length() - 30.0):
		_finish()


func _update_engine_sound() -> void:
	var ratio := clampf(inverse_lerp(Game.speed_min, Game.speed_max, ship.speed), 0.0, 1.0)
	Audio.loop("engine", lerpf(-14.0, -8.0, ratio), lerpf(0.8, 1.45, ratio))


func _update_tasks() -> void:
	var s := ship.s
	if current_zone == null:
		for z in zones:
			if z.passed:
				continue
			if s >= z.gate_s() + 4.0:
				z.passed = true
			elif s >= z.track_s:
				_enter_zone(z)
				break
		return
	var z := current_zone
	var gate_s := z.gate_s()
	Game.task_distance = maxf(0.0, gate_s - s)
	if not z.completed:
		var remaining := z.alive_count()
		if z.kind == "destroy":
			if remaining != Game.task_remaining:
				Game.set_task_remaining(remaining)
			if remaining == 0:
				_complete_zone(z)
		elif z.kind == "survive":
			if Game.task_distance <= SURVIVE_OPEN_DISTANCE:
				_complete_zone(z)
	var gate_shut := z.gate == null or not z.gate.is_open
	if not z.completed and gate_shut and z.kind == "destroy" and not _gate_warned and Game.task_distance < GATE_WARN_DISTANCE:
		_gate_warned = true
		Game.say("GATE LOCKED  BALL READY" if Game.balls > 0 else "GATE LOCKED", "warn", 2.5)
		Audio.play("alarm")
	if s >= gate_s - 1.5:
		# offen ist das Tor, wenn die Aufgabe erfüllt ist oder der Ball es aufgeschossen hat
		if z.completed or (z.gate != null and z.gate.is_open):
			z.passed = true
			checkpoint_s = gate_s + 30.0
			current_zone = null
			Game.clear_task()
		else:
			Game.destroy_player("gate")


func _enter_zone(z: TaskZone) -> void:
	current_zone = z
	_gate_warned = false
	Game.task_length = maxf(1.0, z.gate_s() - z.track_s)
	Game.task_distance = maxf(0.0, z.gate_s() - ship.s)
	if z.completed:
		return
	Game.set_task(z.title, z.members.size() if z.kind == "destroy" else 0)
	Game.say(z.title, "task", 3.5)
	Audio.play("task_start")


func _complete_zone(z: TaskZone) -> void:
	z.completed = true
	if z.gate != null:
		z.gate.open()
	var zone_length := maxf(1.0, z.gate_s() - z.track_s)
	var bonus := Rules.PTS_TASK
	if z.kind == "destroy":
		bonus += Kit.hundreds(Rules.PTS_TASK_TIME_MAX * clampf(Game.task_distance / zone_length, 0.0, 1.0))
	if not Game.task_damage_taken:
		bonus += Rules.PTS_TASK_NO_DAMAGE
	Game.add_score(bonus)
	Game.stat_tasks_done += 1
	Game.add_rockets(Rules.TASK_REWARD_ROCKETS)
	Game.heal(Rules.TASK_REWARD_SHIELD)
	Game.boost = minf(Rules.BOOST_MAX, Game.boost + Rules.TASK_REWARD_BOOST)
	var text := "TASK COMPLETE  +%s" % Game.format_score(bonus)
	if not Game.task_damage_taken:
		text = "PERFECT  +%s" % Game.format_score(bonus)
	Game.say(text, "good", 3.0)
	Game.set_task_remaining(0)
	Audio.play("task_done")


func _on_player_destroyed(reason: String) -> void:
	ship.alive = false
	if not Settings.persist:
		print("DEV death reason=", reason, " s=", snappedf(ship.s, 1.0), " fps=", Engine.get_frames_per_second())
	projectiles.explode(ship.global_position + ship.forward() * 6.0, 16.0, Color(1.0, 0.85, 0.5), 12)
	Game.flash(Color.WHITE, 1.0)
	Audio.stop_loop("engine")
	Audio.play("explosion_big")
	if reason == "gate":
		Game.say("GATE LOCKED  TASK FAILED", "warn", 2.5)
	_respawn_timer = RESPAWN_DELAY


func _after_death() -> void:
	projectiles.clear_all()
	if Game.lives <= 0:
		Game.say("GAME OVER", "warn", 4.0)
		Audio.play("game_over")
		Game.end_run("game_over")
		_end_reason = "game_over"
		_end_timer = 2.6
		return
	var respawn_s := checkpoint_s
	if _final_active and final_gate != null:
		# Anflug aufs Zieltor wiederholen, das Tor ist wieder ganz
		final_gate.reset_entity()
		_final_active = false
	if current_zone != null:
		respawn_s = maxf(START_S, current_zone.track_s - ZONE_RUNUP)
		if not current_zone.completed:
			current_zone.reset_task()
		current_zone = null
	Game.clear_task()
	ship.place(respawn_s)
	Game.respawn_done()
	Audio.play("respawn")


## Zieltor: Aufgabe ansagen, Fortschritt melden, Zerstörung oder Aufprall auswerten.
func _update_final() -> void:
	if final_gate == null or _finished:
		return
	var d := final_gate.track_s - ship.s
	if not _final_active:
		if current_zone != null or d > final_gate.approach:
			return
		_final_active = true
		_final_warned = false
		checkpoint_s = maxf(checkpoint_s, final_gate.track_s - final_gate.approach - ZONE_RUNUP)
		Game.task_length = final_gate.approach
		Game.task_distance = maxf(0.0, d)
		Game.set_task("DESTROY THE GATE", FINAL_STEPS)
		Game.say("DESTROY THE GATE", "task", 3.5)
		Audio.play("task_start")
	Game.task_distance = maxf(0.0, d)
	var remaining := int(ceil(final_gate.hp_fraction() * FINAL_STEPS))
	if remaining != Game.task_remaining:
		Game.set_task_remaining(remaining)
	if final_gate.destroyed:
		_finish()
		return
	if not _final_warned and d < GATE_WARN_DISTANCE:
		_final_warned = true
		Game.say("GATE AHEAD  BALL READY" if Game.balls > 0 else "GATE AHEAD", "warn", 2.5)
		Audio.play("alarm")
	if d <= 1.5:
		Game.destroy_player("gate")


func _finish() -> void:
	_finished = true
	ship.controls_enabled = false
	ship.autopilot = true
	ship.autopilot_fire = false
	ship.autopilot_ball = ""
	Audio.play("level_done")
	var bonus := Game.finish_level()
	_summary.clear()
	_summary_time = 0.0
	if not bonus.is_empty():
		_summary.append([0.0, "LEVEL COMPLETE"])
		_summary.append([1.5, "TIME %s  +%s" % [Game.format_time(bonus.seconds), Game.format_score(bonus.time)]])
		_summary.append([3.2, "SHIELD %d%%  +%s" % [bonus.shield_percent, Game.format_score(bonus.shield)]])
	_end_reason = "finished"
	_end_timer = 5.2


func _update_summary(delta: float) -> void:
	_summary_time += delta
	while not _summary.is_empty() and _summary_time >= float(_summary[0][0]):
		Game.say(str(_summary[0][1]), "good", 1.9)
		_summary.pop_front()
