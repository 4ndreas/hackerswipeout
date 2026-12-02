@tool
class_name TaskZone
extends TrackEntity
## Beginn einer Aufgabe. Die Aufgabe endet am Tor (Gate) mit derselben task_id.
## Mitglieder sind alle Zieltafeln und Geschütze mit derselben task_id.
##   destroy: alle Mitglieder zerstören, dann öffnet das Tor.
##   survive: das Tor öffnet von selbst kurz vor der Ankunft, Bonus ohne Treffer.

@export var task_id := &""
@export var title := "DESTROY ALL TARGETS"
@export_enum("destroy", "survive") var kind := "destroy"

var gate: Gate
var members: Array[Node] = []
var completed := false
var passed := false


func _build_visual() -> void:
	_clear_visual()
	var w := track.half_width if track != null else 9.0
	var line := _add_visual(Kit.box(Vector3(w * 2.0, 0.08, 1.6), Color(0.3, 1.0, 0.4), Vector3(0, 0.06, 0), Vector3.ZERO, null, 1.2))
	line.name = "StartLine"


## Sucht Tor und Mitglieder. Wird von der Spielwelt nach dem Laden des Levels aufgerufen.
func collect() -> void:
	gate = null
	members.clear()
	for node in get_tree().get_nodes_in_group("track_entity"):
		if node is Gate and (node as Gate).task_id == task_id:
			gate = node as Gate
			gate.auto_opens = kind == "survive"
		elif node.is_in_group("task_member") and node.get("task_id") == task_id:
			members.append(node)


func gate_s() -> float:
	return gate.track_s if gate != null else track_s + 400.0


func alive_count() -> int:
	var n := 0
	for m in members:
		if bool(m.get("alive")):
			n += 1
	return n


func reset_task() -> void:
	completed = false
	passed = false
	for m in members:
		m.call("reset_entity")
	if gate != null:
		gate.reset_entity()
