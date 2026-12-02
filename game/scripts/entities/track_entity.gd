@tool
class_name TrackEntity
extends Node3D
## Basis für alles, was am Track sitzt. Position im Track-Raum (Strecke, seitlich, Höhe).
## Im Editor: Werte im Inspektor ändern, das Objekt springt an die passende Stelle.

@export var track_s := 0.0: set = _set_track_s
@export var lateral := 0.0: set = _set_lateral
@export var height := 0.0: set = _set_height
@export var yaw_degrees := 0.0: set = _set_yaw

var track: Track
var _prev_ahead := INF


func _set_track_s(v: float) -> void:
	track_s = v
	snap()

func _set_lateral(v: float) -> void:
	lateral = v
	snap()

func _set_height(v: float) -> void:
	height = v
	snap()

func _set_yaw(v: float) -> void:
	yaw_degrees = v
	snap()


func _ready() -> void:
	add_to_group("track_entity")
	track = find_track()
	if track != null and not track.rebuilt.is_connected(snap):
		track.rebuilt.connect(snap)
	snap()
	_build_visual()
	if not Engine.is_editor_hint():
		_setup()


func find_track() -> Track:
	var n := get_parent()
	while n != null:
		if n is Track:
			return n as Track
		for c in n.get_children():
			if c is Track:
				return c as Track
		n = n.get_parent()
	return null


func snap() -> void:
	if track == null or not is_inside_tree():
		return
	var f := track.frame_at(track_s)
	global_transform = Transform3D(f.basis * Basis(Vector3.UP, deg_to_rad(yaw_degrees)), f * Vector3(lateral, height, 0.0))


## Meter bis das Schiff hier ist (negativ = schon vorbei). Nur im Spiel gültig.
func ahead() -> float:
	return track_s - Game.track_s


## true genau in dem Frame, in dem das Schiff diese Streckenposition überfliegt.
func ship_crossed() -> bool:
	var now := ahead()
	var crossed := _prev_ahead > 0.0 and now <= 0.0 and _prev_ahead < 60.0
	_prev_ahead = now
	return crossed


# --- für Unterklassen ---------------------------------------------------

func _build_visual() -> void:
	pass

func _setup() -> void:
	pass

## Zustand wie beim Levelstart (für Neustart einer Aufgabe).
func reset_entity() -> void:
	_prev_ahead = INF


func _clear_visual() -> void:
	for c in get_children(true):
		if c.has_meta("visual"):
			remove_child(c)
			c.queue_free()


func _add_visual(node: Node3D) -> Node3D:
	node.set_meta("visual", true)
	add_child(node, false, Node.INTERNAL_MODE_BACK)
	return node


func _world() -> Node:
	return get_tree().get_first_node_in_group("world")
