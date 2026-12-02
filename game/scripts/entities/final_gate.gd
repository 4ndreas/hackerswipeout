@tool
class_name FinalGate
extends Gate
## Zieltor am Ende des Levels (Film 0:35 bis 0:38: Tor mit Emblem im Fadenkreuz, dann die Explosion).
## Es muss abgeschossen werden. Ziel ist das Emblem oben in der Mitte, die Zielhilfe greift.
## Wer das Tor erreicht, bevor es zerstört ist, verliert ein Leben und fliegt den Anflug noch einmal.
## Der Ball zerstört es mit einem Treffer.

## Treffer mit dem Laser bis zur Zerstörung (eine Rakete zählt 8).
@export var hit_points := 24
## So viele Meter vor dem Tor beginnt die Aufgabe.
@export var approach := 800.0
@export var points := Rules.PTS_FINAL_GATE

var hit_radius := 2.6
var hittable := false
var alive := true
var destroyed := false
var _hp := 24
var _flash := 0.0


func _init() -> void:
	visual_scale = 1.3
	field_color = Color(1.0, 0.55, 0.1)


func _setup() -> void:
	super()
	add_to_group("targetable")
	_hp = hit_points
	hit_radius = weak_radius() + 0.4


func aim_point() -> Vector3:
	return weak_point()


func hp_fraction() -> float:
	return clampf(float(_hp) / float(maxi(1, hit_points)), 0.0, 1.0)


func take_hit(damage: int, _at: Vector3) -> void:
	if destroyed:
		return
	_hp -= damage
	_flash = 1.0
	if _hp <= 0:
		_destroy()
	else:
		Audio.play("hit", -3.0, 0.8)


## Der Ball zählt wie ein vernichtender Treffer.
func breach() -> void:
	take_hit(999, weak_point())


func _destroy() -> void:
	destroyed = true
	alive = false
	hittable = false
	is_open = true
	_apply_state(true)
	Game.stat_kills += 1
	Game.add_score(points, weak_point())
	Game.flash(Color.WHITE, 1.0)
	Audio.play("explosion_big", 0.0, 0.85)
	Audio.play("gate_open")
	var world := _world()
	if world == null:
		return
	# Kette von Explosionen über das ganze Tor, dann verschwindet es
	var spots := [Vector3(0, 15, 0), Vector3(-11, 9, 0), Vector3(11, 9, 0), Vector3(0, 6, 0), Vector3(-13, 1, 0), Vector3(13, 1, 0), Vector3(0, 12, 0)]
	var tw := create_tween()
	for i in spots.size():
		var at: Vector3 = global_transform * ((spots[i] as Vector3) * visual_scale)
		tw.tween_callback(func() -> void:
			world.call("explode", at, 20.0 + 4.0 * float(i % 3), Color(1.0, 0.75, 0.35))
			Audio.play("explosion", -2.0, randf_range(0.8, 1.2)))
		tw.tween_interval(0.09)
	tw.tween_callback(func() -> void:
		if _model != null:
			_model.visible = false
		for lamp in _lamps:
			lamp.visible = false)


func reset_entity() -> void:
	_prev_ahead = INF
	if destroyed:
		return
	_hp = hit_points
	close()


func _process(delta: float) -> void:
	super(delta)
	if Engine.is_editor_hint():
		return
	var d := ahead()
	hittable = alive and d > -4.0 and d < 520.0
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta * 6.0)
		Kit.set_flash(_model, _flash)
