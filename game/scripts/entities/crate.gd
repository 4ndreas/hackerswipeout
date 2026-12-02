@tool
class_name Crate
extends TrackEntity
## Taumelnder Kasten über der Bahn (Film 0:10). Abschießen gibt Punkte, Rammen kostet Schild.

@export var points := Rules.PTS_CRATE
@export var spin := Vector3(0.7, 1.1, 0.4)

var hit_radius := 2.1
var hittable := false
var alive := true
var _model: Node3D


func _build_visual() -> void:
	_clear_visual()
	_model = Kit.model("crate")
	if _model != null:
		_add_visual(_model)
		return
	_model = _add_visual(Node3D.new())
	_model.add_child(Kit.box(Vector3(2.6, 2.6, 2.6), Color(0.2, 0.1, 0.2)))
	_model.add_child(Kit.box(Vector3(2.0, 2.0, 2.7), Color(0.9, 0.15, 0.2), Vector3.ZERO, Vector3.ZERO, null, 0.4))
	_model.add_child(Kit.box(Vector3(2.7, 0.5, 2.0), Color(0.95, 0.9, 0.8)))


func _setup() -> void:
	add_to_group("targetable")


func aim_point() -> Vector3:
	return global_position


func take_hit(_damage: int, _at: Vector3) -> void:
	if not alive:
		return
	_destroy(true)


func _destroy(by_player: bool) -> void:
	alive = false
	hittable = false
	if _model != null:
		_model.visible = false
	if by_player:
		Game.stat_kills += 1
		Game.add_score(points, global_position)
	var world := _world()
	if world != null:
		world.call("explode", global_position, 7.0, Color(1.0, 0.8, 0.5))
	Audio.play("explosion", -3.0, randf_range(1.1, 1.3))


func reset_entity() -> void:
	super()
	alive = true
	if _model != null:
		_model.visible = true


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	var d := ahead()
	hittable = alive and d > -4.0 and d < 520.0
	if alive and _model != null and d < 700.0 and d > -20.0:
		_model.rotation += spin * delta
	if ship_crossed() and alive and Game.state == Game.State.PLAYING:
		if absf(Game.lateral - lateral) < 2.4 and absf(Game.height - height) < 2.4:
			_destroy(false)
			if Game.damage(15.0, "crate"):
				Game.flash(Color(1, 0.7, 0.4), 0.4)
				var ship := Game.ship as Ship
				if ship != null:
					ship.add_shake(0.7)
