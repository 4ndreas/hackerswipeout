class_name Kit
extends RefCounted
## Werkzeugkasten: Materialien, Platzhalter-Körper und das Laden der Blender-Modelle.
##
## Modelle liegen als .glb unter res://assets/models/. Fehlt eine Datei, bauen die Objekte
## einen Platzhalter aus Quadern. Konvention für Modelle:
##   - Farben als Vertex-Farben (keine Texturen nötig)
##   - Vorderseite zeigt nach +Z (in Blender: -Y), Ursprung auf Fahrbahnhöhe in der Objektmitte
##   - Objekte, deren Name auf "_glow" endet, leuchten (keine Schattierung, kein Nebel)

const RETRO_SHADER := "res://shaders/retro.gdshader"
const GLOW_SHADER := "res://shaders/glow.gdshader"
const MODEL_DIR := "res://assets/models/"

static var _scene_cache: Dictionary = {}


static func retro_material(tint: Color = Color.WHITE, texture: Texture2D = null, emission: float = 0.0) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load(RETRO_SHADER)
	mat.set_shader_parameter("tint", tint)
	if texture != null:
		mat.set_shader_parameter("albedo_tex", texture)
	if emission > 0.0:
		mat.set_shader_parameter("emission", emission)
	return mat


static func glow_material(color: Color, intensity: float = 1.0, soft_edge: float = 0.0, stripes: float = 0.0) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load(GLOW_SHADER)
	mat.set_shader_parameter("color", color)
	mat.set_shader_parameter("intensity", intensity)
	mat.set_shader_parameter("soft_edge", soft_edge)
	mat.set_shader_parameter("stripes", stripes)
	return mat


static func texture(file: String) -> Texture2D:
	var path := "res://assets/textures/" + file
	if ResourceLoader.exists(path):
		return load(path)
	return null


## Quader mit Retro-Material. rotation in Grad.
static func box(size: Vector3, color: Color, position: Vector3 = Vector3.ZERO, rotation_deg: Vector3 = Vector3.ZERO,
		tex: Texture2D = null, emission: float = 0.0) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = position
	mi.rotation_degrees = rotation_deg
	mi.material_override = retro_material(color, tex, emission)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


static func glow_box(size: Vector3, color: Color, intensity: float = 1.0, position: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = position
	mi.material_override = glow_material(color, intensity)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


static func has_model(model: String) -> bool:
	return ResourceLoader.exists(MODEL_DIR + model + ".glb")


## Lädt ein Modell und ersetzt alle Materialien durch das Retro-Material (Vertex-Farben bleiben).
## Das Material hängt als Meta "retro_mat" am Wurzelknoten, z. B. für Trefferblitze.
static func model(model: String) -> Node3D:
	var path := MODEL_DIR + model + ".glb"
	if not _scene_cache.has(path):
		_scene_cache[path] = load(path) if ResourceLoader.exists(path) else null
	var scene: PackedScene = _scene_cache[path]
	if scene == null:
		return null
	var root := scene.instantiate() as Node3D
	if root == null:
		return null
	var mat := retro_material()
	var glow := retro_material(Color.WHITE, null, 1.4)
	glow.set_shader_parameter("shade_strength", 0.0)
	glow.set_shader_parameter("fog_amount", 0.35)
	root.set_meta("retro_mat", mat)
	root.set_meta("glow_mat", glow)
	_apply_materials(root, mat, glow)
	return root


static func _apply_materials(node: Node, mat: Material, glow: Material) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		mi.material_override = glow if String(mi.name).to_lower().contains("_glow") else mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Automatische Vereinfachung in der Ferne unterdrücken, sonst verschwinden Lampen und Kleinteile
		mi.lod_bias = 8.0
	for child in node.get_children():
		_apply_materials(child, mat, glow)


static func find_node(root: Node, prefix: String) -> Node3D:
	if root == null:
		return null
	if String(root.name).to_lower().begins_with(prefix.to_lower()) and root is Node3D:
		return root as Node3D
	for child in root.get_children():
		var hit := find_node(child, prefix)
		if hit != null:
			return hit
	return null


static func set_flash(root: Node, amount: float) -> void:
	if root == null:
		return
	for key: String in ["retro_mat", "glow_mat"]:
		if root.has_meta(key):
			(root.get_meta(key) as ShaderMaterial).set_shader_parameter("flash", amount)


## Punkte immer auf Hunderter runden.
static func hundreds(value: float) -> int:
	return int(round(value / 100.0)) * 100
