extends RefCounted
## Strichschrift für das HUD. Die Zeichen sind als Linienzüge auf einem 5 x 7 Raster beschrieben
## und werden einmal beim Start ohne Kantenglättung in drei Größen in Texturen gerastert.
## So bleibt jede Zeile im 640 x 360 Bild pixelgenau, und ein Zeichen kostet nur einen Zeichenaufruf.
##
## Benutzung (das Skript wird per preload eingebunden, es hat bewusst keinen class_name):
##   HudFont.draw_text(self, Vector2(12, 54), "GATE LOCKED", HudFont.LARGE, farbe)

const SMALL := 0     ## 5 x 7 Pixel, Strich 1 px
const MEDIUM := 1    ## 8 x 10 Pixel, Strich 2 px (ARM-Anzeige, Punkte)
const LARGE := 2     ## 10 x 14 Pixel, Strich 2 px (Meldungen)

const FIRST_CHAR := 32
const CHAR_COUNT := 64               ## ASCII 32 bis 95: Ziffern, Satzzeichen, Großbuchstaben
const COLUMNS := 16

## Rasterpunkte (x 0..4, y 0..7) auf Pixel je Größe. Symmetrisch gewählt, damit O, H, 8 usw. sauber stehen.
const X_MAP := [[0, 1, 2, 3, 4], [0, 1, 3, 5, 6], [0, 2, 4, 6, 8]]
const Y_MAP := [[0, 1, 2, 3, 4, 5, 6, 7], [0, 1, 3, 4, 5, 7, 8, 10], [0, 2, 4, 6, 8, 10, 12, 14]]
const THICKNESS := [1, 2, 2]
const GLYPH_W := [5, 8, 10]
const GLYPH_H := [7, 10, 14]         ## Höhe der Großbuchstaben, Unterlängen (Komma) ragen darunter
const ADVANCE := [6, 10, 13]

## Linienzüge: Ziffernpaare "xy", Züge durch Leerzeichen getrennt. Ein Zug mit einem Punkt ergibt einen Tupfer.
const GLYPHS := {
	"A": "0602204246 0444",
	"B": "00304142334445360600 0333",
	"C": "4130100105163645",
	"D": "00304145360600",
	"E": "40000646 0333",
	"F": "400006 0333",
	"G": "41301001051636454323",
	"H": "0006 4046 0343",
	"I": "1030 1636 2026",
	"J": "4045361605",
	"K": "0006 401346",
	"L": "000646",
	"M": "0600224046",
	"N": "0600 0145 4640",
	"O": "103041453616050110",
	"P": "06003041423303",
	"Q": "103041453616050110 2446",
	"R": "06003041423303 1346",
	"S": "413010010213334445361605",
	"T": "0040 2026",
	"U": "000516364540",
	"V": "0004264440",
	"W": "0006244640",
	"X": "00014546 40410506",
	"Y": "0001234140 2326",
	"Z": "004041050646",
	"0": "103041453616050110",
	"1": "112026 1636",
	"2": "01103041420646",
	"3": "0110304142334445361605 2333",
	"4": "3630030444",
	"5": "400002324345361605",
	"6": "4130100105163645443303",
	"7": "0040412326",
	"8": "103041423344453616050413020110 1333",
	"9": "0516364541301001021343",
	"_": "0646",
	"-": "1333",
	"+": "0343 2125",
	"=": "0242 0545",
	",": "252617",
	".": "2526",
	":": "22 25",
	"/": "4105",
	"!": "2024 26",
	"?": "011030414224 26",
	"%": "4105 00 46",
	"<": "300336",
	">": "104316",
	"(": "30212536",
	")": "10212516",
	"[": "30101636",
	"]": "10303616",
	"'": "2021",
	"\"": "1011 3031",
	"*": "1135 3115 0343",
	"#": "1016 3036 0242 0444",
	"$": "4111021333444516 2026",
	";": "22 252617",
}

static var _textures: Array[ImageTexture] = []
static var _cell: Array[Vector2i] = []


## Erzeugt die Zeichentexturen, falls noch nicht geschehen. Mehrfacher Aufruf ist erlaubt.
static func ensure() -> void:
	if not _textures.is_empty():
		return
	for font_size in 3:
		_build(font_size)


static func text_width(text: String, font_size: int) -> int:
	var count := text.length()
	if count <= 0:
		return 0
	var adv: int = ADVANCE[font_size]
	return count * adv - (adv - int(GLYPH_W[font_size]))


static func text_height(font_size: int) -> int:
	return GLYPH_H[font_size]


## Zeichnet text mit der linken oberen Ecke bei pos. count begrenzt die Zeichenzahl (Schreibeffekt), -1 = alles.
static func draw_text(ci: CanvasItem, pos: Vector2, text: String, font_size: int, color: Color, count: int = -1) -> void:
	if _textures.is_empty():
		ensure()
	var tex := _textures[font_size]
	var cell := _cell[font_size]
	var adv: int = ADVANCE[font_size]
	var total := text.length()
	if count >= 0:
		total = mini(total, count)
	var x := pos.x
	for i in total:
		var code := text.unicode_at(i)
		if code >= 97 and code <= 122:
			code -= 32
		var idx := code - FIRST_CHAR
		if idx > 0 and idx < CHAR_COUNT:
			@warning_ignore("integer_division")
			var src := Rect2((idx % COLUMNS) * cell.x, (idx / COLUMNS) * cell.y, cell.x - 1, cell.y - 1)
			ci.draw_texture_rect_region(tex, Rect2(x, pos.y, cell.x - 1, cell.y - 1), src, color)
		x += adv


static func draw_centered(ci: CanvasItem, center_x: float, y: float, text: String, font_size: int, color: Color, count: int = -1) -> void:
	@warning_ignore("integer_division")
	var x := floorf(center_x) - float(text_width(text, font_size) / 2)
	draw_text(ci, Vector2(x, y), text, font_size, color, count)


static func draw_right(ci: CanvasItem, right_x: float, y: float, text: String, font_size: int, color: Color) -> void:
	draw_text(ci, Vector2(right_x - float(text_width(text, font_size)), y), text, font_size, color)


static func _build(font_size: int) -> void:
	var xm: Array = X_MAP[font_size]
	var ym: Array = Y_MAP[font_size]
	var thick: int = THICKNESS[font_size]
	# Zelle = Zeichenbreite, Höhe samt Unterlänge, plus 1 Pixel Abstand
	var cell := Vector2i(int(xm[4]) + thick + 1, int(ym[7]) + thick + 1)
	@warning_ignore("integer_division")
	var rows := CHAR_COUNT / COLUMNS
	var img := Image.create_empty(cell.x * COLUMNS, cell.y * rows, false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 1, 1, 0))
	for key: String in GLYPHS:
		var idx := key.unicode_at(0) - FIRST_CHAR
		if idx < 0 or idx >= CHAR_COUNT:
			continue
		@warning_ignore("integer_division")
		var origin := Vector2i((idx % COLUMNS) * cell.x, (idx / COLUMNS) * cell.y)
		for stroke: String in (GLYPHS[key] as String).split(" ", false):
			@warning_ignore("integer_division")
			var points := stroke.length() / 2
			var prev := Vector2i.ZERO
			for p in points:
				var gx := stroke.unicode_at(p * 2) - 48
				var gy := stroke.unicode_at(p * 2 + 1) - 48
				var here := Vector2i(int(xm[gx]), int(ym[gy]))
				if p == 0:
					_dab(img, origin + here, thick)
				else:
					_line(img, origin + prev, origin + here, thick)
				prev = here
	_textures.append(ImageTexture.create_from_image(img))
	_cell.append(cell)


static func _dab(img: Image, at: Vector2i, thick: int) -> void:
	for oy in thick:
		for ox in thick:
			img.set_pixel(at.x + ox, at.y + oy, Color.WHITE)


## Bresenham-Linie mit quadratischem Pinsel.
static func _line(img: Image, from: Vector2i, to: Vector2i, thick: int) -> void:
	var dx := absi(to.x - from.x)
	var dy := -absi(to.y - from.y)
	var sx := 1 if from.x < to.x else -1
	var sy := 1 if from.y < to.y else -1
	var err := dx + dy
	var at := from
	while true:
		_dab(img, at, thick)
		if at == to:
			break
		var e2 := err * 2
		if e2 >= dy:
			err += dy
			at.x += sx
		if e2 <= dx:
			err += dx
			at.y += sy
