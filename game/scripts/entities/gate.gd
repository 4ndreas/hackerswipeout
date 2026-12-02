@tool
class_name Gate
extends TrackEntity
## Sechseckiges Tor (Film 0:05 und 0:35). Geschlossen sperrt ein Energiefeld die Bahn.
## Es öffnet sich, wenn die zugehörige Aufgabe erfüllt ist. Wer ins geschlossene Tor fliegt, verliert ein Leben.
## Schwachstelle: das runde Emblem oben in der Mitte. Trifft der Ball (Special) es, springt das Tor auf.

@export var task_id := &""

const FALLBACK_WEAK_POINT := Vector3(0.0, 14.4, 1.6)
const FALLBACK_WEAK_RADIUS := 2.0

var is_open := false
## true, wenn das Tor mit dem Ball aufgeschossen wurde. Bleibt dann auch nach einem Neustart offen.
var breached := false
## Tor einer Durchkomm-Aufgabe: öffnet von selbst, braucht keinen Ball.
var auto_opens := false
## Größe des ganzen Tors. Das Zieltor ist größer als die Aufgabentore.
var visual_scale := 1.0
var field_color := Color(1.0, 0.12, 0.15)
var _weak_local := FALLBACK_WEAK_POINT
var _weak_radius := FALLBACK_WEAK_RADIUS
var _pulse := 0.0
var _model: Node3D
var _field: MeshInstance3D
var _field_mat: ShaderMaterial
var _lamps: Array[MeshInstance3D] = []


func _build_visual() -> void:
	_clear_visual()
	_lamps.clear()
	var w := (track.half_width if track != null else 9.0) + 3.4
	# Alles hängt an einem Träger, damit Unterklassen das ganze Tor größer machen können
	var rig := _add_visual(Node3D.new())
	rig.scale = Vector3.ONE * visual_scale
	_model = Kit.model("gate")
	_weak_local = FALLBACK_WEAK_POINT * visual_scale
	_weak_radius = FALLBACK_WEAK_RADIUS * visual_scale
	if _model != null:
		rig.add_child(_model)
		var emblem := Kit.find_node(_model, "emblem") as MeshInstance3D
		if emblem != null and emblem.mesh != null:
			var box := emblem.mesh.get_aabb()
			_weak_local = global_transform.affine_inverse() * (emblem.global_transform * box.get_center())
			_weak_radius = maxf(box.size.x, box.size.y) * 0.5 * visual_scale
	else:
		_model = Node3D.new()
		rig.add_child(_model)
		var dark := Color(0.14, 0.07, 0.15)
		var pink := Color(0.85, 0.35, 0.55)
		for side: float in [-1.0, 1.0]:
			_model.add_child(Kit.box(Vector3(2.2, 9.0, 2.6), dark, Vector3(side * (w + 0.6), 3.5, 0)))
			_model.add_child(Kit.box(Vector3(2.0, 7.5, 2.4), pink, Vector3(side * (w - 2.2), 11.0, 0), Vector3(0, 0, side * 40.0)))
			_model.add_child(Kit.box(Vector3(2.0, 5.0, 2.4), pink, Vector3(side * (w - 1.2), -1.2, 0), Vector3(0, 0, side * -35.0)))
		_model.add_child(Kit.box(Vector3(w * 1.25, 2.0, 2.6), dark, Vector3(0, 14.0, 0)))
		_model.add_child(Kit.box(Vector3(4.0, 3.0, 2.8), pink, Vector3(0, 14.4, 0)))
	# Energiefeld und Signallampen kommen immer aus dem Code
	_field = MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(w * 2.0, 13.5)
	_field.mesh = quad
	_field.position = Vector3(0, 6.2, 0)
	_field_mat = Kit.glow_material(field_color, 0.9, 0.0, 14.0)
	_field.material_override = _field_mat
	rig.add_child(_field)
	for side: float in [-1.0, 1.0]:
		var lamp := Kit.box(Vector3(1.0, 1.0, 0.6), Color(1.0, 0.1, 0.1), Vector3(side * (w - 1.0), 8.5, 1.5), Vector3.ZERO, null, 2.0)
		rig.add_child(lamp)
		_lamps.append(lamp)
	_apply_state(true)


func _setup() -> void:
	add_to_group("gate")


## Mittelpunkt der Schwachstelle (Emblem) in Weltkoordinaten.
func weak_point() -> Vector3:
	return global_transform * _weak_local


func weak_radius() -> float:
	return _weak_radius


## Vom Ball getroffen: Tor springt auf, ohne dass die Aufgabe erfüllt ist.
func breach() -> void:
	if is_open:
		return
	breached = true
	is_open = true
	_apply_state(false)
	var world := _world()
	if world != null:
		world.call("explode", weak_point(), 18.0, Color(0.6, 1.0, 0.9))
		world.call("explode", global_transform * Vector3(0.0, 6.0, 0.0), 26.0, Color(1.0, 0.4, 0.3))
	Game.flash(Color(0.8, 1.0, 0.9), 0.8)
	Audio.play("explosion_big", -2.0, 1.25)
	Audio.play("gate_open")


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or _model == null:
		return
	# Emblem pulsiert, solange das Tor gesperrt ist: das ist das Ziel für den Ball
	var d := ahead()
	if d < -20.0 or d > 700.0:
		return
	_pulse += delta
	var glow := _model.get_meta("glow_mat") as ShaderMaterial if _model.has_meta("glow_mat") else null
	if glow != null:
		glow.set_shader_parameter("emission", 1.4 if is_open else 1.4 + 1.6 * (0.5 + 0.5 * sin(_pulse * 7.0)))


func open() -> void:
	if is_open:
		return
	is_open = true
	_apply_state(false)
	Audio.play("gate_open")


func close() -> void:
	is_open = false
	_apply_state(true)


func reset_entity() -> void:
	super()
	if not breached:
		close()


func _apply_state(instant: bool) -> void:
	if _field == null:
		return
	var color := Color(0.2, 1.0, 0.3) if is_open else Color(1.0, 0.1, 0.1)
	for lamp in _lamps:
		(lamp.material_override as ShaderMaterial).set_shader_parameter("tint", color)
	if is_open:
		if instant or not is_inside_tree():
			_field.visible = false
		else:
			var tw := create_tween()
			tw.tween_method(func(a: float) -> void: _field_mat.set_shader_parameter("alpha", a), 1.0, 0.0, 0.5)
			tw.tween_callback(func() -> void: _field.visible = false)
	else:
		_field.visible = true
		_field_mat.set_shader_parameter("alpha", 1.0)
