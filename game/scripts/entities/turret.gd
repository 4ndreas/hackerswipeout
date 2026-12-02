@tool
class_name Turret
extends TrackEntity
## Stationärer Geschützturm. Dreht den Kopf zum Spieler und feuert sichtbare Geschosse mit Vorhalt.
## Ausweichen: nach dem Abschuss seitlich oder in der Höhe versetzen.

@export var task_id := &""
@export var hit_points := 4
@export var fire_interval := 1.5
@export var shot_speed := 100.0
@export var shot_damage := 20.0
@export var range_far := 400.0
@export var range_near := 50.0
@export var points := Rules.PTS_TURRET

## Das Modell wird vergrößert, damit das Geschütz aus dem Cockpit früh genug zu erkennen ist.
const MODEL_SCALE := 1.6

var hit_radius := 3.4
var hittable := false
var alive := true
var _hp := 4
var _model: Node3D
var _head: Node3D
var _timer := 0.0
var _flash := 0.0


func _build_visual() -> void:
	_clear_visual()
	_model = Kit.model("turret")
	if _model != null:
		_model.scale = Vector3.ONE * MODEL_SCALE
		_add_visual(_model)
		_head = Kit.find_node(_model, "head")
		return
	_model = _add_visual(Node3D.new())
	_model.add_child(Kit.box(Vector3(3.4, 1.2, 3.4), Color(0.2, 0.1, 0.2), Vector3(0, 0.6, 0)))
	_head = Node3D.new()
	_head.position = Vector3(0, 2.0, 0)
	_model.add_child(_head)
	_head.add_child(Kit.box(Vector3(2.2, 1.6, 2.2), Color(0.75, 0.25, 0.45)))
	_head.add_child(Kit.box(Vector3(0.5, 0.5, 3.2), Color(0.15, 0.08, 0.14), Vector3(0, 0.1, -2.2)))
	_head.add_child(Kit.box(Vector3(0.7, 0.3, 0.3), Color(1.0, 0.2, 0.1), Vector3(0, 0.9, -0.6), Vector3.ZERO, null, 1.5))


func _setup() -> void:
	add_to_group("targetable")
	if task_id != &"":
		add_to_group("task_member")
	_hp = hit_points
	_timer = fire_interval * randf_range(0.4, 1.0)


func aim_point() -> Vector3:
	return global_transform * Vector3(0.0, 1.9 * MODEL_SCALE, 0.0)


func take_hit(damage: int, _at: Vector3) -> void:
	if not alive:
		return
	_hp -= damage
	_flash = 1.0
	if _hp <= 0:
		alive = false
		hittable = false
		if _head != null:
			_head.visible = false
		Game.stat_kills += 1
		Game.add_score(points, aim_point())
		var world := _world()
		if world != null:
			world.call("explode", aim_point(), 11.0, Color(1.0, 0.6, 0.25))
		Audio.play("explosion", 0.0, randf_range(0.8, 0.95))
	else:
		Audio.play("hit", -4.0)


func reset_entity() -> void:
	super()
	alive = true
	_hp = hit_points
	_timer = fire_interval * 0.6
	if _head != null:
		_head.visible = true


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	var d := ahead()
	hittable = alive and d > -4.0 and d < 520.0
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta * 6.0)
		Kit.set_flash(_model, _flash)
	if ship_crossed() and alive and Game.state == Game.State.PLAYING:
		if absf(Game.lateral - lateral) < 3.6 and Game.height < 5.2:
			if Game.damage(30.0, "crash"):
				Game.flash(Color(1, 0.6, 0.3), 0.6)
				Audio.play("crash")
				var ship := Game.ship as Ship
				if ship != null:
					ship.add_shake(1.0)
					ship.speed *= 0.6
	if not alive or Game.state != Game.State.PLAYING or Game.ship == null:
		return
	if d > range_far + 150.0 or d < -10.0:
		return
	var ship := Game.ship as Ship
	if _head != null:
		var to := ship.global_position - _head.global_position
		if to.length_squared() > 1.0:
			var up := global_transform.basis.y
			if absf(to.normalized().dot(up)) < 0.98:
				_head.global_transform = Transform3D(Basis.looking_at(to.normalized(), up), _head.global_position)
	if d > range_far or d < range_near or Game.invulnerable > 1.0:
		return
	_timer -= delta
	if _timer <= 0.0:
		_timer = fire_interval
		_fire(ship)


func _fire(ship: Ship) -> void:
	var world := _world()
	if world == null or track == null:
		return
	var head_pos := _head.global_position if _head != null else aim_point()
	var muzzle := head_pos + (ship.global_position - head_pos).normalized() * 3.0
	# Vorhalt: wo ist das Schiff, wenn das Geschoss ankommt?
	var t := muzzle.distance_to(ship.global_position) / (shot_speed + ship.speed)
	var aim := ship.global_position
	for i in 2:
		aim = track.to_world(ship.s + ship.speed * t, ship.lateral, ship.height + 0.4)
		t = muzzle.distance_to(aim) / shot_speed
	world.call("fire_enemy", muzzle, (aim - muzzle).normalized() * shot_speed, shot_damage)
	Audio.play("enemy_shot", -5.0, randf_range(0.9, 1.05))
