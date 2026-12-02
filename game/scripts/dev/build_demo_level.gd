extends Node
## Baut das Demo-Level und speichert es als res://levels/demo_level.tscn.
##
## Aufruf:  godot --headless --path game res://scenes/dev/build_demo_level.tscn
##
## Die gespeicherte Szene ist danach ganz normal im Editor bearbeitbar (Kurvenpunkte, Objekte).
## Wer hier etwas ändert und neu baut, überschreibt Handarbeit an der Szene. Für eigene Level
## am besten diese Datei kopieren oder die Szene duplizieren.

const OUT := "res://levels/demo_level.tscn"
const POINT_SPACING := 45.0
const ARC_STEP_DEG := 12.0

var _pos := Vector3.ZERO
var _heading := 0.0              # 0 = Richtung -Z, positiv = nach rechts gedreht
var _len := 0.0                  # Soll-Strecke bisher
var _points: Array = []          # {p, dir, tilt}
var _marks: Dictionary = {}
var _tilt_sign := 1.0

var _level: Node3D
var _track: Track
var _entities: Node3D
var _scale := 1.0


func _ready() -> void:
	_tilt_sign = _probe_tilt_sign()
	_layout_track()
	_build_scene()
	_place_entities()
	_save()
	print("Demo-Level gebaut: ", OUT, "  Länge ", snappedf(_track.length(), 1.0), " m, Soll ", snappedf(_len, 1.0), " m")
	print("Marken: ", _marks)
	_check_clearance()
	get_tree().quit()


# --- Track-Baukasten ----------------------------------------------------

func _dir() -> Vector3:
	return Vector3(sin(_heading), 0.0, -cos(_heading))

func _right() -> Vector3:
	return Vector3(cos(_heading), 0.0, sin(_heading))

func mark(label: String) -> void:
	_marks[label] = _len


func _add_point(p: Vector3, dir: Vector3, tilt_deg: float) -> void:
	_points.append({"p": p, "dir": dir.normalized(), "tilt": deg_to_rad(tilt_deg) * _tilt_sign})


## Gerade. climb = Höhenänderung über die ganze Länge (weich ein- und ausgeblendet).
func straight(length: float, climb: float = 0.0) -> void:
	var steps := maxi(1, int(ceil(length / POINT_SPACING)))
	var start := _pos
	if _points.is_empty():
		_add_point(start, _dir(), 0.0)
	for i in range(1, steps + 1):
		var t := float(i) / float(steps)
		var y := climb * (t * t * (3.0 - 2.0 * t))
		var slope := climb / length * 6.0 * t * (1.0 - t)
		var p := start + _dir() * (length * t) + Vector3.UP * y
		_add_point(p, _dir() + Vector3.UP * slope, 0.0)
	_pos = start + _dir() * length + Vector3.UP * climb
	_len += length


## Kurve. angle_deg > 0 = rechts. bank_deg = Querneigung zur Kurveninnenseite.
func turn(angle_deg: float, radius: float, bank_deg: float = 0.0, climb: float = 0.0) -> void:
	var side := signf(angle_deg)
	var total := deg_to_rad(absf(angle_deg))
	var length := total * radius
	var steps := maxi(2, int(ceil(absf(angle_deg) / ARC_STEP_DEG)))
	var center := _pos + _right() * radius * side
	var h0 := _heading
	var y0 := _pos.y
	if _points.is_empty():
		_add_point(_pos, _dir(), 0.0)
	for i in range(1, steps + 1):
		var t := float(i) / float(steps)
		_heading = h0 + total * t * side
		var y := climb * (t * t * (3.0 - 2.0 * t))
		var slope := climb / length * 6.0 * t * (1.0 - t)
		var p := center - _right() * radius * side
		p.y = y0 + y
		var ease := smoothstep(0.0, 0.3, t) * (1.0 - smoothstep(0.7, 1.0, t))
		_add_point(p, _dir() + Vector3.UP * slope, bank_deg * ease * side)
	_pos = center - _right() * radius * side
	_pos.y = y0 + climb
	_len += length


func _probe_tilt_sign() -> float:
	# Prüft, in welche Richtung Curve3D bei positivem Tilt kippt.
	var c := Curve3D.new()
	c.add_point(Vector3(0, 0, 0), Vector3.ZERO, Vector3(0, 0, -10))
	c.add_point(Vector3(0, 0, -40), Vector3(0, 0, 10), Vector3.ZERO)
	c.set_point_tilt(0, 0.5)
	c.set_point_tilt(1, 0.5)
	var t := c.sample_baked_with_rotation(20.0, true, true)
	# Positiv gemeint: Oberseite kippt nach rechts (+X bei Flug Richtung -Z)
	return 1.0 if t.basis.y.x > 0.0 else -1.0


func _layout_track() -> void:
	mark("start")
	straight(320.0)
	turn(60.0, 260.0, 14.0)
	straight(140.0)

	mark("task1")
	straight(220.0)
	turn(-45.0, 300.0, 12.0)
	straight(260.0)
	mark("gate1")

	straight(300.0, -42.0)
	mark("slalom")
	turn(50.0, 220.0, 24.0)
	turn(-50.0, 220.0, 24.0)
	straight(120.0)

	mark("task2")
	straight(260.0)
	turn(30.0, 400.0, 8.0)
	straight(320.0)
	mark("gate2")

	straight(160.0)
	mark("tunnel_in")
	straight(140.0)
	turn(-70.0, 250.0, 10.0, 30.0)
	straight(150.0)
	mark("tunnel_out")

	straight(90.0)
	mark("wall")
	turn(120.0, 200.0, 46.0, 22.0)
	straight(160.0)

	mark("task3")
	straight(200.0)
	turn(-20.0, 500.0, 6.0)
	straight(180.0)
	turn(20.0, 500.0, 6.0)
	straight(200.0)
	mark("gate3")

	straight(240.0, -36.0)
	mark("dive")
	turn(-90.0, 180.0, 36.0, -14.0)
	straight(260.0)

	mark("task4")
	straight(300.0)
	turn(40.0, 350.0, 14.0)
	straight(380.0)
	mark("gate4")

	# Finale: langer Anflug auf das Zieltor, dahinter Auslauf für die Schlussabrechnung
	straight(200.0)
	mark("final")
	straight(260.0)
	turn(-25.0, 600.0, 6.0)
	straight(440.0)
	mark("finish")
	straight(680.0)


# --- Szene --------------------------------------------------------------

func _build_scene() -> void:
	_level = Node3D.new()
	_level.name = "DemoLevel"
	add_child(_level)

	var curve := Curve3D.new()
	curve.bake_interval = 1.0
	curve.up_vector_enabled = true
	var n := _points.size()
	for i in n:
		var pt: Dictionary = _points[i]
		var p: Vector3 = pt.p
		var d: Vector3 = pt.dir
		var d_in := 0.0 if i == 0 else p.distance_to(_points[i - 1].p) / 3.0
		var d_out := 0.0 if i == n - 1 else p.distance_to(_points[i + 1].p) / 3.0
		curve.add_point(p, -d * d_in, d * d_out)
		curve.set_point_tilt(i, pt.tilt)

	_track = Track.new()
	_track.name = "Track"
	_track.curve = curve
	_level.add_child(_track)
	_track.owner = _level
	_scale = curve.get_baked_length() / _len
	_track.tunnels = [Vector2(m("tunnel_in"), m("tunnel_out"))] as Array[Vector2]
	_track.rebuild()

	_entities = Node3D.new()
	_entities.name = "Entities"
	_level.add_child(_entities)
	_entities.owner = _level


## Tatsächliche Strecke einer Marke (plus Versatz in Metern).
func m(label: String, offset: float = 0.0) -> float:
	return float(_marks[label]) * _scale + offset


func _add(node: TrackEntity, label: String, s: float, lateral: float = 0.0, height: float = 0.0) -> TrackEntity:
	node.name = label
	node.track_s = s
	node.lateral = lateral
	node.height = height
	_entities.add_child(node, true)
	node.owner = _level
	return node


func _target(s: float, lateral: float, task: StringName = &"", panel_height: float = 8.5) -> void:
	var t := TargetPanel.new()
	t.task_id = task
	t.panel_height = panel_height
	_add(t, "Target", s, lateral)

func _turret(s: float, lateral: float, task: StringName = &"", interval: float = 1.5) -> void:
	var t := Turret.new()
	t.task_id = task
	t.fire_interval = interval
	_add(t, "Turret", s, lateral)

func _barrier(s: float, kind: Barrier.Kind) -> void:
	var b := Barrier.new()
	b.kind = kind
	_add(b, "Barrier", s)

func _crate(s: float, lateral: float, height: float = 3.0) -> void:
	var c := Crate.new()
	c.spin = Vector3(randf_range(0.4, 1.4), randf_range(0.6, 1.6), randf_range(0.2, 1.0))
	_add(c, "Crate", s, lateral, height)

func _zone(s: float, task: StringName, title: String, kind: String = "destroy") -> void:
	var z := TaskZone.new()
	z.task_id = task
	z.title = title
	z.kind = kind
	_add(z, "Task_" + String(task), s)

func _gate(s: float, task: StringName) -> void:
	var g := Gate.new()
	g.task_id = task
	_add(g, "Gate_" + String(task), s)

func _deco(s: float, lateral: float, height: float, model: String, scale: float = 1.0, yaw: float = 0.0) -> void:
	var d := Deco.new()
	d.model_name = model
	d.model_scale = scale
	d.yaw_degrees = yaw
	_add(d, "Deco_" + model, s, lateral, height)


func _place_entities() -> void:
	seed(1995)
	# Einflug: drei Kästen zum Einschießen
	_crate(m("start", 190.0), 0.0, 2.6)
	_crate(m("start", 250.0), -3.5, 3.2)
	_crate(m("start", 300.0), 3.5, 2.4)

	# Aufgabe 1: drei Zieltafeln
	_zone(m("task1"), &"t1", "DESTROY 3 TARGETS")
	_target(m("task1", 190.0), 0.0, &"t1")
	_target(m("task1", 380.0), 0.0, &"t1")
	_target(m("gate1", -150.0), 0.0, &"t1")
	_gate(m("gate1"), &"t1")

	# Abfahrt und Slalom: Barrieren links, rechts, mittig
	_crate(m("gate1", 120.0), 2.0, 3.0)
	_crate(m("gate1", 200.0), -2.5, 4.0)
	_barrier(m("slalom", 40.0), Barrier.Kind.LEFT)
	_barrier(m("slalom", 150.0), Barrier.Kind.RIGHT)
	_barrier(m("slalom", 260.0), Barrier.Kind.CENTER)
	_barrier(m("slalom", 360.0), Barrier.Kind.LEFT)
	_crate(m("slalom", 440.0), 4.0, 2.5)

	# Aufgabe 2: zwei Geschütze und zwei Tafeln
	_zone(m("task2"), &"t2", "DESTROY THE GUN TURRETS")
	_turret(m("task2", 260.0), -5.0, &"t2")
	_target(m("task2", 330.0), 0.0, &"t2")
	_turret(m("task2", 520.0), 5.0, &"t2")
	_target(m("gate2", -150.0), 0.0, &"t2")
	_gate(m("gate2"), &"t2")

	# Tunnel: Barrieren im Wechsel
	_crate(m("gate2", 90.0), 0.0, 2.8)
	_barrier(m("tunnel_in", 110.0), Barrier.Kind.RIGHT)
	_barrier(m("tunnel_in", 250.0), Barrier.Kind.LEFT)
	_barrier(m("tunnel_in", 390.0), Barrier.Kind.CENTER)
	_barrier(m("tunnel_out", -70.0), Barrier.Kind.RIGHT)

	# Steilkurve: Kästen als Punktelinie
	for i in 5:
		_crate(m("wall", 70.0 + i * 70.0), -3.0 + i * 1.5, 2.6 + (i % 2) * 1.2)

	# Aufgabe 3: Spießrutenlauf, vier Geschütze und Barrieren, Tor öffnet von selbst
	_zone(m("task3"), &"t3", "RUN THE GAUNTLET", "survive")
	_turret(m("task3", 240.0), -5.5, &"t3", 1.3)
	_barrier(m("task3", 300.0), Barrier.Kind.LOW)
	_turret(m("task3", 420.0), 5.5, &"t3", 1.3)
	_barrier(m("task3", 500.0), Barrier.Kind.HIGH)
	_turret(m("task3", 600.0), -5.5, &"t3", 1.2)
	_turret(m("gate3", -150.0), 5.5, &"t3", 1.2)
	_gate(m("gate3"), &"t3")

	# Sturzflug und enge Linkskurve
	_crate(m("gate3", 100.0), 0.0, 3.0)
	_crate(m("gate3", 180.0), 3.0, 4.2)
	_barrier(m("dive", 320.0), Barrier.Kind.LOW)
	_barrier(m("dive", 430.0), Barrier.Kind.HIGH)

	# Aufgabe 4: Finale, vier Tafeln und zwei Geschütze
	_zone(m("task4"), &"t4", "DESTROY ALL 6 TARGETS")
	_target(m("task4", 180.0), 0.0, &"t4")
	_turret(m("task4", 260.0), 5.0, &"t4", 1.3)
	_target(m("task4", 380.0), 0.0, &"t4", 10.0)
	_target(m("task4", 560.0), 0.0, &"t4")
	_turret(m("task4", 660.0), -5.0, &"t4", 1.3)
	_target(m("gate4", -160.0), 0.0, &"t4", 10.0)
	_gate(m("gate4"), &"t4")

	# Zieleinlauf
	_crate(m("gate4", 90.0), -3.0, 2.6)
	_crate(m("gate4", 150.0), 3.0, 3.4)
	# Finale: zwei Geschütze bewachen den Anflug, am Ende steht das Zieltor
	_crate(m("final", 60.0), 0.0, 3.0)
	_turret(m("finish", -470.0), -5.5, &"", 1.3)
	_turret(m("finish", -330.0), 5.5, &"", 1.3)
	var final_gate := FinalGate.new()
	_add(final_gate, "FinalGate", m("finish"))
	_place_scenery()


## Kulisse: Bögen für das Tempogefühl, Türme und Kuppeln im Hintergrund, Werbetafeln am Rand.
func _place_scenery() -> void:
	var total := _track.length()
	# Bögen in Dreiergruppen auf den Geraden
	for label: String in ["start", "task1", "slalom", "task2", "wall", "task3", "dive", "task4", "gate4", "final"]:
		for i in 3:
			_deco(m(label, 30.0 + i * 26.0), 0.0, 0.0, "arch")
	# Türme abwechselnd links und rechts, weit draussen, Fuss tief unter der Bahn
	var s := 150.0
	var side := 1.0
	var n := 0
	while s < total - 100.0:
		var dist := 70.0 + float((n * 37) % 90)
		var scale := 0.8 + float((n * 13) % 7) * 0.12
		_deco(s, side * dist, -78.0 + float((n * 29) % 30), "tower", scale, float((n * 47) % 360))
		side = -side
		n += 1
		s += 330.0 + float((n * 53) % 160)
	# Kuppeln (Film 0:12)
	_deco(m("slalom", 180.0), 115.0, -52.0, "dome", 1.0)
	_deco(m("wall", 210.0), 150.0, -45.0, "dome", 1.3)
	_deco(m("dive", 120.0), -120.0, -60.0, "dome", 0.9)
	_deco(m("task4", 500.0), 110.0, -58.0, "dome", 1.1)
	# Werbetafeln, dem Anflug zugedreht
	_deco(m("start", 150.0), -24.0, 0.0, "billboard", 1.0, 20.0)
	_deco(m("start", 460.0), 25.0, 0.0, "billboard", 1.0, -25.0)
	_deco(m("gate1", 240.0), -26.0, 0.0, "billboard", 1.2, 20.0)
	_deco(m("gate2", 60.0), 25.0, 0.0, "billboard", 1.0, -20.0)
	_deco(m("tunnel_out", 60.0), -25.0, 0.0, "billboard", 1.0, 25.0)
	_deco(m("gate3", 60.0), 26.0, 0.0, "billboard", 1.2, -20.0)
	_deco(m("dive", 380.0), -25.0, 0.0, "billboard", 1.0, 20.0)
	_deco(m("finish", 120.0), 26.0, 0.0, "billboard", 1.3, -20.0)


func _save() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://levels"))
	var packed := PackedScene.new()
	var err := packed.pack(_level)
	assert(err == OK, "pack fehlgeschlagen")
	err = ResourceSaver.save(packed, OUT)
	assert(err == OK, "save fehlgeschlagen")


## Warnt, wenn sich der Track selbst zu nahe kommt (Überkreuzung ohne genug Höhenabstand).
func _check_clearance() -> void:
	var step := 20.0
	var n := int(_track.length() / step)
	var worst := INF
	var worst_at := Vector2.ZERO
	for i in n:
		var a := _track.local_frame_at(i * step).origin
		for j in range(i + 12, n):
			var b := _track.local_frame_at(j * step).origin
			var d := a.distance_to(b)
			if d < worst:
				worst = d
				worst_at = Vector2(i * step, j * step)
	print("Kleinster Abstand zwischen zwei Trackstellen: ", snappedf(worst, 0.1), " m bei s = ", worst_at)
	if worst < 45.0:
		push_warning("Track kommt sich selbst sehr nahe, Layout prüfen.")
