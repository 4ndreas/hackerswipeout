@tool
class_name TargetPanel
extends TrackEntity
## Zieltafel mit Stern auf einem Turm aus zwei Pylonen (Film 0:30). Abschießen gibt Punkte.

@export var task_id := &""
@export var panel_height := 8.5
@export var hit_points := 2
@export var points := Rules.PTS_TARGET

var hit_radius := 2.7
var hittable := false
var alive := true
var _hp := 2
var _model: Node3D
var _panel: Node3D
var _flash := 0.0


func _build_visual() -> void:
	_clear_visual()
	_model = Kit.model("target_tower")
	if _model != null:
		_add_visual(_model)
		_panel = Kit.find_node(_model, "panel")
		if _panel != null:
			_panel.position.y = panel_height
		return
	_model = _add_visual(Node3D.new())
	var dark := Color(0.16, 0.08, 0.16)
	for side: float in [-1.0, 1.0]:
		_model.add_child(Kit.box(Vector3(0.9, panel_height + 3.5, 0.9), dark, Vector3(side * 7.5, (panel_height + 3.5) * 0.5 - 1.0, 0), Vector3(0, 0, side * 22.0)))
	_model.add_child(Kit.box(Vector3(9.0, 0.5, 0.6), dark, Vector3(0, panel_height + 2.6, 0)))
	_panel = Node3D.new()
	_panel.position = Vector3(0, panel_height, 0)
	_model.add_child(_panel)
	_panel.add_child(Kit.box(Vector3(4.6, 4.6, 0.4), Color(0.85, 0.08, 0.1), Vector3.ZERO, Vector3.ZERO, null, 0.6))
	_panel.add_child(Kit.box(Vector3(2.2, 2.2, 0.5), Color(1.0, 0.85, 0.2), Vector3(0, 0, 0.05), Vector3(0, 0, 45), null, 1.0))
	_panel.add_child(Kit.box(Vector3(2.2, 2.2, 0.5), Color(1.0, 0.85, 0.2), Vector3(0, 0, 0.06), Vector3.ZERO, null, 1.0))


func _setup() -> void:
	add_to_group("targetable")
	if task_id != &"":
		add_to_group("task_member")
	_hp = hit_points


func aim_point() -> Vector3:
	return global_transform * Vector3(0.0, panel_height, 0.0)


func take_hit(damage: int, _at: Vector3) -> void:
	if not alive:
		return
	_hp -= damage
	_flash = 1.0
	if _hp <= 0:
		alive = false
		hittable = false
		if _panel != null:
			_panel.visible = false
		Game.stat_kills += 1
		Game.add_score(points, aim_point())
		var world := _world()
		if world != null:
			world.call("explode", aim_point(), 9.0, Color(1.0, 0.75, 0.3))
		Audio.play("explosion", -1.0, randf_range(0.95, 1.1))
	else:
		Audio.play("hit", -4.0)


func reset_entity() -> void:
	super()
	alive = true
	_hp = hit_points
	if _panel != null:
		_panel.visible = true


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	var d := ahead()
	hittable = alive and d > -4.0 and d < 520.0
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta * 6.0)
		Kit.set_flash(_model, _flash)
	if alive and _panel != null and d < 700.0:
		_panel.rotation.z = sin(Time.get_ticks_msec() * 0.002 + track_s) * 0.08
