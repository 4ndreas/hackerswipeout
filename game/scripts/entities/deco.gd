@tool
class_name Deco
extends TrackEntity
## Kulisse ohne Spielfunktion: Werbetafel, Säule, Kuppel. Lädt ein Modell aus assets/models.

@export var model_name := "": set = _set_model_name
@export var model_scale := 1.0: set = _set_model_scale


func _set_model_name(v: String) -> void:
	model_name = v
	if is_inside_tree():
		_build_visual()

func _set_model_scale(v: float) -> void:
	model_scale = v
	if is_inside_tree():
		_build_visual()


func _build_visual() -> void:
	_clear_visual()
	if model_name.is_empty():
		return
	var m := Kit.model(model_name)
	if m == null:
		m = Kit.box(Vector3(4, 8, 4), Color(0.2, 0.1, 0.2), Vector3(0, 4, 0))
	m.scale = Vector3.ONE * model_scale
	_add_visual(m)
