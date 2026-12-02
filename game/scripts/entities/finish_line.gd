@tool
class_name FinishLine
extends TrackEntity
## Ziellinie. Überfliegen beendet das Level.


func _build_visual() -> void:
	_clear_visual()
	var w := (track.half_width if track != null else 9.0) + 3.0
	var root := _add_visual(Node3D.new())
	var tex := Kit.texture("track_curb.png")
	for side: float in [-1.0, 1.0]:
		root.add_child(Kit.box(Vector3(1.6, 14.0, 1.6), Color(0.15, 0.08, 0.15), Vector3(side * w, 7.0, 0)))
	var beam := Kit.box(Vector3(w * 2.0 + 1.6, 2.4, 1.8), Color.WHITE, Vector3(0, 13.0, 0), Vector3.ZERO, tex)
	(beam.material_override as ShaderMaterial).set_shader_parameter("uv_scale", Vector2(8.0, 1.0))
	root.add_child(beam)
	root.add_child(Kit.box(Vector3(w * 2.0, 0.08, 3.0), Color(1.0, 0.95, 0.8), Vector3(0, 0.06, 0), Vector3.ZERO, null, 1.0))
