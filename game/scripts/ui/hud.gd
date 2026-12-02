extends Control
## Bord-HUD im Stil der grünen Vektoranzeige aus dem Film (Hackers, 1995).
##
## Aufbau wie im Film: festes Fadenkreuz in der Bildmitte, links davon die Tempo-Skala, rechts die
## Schild-Skala, oben links der Pilotenname, oben in der Mitte ARM_n, oben rechts der Punktezähler,
## unten zwei Lampen (LOCK und WARN). Dazu kommen Dinge, die der Film nicht zeigt: Leben,
## Aufgabenanzeige, Meldungen, Punkte-Einblendungen und Vollbild-Effekte.
##
## Gezeichnet wird in 640 x 360 mit ganzen Pixeln und ohne Kantenglättung. Das Grün wird wie im
## Film halb additiv über das Bild gelegt (über Rot wirkt es gelbgrün). Dafür sorgt LINE_SHADER.
## Das HUD liest nur aus dem Autoload Game und verändert dort nichts.

const HudFont := preload("res://scripts/ui/hud_font.gd")
const HudSprites := preload("res://scripts/ui/hud_sprites.gd")

const GREEN := Color(0.25, 1.0, 0.38)
const LIME := Color(0.85, 1.0, 0.3)
const ALERT := Color(1.0, 0.48, 0.1)
const ALERT_HOT := Color(1.0, 0.92, 0.7)     ## Aufblitzen von Warnmeldungen

const NAME_FONT_PATH := "res://assets/fonts/anton.ttf"
const NAME_FONT_SIZE := 26           ## ergibt 22 Pixel hohe Großbuchstaben
const NAME_STRETCH := 2.0            ## die Schrift im Film ist etwa doppelt so breit wie Anton

# Maße in Pixeln des 640 x 360 Bildes, bezogen auf die Bildmitte
## Abstand der beiden Skalen von der Bildmitte. Wie im Film bei rund 30 und 70 Prozent der Bildbreite,
## also knapp außerhalb der mittleren Monitorspalte der 3 x 3 Videowand (Stege bei 213 und 427).
const SCALE_DX := 126
const SCALE_LENGTH := 138            ## die Skalen enden unten auf Höhe des Fadenkreuzes
const TICK_NEAR := 57                ## waagerechte Striche neben dem Fadenkreuz
const TICK_FAR := 76
const LAMP_DY := 92                  ## Lampen knapp über dem Armaturenbrett
const MARGIN := 12

const LOW_SHIELD := 30.0
const GATE_WARN_DISTANCE := 260.0
const FLASH_TIME := 0.3
const DAMAGE_TIME := 0.55
const POPUP_TIME := 1.1
const POPUP_COUNT := 12
const MESSAGE_TYPE_SPEED := 48.0     ## Zeichen pro Sekunde beim Einblenden
const MESSAGE_Y := 78

## Halb additive Mischung wie im Film: Über dunklem und rotem Hintergrund addiert sich das Grün zum Bild
## (über Rot wirkt es gelbgrün). Über hellem Hintergrund wird das Bild unter den Linien abgedunkelt,
## damit sie lesbar bleiben. Dafür liest der Shader das bisher gezeichnete Bild.
const LINE_SHADER := "
shader_type canvas_item;
render_mode unshaded;
uniform sampler2D screen_tex : hint_screen_texture, filter_nearest;
uniform float gain = 1.0;
uniform float band_y = -100.0;
void fragment() {
	vec4 c = COLOR;
	vec3 bg = texture(screen_tex, SCREEN_UV).rgb;
	// alike: Hintergrund ähnelt der Linienfarbe, light: Hintergrund ist hell
	float alike = dot(bg, c.rgb) / max(0.001, dot(c.rgb, vec3(1.0)));
	float light = smoothstep(0.2, 0.62, dot(bg, vec3(0.3, 0.5, 0.2)));
	float cover = max(light, smoothstep(0.2, 0.62, alike));
	float band = 1.0 + 0.1 * (1.0 - smoothstep(0.0, 14.0, abs(FRAGCOORD.y - band_y)));
	vec3 lit = c.rgb * gain * band * mix(1.0, 0.84, light) + bg * mix(0.6, 0.08, cover);
	COLOR = vec4(lit, c.a);
}
"

## Bildblitz (rein additiv) und roter Randschleier bei Treffern.
const FX_SHADER := "
shader_type canvas_item;
render_mode blend_premul_alpha, unshaded;
uniform vec3 flash_rgb = vec3(0.0);
uniform vec3 edge_rgb = vec3(1.0, 0.1, 0.04);
uniform float edge_amount = 0.0;
void fragment() {
	vec2 v = UV * 2.0 - 1.0;
	float e = smoothstep(0.6, 1.3, length(v * vec2(0.92, 1.0))) * edge_amount;
	e *= 0.78 + 0.22 * step(1.0, mod(FRAGCOORD.y, 2.0));
	COLOR = vec4(flash_rgb + edge_rgb * e, e * 0.4);
}
"

static var _name_font: FontVariation = null
static var _line_shader: Shader = null
static var _fx_shader: Shader = null

var _sprites: Texture2D
var _line_mat: ShaderMaterial
var _fx: ColorRect
var _fx_mat: ShaderMaterial
var _rng := RandomNumberGenerator.new()
var _time := 0.0

# Punktezähler
var _score_shown := 0.0
var _score_glow := 0.0

# ARM, Leben, Schild
var _rockets_seen := -1
var _arm_text := ""
var _name_shown := ""
var _name_chars: Array[String] = []
var _name_x := PackedFloat32Array()
var _arm_flash := 0.0
var _lives_seen := -1
var _lives_flash := 0.0
var _shield_hit := 0.0

# Zielaufschaltung
var _lock_id := 0
var _lock_age := 0.0

# Meldung
var _msg_text := ""
var _msg_second := ""                ## zweite Zeile, wenn die Meldung nicht zwischen die Skalen passt
var _msg_font := 0
var _msg_kind := ""
var _msg_age := 0.0
var _msg_duration := 0.0

# Punkte-Einblendungen (fester Vorrat, wird reihum überschrieben)
var _pop_text: Array[String] = []
var _pop_pos := PackedVector2Array()
var _pop_age := PackedFloat32Array()
var _pop_good := PackedByteArray()
var _pop_next := 0

# Vollbild-Effekte
var _flash_color := Color.BLACK
var _flash_left := 0.0
var _damage_pulse := 0.0
var _damage_peak := 0.0

# Aufgabe
var _task_active := false
var _task_title := ""
var _task_dist_max := 0.0
var _task_wait := 0                  ## Frames, bis Game.task_distance zur neuen Aufgabe gehört
var _task_done_age := -1.0
var _dist_shown := -1
var _dist_text := ""

# Lebendigkeit
var _horizon := Vector2.RIGHT
var _jitter := 0.0
var _jitter_wait := 3.0
var _jitter_left := 0.0
var _gain := 1.0
var _gain_wait := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_rng.seed = 1995
	HudFont.ensure()
	_sprites = HudSprites.texture()
	_load_name_font()

	if _line_shader == null:
		_line_shader = Shader.new()
		_line_shader.code = LINE_SHADER
		_fx_shader = Shader.new()
		_fx_shader.code = FX_SHADER
	_line_mat = ShaderMaterial.new()
	_line_mat.shader = _line_shader
	material = _line_mat

	_fx = ColorRect.new()
	_fx.name = "Fx"
	_fx.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx.show_behind_parent = true
	_fx.visible = false
	_fx_mat = ShaderMaterial.new()
	_fx_mat.shader = _fx_shader
	_fx.material = _fx_mat
	add_child(_fx)

	_pop_text.resize(POPUP_COUNT)
	_pop_pos.resize(POPUP_COUNT)
	_pop_age.resize(POPUP_COUNT)
	_pop_good.resize(POPUP_COUNT)
	for i in POPUP_COUNT:
		_pop_text[i] = ""
		_pop_age[i] = -1.0

	_take_over_state()
	Game.run_started.connect(_on_run_started)
	Game.rockets_changed.connect(_on_rockets_changed)
	Game.lives_changed.connect(_on_lives_changed)
	Game.player_damaged.connect(_on_player_damaged)
	Game.message.connect(_on_message)
	Game.points_awarded.connect(_on_points_awarded)
	Game.screen_flash.connect(_on_screen_flash)
	Game.task_changed.connect(_on_task_changed)
	Game.lock_changed.connect(_on_lock_changed)


func _load_name_font() -> void:
	if _name_font != null or not ResourceLoader.exists(NAME_FONT_PATH):
		return
	var base := load(NAME_FONT_PATH) as FontFile
	if base == null:
		return
	# eigene Kopie ohne Kantenglättung, die Schrift der anderen Szenen bleibt unberührt
	var copy := base.duplicate() as FontFile
	copy.antialiasing = TextServer.FONT_ANTIALIASING_NONE
	copy.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
	copy.hinting = TextServer.HINTING_NORMAL
	# in die Breite gezogen, damit aus der schmalen Anton die breite Blockschrift des Films wird
	var wide := FontVariation.new()
	wide.base_font = copy
	wide.variation_transform = Transform2D(Vector2(NAME_STRETCH, 0.0), Vector2(0.0, 1.0), Vector2.ZERO)
	_name_font = wide


## Legt die Zeichen des Namens mit ihren Positionen ab. Die Verbreiterung wirkt nur auf die Umrisse,
## deshalb werden die Zeichen einzeln gesetzt.
func _layout_name(pilot: String) -> void:
	_name_shown = pilot
	_name_chars.clear()
	_name_x.clear()
	if _name_font == null:
		return
	var x := 0.0
	for i in pilot.length():
		var ch := pilot[i]
		_name_chars.append(ch)
		_name_x.append(x)
		x += roundf(_name_font.base_font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_FONT_SIZE).x * NAME_STRETCH) + 1.0


## Übernimmt den aktuellen Spielstand ohne Effekte (HUD-Start, Beginn eines Laufs).
func _take_over_state() -> void:
	_score_shown = float(Game.score)
	_score_glow = 0.0
	_rockets_seen = Game.rockets
	_arm_text = "ARM_%d" % Game.rockets
	_arm_flash = 0.0
	_lives_seen = Game.lives
	_lives_flash = 0.0
	_shield_hit = 0.0
	_msg_text = ""
	_msg_duration = 0.0
	_flash_left = 0.0
	_damage_pulse = 0.0
	_lock_id = Game.lock_target.get_instance_id() if is_instance_valid(Game.lock_target) else 0
	_lock_age = 1.0
	for i in POPUP_COUNT:
		_pop_age[i] = -1.0
	_task_active = false
	_task_title = ""
	_on_task_changed()


# --- Signale ------------------------------------------------------------

func _on_run_started() -> void:
	_take_over_state()


func _on_rockets_changed(rockets: int) -> void:
	if rockets == _rockets_seen:
		return
	_rockets_seen = rockets
	_arm_text = "ARM_%d" % rockets
	_arm_flash = 0.5


func _on_lives_changed(lives: int) -> void:
	if lives == _lives_seen:
		return
	_lives_seen = lives
	_lives_flash = 1.2


func _on_player_damaged(amount: float, _source: String) -> void:
	_damage_peak = clampf(amount / 22.0, 0.4, 1.0)
	_damage_pulse = DAMAGE_TIME
	_shield_hit = 0.45


func _on_message(text: String, kind: String, duration: float) -> void:
	_msg_text = text.to_upper().strip_edges()
	_msg_second = ""
	_msg_font = HudFont.LARGE
	# Lange Meldungen umbrechen, damit sie zwischen den beiden Skalen bleiben
	var room := SCALE_DX * 2 - 28
	if HudFont.text_width(_msg_text, _msg_font) > room:
		var cut := _msg_text.find("  ")
		if cut < 0:
			@warning_ignore("integer_division")
			var middle := _msg_text.length() / 2
			var before := _msg_text.rfind(" ", middle)
			var after := _msg_text.find(" ", middle)
			cut = before
			if before < 0 or (after >= 0 and after - middle < middle - before):
				cut = after
		if cut > 0:
			_msg_second = _msg_text.substr(cut).strip_edges()
			_msg_text = _msg_text.substr(0, cut).strip_edges()
		if maxi(HudFont.text_width(_msg_text, _msg_font), HudFont.text_width(_msg_second, _msg_font)) > room:
			_msg_font = HudFont.MEDIUM
	_msg_kind = kind
	_msg_age = 0.0
	_msg_duration = maxf(duration, 0.4)


func _on_points_awarded(points: int, world_pos: Vector3) -> void:
	var at := size * Vector2(0.5, 0.5) + Vector2(0.0, -40.0)
	var cam := _camera()
	if cam != null and world_pos.is_finite() and not cam.is_position_behind(world_pos):
		at = cam.unproject_position(world_pos)
	var i := _pop_next
	_pop_next = (_pop_next + 1) % POPUP_COUNT
	_pop_text[i] = ("+" if points > 0 else "") + Game.format_score(points)
	var half := HudFont.text_width(_pop_text[i], HudFont.MEDIUM) * 0.5
	at.x = clampf(at.x, half + 4.0, size.x - half - 4.0)
	at.y = clampf(at.y, 60.0, size.y * 0.8)
	_pop_pos[i] = at.floor()
	_pop_age[i] = 0.0
	_pop_good[i] = 1 if points > 0 else 0


func _on_screen_flash(color: Color, strength: float) -> void:
	var s := clampf(strength, 0.0, 1.0)
	# ein laufender stärkerer Blitz wird nicht von einem schwächeren abgelöst
	if _flash_left > 0.0 and _flash_color.a * (_flash_left / FLASH_TIME) > s:
		return
	_flash_color = Color(color.r, color.g, color.b, s)
	_flash_left = FLASH_TIME


func _on_task_changed() -> void:
	var fresh := Game.task_active and (not _task_active or Game.task_title != _task_title)
	_task_active = Game.task_active
	_task_title = Game.task_title
	if fresh:
		# Die Spielwelt setzt die Entfernung erst im nächsten Frame, bis dahin steht dort ein alter Wert
		_task_wait = 2
		_task_dist_max = 0.0
		_dist_text = ""
		_task_done_age = -1.0
		_dist_shown = -1
	if _task_active and Game.task_total > 0 and Game.task_remaining <= 0:
		if _task_done_age < 0.0:
			_task_done_age = 0.0
	elif not _task_active:
		_task_done_age = -1.0


func _on_lock_changed(target: Node3D) -> void:
	var id := target.get_instance_id() if is_instance_valid(target) else 0
	if id != _lock_id:
		_lock_id = id
		_lock_age = 0.0


# --- Ablauf -------------------------------------------------------------

func _process(delta: float) -> void:
	_time += delta

	# Zähler läuft dem echten Stand schnell hinterher
	var target := float(Game.score)
	if _score_shown != target:
		var step := maxf(absf(target - _score_shown) * 7.0, 30000.0) * delta
		_score_shown = move_toward(_score_shown, target, step)
		_score_glow = 0.25
	else:
		_score_glow = maxf(0.0, _score_glow - delta)

	_arm_flash = maxf(0.0, _arm_flash - delta)
	_lives_flash = maxf(0.0, _lives_flash - delta)
	_shield_hit = maxf(0.0, _shield_hit - delta)
	_flash_left = maxf(0.0, _flash_left - delta)
	_damage_pulse = maxf(0.0, _damage_pulse - delta)
	_lock_age += delta
	if _msg_duration > 0.0:
		_msg_age += delta
		if _msg_age >= _msg_duration:
			_msg_duration = 0.0
	for i in POPUP_COUNT:
		if _pop_age[i] >= 0.0:
			_pop_age[i] += delta
			if _pop_age[i] >= POPUP_TIME:
				_pop_age[i] = -1.0

	if _task_active:
		if _task_wait > 0:
			_task_wait -= 1
		if _task_wait == 0:
			_task_dist_max = maxf(_task_dist_max, Game.task_distance)
			var metres := int(Game.task_distance)
			if metres != _dist_shown:
				_dist_shown = metres
				_dist_text = "%dM" % metres
		if _task_done_age >= 0.0:
			_task_done_age += delta

	_update_horizon(delta)
	_update_life(delta)
	_update_fx()
	queue_redraw()


## Richtung des Horizonts im Bild, aus der Rolllage der Kamera. Für den dünnen Lagestrich am Fadenkreuz.
func _update_horizon(delta: float) -> void:
	var cam := _camera()
	if cam == null:
		return
	var b := cam.global_transform.basis
	var dir := Vector2(b.y.y, b.x.y)
	if dir.length_squared() < 0.0001:
		return
	_horizon = _horizon.lerp(dir.normalized(), 1.0 - exp(-10.0 * delta)).normalized()


## Leichtes Flackern und gelegentlich ein Pixel seitlicher Versatz, wie bei einer Röhre.
func _update_life(delta: float) -> void:
	_gain_wait -= delta
	if _gain_wait <= 0.0:
		_gain_wait = 0.05
		_gain = _rng.randf_range(0.93, 1.0)
	_jitter = 0.0
	if _jitter_left > 0.0:
		_jitter_left -= delta
		_jitter = 1.0
	else:
		_jitter_wait -= delta
		if _jitter_wait <= 0.0:
			_jitter_wait = _rng.randf_range(2.5, 7.0)
			_jitter_left = 0.07
	_line_mat.set_shader_parameter("gain", _gain)
	_line_mat.set_shader_parameter("band_y", fmod(_time * 46.0, size.y + 240.0) - 20.0)


func _update_fx() -> void:
	var flash := 0.0
	if _flash_left > 0.0:
		var k := _flash_left / FLASH_TIME
		flash = _flash_color.a * k * k * 0.9
	var edge := 0.0
	if _damage_pulse > 0.0:
		var k := _damage_pulse / DAMAGE_TIME
		edge = _damage_peak * k * (2.0 - k)
	if Game.state == Game.State.PLAYING and Game.shield < LOW_SHIELD:
		edge = maxf(edge, 0.16 + 0.07 * sin(_time * 7.0))
	var active := flash > 0.003 or edge > 0.003
	if active:
		_fx_mat.set_shader_parameter("flash_rgb", Vector3(_flash_color.r, _flash_color.g, _flash_color.b) * flash)
		_fx_mat.set_shader_parameter("edge_amount", edge)
	if _fx.visible != active:
		_fx.visible = active


# --- Zeichnen -----------------------------------------------------------

func _draw() -> void:
	var cx := int(size.x * 0.5)
	var cy := int(size.y * 0.5)
	draw_set_transform(Vector2(_jitter, 0.0))
	_draw_speed_scale(cx - SCALE_DX, cy)
	_draw_shield_scale(cx + SCALE_DX, cy)
	_draw_crosshair(cx, cy)
	_draw_lock(cx, cy)
	_draw_name_and_lives()
	_draw_arm(cx)
	_draw_ball(cx)
	_draw_ball_target()
	_draw_score()
	_draw_lamps(cx, cy + LAMP_DY)
	_draw_task()
	_draw_message(cx)
	_draw_popups()


## Kamera des Schiffs oder null. Game.camera kann zwischen zwei Läufen auf ein freigegebenes Objekt zeigen.
func _camera() -> Camera3D:
	if not is_instance_valid(Game.camera):
		return null
	var cam := Game.camera
	return cam if cam.is_inside_tree() else null


func _has_lock() -> bool:
	return _lock_id != 0 and is_instance_valid(Game.lock_target)


func _blink(rate: float, duty: float = 0.5) -> bool:
	return fmod(_time * rate, 1.0) < duty


func _faded(color: Color, alpha: float) -> Color:
	return Color(color.r, color.g, color.b, color.a * alpha)


func _box(x: float, y: float, w: float, h: float, color: Color) -> void:
	draw_rect(Rect2(x, y, w, h), color)


func _frame(x: float, y: float, w: float, h: float, color: Color) -> void:
	_box(x, y, w, 1, color)
	_box(x, y + h - 1, w, 1, color)
	_box(x, y + 1, 1, h - 2, color)
	_box(x + w - 1, y + 1, 1, h - 2, color)


## Kleiner Dreieckszeiger, 5 Pixel breit, 9 hoch. direction 1 zeigt nach rechts, -1 nach links.
func _pointer(tip_x: float, y: float, direction: int, color: Color) -> void:
	for i in 5:
		var px := tip_x - 1.0 - float(i) if direction > 0 else tip_x + float(i)
		_box(px, y - float(i), 1, float(i * 2 + 1), color)


## Linke Skala: Tempo. Der Zeiger läuft zwischen speed_min (unten) und speed_max (oben).
func _draw_speed_scale(x: int, cy: int) -> void:
	var top := cy - SCALE_LENGTH
	var color := GREEN
	_box(x - 1, top, 2, SCALE_LENGTH + 1, color)
	var span := maxf(1.0, Game.speed_max - Game.speed_min)
	# Marke für das Reisetempo: kurzer Querstrich durch die Skala
	var base_y := cy - roundf(clampf((Game.speed_base - Game.speed_min) / span, 0.0, 1.0) * SCALE_LENGTH)
	_box(x - 4, base_y, 8, 1, color)
	var ratio := clampf((Game.speed - Game.speed_min) / span, 0.0, 1.0)
	var y := cy - roundf(ratio * SCALE_LENGTH)
	var tip := float(x - 3)
	if Game.boosting:
		color = LIME
		# Pfeilspitzen wandern nach oben
		var shift := float(int(_time * 14.0) % 4)
		for n in 2:
			var ay := y - 8.0 - float(n * 5) - shift
			_box(tip - 3, ay, 1, 1, color)
			_box(tip - 4, ay + 1, 3, 1, color)
			_box(tip - 5, ay + 2, 5, 1, color)
		HudFont.draw_right(self, tip - 10, y - 3, "BOOST", HudFont.SMALL, color)
	elif Game.braking:
		color = ALERT
		var shift := float(int(_time * 14.0) % 4)
		for n in 2:
			var ay := y + 8.0 + float(n * 5) + shift
			_box(tip - 3, ay, 1, 1, color)
			_box(tip - 4, ay - 1, 3, 1, color)
			_box(tip - 5, ay - 2, 5, 1, color)
		HudFont.draw_right(self, tip - 10, y - 3, "BRAKE", HudFont.SMALL, color)
	_pointer(tip, y, 1, color)
	HudFont.draw_centered(self, x, top - 10, "SPD", HudFont.SMALL, GREEN)
	_draw_boost_gauge(x, cy + 12)


## Boost-Vorrat als liegender Balken unter der Tempo-Skala. Blinkt, wenn er zum Zünden nicht reicht.
func _draw_boost_gauge(x: int, y: int) -> void:
	var w := 44
	var left := x - w / 2
	var level := clampf(Game.boost / Rules.BOOST_MAX, 0.0, 1.0)
	var low := Game.boost < Rules.BOOST_MIN_START
	var color := GREEN
	if Game.boosting:
		color = LIME
	elif low:
		color = ALERT if _blink(5.0) else _faded(ALERT, 0.45)
	_frame(left, y, w, 6, color)
	var fill := int(round((w - 4) * level))
	if fill > 0:
		_box(left + 2, y + 2, fill, 2, color)
	# Marke: ab hier zündet der Boost
	var mark_x := left + 2 + int(round((w - 4) * Rules.BOOST_MIN_START / Rules.BOOST_MAX))
	_box(mark_x, y - 2, 1, 2, color)
	HudFont.draw_centered(self, x, y + 9, "BOOST", HudFont.SMALL, color)


## Rechte Skala: Schild 0 bis 100, mit Strichen alle 20 und Klammern oben und unten wie im Film.
func _draw_shield_scale(x: int, cy: int) -> void:
	var top := cy - SCALE_LENGTH
	var low := Game.shield < LOW_SHIELD
	var color := GREEN
	if low:
		color = ALERT
		if not _blink(3.5, 0.7) and Game.state == Game.State.PLAYING:
			color = _faded(ALERT, 0.3)
	_box(x, top, 2, SCALE_LENGTH + 1, color)
	for i in 6:
		@warning_ignore("integer_division")
		var ty := cy - (i * SCALE_LENGTH + 2) / 5
		if i == 0:
			_box(x - 8, ty - 1, 12, 2, color)
		elif i == 5:
			_box(x - 8, ty, 8, 2, color)
		else:
			_box(x - 6, ty - 1, 6, 2, color)
	var ratio := clampf(Game.shield / Rules.MAX_SHIELD, 0.0, 1.0)
	var y := cy - roundf(ratio * SCALE_LENGTH)
	var pointer_color := color
	if _shield_hit > 0.0 and _blink(14.0):
		pointer_color = Color.WHITE
	_pointer(float(x + 4), y, -1, pointer_color)
	HudFont.draw_centered(self, x + 1, top - 10, "SHD", HudFont.SMALL, color)
	if low and Game.state == Game.State.PLAYING and _blink(3.5, 0.7):
		HudFont.draw_text(self, Vector2(x + 13, y - 3), "LOW", HudFont.SMALL, ALERT)


## Fadenkreuz: vier Bögen um vier Punkte, Striche links, rechts, oben und unten, dazu der dünne Lagestrich.
func _draw_crosshair(cx: int, cy: int) -> void:
	if Game.state == Game.State.RESPAWN:
		return
	if Game.state == Game.State.ENDED and Game.lives <= 0:
		return
	if Game.invulnerable > 0.0 and not _blink(7.0, 0.55):
		return
	var color := GREEN
	var locked := _has_lock()
	var half := HudSprites.CROSS_RECT.size.x * 0.5
	var dot := LIME if locked else color
	draw_texture_rect_region(_sprites, Rect2(cx - half, cy - half, half * 2.0, half * 2.0), HudSprites.CROSS_RECT, dot)
	_box(cx - 5, cy - 5, 2, 2, dot)
	_box(cx + 3, cy - 5, 2, 2, dot)
	_box(cx - 5, cy + 3, 2, 2, dot)
	_box(cx + 3, cy + 3, 2, 2, dot)
	_box(cx - TICK_FAR, cy - 1, TICK_FAR - TICK_NEAR, 2, color)
	_box(cx + TICK_NEAR, cy - 1, TICK_FAR - TICK_NEAR, 2, color)
	_box(cx - 1, cy - 66, 2, 19, color)
	_box(cx - 1, cy + 51, 2, 19, color)
	# Lagestrich: bleibt parallel zum Horizont, wenn das Schiff rollt
	var c := Vector2(cx, cy)
	var r0 := float(HudSprites.CROSS_RADIUS) + 3.0
	var r1 := float(HudSprites.CROSS_RADIUS) + 20.0
	var normal := Vector2(-_horizon.y, _horizon.x)
	var thin := _faded(color, 0.8)
	for n in 2:
		var side := -1.0 if n == 0 else 1.0
		var a := (c + _horizon * r0 * side).floor() + Vector2(0.5, 0.5)
		var b := (c + _horizon * r1 * side).floor() + Vector2(0.5, 0.5)
		draw_line(a, b, thin, -1.0, false)
		draw_line(b, (b - normal * 4.0).floor() + Vector2(0.5, 0.5), thin, -1.0, false)


## Aufschaltmarke: vier Eckwinkel, die sich um das Ziel schließen, und ein dünner Strich zur Bildmitte.
func _draw_lock(cx: int, cy: int) -> void:
	var cam := _camera()
	if cam == null or not _has_lock() or Game.state != Game.State.PLAYING:
		return
	var target := Game.lock_target
	if not target.has_method("aim_point"):
		return
	var world_pos: Vector3 = target.call("aim_point")
	if cam.is_position_behind(world_pos):
		return
	var at := cam.unproject_position(world_pos).floor()
	var dist := maxf(1.0, cam.global_position.distance_to(world_pos))
	var focal := size.y * 0.5 / tan(deg_to_rad(cam.fov) * 0.5)
	var radius_var: Variant = target.get("hit_radius")
	var radius := float(radius_var) if radius_var != null else 2.5
	var half := clampf(roundf(radius / dist * focal) + 3.0, 9.0, 46.0)
	# schließt sich in 0,2 Sekunden von außen
	var closing := 1.0 - clampf(_lock_age / 0.2, 0.0, 1.0)
	half = roundf(half * (1.0 + 1.8 * closing * closing))
	var color := LIME
	if closing <= 0.0 and not _blink(5.0, 0.7):
		color = _faded(LIME, 0.55)
	var arm := clampf(roundf(half * 0.45), 3.0, 9.0)
	var thick := 2.0 if half >= 10.0 else 1.0
	for n in 4:
		var sx := -1.0 if n % 2 == 0 else 1.0
		var sy := -1.0 if n < 2 else 1.0
		var corner := at + Vector2(sx * half, sy * half)
		_box(minf(corner.x, corner.x - sx * arm), corner.y - (thick if sy > 0.0 else 0.0), arm, thick, color)
		_box(corner.x - (thick if sx > 0.0 else 0.0), minf(corner.y, corner.y - sy * arm), thick, arm, color)
	# kurze Marken auf den Seitenmitten, laufen mit dem Puls
	var pulse := 2.0 + float(int(_time * 10.0) % 3)
	_box(at.x - 1, at.y - half - pulse - 3, 1, 3, color)
	_box(at.x - 1, at.y + half + pulse, 1, 3, color)
	_box(at.x - half - pulse - 3, at.y - 1, 3, 1, color)
	_box(at.x + half + pulse, at.y - 1, 3, 1, color)
	# dünner Strich von der Bildmitte zum Ziel, wenn es nicht ohnehin in der Mitte liegt
	var c := Vector2(cx, cy)
	var to := at - c
	if to.length() > half + 9.0:
		var dir := to.normalized()
		var a := (c + dir * 8.0).floor() + Vector2(0.5, 0.5)
		var b := (at - dir * (half + 2.0)).floor() + Vector2(0.5, 0.5)
		draw_line(a, b, _faded(LIME, 0.8), -1.0, false)


## Pilotenname in fetten Blockbuchstaben, darunter die Leben als kleine Schiffe.
func _draw_name_and_lives() -> void:
	var pilot := Game.player_name
	if _name_font != null:
		if pilot != _name_shown:
			_layout_name(pilot)
		for i in _name_chars.size():
			draw_string(_name_font, Vector2(MARGIN + _name_x[i], 32), _name_chars[i], HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_FONT_SIZE, GREEN)
	else:
		HudFont.draw_text(self, Vector2(MARGIN, 14), pilot, HudFont.LARGE, GREEN)
	var lives := Game.lives
	if _lives_flash > 0.0 and not _blink(8.0):
		return
	var color := GREEN
	if _lives_flash > 0.0 or lives <= 1:
		color = ALERT
	var shown := mini(lives, 6)
	for i in shown:
		draw_texture_rect_region(_sprites, Rect2(MARGIN + i * 12, 40, HudSprites.SHIP_SIZE.x, HudSprites.SHIP_SIZE.y), HudSprites.SHIP_RECT, color)
	if lives > shown:
		HudFont.draw_text(self, Vector2(MARGIN + shown * 12 + 2, 41), "+%d" % (lives - shown), HudFont.SMALL, color)


func _draw_arm(cx: int) -> void:
	var color := GREEN
	if _arm_flash > 0.0:
		if not _blink(12.0):
			return
		color = LIME
	elif Game.rockets <= 0:
		color = _faded(ALERT, 0.9)
	HudFont.draw_centered(self, cx, 38, _arm_text, HudFont.MEDIUM, color)


## Special unter der ARM-Anzeige: BALL_1 solange der Ball noch da ist, danach blass BALL_0.
func _draw_ball(cx: int) -> void:
	if Game.balls > 0:
		HudFont.draw_centered(self, cx, 52, "BALL_%d" % Game.balls, HudFont.SMALL, GREEN)
	else:
		HudFont.draw_centered(self, cx, 52, "BALL_0", HudFont.SMALL, _faded(GREEN, 0.35))


## Marke auf dem Emblem des nächsten gesperrten Tors, solange der Ball noch da ist. Hier muss er treffen.
func _draw_ball_target() -> void:
	var cam := _camera()
	if cam == null or Game.balls <= 0 or Game.state != Game.State.PLAYING or not is_instance_valid(Game.ship):
		return
	var gate: Gate = (Game.ship as Ship).next_locked_gate(450.0)
	if gate == null:
		return
	var world_pos := gate.weak_point()
	if cam.is_position_behind(world_pos):
		return
	var at := cam.unproject_position(world_pos).floor() + Vector2(0.5, 0.5)
	var dist := maxf(1.0, cam.global_position.distance_to(world_pos))
	var focal := size.y * 0.5 / tan(deg_to_rad(cam.fov) * 0.5)
	var r := clampf(roundf(gate.weak_radius() / dist * focal) + 3.0, 5.0, 28.0)
	var color := LIME if _blink(4.0, 0.6) else _faded(LIME, 0.45)
	var top := at + Vector2(0, -r)
	var right := at + Vector2(r, 0)
	var bottom := at + Vector2(0, r)
	var left := at + Vector2(-r, 0)
	draw_line(top, right, color, -1.0, false)
	draw_line(right, bottom, color, -1.0, false)
	draw_line(bottom, left, color, -1.0, false)
	draw_line(left, top, color, -1.0, false)
	HudFont.draw_text(self, Vector2(at.x + r + 4.0, at.y - 3.0).floor(), "BALL", HudFont.SMALL, color)


## Punktezähler: sieben Segmentziffern mit führenden Nullen in einem dünnen Rahmen.
func _draw_score() -> void:
	var digits := 7
	var w := digits * HudSprites.DIGIT_PITCH - (HudSprites.DIGIT_PITCH - HudSprites.DIGIT_SIZE.x) + 8
	var h := HudSprites.DIGIT_SIZE.y + 6
	var x := size.x - MARGIN - w
	var y := 9.0
	_frame(x, y, w, h, GREEN)
	var color := LIME if _score_glow > 0.0 else GREEN
	var value := int(_score_shown)
	if _score_shown != float(Game.score):
		# beim Hochzählen bleiben die letzten beiden Stellen auf 00, wie alle Punktwerte im Spiel
		@warning_ignore("integer_division")
		value = value / 100 * 100
	value = clampi(value, 0, 9999999)
	for i in digits:
		var digit := value % 10
		@warning_ignore("integer_division")
		value = value / 10
		var dx := x + 4 + (digits - 1 - i) * HudSprites.DIGIT_PITCH
		draw_texture_rect_region(_sprites, Rect2(dx, y + 3, HudSprites.DIGIT_SIZE.x, HudSprites.DIGIT_SIZE.y), HudSprites.digit_rect(digit), color)
	# Laufzeit unter dem Zähler: sie bestimmt den Zeitbonus am Ziel
	HudFont.draw_right(self, x + w, y + h + 5, "TIME " + Game.format_time(Game.run_time), HudFont.SMALL, GREEN)


## Zwei Lampen unter den Skalen: links LOCK (Ziel aufgeschaltet), rechts WARN (Beschuss).
func _draw_lamps(cx: int, y: int) -> void:
	var r := float(HudSprites.LAMP_RADIUS)
	var lamp_size := Vector2(r * 2.0, r * 2.0)
	var playing := Game.state == Game.State.PLAYING
	var left := Vector2(cx - SCALE_DX - r, y - r)
	var locked := playing and _has_lock()
	var lock_color := LIME if locked else GREEN
	draw_texture_rect_region(_sprites, Rect2(left, lamp_size), HudSprites.LAMP_RING_RECT, lock_color)
	if locked:
		draw_texture_rect_region(_sprites, Rect2(left, lamp_size), HudSprites.LAMP_CORE_RECT, lock_color)
	HudFont.draw_right(self, left.x - 4, y - 4, "LOCK", HudFont.SMALL, lock_color)

	var right := Vector2(cx + SCALE_DX - r + 1, y - r)
	var warn := playing and Game.incoming > 0
	var warn_on := warn and _blink(6.0)
	var warn_color := ALERT if warn else GREEN
	draw_texture_rect_region(_sprites, Rect2(right, lamp_size), HudSprites.LAMP_RING_RECT, warn_color)
	if warn_on:
		draw_texture_rect_region(_sprites, Rect2(right, lamp_size), HudSprites.LAMP_CORE_RECT, warn_color)
	var label_color := GREEN
	if warn:
		label_color = _faded(ALERT, 1.0 if warn_on else 0.5)
	HudFont.draw_text(self, Vector2(right.x + lamp_size.x + 4, y - 4), "WARN", HudFont.SMALL, label_color)


## Aufgabe: Titel, Fortschritt als Kästchen, Entfernung zum Tor als Strich mit Marke.
func _draw_task() -> void:
	if not _task_active:
		return
	var total := Game.task_total
	var remaining := Game.task_remaining
	var done := total > 0 and remaining <= 0
	var known := _task_wait == 0
	var urgent := known and remaining > 0 and Game.task_distance < GATE_WARN_DISTANCE
	var color := GREEN
	if done:
		color = LIME
		# kurzes Aufblinken, wenn die Aufgabe erfüllt ist
		if _task_done_age >= 0.0 and _task_done_age < 0.8 and not _blink(8.0):
			return
	elif urgent:
		color = ALERT
		if not _blink(4.0, 0.65):
			color = _faded(ALERT, 0.25)
	var x := float(MARGIN)
	var y := 56.0
	HudFont.draw_text(self, Vector2(x, y), _task_title, HudFont.SMALL, color)
	y += 11.0
	if total > 0:
		var finished := total - remaining
		if total <= 14:
			for i in total:
				var bx := x + i * 9.0
				if i < finished:
					_box(bx, y, 7, 7, color)
				else:
					_frame(bx, y, 7, 7, color)
		else:
			HudFont.draw_text(self, Vector2(x, y), "%d/%d" % [finished, total], HudFont.SMALL, color)
		y += 12.0
	# Strecke bis zum Tor: links der Start der Aufgabe, rechts das Tor
	var length := 96.0
	_box(x, y + 3, length, 1, color)
	_box(x, y + 1, 1, 5, color)
	_box(x + length - 1, y - 1, 1, 9, color)
	_box(x + length - 3, y - 1, 2, 1, color)
	_box(x + length - 3, y + 7, 2, 1, color)
	var ratio := 0.0
	if known and _task_dist_max > 1.0:
		ratio = 1.0 - clampf(Game.task_distance / _task_dist_max, 0.0, 1.0)
	var px := x + 2.0 + roundf(ratio * (length - 8.0))
	_pointer(px + 3.0, y + 3.0, 1, color)
	HudFont.draw_text(self, Vector2(x + length + 5, y), _dist_text, HudFont.SMALL, color)


## Meldung im oberen Bilddrittel: wird Zeichen für Zeichen geschrieben, flackert kurz und erlischt am Ende.
func _draw_message(cx: int) -> void:
	if _msg_duration <= 0.0 or _msg_text.is_empty():
		return
	if _msg_duration - _msg_age < 0.22 and not _blink(22.0):
		return
	if _msg_age < 0.12 and _rng.randf() < 0.4:
		return
	var color := GREEN
	match _msg_kind:
		"warn":
			color = ALERT
			if _msg_age < 1.2 and not _blink(5.0, 0.6):
				color = ALERT_HOT
		"good":
			color = LIME
	var font_size := _msg_font
	var text_h := HudFont.text_height(font_size)
	var first := _msg_text.length()
	var total := first + _msg_second.length()
	var speed := maxf(MESSAGE_TYPE_SPEED, float(total) / 0.6)
	var count := mini(total, int(_msg_age * speed))
	var two_lines := not _msg_second.is_empty()
	var y := float(MESSAGE_Y)
	if two_lines:
		@warning_ignore("integer_division")
		y -= float((text_h + 4) / 2 + 2)
	var w1 := HudFont.text_width(_msg_text, font_size)
	var w2 := HudFont.text_width(_msg_second, font_size)
	@warning_ignore("integer_division")
	var x1 := float(cx - w1 / 2)
	@warning_ignore("integer_division")
	var x2 := float(cx - w2 / 2)
	var y2 := y + float(text_h + 4)
	HudFont.draw_text(self, Vector2(x1, y), _msg_text, font_size, color, count)
	if two_lines and count > first:
		HudFont.draw_text(self, Vector2(x2, y2), _msg_second, font_size, color, count - first)
	if count < total:
		# Schreibmarke
		var adv := int(HudFont.ADVANCE[font_size])
		var mark_w := float(int(HudFont.GLYPH_W[font_size]))
		if count < first:
			_box(x1 + float(count * adv), y, mark_w, text_h, color)
		else:
			_box(x2 + float((count - first) * adv), y2, mark_w, text_h, color)
		return
	# dünne Linie mit Endstrichen unter der Meldung, kleines Etikett darüber
	var line := _faded(color, 0.8)
	var width := maxi(w1, w2)
	@warning_ignore("integer_division")
	var x := float(cx - width / 2)
	var bottom := (y2 if two_lines else y) + float(text_h)
	_box(x - 6, bottom + 4, width + 12, 1, line)
	_box(x - 6, bottom + 1, 1, 3, line)
	_box(x + width + 5, bottom + 1, 1, 3, line)
	if _msg_kind == "task":
		HudFont.draw_text(self, Vector2(x - 6, y - 11), "TASK", HudFont.SMALL, line)
	elif _msg_kind == "warn":
		HudFont.draw_text(self, Vector2(x - 6, y - 11), "WARNING", HudFont.SMALL, line)


## Punkte-Einblendungen: steigen auf und verblassen.
func _draw_popups() -> void:
	for i in POPUP_COUNT:
		var age := _pop_age[i]
		if age < 0.0:
			continue
		var k := age / POPUP_TIME
		var alpha := 1.0 if k < 0.55 else 1.0 - (k - 0.55) / 0.45
		if age < 0.1 and _blink(30.0):
			continue
		var color := LIME if _pop_good[i] == 1 else ALERT
		var at := _pop_pos[i] + Vector2(0.0, -roundf(26.0 * k * (2.0 - k)))
		HudFont.draw_centered(self, at.x, at.y - 5.0, _pop_text[i], HudFont.MEDIUM, _faded(color, alpha))
