class_name Ship
extends Node3D
## Das Spielerschiff. Bewegt sich im Track-Raum: s läuft von selbst, der Spieler steuert
## Nase (Gieren/Nicken), daraus ergeben sich seitlicher Versatz und Höhe. Die Cockpit-Kamera hängt am Schiff.

const MAX_YAW := deg_to_rad(24.0)
const MAX_PITCH := deg_to_rad(13.0)
const TURN_RESPONSE := 6.0          ## wie schnell die Nase dem Knüppel folgt (1/s)
const VERTICAL_GAIN := 0.85
const DRIFT_TIME := 0.16            ## Fliehkraft in Kurven: seitliche Abdrift = Krümmung * v² * DRIFT_TIME
const ACCEL := 48.0
const BRAKE_DECEL := 60.0
const HEIGHT_MIN := 1.1
const HEIGHT_MAX := 6.0
const HEIGHT_START := 2.4
const WALL_MARGIN := 1.5
const LOOKAHEAD := 10.0
const FOV_MIN := 74.0
const FOV_MAX := 94.0

var track: Track
var s := 0.0
var lateral := 0.0
var height := HEIGHT_START
var yaw := 0.0                      ## positiv = Nase nach rechts
var pitch := 0.0                    ## positiv = Nase nach oben
var speed := 0.0
var alive := true
var controls_enabled := true
## Entwicklungs-Autopilot: hält die Bahnmitte und feuert. Für Testläufe und den Vorspann.
var autopilot := false
var autopilot_fire := true
## Entwicklerschalter: Autopilot schießt gesperrte Tore mit dem Ball auf ("hit") oder verschießt ihn ("miss").
var autopilot_ball := ""
var prev_position := Vector3.ZERO
var velocity := Vector3.ZERO

var camera: Camera3D
var _camera_rig: Node3D
var _shake := 0.0
var _wall_cooldown := 0.0
var _time := 0.0
var _roll := 0.0
var _boost_on := false


func _ready() -> void:
	_camera_rig = Node3D.new()
	_camera_rig.name = "CameraRig"
	_camera_rig.position = Vector3(0.0, 0.55, 0.0)
	add_child(_camera_rig)
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.near = 0.08
	camera.far = 2600.0
	camera.fov = FOV_MIN
	camera.current = true
	_camera_rig.add_child(camera)
	Game.camera = camera
	Game.ship = self


func place(new_s: float, new_lateral: float = 0.0, new_height: float = HEIGHT_START) -> void:
	s = new_s
	lateral = new_lateral
	height = new_height
	yaw = 0.0
	pitch = 0.0
	speed = Game.speed_min
	alive = true
	_shake = 0.0
	_update_transform()
	prev_position = global_position
	velocity = Vector3.ZERO


func add_shake(amount: float) -> void:
	_shake = minf(1.5, _shake + amount)


func steer_input() -> Vector2:
	if not alive:
		return Vector2.ZERO
	if autopilot:
		return _autopilot_input()
	if not controls_enabled:
		return Vector2.ZERO
	var v := Input.get_vector("steer_left", "steer_right", "steer_down", "steer_up")
	if Settings.invert_y:
		v.y = -v.y
	return v


func _process(delta: float) -> void:
	if track == null:
		return
	_time += delta
	prev_position = global_position
	if alive:
		_fly(delta)
	_update_transform()
	if delta > 0.0:
		velocity = (global_position - prev_position) / delta
	_publish()


func _fly(delta: float) -> void:
	var inp := steer_input()
	var k := 1.0 - exp(-TURN_RESPONSE * delta)
	yaw = lerpf(yaw, inp.x * MAX_YAW, k)
	pitch = lerpf(pitch, inp.y * MAX_PITCH, k)

	# Tempo: fliegt von selbst, Boost und Bremse verschieben den Sollwert
	var boosting := false
	var braking := false
	if controls_enabled and not autopilot:
		boosting = Input.is_action_pressed("boost")
		braking = Input.is_action_pressed("brake")
	# Boost verbraucht den Vorrat. Nachgeladen wird nur, solange die Taste losgelassen ist.
	var boost_held := boosting and not braking
	if boost_held and not _boost_on and Game.boost >= Rules.BOOST_MIN_START:
		_boost_on = true
		Audio.play("respawn", -6.0, 1.5)
	if _boost_on:
		Game.boost = maxf(0.0, Game.boost - Rules.BOOST_DRAIN * delta)
		if not boost_held or Game.boost <= 0.0:
			_boost_on = false
	elif not boost_held:
		Game.boost = minf(Rules.BOOST_MAX, Game.boost + Rules.BOOST_REGEN * delta)
	boosting = _boost_on
	var target := Game.speed_base
	if boosting:
		target = Game.speed_max
	elif braking:
		target = Game.speed_min
	var rate := BRAKE_DECEL if speed > target else ACCEL
	speed = move_toward(speed, target, rate * delta)
	Game.boosting = boosting
	Game.braking = braking

	# seitlich: Nase plus Fliehkraft in Kurven
	var curv := track.curvature_at(s)
	var drift := -curv * speed * speed * DRIFT_TIME
	lateral += (speed * sin(yaw) + drift) * delta
	height += speed * sin(pitch) * VERTICAL_GAIN * delta

	var ceiling := HEIGHT_MAX
	if track.in_tunnel(s) or track.in_tunnel(s + 30.0):
		ceiling = minf(HEIGHT_MAX, track.tunnel_height * 0.62 - 1.2)
	if height < HEIGHT_MIN:
		height = HEIGHT_MIN
		pitch = maxf(pitch, 0.0)
	elif height > ceiling:
		# Nur die Höhe wird gehalten. Die Nase darf weiter nach oben zeigen, sonst kann man hohe Ziele nicht anvisieren.
		height = move_toward(height, ceiling, 12.0 * delta)

	# Banden
	_wall_cooldown = maxf(0.0, _wall_cooldown - delta)
	var limit := track.half_width - WALL_MARGIN
	if absf(lateral) > limit:
		var side := signf(lateral)
		lateral = side * limit
		yaw = -side * MAX_YAW * 0.45
		if _wall_cooldown <= 0.0:
			_wall_cooldown = 0.35
			speed = maxf(Game.speed_min * 0.8, speed * 0.86)
			add_shake(0.55)
			Game.damage(5.0, "wall")
			Audio.play("wall_hit", -3.0, randf_range(0.9, 1.1))

	s = minf(s + speed * cos(yaw) * delta, track.length() - 2.0)


func _update_transform() -> void:
	var f := track.frame_at(s)
	var ahead := track.frame_at(minf(s + LOOKAHEAD, track.length()))
	var basis := f.basis.orthonormalized().slerp(ahead.basis.orthonormalized(), 0.55)
	var bob := sin(_time * 2.3) * 0.05
	var origin := f * Vector3(lateral, height + bob, 0.0)
	_roll = lerpf(_roll, yaw * 0.9, 0.2)
	var local := Basis(Vector3.UP, -yaw) * Basis(Vector3.RIGHT, pitch) * Basis(Vector3.BACK, -_roll)
	global_transform = Transform3D(basis * local, origin)

	var delta := get_process_delta_time()
	_shake = maxf(0.0, _shake - delta * 1.8)
	var sh := _shake * _shake
	camera.position = Vector3(randf_range(-1, 1), randf_range(-1, 1), 0.0) * sh * 0.22
	camera.rotation = Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * sh * 0.03
	var ratio := inverse_lerp(Game.speed_min, Game.speed_max, speed)
	camera.fov = lerpf(camera.fov, lerpf(FOV_MIN, FOV_MAX, clampf(ratio, 0.0, 1.0)), 0.08)


func _publish() -> void:
	Game.speed = speed
	Game.track_s = s
	Game.track_length = track.length()
	Game.height = height
	Game.height_max = HEIGHT_MAX
	Game.lateral = lateral
	Game.half_width = track.half_width


## Blickrichtung des Schiffs in Weltkoordinaten.
func forward() -> Vector3:
	return -global_transform.basis.z


## Nächstes gesperrtes Tor voraus innerhalb von max_distance Metern, sonst null.
## Tore, die von selbst öffnen (Durchkomm-Aufgaben), zählen nicht.
func next_locked_gate(max_distance: float) -> Gate:
	var best: Gate = null
	var best_d := max_distance
	for node in get_tree().get_nodes_in_group("gate"):
		var gate := node as Gate
		if gate == null or gate.is_open or gate.auto_opens:
			continue
		var d := gate.track_s - s
		if d > 25.0 and d < best_d:
			best_d = d
			best = gate
	return best


func _autopilot_input() -> Vector2:
	var want_lateral := 0.0
	var want_height := HEIGHT_START
	if autopilot_ball == "hit" and Game.balls > 0:
		var gate := next_locked_gate(340.0)
		if gate != null:
			var to_gate: Vector3 = global_transform.affine_inverse() * gate.weak_point()
			if to_gate.z < -5.0:
				# Fehlwinkel auf die aktuelle Nasenstellung aufschlagen, dann steht das Fadenkreuz genau auf dem Emblem
				var err_yaw := atan2(to_gate.x, -to_gate.z)
				var err_pitch := atan2(to_gate.y - 0.55, -to_gate.z)
				return Vector2(clampf((yaw + err_yaw) / MAX_YAW, -1.0, 1.0), clampf((pitch + err_pitch) / MAX_PITCH, -1.0, 1.0))
	# nächste Barriere suchen und rechtzeitig ausweichen
	var barrier: Barrier = null
	var barrier_dist := 240.0
	for node in get_tree().get_nodes_in_group("barrier"):
		var d: float = (node as Barrier).track_s - s
		if d > -4.0 and d < barrier_dist:
			barrier_dist = d
			barrier = node as Barrier
	if barrier != null:
		match barrier.kind:
			Barrier.Kind.LEFT:
				want_lateral = 4.5
			Barrier.Kind.RIGHT:
				want_lateral = -4.5
			Barrier.Kind.CENTER:
				want_lateral = 6.2 if lateral >= 0.0 else -6.2
			Barrier.Kind.LOW:
				want_height = 5.2
			Barrier.Kind.HIGH:
				want_height = 1.8
	elif Game.incoming > 0:
		want_lateral = sin(_time * 2.2) * 5.0
		want_height = HEIGHT_START + sin(_time * 3.1) * 1.2
	# kein Hindernis voraus: nächstes lebendes Ziel direkt anvisieren, die Zielhilfe erledigt den Rest
	if barrier == null and autopilot_fire:
		var best: Node3D = null
		var best_d := 430.0
		for node in get_tree().get_nodes_in_group("targetable"):
			if not bool(node.get("hittable")):
				continue
			var d: float = float(node.get("track_s")) - s
			if d > 25.0 and d < best_d:
				best_d = d
				best = node as Node3D
		if best != null:
			var local: Vector3 = global_transform.affine_inverse() * (best.call("aim_point") as Vector3)
			if local.z < -5.0:
				var err_yaw := atan2(local.x, -local.z)
				var err_pitch := atan2(local.y - 0.55, -local.z)
				var aim_x := clampf((yaw + err_yaw) / MAX_YAW, -1.0, 1.0)
				# nicht in die Bande zielen: nahe am Rand hat Zurücklenken Vorrang
				if absf(lateral) > 4.5 and signf(aim_x) == signf(lateral):
					aim_x = clampf(-lateral * 0.25, -1.0, 1.0)
				return Vector2(aim_x, clampf((pitch + err_pitch) / MAX_PITCH, -1.0, 1.0))
	var x := clampf((want_lateral - lateral) * 0.25 - yaw * 2.0, -1.0, 1.0)
	var y := clampf((want_height - height) * 0.5 - pitch * 2.0, -1.0, 1.0)
	return Vector2(x, y)
