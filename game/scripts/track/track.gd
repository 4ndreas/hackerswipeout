@tool
class_name Track
extends Path3D
## Der Track: eine Kurve (Path3D), aus der Bahn, Banden, Tunnel und Stützen als Mesh erzeugt werden.
##
## Alles im Spiel rechnet im "Track-Raum":
##   s       = Strecke entlang der Mittellinie in Metern
##   lateral = Versatz nach rechts in Metern (0 = Mitte)
##   height  = Höhe über der Fahrbahn in Metern
## frame_at(s) liefert das zugehörige Koordinatensystem in Weltkoordinaten.
##
## Im Editor: Kurvenpunkte verschieben, Neigung über "Tilt" pro Punkt. Das Mesh baut sich neu.

signal rebuilt

const SAMPLE_STEP := 2.0

@export_group("Querschnitt")
@export var half_width := 9.0: set = _set_half_width
@export var curb_width := 1.3: set = _set_curb_width
@export var wall_height := 2.6: set = _set_wall_height
@export var wall_out := 2.4: set = _set_wall_out
@export var hull_depth := 1.6: set = _set_hull_depth

@export_group("Tunnel")
## Je Eintrag ein Tunnel: x = Start-Strecke, y = End-Strecke in Metern.
@export var tunnels: Array[Vector2] = []: set = _set_tunnels
@export var tunnel_height := 8.5: set = _set_tunnel_height

@export_group("Mesh")
@export var ring_step := 4.0: set = _set_ring_step
@export var chunk_length := 200.0
@export var support_spacing := 96.0
@export var support_depth := 70.0
@export_tool_button("Mesh neu bauen") var rebuild_action: Callable = rebuild

var _pos := PackedVector3Array()
var _right := PackedVector3Array()
var _up := PackedVector3Array()
var _fwd := PackedVector3Array()
var _curv := PackedFloat32Array()
var _length := 0.0
var _dirty := false
var _materials: Dictionary = {}


func _set_half_width(v: float) -> void:
	half_width = v
	_queue_rebuild()

func _set_curb_width(v: float) -> void:
	curb_width = v
	_queue_rebuild()

func _set_wall_height(v: float) -> void:
	wall_height = v
	_queue_rebuild()

func _set_wall_out(v: float) -> void:
	wall_out = v
	_queue_rebuild()

func _set_hull_depth(v: float) -> void:
	hull_depth = v
	_queue_rebuild()

func _set_tunnels(v: Array[Vector2]) -> void:
	tunnels = v
	_queue_rebuild()

func _set_tunnel_height(v: float) -> void:
	tunnel_height = v
	_queue_rebuild()

func _set_ring_step(v: float) -> void:
	ring_step = maxf(1.0, v)
	_queue_rebuild()


func _ready() -> void:
	if not curve_changed.is_connected(_queue_rebuild):
		curve_changed.connect(_queue_rebuild)
	rebuild()


func _queue_rebuild() -> void:
	if _dirty or not is_inside_tree():
		return
	_dirty = true
	_deferred_rebuild.call_deferred()


func _deferred_rebuild() -> void:
	if _dirty:
		rebuild()


# --- Abfragen -----------------------------------------------------------

func length() -> float:
	return _length


## Koordinatensystem an Strecke s (Weltkoordinaten): X = rechts, Y = oben, -Z = Flugrichtung.
func frame_at(s: float) -> Transform3D:
	var local := local_frame_at(s)
	if is_inside_tree():
		return global_transform * local
	return local


func local_frame_at(s: float) -> Transform3D:
	var n := _pos.size()
	if n < 2:
		return Transform3D.IDENTITY
	var f := clampf(s, 0.0, _length) / SAMPLE_STEP
	var i := mini(int(f), n - 2)
	var t := clampf(f - float(i), 0.0, 1.0)
	var p := _pos[i].lerp(_pos[i + 1], t)
	var fw := _fwd[i].lerp(_fwd[i + 1], t).normalized()
	var up := _up[i].lerp(_up[i + 1], t).normalized()
	var r := fw.cross(up).normalized()
	up = r.cross(fw).normalized()
	return Transform3D(Basis(r, up, -fw), p)


func to_world(s: float, lateral: float, height: float) -> Vector3:
	return frame_at(s) * Vector3(lateral, height, 0.0)


## Seitliche Krümmung in 1/m. Positiv = Kurve nach rechts.
func curvature_at(s: float) -> float:
	var n := _curv.size()
	if n < 2:
		return 0.0
	var f := clampf(s, 0.0, _length) / SAMPLE_STEP
	var i := mini(int(f), n - 2)
	return lerpf(_curv[i], _curv[i + 1], clampf(f - float(i), 0.0, 1.0))


func in_tunnel(s: float) -> bool:
	for t in tunnels:
		if s >= t.x and s <= t.y:
			return true
	return false


## Grobe Rückrechnung Weltpunkt -> Track-Raum. Sucht um einen Schätzwert herum.
func to_track(world_pos: Vector3, s_hint: float, search: float = 80.0) -> Vector3:
	var local := world_pos
	if is_inside_tree():
		local = global_transform.affine_inverse() * world_pos
	var n := _pos.size()
	if n < 2:
		return Vector3.ZERO
	var i0 := clampi(int((s_hint - search) / SAMPLE_STEP), 0, n - 1)
	var i1 := clampi(int((s_hint + search) / SAMPLE_STEP), 0, n - 1)
	var best := i0
	var best_d := INF
	for i in range(i0, i1 + 1):
		var d := _pos[i].distance_squared_to(local)
		if d < best_d:
			best_d = d
			best = i
	var rel := local - _pos[best]
	var s := float(best) * SAMPLE_STEP + rel.dot(_fwd[best])
	return Vector3(rel.dot(_right[best]), rel.dot(_up[best]), s)


# --- Aufbau -------------------------------------------------------------

func rebuild() -> void:
	_dirty = false
	_bake_frames()
	_build_meshes()
	rebuilt.emit()


func _bake_frames() -> void:
	_pos.clear()
	_right.clear()
	_up.clear()
	_fwd.clear()
	_curv.clear()
	_length = 0.0
	if curve == null or curve.point_count < 2:
		return
	_length = curve.get_baked_length()
	var n := int(ceil(_length / SAMPLE_STEP)) + 1
	_pos.resize(n)
	_right.resize(n)
	_up.resize(n)
	_fwd.resize(n)
	_curv.resize(n)
	for i in n:
		var s := minf(float(i) * SAMPLE_STEP, _length)
		var t := curve.sample_baked_with_rotation(s, true, true)
		var a := curve.sample_baked(maxf(s - 1.0, 0.0), true)
		var b := curve.sample_baked(minf(s + 1.0, _length), true)
		var fw := (b - a).normalized()
		var up := t.basis.y.normalized()
		var r := fw.cross(up).normalized()
		up = r.cross(fw).normalized()
		_pos[i] = t.origin
		_fwd[i] = fw
		_up[i] = up
		_right[i] = r
	for i in n:
		var j := mini(i + 1, n - 1)
		var k := maxi(i - 1, 0)
		var d := (_fwd[j] - _fwd[k]) / (float(j - k) * SAMPLE_STEP)
		_curv[i] = d.dot(_right[i])


func _material(kind: String) -> Material:
	if _materials.has(kind):
		return _materials[kind]
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/retro.gdshader")
	var tex_path := "res://assets/textures/track_%s.png" % kind
	if ResourceLoader.exists(tex_path):
		mat.set_shader_parameter("albedo_tex", load(tex_path))
	_materials[kind] = mat
	return mat


func _build_meshes() -> void:
	for child in get_children(true):
		if child.has_meta("track_generated"):
			remove_child(child)
			child.queue_free()
	if _pos.size() < 2:
		return
	var s0 := 0.0
	var index := 0
	while s0 < _length - 0.01:
		var s1 := minf(s0 + chunk_length, _length)
		var mi := MeshInstance3D.new()
		mi.name = "Chunk%03d" % index
		mi.mesh = _build_chunk(s0, s1)
		mi.set_meta("track_generated", true)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi, false, Node.INTERNAL_MODE_BACK)
		s0 = s1
		index += 1


func _build_chunk(s0: float, s1: float) -> ArrayMesh:
	var kinds := ["floor", "curb", "wall", "hull", "tunnel"]
	var tools: Dictionary = {}
	for kind: String in kinds:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		tools[kind] = st
	var used: Dictionary = {}

	var w := half_width
	var cw := curb_width
	var wo := w + wall_out
	var ledge := wo + 0.9
	var rings := maxi(1, int(ceil((s1 - s0) / ring_step)))
	for i in rings:
		var sa := s0 + (s1 - s0) * float(i) / float(rings)
		var sb := s0 + (s1 - s0) * float(i + 1) / float(rings)
		var fa := local_frame_at(sa)
		var fb := local_frame_at(sb)
		# Fahrbahn
		_strip(tools.floor, fa, fb, sa, sb, Vector2(-w + cw, 0), Vector2(w - cw, 0), 0.0, 2.0, 8.0, Color.WHITE, 1.0)
		# Warnstreifen links und rechts
		_strip(tools.curb, fa, fb, sa, sb, Vector2(-w, 0), Vector2(-w + cw, 0), 0.0, 1.0, 4.0, Color.WHITE, 1.0)
		_strip(tools.curb, fa, fb, sa, sb, Vector2(w - cw, 0), Vector2(w, 0), 1.0, 0.0, 4.0, Color.WHITE, 1.0)
		# Banden, schräg nach außen
		_strip(tools.wall, fa, fb, sa, sb, Vector2(-wo, wall_height), Vector2(-w, 0), 0.0, 1.0, 12.0, Color.WHITE, 1.0)
		_strip(tools.wall, fa, fb, sa, sb, Vector2(w, 0), Vector2(wo, wall_height), 1.0, 0.0, 12.0, Color.WHITE, 1.0)
		# Bandenkrone
		_strip(tools.curb, fa, fb, sa, sb, Vector2(-ledge, wall_height), Vector2(-wo, wall_height), 0.0, 1.0, 4.0, Color(0.8, 0.8, 0.8), 1.0)
		_strip(tools.curb, fa, fb, sa, sb, Vector2(wo, wall_height), Vector2(ledge, wall_height), 1.0, 0.0, 4.0, Color(0.8, 0.8, 0.8), 1.0)
		# Rumpf: Außenseiten und Unterseite
		_strip(tools.hull, fa, fb, sa, sb, Vector2(-ledge, -hull_depth), Vector2(-ledge, wall_height), 0.0, 1.0, 12.0, Color.WHITE, -1.0)
		_strip(tools.hull, fa, fb, sa, sb, Vector2(ledge, wall_height), Vector2(ledge, -hull_depth), 0.0, 1.0, 12.0, Color.WHITE, -1.0)
		_strip(tools.hull, fa, fb, sa, sb, Vector2(ledge, -hull_depth), Vector2(-ledge, -hull_depth), 0.0, 3.0, 12.0, Color(0.6, 0.6, 0.6), -1.0)
		used["floor"] = true
		used["curb"] = true
		used["wall"] = true
		used["hull"] = true
		# Tunnelröhre
		var mid := (sa + sb) * 0.5
		if in_tunnel(mid):
			var th := tunnel_height
			var pts := [
				Vector2(-wo, wall_height), Vector2(-wo, th * 0.62), Vector2(-w * 0.5, th),
				Vector2(w * 0.5, th), Vector2(wo, th * 0.62), Vector2(wo, wall_height),
			]
			for k in pts.size() - 1:
				var shade := Color.WHITE if k != 2 else Color(0.75, 0.75, 0.75)
				_strip(tools.tunnel, fa, fb, sa, sb, pts[k], pts[k + 1], float(k), float(k + 1), 12.0, shade, 1.0)
			used["tunnel"] = true

	# Stützpfeiler
	if support_spacing > 0.0:
		var first := ceilf(s0 / support_spacing) * support_spacing
		var sp := first
		while sp < s1:
			_support(tools.hull, sp)
			sp += support_spacing

	var mesh := ArrayMesh.new()
	for kind: String in kinds:
		if not used.has(kind):
			continue
		var st: SurfaceTool = tools[kind]
		st.commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, _material(kind))
	return mesh


## Ein Band zwischen zwei Querschnittspunkten (a, b in lateral/Höhe) von Ring A nach Ring B.
## inward = 1: Fläche zeigt zur Bahnmitte/nach oben, -1: nach außen.
func _strip(st: SurfaceTool, fa: Transform3D, fb: Transform3D, sa: float, sb: float,
		a: Vector2, b: Vector2, ua: float, ub: float, v_len: float, color: Color, inward: float) -> void:
	var p0 := fa * Vector3(a.x, a.y, 0.0)
	var p1 := fa * Vector3(b.x, b.y, 0.0)
	var p2 := fb * Vector3(b.x, b.y, 0.0)
	var p3 := fb * Vector3(a.x, a.y, 0.0)
	var normal := (p1 - p0).cross(p3 - p0).normalized()
	var center := (p0 + p1 + p2 + p3) * 0.25
	var probe := (fa.origin + fb.origin) * 0.5 + fa.basis.y * 2.0
	if (probe - center).dot(normal) * inward < 0.0:
		normal = -normal
	var va := sa / v_len
	var vb := sb / v_len
	var lin := color
	var verts := [p0, p1, p2, p0, p2, p3]
	var uvs := [Vector2(ua, va), Vector2(ub, va), Vector2(ub, vb), Vector2(ua, va), Vector2(ub, vb), Vector2(ua, vb)]
	for i in 6:
		st.set_normal(normal)
		st.set_color(lin)
		st.set_uv(uvs[i])
		st.add_vertex(verts[i])


func _support(st: SurfaceTool, s: float) -> void:
	var f := local_frame_at(s)
	var top := f.origin - f.basis.y * hull_depth
	var half := 1.6
	var fwd := Vector3(-f.basis.z.x, 0.0, -f.basis.z.z).normalized()
	if fwd.length_squared() < 0.01:
		return
	var side := fwd.cross(Vector3.UP).normalized()
	var corners := [
		top + (side * half + fwd * half), top + (side * half - fwd * half),
		top + (-side * half - fwd * half), top + (-side * half + fwd * half),
	]
	var down := Vector3.DOWN * support_depth
	var lin := Color(0.55, 0.55, 0.55)
	for i in 4:
		var a: Vector3 = corners[i]
		var b: Vector3 = corners[(i + 1) % 4]
		var normal := (b - a).cross(down).normalized()
		if normal.dot((a + b) * 0.5 - top) < 0.0:
			normal = -normal
		var quad := [a, b, b + down, a, b + down, a + down]
		var uvs := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 6), Vector2(0, 0), Vector2(1, 6), Vector2(0, 6)]
		for k in 6:
			st.set_normal(normal)
			st.set_color(lin)
			st.set_uv(uvs[k])
			st.add_vertex(quad[k])
