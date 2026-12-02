class_name Projectiles
extends Node3D
## Verwaltet alle Geschosse und Explosionen. Keine Physik-Engine: Geschosse sind Strecken,
## Ziele sind Kugeln (aim_point + hit_radius), die Trefferprüfung läuft pro Frame.

const BOLT_SPEED := 520.0
const BOLT_LIFE := 1.0
const BOLT_DAMAGE := 1
const ROCKET_SPEED := 210.0
const ROCKET_LIFE := 3.2
const ROCKET_DAMAGE := 8
const ROCKET_SPLASH := 16.0
const ROCKET_TURN := 3.5
const SHIP_RADIUS := 1.6
const ENEMY_LIFE := 6.0

var ship: Ship

var _bolts: Array = []
var _rockets: Array = []
var _enemy: Array = []
var _debris: Array = []
var _balls: Array = []
var _ball_mesh: SphereMesh
var _bolt_mesh: BoxMesh
var _bolt_mat: ShaderMaterial
var _rocket_mesh: BoxMesh
var _rocket_mat: ShaderMaterial
var _enemy_mesh: SphereMesh
var _enemy_mat: ShaderMaterial
var _enemy_core_mat: ShaderMaterial
var _blast_mesh: SphereMesh
var _debris_mesh: BoxMesh


func _ready() -> void:
	_bolt_mesh = BoxMesh.new()
	_bolt_mesh.size = Vector3(0.09, 0.09, 9.0)
	_bolt_mat = Kit.glow_material(Color(0.8, 1.0, 0.6), 1.2)
	_rocket_mesh = BoxMesh.new()
	_rocket_mesh.size = Vector3(0.35, 0.35, 2.4)
	_rocket_mat = Kit.glow_material(Color(1.0, 0.75, 0.35), 2.0)
	_enemy_mesh = SphereMesh.new()
	_enemy_mesh.radius = 0.75
	_enemy_mesh.height = 1.5
	_enemy_mesh.radial_segments = 8
	_enemy_mesh.rings = 4
	_enemy_mat = Kit.glow_material(Color(1.0, 0.45, 0.15), 1.5)
	_enemy_core_mat = Kit.glow_material(Color(1.0, 0.95, 0.7), 2.0)
	_blast_mesh = SphereMesh.new()
	_blast_mesh.radius = 1.0
	_blast_mesh.height = 2.0
	_blast_mesh.radial_segments = 10
	_blast_mesh.rings = 5
	_ball_mesh = SphereMesh.new()
	_ball_mesh.radius = Rules.BALL_RADIUS
	_ball_mesh.height = Rules.BALL_RADIUS * 2.0
	_ball_mesh.radial_segments = 12
	_ball_mesh.rings = 6
	_debris_mesh = BoxMesh.new()
	_debris_mesh.size = Vector3(0.7, 0.25, 0.9)


func clear_all() -> void:
	for list: Array in [_bolts, _rockets, _enemy, _debris, _balls]:
		for item: Dictionary in list:
			(item.node as Node).queue_free()
		list.clear()
	Game.incoming = 0


# --- Abschuss -----------------------------------------------------------

func fire_bolt(origin: Vector3, direction: Vector3, inherit: Vector3 = Vector3.ZERO) -> void:
	var node := MeshInstance3D.new()
	node.mesh = _bolt_mesh
	node.material_override = _bolt_mat
	add_child(node)
	var vel := direction.normalized() * BOLT_SPEED + inherit
	_orient(node, origin, vel)
	_bolts.append({"node": node, "pos": origin, "vel": vel, "life": BOLT_LIFE})


func fire_rocket(origin: Vector3, direction: Vector3, target: Node3D, inherit_speed: float = 0.0) -> void:
	var node := MeshInstance3D.new()
	node.mesh = _rocket_mesh
	node.material_override = _rocket_mat
	add_child(node)
	var speed := ROCKET_SPEED + inherit_speed
	var vel := direction.normalized() * speed
	_orient(node, origin, vel)
	_rockets.append({"node": node, "pos": origin, "vel": vel, "life": ROCKET_LIFE, "target": target, "speed": speed})


func fire_enemy(origin: Vector3, velocity: Vector3, damage: float = 20.0) -> void:
	var node := MeshInstance3D.new()
	node.mesh = _enemy_mesh
	node.material_override = _enemy_mat
	var core := MeshInstance3D.new()
	core.mesh = _enemy_mesh
	core.scale = Vector3.ONE * 0.5
	core.material_override = _enemy_core_mat
	node.add_child(core)
	add_child(node)
	node.global_position = origin
	_enemy.append({"node": node, "pos": origin, "vel": velocity, "life": ENEMY_LIFE, "damage": damage})


## Special: der Ball. Fliegt geradeaus, keine Zielhilfe. Öffnet ein gesperrtes Tor, wenn er dessen Emblem trifft.
func fire_ball(origin: Vector3, direction: Vector3, inherit_speed: float = 0.0) -> void:
	var node := MeshInstance3D.new()
	node.mesh = _ball_mesh
	node.material_override = Kit.glow_material(Color(0.45, 1.0, 0.85), 1.1)
	var core := MeshInstance3D.new()
	core.mesh = _ball_mesh
	core.scale = Vector3.ONE * 0.6
	core.material_override = Kit.glow_material(Color(1.0, 1.0, 0.95), 1.6)
	node.add_child(core)
	add_child(node)
	node.global_position = origin
	var vel := direction.normalized() * (Rules.BALL_SPEED + inherit_speed)
	_balls.append({"node": node, "pos": origin, "vel": vel, "life": Rules.BALL_LIFE, "trail": 0.0})


# --- Effekte ------------------------------------------------------------

## Explosion: wachsende Leuchtkugel plus Trümmer. size in Metern.
func explode(at: Vector3, size: float = 6.0, color: Color = Color(1.0, 0.8, 0.45), debris: int = 6,
		debris_color: Color = Color(0.5, 0.2, 0.35)) -> void:
	for layer in 2:
		var node := MeshInstance3D.new()
		node.mesh = _blast_mesh
		var mat := Kit.glow_material(color if layer == 0 else Color(1.0, 0.95, 0.85), 0.75 if layer == 0 else 1.0)
		node.material_override = mat
		add_child(node)
		node.global_position = at
		var end_scale := size * (1.0 if layer == 0 else 0.55)
		node.scale = Vector3.ONE * end_scale * 0.25
		var tw := node.create_tween().set_parallel(true)
		tw.tween_property(node, "scale", Vector3.ONE * end_scale, 0.45).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
		tw.tween_method(func(a: float) -> void: mat.set_shader_parameter("alpha", a), 1.0, 0.0, 0.45 if layer == 0 else 0.28)
		tw.chain().tween_callback(node.queue_free)
	for i in debris:
		var shard := MeshInstance3D.new()
		shard.mesh = _debris_mesh
		shard.material_override = Kit.retro_material(debris_color.lerp(Color.BLACK, randf() * 0.5))
		add_child(shard)
		shard.global_position = at
		shard.scale = Vector3.ONE * randf_range(0.5, 1.6) * clampf(size / 6.0, 0.6, 2.0)
		var vel := Vector3(randf_range(-1, 1), randf_range(0.2, 1.2), randf_range(-1, 1)).normalized() * randf_range(8.0, 26.0)
		var spin := Vector3(randf_range(-9, 9), randf_range(-9, 9), randf_range(-9, 9))
		_debris.append({"node": shard, "vel": vel, "spin": spin, "life": randf_range(0.8, 1.5)})


func spark(at: Vector3, color: Color = Color(1.0, 1.0, 0.7)) -> void:
	explode(at, 1.6, color, 0)


# --- Ablauf -------------------------------------------------------------

func _process(delta: float) -> void:
	var targets := get_tree().get_nodes_in_group("targetable")
	_update_bolts(delta, targets)
	_update_rockets(delta, targets)
	_update_enemy(delta)
	_update_balls(delta, targets)
	_update_debris(delta)


func _update_bolts(delta: float, targets: Array) -> void:
	var i := _bolts.size() - 1
	while i >= 0:
		var b: Dictionary = _bolts[i]
		var a: Vector3 = b.pos
		var c: Vector3 = a + (b.vel as Vector3) * delta
		var hit := _first_hit(a, c, targets, 0.25)
		b.life = float(b.life) - delta
		if not hit.is_empty():
			Game.stat_hits += 1
			(hit.target as Node).call("take_hit", BOLT_DAMAGE, hit.point)
			spark(hit.point)
			(b.node as Node).queue_free()
			_bolts.remove_at(i)
		elif float(b.life) <= 0.0:
			(b.node as Node).queue_free()
			_bolts.remove_at(i)
		else:
			b.pos = c
			(b.node as Node3D).global_position = c
		i -= 1


func _update_rockets(delta: float, targets: Array) -> void:
	var i := _rockets.size() - 1
	while i >= 0:
		var r: Dictionary = _rockets[i]
		var vel: Vector3 = r.vel
		var target: Node3D = r.target
		if target != null and is_instance_valid(target) and bool(target.get("hittable")):
			var want := ((target.call("aim_point") as Vector3) - (r.pos as Vector3)).normalized()
			var dir := vel.normalized().slerp(want, clampf(ROCKET_TURN * delta, 0.0, 1.0)).normalized()
			vel = dir * float(r.speed)
			r.vel = vel
		var a: Vector3 = r.pos
		var c: Vector3 = a + vel * delta
		var hit := _first_hit(a, c, targets, 0.8)
		r.life = float(r.life) - delta
		if not hit.is_empty() or float(r.life) <= 0.0:
			var at: Vector3 = hit.point if not hit.is_empty() else c
			_rocket_blast(at, targets)
			(r.node as Node).queue_free()
			_rockets.remove_at(i)
		else:
			r.pos = c
			_orient(r.node, c, vel)
		i -= 1


func _rocket_blast(at: Vector3, targets: Array) -> void:
	explode(at, 13.0, Color(1.0, 0.7, 0.3), 8)
	Audio.play("explosion", -2.0, 0.9)
	for t: Node in targets:
		if not bool(t.get("hittable")):
			continue
		var d := (t.call("aim_point") as Vector3).distance_to(at)
		if d <= ROCKET_SPLASH + float(t.get("hit_radius")):
			Game.stat_hits += 1
			t.call("take_hit", ROCKET_DAMAGE, at)


func _update_balls(delta: float, targets: Array) -> void:
	var i := _balls.size() - 1
	while i >= 0:
		var b: Dictionary = _balls[i]
		var a: Vector3 = b.pos
		var c: Vector3 = a + (b.vel as Vector3) * delta
		b.life = float(b.life) - delta
		var done := false
		# gesperrte Tore: zählt nur ein Treffer auf das Emblem
		for node in get_tree().get_nodes_in_group("gate"):
			var gate := node as Gate
			if gate == null or gate.is_open:
				continue
			var reach := gate.weak_radius() + Rules.BALL_RADIUS + Rules.BALL_HIT_TOLERANCE
			if _segment_distance(a, c, gate.weak_point()) <= reach:
				gate.breach()
				Game.add_score(Rules.PTS_BREACH)
				Game.say("GATE BREACHED", "good", 3.0)
				done = true
				break
		if not done:
			# alles andere, was er streift, geht kaputt, er fliegt weiter
			var hit := _first_hit(a, c, targets, Rules.BALL_RADIUS)
			if not hit.is_empty():
				Game.stat_hits += 1
				(hit.target as Node).call("take_hit", 99, hit.point)
			if float(b.life) <= 0.0:
				done = true
				explode(c, 6.0, Color(0.5, 1.0, 0.9), 0)
				if Game.state == Game.State.PLAYING:
					Game.say("BALL MISSED", "warn", 2.5)
		if done:
			(b.node as Node).queue_free()
			_balls.remove_at(i)
		else:
			b.pos = c
			var n3 := b.node as Node3D
			n3.global_position = c
			n3.scale = Vector3.ONE * (1.0 + 0.12 * sin(float(b.life) * 40.0))
			b.trail = float(b.trail) - delta
			if float(b.trail) <= 0.0:
				b.trail = 0.05
				explode(c, 2.2, Color(0.4, 1.0, 0.8), 0)
		i -= 1


func _update_enemy(delta: float) -> void:
	var incoming := 0
	var ship_ok := ship != null and ship.alive
	var ship_prev := ship.prev_position if ship != null else Vector3.ZERO
	var ship_now := ship.global_position if ship != null else Vector3.ZERO
	var i := _enemy.size() - 1
	while i >= 0:
		var e: Dictionary = _enemy[i]
		var a: Vector3 = e.pos
		var c: Vector3 = a + (e.vel as Vector3) * delta
		e.life = float(e.life) - delta
		var remove := float(e.life) <= 0.0
		if ship_ok and not remove:
			# Relativbewegung: Geschoss gegen ruhendes Schiff
			var ra := a - ship_prev
			var rc := c - ship_now
			if _segment_distance(ra, rc, Vector3.ZERO) <= SHIP_RADIUS:
				remove = true
				if Game.damage(float(e.damage), "shot"):
					ship.add_shake(0.8)
					Game.flash(Color(1.0, 0.35, 0.2), 0.55)
					Audio.play("player_hit")
				spark(c, Color(1.0, 0.5, 0.2))
			elif (c - ship_now).dot(ship.forward()) < -25.0:
				remove = true
			else:
				incoming += 1
		if remove:
			(e.node as Node).queue_free()
			_enemy.remove_at(i)
		else:
			e.pos = c
			var node := e.node as Node3D
			node.global_position = c
			node.scale = Vector3.ONE * (1.0 + 0.2 * sin(float(e.life) * 30.0))
		i -= 1
	Game.incoming = incoming


func _update_debris(delta: float) -> void:
	var i := _debris.size() - 1
	while i >= 0:
		var d: Dictionary = _debris[i]
		d.life = float(d.life) - delta
		var node := d.node as Node3D
		if float(d.life) <= 0.0:
			node.queue_free()
			_debris.remove_at(i)
		else:
			var vel: Vector3 = d.vel
			vel.y -= 24.0 * delta
			d.vel = vel
			node.global_position += vel * delta
			node.rotation += (d.spin as Vector3) * delta
		i -= 1


func _first_hit(a: Vector3, b: Vector3, targets: Array, extra: float) -> Dictionary:
	var best := {}
	var best_t := 2.0
	var ab := b - a
	var len2 := ab.length_squared()
	if len2 < 0.000001:
		return best
	for t: Node in targets:
		if not bool(t.get("hittable")):
			continue
		var c: Vector3 = t.call("aim_point")
		var radius := float(t.get("hit_radius")) + extra
		var u := clampf((c - a).dot(ab) / len2, 0.0, 1.0)
		var p := a + ab * u
		if p.distance_squared_to(c) <= radius * radius and u < best_t:
			best_t = u
			best = {"target": t, "point": p}
	return best


static func _segment_distance(a: Vector3, b: Vector3, p: Vector3) -> float:
	var ab := b - a
	var len2 := ab.length_squared()
	if len2 < 0.000001:
		return a.distance_to(p)
	var u := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
	return (a + ab * u).distance_to(p)


func _orient(node: Node3D, at: Vector3, vel: Vector3) -> void:
	var dir := vel.normalized()
	var up := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.98 else Vector3.RIGHT
	node.global_transform = Transform3D(Basis.looking_at(dir, up), at)
