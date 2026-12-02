class_name Weapons
extends Node
## Bordwaffen und Zielhilfe. Das Fadenkreuz sitzt fest in der Bildmitte.
## Liegt ein Ziel nah genug am Fadenkreuz, wird es aufgeschaltet und die Schüsse fliegen dorthin.

const FIRE_INTERVAL := 0.11
const ROCKET_INTERVAL := 0.55
const LOCK_RANGE := 420.0
const LOCK_ANGLE := deg_to_rad(5.0)
const BALL_INTERVAL := 0.5
const MUZZLES := [Vector3(-1.6, -0.7, -6.0), Vector3(1.6, -0.7, -6.0)]

var ship: Ship
var projectiles: Projectiles

var _fire_timer := 0.0
var _rocket_timer := 0.0
var _muzzle := 0
var _ball_timer := 0.0


func _process(delta: float) -> void:
	if ship == null or projectiles == null:
		return
	_fire_timer = maxf(0.0, _fire_timer - delta)
	_rocket_timer = maxf(0.0, _rocket_timer - delta)
	_ball_timer = maxf(0.0, _ball_timer - delta)
	if not ship.alive or Game.state != Game.State.PLAYING:
		Game.set_lock(null)
		return
	_update_lock()
	var want_fire := false
	var want_rocket := false
	var want_ball := false
	if ship.autopilot:
		want_fire = ship.autopilot_fire and Game.lock_target != null
		want_ball = _autopilot_wants_ball()
	elif ship.controls_enabled:
		want_fire = Input.is_action_pressed("fire")
		want_rocket = Input.is_action_just_pressed("rocket")
		want_ball = Input.is_action_just_pressed("special")
	if want_ball and _ball_timer <= 0.0:
		_ball_timer = BALL_INTERVAL
		_fire_ball()
	if want_fire and _fire_timer <= 0.0:
		_fire_timer = FIRE_INTERVAL
		_fire_bolt()
	if want_rocket and _rocket_timer <= 0.0:
		_rocket_timer = ROCKET_INTERVAL
		_fire_rocket()


func _update_lock() -> void:
	var origin := ship.camera.global_position
	var fwd := ship.forward()
	var best: Node3D = null
	var best_score := INF
	for t: Node in get_tree().get_nodes_in_group("targetable"):
		if not bool(t.get("hittable")):
			continue
		var to := (t.call("aim_point") as Vector3) - origin
		var dist := to.length()
		if dist > LOCK_RANGE or dist < 6.0:
			continue
		var cosang := to.dot(fwd) / dist
		if cosang <= 0.0:
			continue
		var ang := acos(clampf(cosang, -1.0, 1.0))
		var allowed := LOCK_ANGLE + atan(float(t.get("hit_radius")) / dist)
		if ang > allowed:
			continue
		var score := ang + dist * 0.00008
		if score < best_score:
			best_score = score
			best = t as Node3D
	if best != Game.lock_target:
		Game.set_lock(best)
		if best != null:
			Audio.play("lock", -8.0)


func _aim_direction(from: Vector3) -> Vector3:
	var target := Game.lock_target
	if target != null and is_instance_valid(target):
		return ((target.call("aim_point") as Vector3) - from).normalized()
	var far := ship.camera.global_position + ship.forward() * 420.0
	return (far - from).normalized()


func _fire_bolt() -> void:
	var from := ship.global_transform * (MUZZLES[_muzzle] as Vector3)
	_muzzle = (_muzzle + 1) % MUZZLES.size()
	projectiles.fire_bolt(from, _aim_direction(from))
	Game.add_score(-Rules.PTS_SHOT_COST)
	Game.stat_shots += 1
	Audio.play("laser", -7.0, randf_range(0.96, 1.05))


func _fire_rocket() -> void:
	if not Game.use_rocket():
		Audio.play("empty", -6.0)
		return
	var from := ship.global_transform * Vector3(0.0, -0.8, -1.5)
	projectiles.fire_rocket(from, _aim_direction(from), Game.lock_target, ship.speed)
	Game.add_score(-Rules.PTS_ROCKET_COST)
	Game.stat_shots += 1
	ship.add_shake(0.25)
	Audio.play("rocket", -3.0)


## Special. Der Ball startet genau auf der Linie des Fadenkreuzes, ohne Zielhilfe.
func _fire_ball() -> void:
	if not Game.use_ball():
		Audio.play("empty", -6.0)
		return
	var dir := ship.forward()
	var from := ship.camera.global_position + dir * 5.0
	projectiles.fire_ball(from, dir, ship.speed)
	ship.add_shake(0.5)
	Game.flash(Color(0.5, 1.0, 0.9), 0.3)
	Audio.play("rocket", 0.0, 0.6)
	Audio.play("lock", -2.0, 0.5)


## Nur für Testläufe: Autopilot feuert den Ball, wenn das Emblem des nächsten gesperrten Tors im Fadenkreuz liegt.
func _autopilot_wants_ball() -> bool:
	if ship.autopilot_ball == "" or Game.balls <= 0:
		return false
	if ship.autopilot_ball == "miss":
		return ship.s > 150.0
	var gate := ship.next_locked_gate(300.0)
	if gate == null:
		return false
	var to := gate.weak_point() - ship.camera.global_position
	var ang := acos(clampf(to.normalized().dot(ship.forward()), -1.0, 1.0))
	return ang < deg_to_rad(0.35)
