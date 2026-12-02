@tool
class_name Barrier
extends TrackEntity
## Feste Barriere mit Warnstreifen (Film 0:21). Nicht zerstörbar, man muss ausweichen.

enum Kind { LEFT, RIGHT, CENTER, LOW, HIGH }

@export var kind: Kind = Kind.LEFT: set = _set_kind
@export var crash_damage := 35.0

const SHIP_HALF := 1.0
const CENTER_HALF := 3.4
const LOW_TOP := 3.0
const HIGH_BOTTOM := 3.9


func _set_kind(v: Kind) -> void:
	kind = v
	if is_inside_tree():
		_build_visual()


func _build_visual() -> void:
	_clear_visual()
	var root := _add_visual(Node3D.new())
	var w := track.half_width if track != null else 9.0
	var tex := Kit.texture("track_curb.png")
	var size := Vector3.ZERO
	var pos := Vector3.ZERO
	match kind:
		Kind.LEFT:
			size = Vector3(w, 7.0, 1.2)
			pos = Vector3(-w * 0.5, 3.5, 0)
		Kind.RIGHT:
			size = Vector3(w, 7.0, 1.2)
			pos = Vector3(w * 0.5, 3.5, 0)
		Kind.CENTER:
			size = Vector3(CENTER_HALF * 2.0, 7.0, 1.2)
			pos = Vector3(0, 3.5, 0)
		Kind.LOW:
			size = Vector3(w * 2.0, LOW_TOP, 1.2)
			pos = Vector3(0, LOW_TOP * 0.5, 0)
		Kind.HIGH:
			size = Vector3(w * 2.0 + 4.0, 4.0, 1.2)
			pos = Vector3(0, HIGH_BOTTOM + 2.0, 0)
	var body := Kit.box(size, Color.WHITE, pos, Vector3.ZERO, tex)
	(body.material_override as ShaderMaterial).set_shader_parameter("uv_scale", Vector2(maxf(1.0, size.x / 4.0), maxf(1.0, size.y / 4.0)))
	root.add_child(body)
	# Warnlicht
	root.add_child(Kit.box(Vector3(size.x, 0.25, 1.3), Color(1.0, 0.2, 0.1), pos + Vector3(0, size.y * 0.5 + 0.1, 0), Vector3.ZERO, null, 1.5))


func _setup() -> void:
	add_to_group("barrier")


func blocks(ship_lateral: float, ship_height: float) -> bool:
	match kind:
		Kind.LEFT:
			return ship_lateral < SHIP_HALF
		Kind.RIGHT:
			return ship_lateral > -SHIP_HALF
		Kind.CENTER:
			return absf(ship_lateral) < CENTER_HALF + SHIP_HALF
		Kind.LOW:
			return ship_height < LOW_TOP + 0.5
		Kind.HIGH:
			return ship_height > HIGH_BOTTOM - 0.5
	return false


func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if ship_crossed() and Game.state == Game.State.PLAYING and blocks(Game.lateral, Game.height):
		if Game.damage(crash_damage, "barrier"):
			Game.invulnerable = maxf(Game.invulnerable, 0.8)
			Game.flash(Color(1, 0.8, 0.3), 0.7)
			Audio.play("crash")
			var ship := Game.ship as Ship
			if ship != null:
				ship.add_shake(1.2)
				ship.speed *= 0.55
