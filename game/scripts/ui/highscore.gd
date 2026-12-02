extends Node3D
## Highscore-Szene nach dem Film: schwere Blockbuchstaben auf Steinstufen unter blauem Himmel.
## Der neue Eintrag fällt hochkant herab, zerschlägt die Zeile auf seinem Platz, schwenkt in die
## Waagerechte und kracht auf die Stufe. Die getroffene Zeile zerfällt in einzelne Buchstaben
## (Physik) und setzt sich eine Stufe tiefer wieder zusammen, alle Zeilen darunter rutschen nach.
##
## Schafft es der Eintrag nicht in die Tabelle, prallt er an der letzten Zeile ab und zerschellt am Boden.
##
## Aufbau: Treppe mit acht Stufen, Platz 1 steht oben hinten, jeder weitere Platz eine Stufe tiefer
## und näher an der Kamera. Jedes Zeichen ist ein eigener RigidBody3D, der statisch eingefroren in
## seiner Zeile steht und dort als Hindernis für Trümmer dient. Alles, was lesbar bleiben muss, wird
## per Zeitfunktion bewegt, nur Trümmer rechnet die Physik. Die ganze Szene hängt an einer einzigen
## Uhr (_t), es gibt keine Tweens. Himmel, Stein und Buchstaben sind Shader ohne Texturen
## (shaders/hs_*.gdshader).

signal finished

const FONT_PATH := "res://assets/fonts/anton.ttf"
const LETTER_SHADER := "res://shaders/hs_letter.gdshader"
const STONE_SHADER := "res://shaders/hs_stone.gdshader"
const SKY_SHADER := "res://shaders/hs_sky.gdshader"

const MAX_ROWS := 8
const FONT_SIZE := 128
const CAP := 1.0                 ## Versalhöhe in Metern
const DEPTH := 0.55              ## Tiefe der Extrusion
const BASE_LIFT := 0.08          ## Grundlinie über der Stufe (Platz für das Komma)
const RISE := 1.45               ## Stufenhöhe
const RUN := 0.8                 ## Stufentiefe
const STAIR_W := 11.0
const STAIR_BACK := -7.0         ## so weit reicht die oberste Stufe nach hinten
const FLOOR_Y := -MAX_ROWS * RISE
const HIT_X := -0.6              ## dort trifft der hochkant fallende Eintrag die Zeile
const FALL_FROM := 7.6           ## Höhe der Unterkante, wenn der Block ins Bild kommt
const FALL_READY := 1.5          ## so hoch über dem Ziel holt er zum Schlag aus
const HOVER := 1.4               ## Schwebehöhe vor dem letzten Schlag
const HOVER_OUT := 3.4           ## so weit schwingt der Block dabei auf die Kamera zu
const HOVER_TILT := -0.14        ## Neigung beim Schweben: Oberkante nach hinten, man sieht die Unterseite

const LAYER_STONE := 1
const LAYER_ROWS := 2
const LAYER_ENTRY := 4
const LAYER_DEBRIS := 8

const SKIP_LOCK := 2.0           ## so lange wird ein Tastendruck ignoriert
const MAX_SPEED := 20.0          ## Sicherung: schneller wird kein Trümmerteil
const MAX_SPIN := 18.0

const TOP_LEFT := Color(0.93, 0.37, 0.17)
const TOP_RIGHT := Color(0.99, 0.68, 0.25)
const LOW_LEFT := Color(0.56, 0.15, 0.11)
const LOW_RIGHT := Color(0.76, 0.30, 0.15)
const NEW_LEFT := Color(1.0, 0.50, 0.14)
const NEW_RIGHT := Color(1.0, 0.88, 0.30)


## Eine Tabellenzeile: Wurzelknoten auf der Grundlinie (Mitte der Zeile), darunter ein Körper je Zeichen.
class Row:
	var root: Node3D
	var text := ""
	var width := 0.0
	var rank := 0.0                          ## bestimmt die Farbe, läuft beim Rutschen mit
	var fresh := false                       ## der neue Eintrag behält seine helle Farbe
	var letters: Array[RigidBody3D] = []
	var homes: Array[Transform3D] = []       ## Platz des Zeichens in der Zeile
	var mats: Array[ShaderMaterial] = []
	var fracs: Array[float] = []             ## Lage in der Zeile 0..1 für den Farbverlauf
	var loose := false


var _font: Font
var _letter_shader: Shader
var _stone_shader: Shader
var _glyphs: Dictionary = {}
var _pixel_size := 0.01
var _baseline := 0.0
var _rng := RandomNumberGenerator.new()

var _cam: Camera3D
var _cam_pos := Vector3.ZERO
var _cam_look := Vector3.ZERO
var _cam_fov := 46.0
var _cam_ready := false
var _shake := 0.0

var _rows: Array[Row] = []       ## Tabelle vor dem neuen Eintrag, Index = alter Platz
var _entry: Row = null
var _rank := -1
var _count := 0
var _running := false
var _done := false
var _t := 0.0
var _fired: Dictionary = {}
var _loose: Array[RigidBody3D] = []
var _debris_mask := LAYER_STONE | LAYER_ROWS | LAYER_DEBRIS
var _flash := 0.0

# Zeitplan in Sekunden, wird in present() gesetzt
var _t_fall := 1.0
var _t_imp1 := 3.0
var _t_swing := 0.0
var _t_hover := 0.0
var _t_drop := 0.0
var _t_imp2 := 0.0
var _t_reasm := 0.0
var _t_final := 0.0
var _t_crane := 0.0
var _t_ground := 0.0
var _t_end := 12.0

# Rutschende Zeilen: {row, from, to, t0}
var _hops: Array[Dictionary] = []
# Zeichen, die sich wieder zusammensetzen: {body, from, to, t0, dur}
var _flights: Array[Dictionary] = []
var _reasm_row: Row = null
var _reasm_end := 0.0

# Sturz des nicht platzierten Eintrags
var _tumble_from := Transform3D.IDENTITY
var _tumble_to := Transform3D.IDENTITY
var _tumble_v0 := 0.0
var _label: Label


func _ready() -> void:
	_rng.seed = 1995
	_font = load(FONT_PATH)
	_letter_shader = load(LETTER_SHADER)
	_stone_shader = load(STONE_SHADER)
	_measure_font()
	_build_sky_and_light()
	_build_set()
	_cam = Camera3D.new()
	_cam.fov = _cam_fov
	_cam.near = 0.1
	_cam.far = 400.0
	add_child(_cam)
	_cam.make_current()


## entries_before: Array aus {"name": String, "score": int}, beste zuerst, Stand VOR dem neuen Eintrag.
## rank: Platz des neuen Eintrags (0 = Erster) oder -1, wenn er nicht in die Liste kommt.
func present(entries_before: Array, pilot: String, score: int, rank: int) -> void:
	_count = mini(entries_before.size(), MAX_ROWS)
	_rank = rank if rank < 0 else clampi(rank, 0, mini(_count, MAX_ROWS - 1))
	for i in _count:
		var e: Dictionary = entries_before[i]
		var row := _make_row(_row_text(str(e.get("name", "")), int(e.get("score", 0))), float(i), false)
		row.root.position = _row_pos(float(i))
		_rows.append(row)
	# Der Name wird so gezeigt, wie ihn die Rangliste speichert
	_entry = _make_row(_row_text(Scores.clean_name(pilot), score), float(maxi(_rank, 0)), true)
	_entry.root.visible = false
	for body in _entry.letters:
		body.collision_layer = LAYER_ENTRY

	var target := float(_rank if _rank >= 0 else maxi(_count - 1, 0))
	_t_fall = 0.6
	_t_imp1 = 3.6 + 0.22 * target
	if _rank >= 0:
		_t_swing = _t_imp1 + 0.9
		_t_hover = _t_swing + 0.85
		_t_drop = _t_hover + 0.2
		_t_imp2 = _t_drop + 0.3
		_t_reasm = _t_imp2 + 0.55
		_t_final = _t_imp2 + 1.8
		_t_end = _t_final + 5.0
	else:
		_t_ground = _t_imp1 + 0.95
		_t_crane = _t_ground + 2.6
		_t_end = _t_crane + 2.4 + 3.6
		_prepare_tumble()
		_build_label(_entry.text)
	_t = 0.0
	_running = true
	_update_entry()
	_update_camera(0.0)


# --- Ablauf -------------------------------------------------------------

func _process(delta: float) -> void:
	if not _running or _done:
		return
	# Bei sehr niedriger Bildrate lieber langsamer laufen als Ereignisse überspringen
	_t += minf(delta, 0.1)
	if _rank >= 0:
		_events_ranked()
	else:
		_events_unranked()
	_update_entry()
	_update_hops()
	_update_flights()
	_hold_rows()
	_update_flash(delta)
	_update_camera(delta)
	if _t >= _t_end or (_t >= SKIP_LOCK and (Input.is_action_just_pressed("start") or Input.is_action_just_pressed("fire"))):
		_done = true
		finished.emit()


func _physics_process(_delta: float) -> void:
	# Sicherung gegen durchgehende Physik: Tempo deckeln, Verlorenes anhalten
	for i in range(_loose.size() - 1, -1, -1):
		var body := _loose[i]
		if body.freeze:
			_loose.remove_at(i)
			continue
		if body.global_position.y < FLOOR_Y - 40.0:
			body.freeze = true
			body.visible = false
			_loose.remove_at(i)
			continue
		# Sicherung gegen Durchtunneln: wer mit dem Mittelpunkt im Stein steckt, wird obenauf gesetzt
		var pos := body.global_position
		var surface := _surface_y(pos)
		if pos.y < surface - 0.02:
			pos.y = surface + 0.3
			body.global_position = pos
			body.linear_velocity = Vector3(body.linear_velocity.x * 0.5, 0.0, body.linear_velocity.z * 0.5)
		if body.linear_velocity.length() > MAX_SPEED:
			body.linear_velocity = body.linear_velocity.normalized() * MAX_SPEED
		if body.angular_velocity.length() > MAX_SPIN:
			body.angular_velocity = body.angular_velocity.normalized() * MAX_SPIN


## Höhe der Steinoberfläche (Treppe oder Boden) unter einem Punkt. Sockel und Seitenblöcke zählen nicht mit.
func _surface_y(pos: Vector3) -> float:
	if absf(pos.x) <= STAIR_W * 0.5 and pos.z >= STAIR_BACK and pos.z <= (MAX_ROWS - 0.5) * RUN:
		var step := clampi(int(floor(pos.z / RUN + 0.5)), 0, MAX_ROWS - 1)
		return -float(step) * RISE
	if absf(pos.x) <= 34.0 and pos.z >= -12.0 and pos.z <= 46.0:
		return FLOOR_Y
	return -INF


func _once(key: String, at: float) -> bool:
	if _t < at or _fired.has(key):
		return false
	_fired[key] = true
	return true


func _events_ranked() -> void:
	if _once("fall", _t_fall):
		_entry.root.visible = true
		Audio.play("score_fall")
	if _once("imp1", _t_imp1):
		_shake = 0.3
		_flash = 0.5
		Audio.play("score_slam", -4.0, 1.25)
		var hit := _row_pos(float(_rank)) + Vector3(HIT_X, CAP, 0.0)
		if _rank < _count:
			Audio.play("letters_scatter")
			_scatter_row(_rows[_rank], hit, 1.0)
		_spawn_chips(hit + Vector3(0.0, -0.6, 0.3), 7)
	if _once("solid", _t_swing):
		# Ab jetzt ist der neue Eintrag für Trümmer ein festes Hindernis
		_debris_mask |= LAYER_ENTRY
		for body in _loose:
			body.collision_mask = _debris_mask
	if _once("imp2", _t_imp2):
		_shake = 0.55
		_flash = 1.0
		Audio.play("score_slam")
		_spawn_chips(_row_pos(float(_rank)) + Vector3(0.0, 0.2, 0.5), 10)
		_start_hops()
	if _once("reasm", _t_reasm):
		_start_reassembly()


func _events_unranked() -> void:
	if _once("fall", _t_fall):
		_entry.root.visible = true
		Audio.play("score_fall")
	if _once("imp1", _t_imp1):
		_shake = 0.25
		_flash = 0.4
		Audio.play("score_slam", -4.0, 1.25)
		_spawn_chips(_row_pos(float(maxi(_count - 1, 0))) + Vector3(HIT_X, CAP, 0.3), 5)
	if _once("ground", _t_ground):
		_shake = 0.5
		Audio.play("score_slam")
		Audio.play("letters_scatter")
		var centre := _entry.root.global_transform * Vector3(0.0, CAP * 0.5, 0.0)
		_scatter_row(_entry, centre + Vector3(0.0, -0.5, -0.6), 0.8)
		_spawn_chips(centre, 8)
	if _once("label", _t_ground + 0.6):
		_label.visible = true


# --- Der neue Eintrag ---------------------------------------------------

## Lage der Zeile aus Mittelpunkt des Blocks und Drehung.
func _block_xform(centre: Vector3, rot: Basis) -> Transform3D:
	return Transform3D(rot, centre - rot * Vector3(0.0, CAP * 0.5, 0.0))


## Unterkante des hochkant fallenden Blocks zur Zeit t (beide Fälle).
## Wie im Film sinkt der Block erst schwer und gleichmäßig durch die Totale. Kurz vor dem Schlag
## holt er aus (ein Stück nach oben) und rammt dann in einem Zug nach unten.
func _fall_bottom(target: float, has_row: bool) -> float:
	var y_step := -target * RISE + BASE_LIFT
	var y_hit := y_step + (CAP if has_row else 0.0)
	var y_from := FALL_FROM
	var y_ready := y_hit + FALL_READY
	var t_ready := _t_imp1 - 0.75
	var t_plunge := _t_imp1 - 0.2
	if _t < t_ready:
		var u := clampf((_t - _t_fall) / (t_ready - _t_fall), 0.0, 1.0)
		return lerpf(y_from, y_ready, 1.0 - pow(1.0 - u, 1.3))
	if _t < t_plunge:
		var u := (_t - t_ready) / (t_plunge - t_ready)
		return y_ready + 0.4 * u * u * (3.0 - 2.0 * u)
	if _t < _t_imp1:
		var u := (_t - t_plunge) / (_t_imp1 - t_plunge)
		return lerpf(y_ready + 0.4, y_hit, u * u)
	if not has_row:
		var w0 := (_t - _t_imp1) / 0.3
		return y_hit + (0.1 * sin(PI * w0) * (1.0 - w0) if w0 < 1.0 else 0.0)
	# Durchschlag durch die Zeile bis auf die Stufe, danach ein kurzer Nachfederer
	var v := (_t - _t_imp1) / 0.07
	if v < 1.0:
		return lerpf(y_hit, y_step, v)
	var w := (_t - _t_imp1 - 0.07) / 0.3
	if w < 1.0:
		return y_step + 0.1 * sin(PI * w) * (1.0 - w)
	return y_step


## Der Block kommt wie im Film von vorn oben: anfangs nah an der Kamera, am Ende genau über der Zeile.
func _fall_lead(u: float) -> float:
	return 3.5 * pow(1.0 - u, 1.2)


func _update_entry() -> void:
	if _entry == null or _entry.loose:
		return
	if _rank >= 0:
		_entry.root.transform = _entry_pose_ranked()
	else:
		_entry.root.transform = _entry_pose_unranked()


func _entry_pose_ranked() -> Transform3D:
	var w := _entry.width
	var home := _row_pos(float(_rank))
	var upright := Basis(Vector3.BACK, PI * 0.5)
	if _t < _t_swing:
		var u := clampf((_t - _t_fall) / (_t_imp1 - _t_fall), 0.0, 1.0)
		var yaw := -0.6 * pow(1.0 - u, 1.5)
		var bottom := _fall_bottom(float(_rank), _rank < _count)
		return _block_xform(Vector3(HIT_X, bottom + w * 0.5, home.z + _fall_lead(u)), Basis(Vector3.UP, yaw) * upright)
	var c0 := Vector3(HIT_X, home.y + w * 0.5, home.z)
	var c1 := Vector3(0.0, home.y + HOVER + CAP * 0.5, home.z + HOVER_OUT)
	if _t < _t_hover:
		# Schwenk in die Waagerechte: der Block springt hoch und dreht sich um die Blickachse
		var u := (_t - _t_swing) / (_t_hover - _t_swing)
		var e := u * u * u * (u * (u * 6.0 - 15.0) + 10.0)
		var centre := c0.lerp(c1, e) + Vector3(0.0, 1.1 * sin(PI * u), 0.0)
		var rot := Basis(Vector3.RIGHT, HOVER_TILT * e) * Basis(Vector3.BACK, PI * 0.5 * (1.0 - e))
		return _block_xform(centre, rot)
	if _t < _t_drop:
		var u := (_t - _t_hover) / (_t_drop - _t_hover)
		return _block_xform(c1 + Vector3(0.0, 0.12 * u, 0.0), Basis(Vector3.RIGHT, HOVER_TILT))
	if _t < _t_imp2:
		var u := (_t - _t_drop) / (_t_imp2 - _t_drop)
		var centre := Vector3(0.0, lerpf(c1.y + 0.12, home.y + CAP * 0.5, u * u), lerpf(c1.z, home.z, 1.0 - (1.0 - u) * (1.0 - u)))
		return _block_xform(centre, Basis(Vector3.RIGHT, HOVER_TILT * (1.0 - u)))
	var b := (_t - _t_imp2) / 0.3
	var bounce := 0.09 * sin(PI * b) * (1.0 - b) if b < 1.0 else 0.0
	return Transform3D(Basis.IDENTITY, home + Vector3(0.0, bounce, 0.0))


func _prepare_tumble() -> void:
	var last := float(maxi(_count - 1, 0))
	var home := _row_pos(last)
	var w := _entry.width
	var top := home.y + (CAP if _count > 0 else 0.0)
	_tumble_from = _block_xform(Vector3(HIT_X, top + w * 0.5, home.z), Basis(Vector3.BACK, PI * 0.5))
	# Ziel: flach auf dem Boden vor der Treppe, Schrift nach oben
	var lying := Basis(Vector3.UP, 0.12) * Basis(Vector3.RIGHT, -PI * 0.5)
	var front := (MAX_ROWS - 0.5) * RUN
	var centre := Vector3(0.2, FLOOR_Y + DEPTH * 0.5 + 0.05, maxf(home.z, front) + 3.2)
	_tumble_to = Transform3D(lying, centre - lying * Vector3(0.0, CAP * 0.5, 0.0))
	var dur := 0.95
	var g := float(ProjectSettings.get_setting("physics/3d/default_gravity", 22.0))
	_tumble_v0 = (_tumble_to.origin.y - _tumble_from.origin.y + 0.5 * g * dur * dur) / dur


func _entry_pose_unranked() -> Transform3D:
	var last := float(maxi(_count - 1, 0))
	var home := _row_pos(last)
	var w := _entry.width
	var upright := Basis(Vector3.BACK, PI * 0.5)
	if _t < _t_imp1:
		var u := clampf((_t - _t_fall) / (_t_imp1 - _t_fall), 0.0, 1.0)
		var yaw := -0.6 * pow(1.0 - u, 1.5)
		var bottom := _fall_bottom(last, false) + (CAP if _count > 0 else 0.0)
		return _block_xform(Vector3(HIT_X, bottom + w * 0.5, home.z + _fall_lead(u)), Basis(Vector3.UP, yaw) * upright)
	# Abprall: Wurfparabel nach vorn, dabei kippt der Block flach auf den Boden
	var dur := _t_ground - _t_imp1
	var tau := clampf(_t - _t_imp1, 0.0, dur)
	var u := tau / dur
	var g := float(ProjectSettings.get_setting("physics/3d/default_gravity", 22.0))
	var origin := _tumble_from.origin.lerp(_tumble_to.origin, u)
	origin.y = _tumble_from.origin.y + _tumble_v0 * tau - 0.5 * g * tau * tau
	var q := _tumble_from.basis.get_rotation_quaternion().slerp(_tumble_to.basis.get_rotation_quaternion(), u * u * (3.0 - 2.0 * u))
	return Transform3D(Basis(q), origin)


# --- Zeilen rutschen, zerfallen, setzen sich neu zusammen ---------------

func _start_hops() -> void:
	# Alle Zeilen unter dem neuen Eintrag rutschen eine Stufe tiefer. Die letzte fällt aus der Tabelle.
	for k in range(_rank + 1, _count):
		var row := _rows[k]
		var t0 := _t_imp2 + 0.04 * float(k - _rank)
		if k + 1 >= MAX_ROWS:
			_scatter_row(row, row.root.position + Vector3(0.0, 0.3, -1.2), 0.55)
			continue
		_hops.append({"row": row, "from": float(k), "to": float(k + 1), "t0": t0})


func _update_hops() -> void:
	for i in range(_hops.size() - 1, -1, -1):
		var hop: Dictionary = _hops[i]
		var row: Row = hop.row
		var u := clampf((_t - float(hop.t0)) / 0.34, 0.0, 1.0)
		var e := u * u * (3.0 - 2.0 * u)
		var f := lerpf(float(hop.from), float(hop.to), e)
		row.root.position = _row_pos(f) + Vector3(0.0, 0.35 * sin(PI * u), 0.0)
		row.rank = f
		_paint_row(row)
		if u >= 1.0:
			_hops.remove_at(i)


func _scatter_row(row: Row, origin: Vector3, power: float) -> void:
	row.loose = true
	for body in row.letters:
		var xf := body.global_transform
		body.top_level = true
		body.global_transform = xf
		body.collision_layer = LAYER_DEBRIS
		body.collision_mask = _debris_mask
		body.freeze = false
		body.sleeping = false
		var d := xf.origin - origin
		var side := signf(d.x) if absf(d.x) > 0.05 else _rng.randf_range(-1.0, 1.0)
		var near := exp(-absf(d.x) / 1.8)
		var v := Vector3(
			side * (2.0 + 5.5 * near) + _rng.randf_range(-1.0, 1.0),
			2.5 + 5.5 * near + _rng.randf_range(0.0, 2.5),
			1.4 + _rng.randf_range(0.0, 2.2))
		body.linear_velocity = v * power
		body.angular_velocity = Vector3(_rng.randf_range(-7.0, 7.0), _rng.randf_range(-5.0, 5.0), _rng.randf_range(-8.0, 8.0)) * power
		_loose.append(body)


func _start_reassembly() -> void:
	# Die getroffene Zeile bleibt in der Tabelle, nur einen Platz tiefer: ihre Buchstaben fliegen
	# von dort, wo sie gerade liegen, an ihren Platz auf der nächsten Stufe.
	if _rank >= _count or _rank + 1 >= MAX_ROWS:
		return
	var row := _rows[_rank]
	row.rank = float(_rank + 1)
	row.root.position = _row_pos(row.rank)
	_paint_row(row)
	_reasm_row = row
	for i in row.letters.size():
		var body := row.letters[i]
		var from := body.global_transform
		body.freeze = true
		body.collision_layer = 0
		body.collision_mask = 0
		var t0 := _t + 0.035 * float(i)
		var to := row.root.global_transform * row.homes[i]
		_flights.append({"body": body, "from": from, "to": to, "t0": t0, "dur": 0.55})
		_reasm_end = t0 + 0.55


func _update_flights() -> void:
	for i in range(_flights.size() - 1, -1, -1):
		var fl: Dictionary = _flights[i]
		var body: RigidBody3D = fl.body
		var from: Transform3D = fl.from
		var to: Transform3D = fl.to
		var u := clampf((_t - float(fl.t0)) / float(fl.dur), 0.0, 1.0)
		var e := 1.0 - pow(1.0 - u, 3.0)
		var pos := from.origin.lerp(to.origin, e) + Vector3(0.0, 0.9 * sin(PI * u), 0.6 * sin(PI * u))
		var q := from.basis.get_rotation_quaternion().slerp(to.basis.get_rotation_quaternion(), e)
		body.global_transform = Transform3D(Basis(q), pos)
		if u >= 1.0:
			_flights.remove_at(i)
	if _reasm_row != null and _flights.is_empty() and _t >= _reasm_end:
		# Zurück in die Zeile hängen, ab jetzt wieder ein fester Teil der Tabelle
		var row := _reasm_row
		_reasm_row = null
		row.loose = false
		for i in row.letters.size():
			var body := row.letters[i]
			body.top_level = false
			body.transform = row.homes[i]
			body.collision_layer = LAYER_ROWS
		_shake = maxf(_shake, 0.12)


## Jedes Zeichen einer stehenden Zeile sitzt exakt auf seinem Platz, egal was die Physik zuletzt meldete.
func _hold_rows() -> void:
	for row in _rows:
		_hold_row(row)
	_hold_row(_entry)


func _hold_row(row: Row) -> void:
	if row == null or row.loose:
		return
	for i in row.letters.size():
		var body := row.letters[i]
		if not body.transform.is_equal_approx(row.homes[i]):
			body.transform = row.homes[i]


func _update_flash(delta: float) -> void:
	_flash = maxf(0.0, _flash - delta * 2.2)
	if _entry == null:
		return
	var amount := _flash
	if _rank >= 0 and _t > _t_final:
		# Im Schlussbild pulsiert der eigene Eintrag leicht
		amount = maxf(amount, 0.16 + 0.16 * sin((_t - _t_final) * 5.0))
	for mat in _entry.mats:
		mat.set_shader_parameter("flash", amount)


# --- Kamera -------------------------------------------------------------

func _row_pos(rank: float) -> Vector3:
	return Vector3(0.0, -rank * RISE + BASE_LIFT, rank * RUN)


## Hält die Kamera über dem Boden, auch wenn die Sicht für die untersten Zeilen sehr tief liegt.
func _view(f: float, offset: Vector3, look: Vector3) -> Array[Vector3]:
	var s := _row_pos(f)
	var pos := s + offset
	pos.y = maxf(pos.y, FLOOR_Y + 0.6)
	return [pos, s + look]


## Totale: etwa fünf Zeilen, tiefe Kamera mit Blick nach oben, die Säulen stürzen zusammen.
func _view_wide(f: float) -> Array[Vector3]:
	return _view(f, Vector3(-0.4, -2.2, 11.0), Vector3(0.0, 0.5, 0.0))


## Totale mit Blick weit nach oben: die Tabelle steht im unteren Bilddrittel, darüber kommt der Block herab.
func _view_fall(f: float) -> Array[Vector3]:
	return _view(f, Vector3(-0.4, -2.2, 11.0), Vector3(0.0, 2.2, 0.0))


## Nah an einer Zeile, wie die Großaufnahme im Film (lange Brennweite).
func _view_close(f: float) -> Array[Vector3]:
	return _view(f, Vector3(-0.25, -0.8, 7.8), Vector3(0.0, 1.45, 0.0))


## Blick nach oben auf den schwebenden Block.
func _view_up(f: float) -> Array[Vector3]:
	return _view(f, Vector3(-0.2, -1.2, 7.6), Vector3(0.0, 1.3, 2.4))


## Schlussbild: vier Zeilen gut lesbar, darüber Sockel und Säulen.
func _view_table(f: float) -> Array[Vector3]:
	return _view(f, Vector3(-0.4, -1.9, 9.5), Vector3(0.0, 0.3, 0.0))


func _view_medium(f: float) -> Array[Vector3]:
	return _view(f, Vector3(-0.3, -1.6, 9.0), Vector3(0.0, 0.0, 0.0))


func _view_ground() -> Array[Vector3]:
	var front := (MAX_ROWS - 0.5) * RUN
	return [Vector3(-1.2, FLOOR_Y + 1.5, front + 10.5), Vector3(0.0, FLOOR_Y + 1.3, front + 1.5)]


func _top_focus() -> float:
	return clampf(float(_count) * 0.5 - 0.5, 0.6, 1.5)


func _camera_goal() -> Array:
	var top := _top_focus()
	var view: Array[Vector3] = _view_fall(top)
	var fov := 46.0
	var rate := 3.0
	var target := float(_rank if _rank >= 0 else maxi(_count - 1, 0))
	if _t < _t_imp1 - 0.75:
		# Die Totale wandert mit dem fallenden Block die Treppe hinab
		var bottom := _fall_bottom(target, false)
		var f := clampf(-bottom / RISE + 1.5, top, maxf(top, target))
		view = _view_fall(f)
		rate = 2.4
	elif _rank >= 0:
		if _t < _t_swing:
			view = _view_close(target)
			rate = 6.0
			fov = 38.0
		elif _t < _t_drop + 0.08:
			view = _view_up(target)
			rate = 4.0
			fov = 50.0
		elif _t < _t_final:
			view = _view_medium(target)
			rate = 4.0
			fov = 46.0
		else:
			# Schlussbild: die Spitze der Tabelle, bei hinteren Plätzen so tief, dass der eigene Eintrag im Bild ist
			view = _view_table(maxf(minf(top, 1.3), target - 1.0))
			rate = 2.5
	else:
		if _t < _t_crane:
			view = _view_ground()
			rate = 4.0
		else:
			view = _view_table(minf(top, 1.3))
			rate = 1.6
	return [view[0], view[1], fov, rate]


func _update_camera(delta: float) -> void:
	var goal := _camera_goal()
	var pos: Vector3 = goal[0]
	var look: Vector3 = goal[1]
	if not _cam_ready:
		_cam_pos = pos
		_cam_look = look
		if _rank >= 0 and _rank <= 3 and _count > 5:
			# Auftakt: die Kamera steigt von den unteren Plätzen zur Spitze der Tabelle
			var low := _view_wide(float(_count) - 3.0)
			_cam_pos = low[0]
			_cam_look = low[1]
		_cam_fov = float(goal[2])
		_cam_ready = true
	else:
		var k := 1.0 - exp(-float(goal[3]) * delta)
		_cam_pos = _cam_pos.lerp(pos, k)
		_cam_look = _cam_look.lerp(look, k)
		_cam_fov = lerpf(_cam_fov, float(goal[2]), k)
	_shake *= exp(-5.0 * delta)
	# Leichtes Treiben, damit das Standbild lebt, plus Erschütterung
	var drift := Vector3(sin(_t * 0.43) * 0.22, sin(_t * 0.31 + 1.0) * 0.1, 0.0)
	var jolt := Vector3(sin(_t * 71.0), sin(_t * 53.0 + 2.0), sin(_t * 37.0 + 4.0)) * _shake
	_cam.position = _cam_pos + drift + jolt
	_cam.fov = _cam_fov
	_cam.look_at(_cam_look + jolt * 0.4, Vector3.UP)
	_cam.rotate_object_local(Vector3.BACK, sin(_t * 59.0) * _shake * 0.05)


# --- Schrift ------------------------------------------------------------

func _row_text(pilot: String, score: int) -> String:
	return "%s-%s" % [pilot.to_upper(), Game.format_score(score)]


func _measure_font() -> void:
	var probe := TextMesh.new()
	probe.font = _font
	probe.font_size = FONT_SIZE
	probe.pixel_size = 1.0
	probe.depth = 1.0
	probe.text = "H"
	var box := probe.get_aabb()
	_pixel_size = CAP / maxf(box.size.y, 1.0)
	_baseline = -box.position.y * _pixel_size


func _glyph(ch: String) -> Dictionary:
	if _glyphs.has(ch):
		return _glyphs[ch]
	var mesh := TextMesh.new()
	mesh.font = _font
	mesh.font_size = FONT_SIZE
	mesh.pixel_size = _pixel_size
	mesh.depth = DEPTH
	mesh.curve_step = 1.0
	mesh.text = ch
	var box := mesh.get_aabb()
	var shape := BoxShape3D.new()
	shape.size = Vector3(maxf(box.size.x * 0.94, 0.12), maxf(box.size.y * 0.97, 0.12), DEPTH)
	var glyph := {"mesh": mesh, "box": box, "shape": shape}
	_glyphs[ch] = glyph
	return glyph


func _palette(row: Row, frac: float) -> Array[Color]:
	var face: Color
	if row.fresh:
		face = NEW_LEFT.lerp(NEW_RIGHT, frac)
	else:
		var k := pow(clampf(row.rank / float(MAX_ROWS - 1), 0.0, 1.0), 0.8)
		face = TOP_LEFT.lerp(TOP_RIGHT, frac).lerp(LOW_LEFT.lerp(LOW_RIGHT, frac), k)
	var side := Color(face.r * 0.26, face.g * 0.17, face.b * 0.15)
	return [face, side]


func _paint_row(row: Row) -> void:
	for i in row.mats.size():
		var colors := _palette(row, row.fracs[i])
		row.mats[i].set_shader_parameter("face_color", colors[0])
		row.mats[i].set_shader_parameter("side_color", colors[1])


## Baut eine Zeile aus einem Körper je Zeichen. Die Abstände kommen aus der Schrift (mit Kerning),
## damit die Zeile wie ein Wort aussieht.
func _make_row(text: String, rank: float, fresh: bool) -> Row:
	var row := Row.new()
	row.text = text
	row.rank = rank
	row.fresh = fresh
	row.root = Node3D.new()
	add_child(row.root)
	var scale_px := _pixel_size
	var total := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x * scale_px
	row.width = total
	var bounce := PhysicsMaterial.new()
	bounce.friction = 0.8
	bounce.bounce = 0.22
	for i in text.length():
		var ch := text[i]
		if ch == " ":
			continue
		var left := _font.get_string_size(text.substr(0, i), HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x * scale_px if i > 0 else 0.0
		var right := _font.get_string_size(text.substr(0, i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x * scale_px
		var glyph := _glyph(ch)
		var box: AABB = glyph.box
		var centre := box.get_center()
		# Das Glyphennetz ist um seine Laufweite zentriert, die Grundlinie liegt bei -_baseline
		var mesh_origin := Vector3((left + right) * 0.5 - total * 0.5, _baseline, 0.0)
		var body := RigidBody3D.new()
		# Statisch eingefroren: so meldet die Physik nichts zurück und der Körper folgt exakt seiner Zeile
		body.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
		body.freeze = true
		body.mass = 1.0
		body.continuous_cd = true
		body.angular_damp = 0.5
		body.physics_material_override = bounce
		body.collision_layer = LAYER_ROWS
		body.collision_mask = 0
		var home := Transform3D(Basis.IDENTITY, mesh_origin + centre)
		body.transform = home
		var col := CollisionShape3D.new()
		col.shape = glyph.shape
		body.add_child(col)
		var mi := MeshInstance3D.new()
		mi.mesh = glyph.mesh
		mi.position = -centre
		var mat := ShaderMaterial.new()
		mat.shader = _letter_shader
		mi.material_override = mat
		body.add_child(mi)
		row.root.add_child(body)
		row.letters.append(body)
		row.homes.append(home)
		row.mats.append(mat)
		row.fracs.append(clampf((home.origin.x + total * 0.5) / maxf(total, 0.01), 0.0, 1.0))
	_paint_row(row)
	return row


# --- Kulisse ------------------------------------------------------------

func _build_sky_and_light() -> void:
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = load(SKY_SHADER)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.66, 0.80)
	env.ambient_light_energy = 0.5
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.fog_enabled = true
	env.fog_light_color = Color(0.70, 0.82, 0.95)
	env.fog_density = 0.006
	env.fog_sky_affect = 0.0
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.light_energy = 1.0
	sun.basis = Basis.looking_at(Vector3(-0.42, -0.72, -0.55).normalized(), Vector3.UP)
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 42.0
	sun.shadow_bias = 0.06
	sun.shadow_normal_bias = 1.2
	add_child(sun)


func _stone(base: Color, streaks: float, seed_value: float, flutes: float = 0.0, stain: Color = Color(0.07, 0.07, 0.10)) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = _stone_shader
	mat.set_shader_parameter("base_color", base)
	mat.set_shader_parameter("stain_color", stain)
	mat.set_shader_parameter("streaks", streaks)
	mat.set_shader_parameter("flutes", flutes)
	mat.set_shader_parameter("seed", seed_value)
	return mat


## Steinquader mit dickem, festem Stoßkörper. lo und hi sind gegenüberliegende Ecken.
func _block(lo: Vector3, hi: Vector3, mat: Material, solid: bool = true) -> void:
	var size := (hi - lo).abs()
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = (lo + hi) * 0.5
	add_child(mi)
	if not solid:
		return
	var body := StaticBody3D.new()
	body.collision_layer = LAYER_STONE
	body.collision_mask = 0
	body.position = mi.position
	var shape := BoxShape3D.new()
	shape.size = size
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	add_child(body)


func _column(pos: Vector3, radius: float, height: float, mat: Material) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius * 0.94
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 28
	mesh.rings = 1
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos + Vector3(0.0, height * 0.5, 0.0)
	add_child(mi)


func _build_set() -> void:
	var half := STAIR_W * 0.5
	var deep := FLOOR_Y - 3.0
	var step_mat := _stone(Color(0.23, 0.21, 0.24), 0.7, 1.0)
	# Treppe: jede Stufe ist ein massiver Block bis unter den Boden, nichts kann hindurchfallen
	for i in MAX_ROWS:
		var top := -float(i) * RISE
		var back := (float(i) - 0.5) * RUN if i > 0 else STAIR_BACK
		_block(Vector3(-half, deep, back), Vector3(half, top, (float(i) + 0.5) * RUN), step_mat)
	# Boden vor der Treppe
	var floor_mat := _stone(Color(0.40, 0.38, 0.38), 0.0, 2.0)
	_block(Vector3(-34.0, deep, -12.0), Vector3(34.0, FLOOR_Y, 46.0), floor_mat)

	# Zwei Sockel mit dunklen, kannelierten Säulen hinter dem ersten Platz (wie im Film)
	var plinth_mat := _stone(Color(0.31, 0.32, 0.39), 1.0, 3.0)
	var shaft_mat := _stone(Color(0.15, 0.19, 0.30), 0.6, 4.0, 14.0, Color(0.01, 0.02, 0.05))
	for side: float in [-1.0, 1.0]:
		var x0 := side * 0.42
		var x1 := side * 3.75
		_block(Vector3(minf(x0, x1), 0.0, -3.0), Vector3(maxf(x0, x1), 2.5, -0.5), plinth_mat)
		_column(Vector3((x0 + x1) * 0.5, 2.5, -1.75), 1.1, 70.0, shaft_mat)

	# Große, helle Säulen außen und weitere in der Tiefe
	var pale_mat := _stone(Color(0.46, 0.43, 0.40), 1.0, 5.0, 12.0, Color(0.07, 0.06, 0.07))
	var far_mat := _stone(Color(0.24, 0.28, 0.40), 0.6, 6.0, 12.0, Color(0.04, 0.05, 0.10))
	_column(Vector3(-10.5, FLOOR_Y, -2.5), 1.9, 90.0, pale_mat)
	_column(Vector3(10.8, FLOOR_Y, -4.0), 1.9, 90.0, pale_mat)
	_column(Vector3(-19.0, FLOOR_Y, -16.0), 2.2, 110.0, far_mat)
	_column(Vector3(18.0, FLOOR_Y, -18.0), 2.2, 110.0, far_mat)
	_column(Vector3(-5.5, FLOOR_Y, -24.0), 2.2, 120.0, far_mat)
	_column(Vector3(7.0, FLOOR_Y, -27.0), 2.2, 120.0, far_mat)

	# Steinblöcke links (hell) und rechts (dunkel) neben der Treppe, abgetreppt
	var left_mat := _stone(Color(0.60, 0.55, 0.45), 0.9, 7.0)
	var right_mat := _stone(Color(0.26, 0.26, 0.31), 0.8, 8.0)
	for k in 4:
		var top := -float(k * 2) * RISE + 0.7 - 0.35 * float(k % 2)
		var z0 := (float(k * 2) - 0.5) * RUN - (5.0 if k == 0 else 0.0)
		var z1 := (float(k * 2) + 1.5) * RUN
		_block(Vector3(-half - 4.2, deep, z0), Vector3(-half - 0.25, top, z1), left_mat)
		_block(Vector3(half + 0.25, deep, z0 + 0.4), Vector3(half + 4.6, top - 0.5, z1 + 0.4), right_mat)


func _spawn_chips(pos: Vector3, amount: int) -> void:
	var mat := _stone(Color(0.62, 0.60, 0.60), 0.0, 9.0)
	for i in amount:
		var s := _rng.randf_range(0.14, 0.24)
		var mesh := BoxMesh.new()
		mesh.size = Vector3(s, s * _rng.randf_range(0.6, 1.0), s * _rng.randf_range(0.7, 1.3))
		var shape := BoxShape3D.new()
		shape.size = mesh.size
		var body := RigidBody3D.new()
		body.mass = 0.2
		body.continuous_cd = true
		body.collision_layer = LAYER_DEBRIS
		body.collision_mask = LAYER_STONE | LAYER_ROWS | LAYER_ENTRY
		var col := CollisionShape3D.new()
		col.shape = shape
		body.add_child(col)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = mat
		body.add_child(mi)
		add_child(body)
		body.global_position = pos + Vector3(_rng.randf_range(-1.6, 1.6), _rng.randf_range(0.0, 0.4), _rng.randf_range(-0.1, 0.3))
		body.linear_velocity = Vector3(_rng.randf_range(-4.0, 4.0), _rng.randf_range(3.0, 8.0), _rng.randf_range(0.8, 4.0))
		body.angular_velocity = Vector3(_rng.randf_range(-12.0, 12.0), _rng.randf_range(-12.0, 12.0), _rng.randf_range(-12.0, 12.0))
		_loose.append(body)


# --- Hinweis "nicht platziert" ------------------------------------------

func _build_label(text: String) -> void:
	# Bauchbinde am unteren Bildrand, damit der Hinweis vor jedem Hintergrund lesbar ist
	var layer := CanvasLayer.new()
	add_child(layer)
	_label = Label.new()
	_label.text = "%s   NOT RANKED" % text
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.add_theme_font_override("font", _font)
	_label.add_theme_font_size_override("font_size", 30)
	_label.add_theme_color_override("font_color", Color(1.0, 0.62, 0.18))
	var band := StyleBoxFlat.new()
	band.bg_color = Color(0.05, 0.03, 0.04, 0.82)
	_label.add_theme_stylebox_override("normal", band)
	_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_label.offset_top = -46.0
	_label.offset_bottom = 0.0
	_label.visible = false
	layer.add_child(_label)
