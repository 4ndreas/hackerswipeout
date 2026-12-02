extends Node
## Zentraler Spielzustand (Autoload "Game").
## Alle Systeme schreiben hier hinein, HUD und Ton lesen von hier.
## Punktwerte und Spielregeln stehen in rules.gd.

signal run_started
signal run_ended(reason: String)                 ## "finished" oder "game_over"
signal score_changed(score: int)
signal points_awarded(points: int, world_pos: Vector3)
signal shield_changed(shield: float)
signal lives_changed(lives: int)
signal rockets_changed(rockets: int)
signal balls_changed(balls: int)
signal player_damaged(amount: float, source: String)
signal player_destroyed(reason: String)
signal player_respawned
signal message(text: String, kind: String, duration: float)  ## kind: "task", "good", "warn", "info"
signal task_changed
signal lock_changed(target: Node3D)
signal screen_flash(color: Color, strength: float)

enum State { TITLE, PLAYING, RESPAWN, ENDED }

var state: State = State.TITLE
var player_name := "DADE"
var score := 0
var lives := Rules.START_LIVES
var shield := Rules.MAX_SHIELD
var rockets := Rules.START_ROCKETS
## Special: Bälle, mit denen sich ein gesperrtes Tor aufschießen lässt
var balls := Rules.BALLS_PER_GAME
## Entwicklerschalter: kein Schaden
var god_mode := false
var invulnerable := 0.0                ## Restzeit Unverwundbarkeit in Sekunden

# Flugdaten, vom Schiff jeden Frame gesetzt (nur lesen)
var speed := 0.0
var speed_min := Rules.SPEED_MIN
var speed_base := Rules.SPEED_BASE
var speed_max := Rules.SPEED_MAX
## Boost-Vorrat 0 bis Rules.BOOST_MAX
var boost := Rules.BOOST_MAX
var boosting := false
var braking := false
var track_s := 0.0
var track_length := 1.0
var height := 0.0
var height_max := 6.0
var lateral := 0.0
var half_width := 9.0
var camera: Camera3D = null
var ship: Node3D = null

# Zielhilfe
var lock_target: Node3D = null
## Anzahl feindlicher Geschosse, die gerade auf den Spieler zufliegen
var incoming := 0

# Aufgabe
var task_active := false
var task_title := ""
var task_total := 0
var task_remaining := 0
var task_distance := 0.0               ## Meter bis zum Tor der Aufgabe
var task_length := 0.0                 ## Gesamtlänge der Aufgabe in Metern
var task_damage_taken := false

# Statistik für das Levelende
var stat_shots := 0
var stat_hits := 0
var stat_kills := 0
var stat_tasks_done := 0
var stat_tasks_total := 0
var run_time := 0.0


func _process(delta: float) -> void:
	# die Uhr läuft auch während der Explosion nach einem Absturz weiter
	if state == State.PLAYING or state == State.RESPAWN:
		run_time += delta
	if state == State.PLAYING:
		if invulnerable > 0.0:
			invulnerable = maxf(0.0, invulnerable - delta)


func start_run(pilot: String) -> void:
	player_name = pilot.strip_edges().to_upper()
	if player_name.is_empty():
		player_name = "DADE"
	score = 0
	lives = Rules.START_LIVES
	shield = Rules.MAX_SHIELD
	rockets = Rules.START_ROCKETS
	balls = Rules.BALLS_PER_GAME
	boost = Rules.BOOST_MAX
	invulnerable = 0.0
	lock_target = null
	task_active = false
	task_title = ""
	stat_shots = 0
	stat_hits = 0
	stat_kills = 0
	stat_tasks_done = 0
	stat_tasks_total = 0
	run_time = 0.0
	state = State.PLAYING
	run_started.emit()
	score_changed.emit(score)
	lives_changed.emit(lives)
	shield_changed.emit(shield)
	rockets_changed.emit(rockets)
	balls_changed.emit(balls)
	task_changed.emit()


func add_score(points: int, world_pos: Vector3 = Vector3.INF) -> void:
	if points == 0:
		return
	score = maxi(0, score + points)
	score_changed.emit(score)
	if world_pos != Vector3.INF:
		points_awarded.emit(points, world_pos)


func flash(color: Color = Color.WHITE, strength: float = 1.0) -> void:
	screen_flash.emit(color, strength)


func say(text: String, kind: String = "info", duration: float = 2.5) -> void:
	message.emit(text, kind, duration)


## Schaden am Spieler. Gibt true zurück, wenn der Treffer gezählt hat.
func damage(amount: float, source: String = "") -> bool:
	if state != State.PLAYING or invulnerable > 0.0 or god_mode:
		return false
	shield = maxf(0.0, shield - amount)
	task_damage_taken = true
	if not Settings.persist:
		print("DEV damage ", amount, " ", source, " s=", snappedf(track_s, 1.0), " lat=", snappedf(lateral, 0.1), " h=", snappedf(height, 0.1))
	shield_changed.emit(shield)
	player_damaged.emit(amount, source)
	if shield <= 0.0:
		destroy_player(source)
	return true


func heal(amount: float) -> void:
	shield = minf(Rules.MAX_SHIELD, shield + amount)
	shield_changed.emit(shield)


## Schiff zerstört: Leben weg, danach Neustart am letzten Kontrollpunkt oder Spielende.
func destroy_player(reason: String = "") -> void:
	if state != State.PLAYING:
		return
	lives -= 1
	lives_changed.emit(lives)
	state = State.RESPAWN
	set_lock(null)
	player_destroyed.emit(reason)


## Wird von der Spielwelt nach der Explosion aufgerufen.
func respawn_done() -> void:
	shield = Rules.MAX_SHIELD
	invulnerable = 2.5
	state = State.PLAYING
	shield_changed.emit(shield)
	player_respawned.emit()


func use_rocket() -> bool:
	if rockets <= 0:
		return false
	rockets -= 1
	rockets_changed.emit(rockets)
	return true


func use_ball() -> bool:
	if balls <= 0:
		return false
	balls -= 1
	balls_changed.emit(balls)
	return true


func add_rockets(count: int) -> void:
	rockets = clampi(rockets + count, 0, Rules.MAX_ROCKETS)
	rockets_changed.emit(rockets)


func set_lock(target: Node3D) -> void:
	if target == lock_target:
		return
	lock_target = target
	lock_changed.emit(target)


func set_task(title: String, total: int) -> void:
	task_active = true
	task_title = title
	task_total = total
	task_remaining = total
	task_damage_taken = false
	task_changed.emit()


func set_task_remaining(remaining: int) -> void:
	task_remaining = remaining
	task_changed.emit()


func clear_task() -> void:
	task_active = false
	task_title = ""
	task_total = 0
	task_remaining = 0
	task_changed.emit()


## Level geschafft: Schlusspunkte aus Zeit und Schild gutschreiben, dann Spielende melden.
## Rückgabe: {"seconds", "time", "shield_percent", "shield"} oder leer, wenn das Spiel schon zu Ende ist.
func finish_level() -> Dictionary:
	if state == State.ENDED:
		return {}
	var seconds := run_time
	var time_bonus := Kit.hundreds(maxf(0.0, Rules.TIME_BONUS_ZERO - seconds) * Rules.PTS_TIME_PER_SECOND)
	var lives_factor := clampf(float(lives) / float(Rules.START_LIVES), 0.0, 1.0)
	var shield_bonus := Kit.hundreds(round(shield) * Rules.PTS_SHIELD_BONUS * lives_factor)
	var bonus := {
		"seconds": seconds,
		"time": time_bonus,
		"shield_percent": int(round(shield)),
		"shield": shield_bonus,
	}
	add_score(time_bonus + shield_bonus)
	end_run("finished")
	return bonus


func end_run(reason: String) -> void:
	if state == State.ENDED:
		return
	state = State.ENDED
	set_lock(null)
	clear_task()
	run_ended.emit(reason)


func back_to_title() -> void:
	state = State.TITLE


## 83.46 -> "1:23.4"
static func format_time(seconds: float) -> String:
	var tenths := int(floor(maxf(0.0, seconds) * 10.0))
	@warning_ignore("integer_division")
	return "%d:%02d.%d" % [tenths / 600, (tenths / 10) % 60, tenths % 10]


## 1013700 -> "1,013,700" (Schreibweise der Highscore-Tafel im Film)
static func format_score(value: int) -> String:
	var digits := str(absi(value))
	var out := ""
	var count := 0
	for i in range(digits.length() - 1, -1, -1):
		out = digits[i] + out
		count += 1
		if count % 3 == 0 and i > 0:
			out = "," + out
	return ("-" if value < 0 else "") + out
