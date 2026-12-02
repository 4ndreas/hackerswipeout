extends RefCounted
## Kleine Bildvorlagen für das HUD, einmal beim Start pixelgenau gerastert:
## Fadenkreuz-Bögen, Lampenring, Segmentziffern der Punkteanzeige, Schiffssymbol.
## Alles weiß auf durchsichtig, die Farbe kommt beim Zeichnen dazu.

const CROSS_RADIUS := 27             ## Außenradius der Fadenkreuz-Bögen in Pixeln
const CROSS_ARC_DEG := 25.0          ## halber Öffnungswinkel eines Bogens
const LAMP_RADIUS := 9
const DIGIT_SIZE := Vector2i(12, 17)
const DIGIT_PITCH := 15
const SHIP_SIZE := Vector2i(9, 8)

const CROSS_RECT := Rect2(0, 0, 56, 56)
const LAMP_RING_RECT := Rect2(58, 0, 18, 18)
const LAMP_CORE_RECT := Rect2(78, 0, 18, 18)
const SHIP_RECT := Rect2(98, 0, 9, 8)
const DIGIT_ORIGIN := Vector2i(0, 58)

## Segmente a bis g als Bits 0 bis 6
const SEGMENTS := [0x3F, 0x06, 0x5B, 0x4F, 0x66, 0x6D, 0x7D, 0x07, 0x7F, 0x6F]

const SHIP_ROWS := [
	"....#....",
	"....#....",
	"...###...",
	"...###...",
	"..#####..",
	"..#####..",
	".###.###.",
	"##.....##",
]

static var _texture: ImageTexture = null


static func texture() -> ImageTexture:
	if _texture == null:
		_build()
	return _texture


static func digit_rect(digit: int) -> Rect2:
	return Rect2(DIGIT_ORIGIN.x + digit * (DIGIT_SIZE.x + 1), DIGIT_ORIGIN.y, DIGIT_SIZE.x, DIGIT_SIZE.y)


static func _build() -> void:
	var img := Image.create_empty(160, 76, false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 1, 1, 0))
	_build_cross(img)
	_build_lamp(img)
	for d in 10:
		_build_digit(img, d)
	for y in SHIP_ROWS.size():
		var row: String = SHIP_ROWS[y]
		for x in row.length():
			if row[x] == "#":
				img.set_pixel(int(SHIP_RECT.position.x) + x, int(SHIP_RECT.position.y) + y, Color.WHITE)
	_texture = ImageTexture.create_from_image(img)


## Vier Bögen eines unterbrochenen Kreises, 2 Pixel stark. Der Mittelpunkt liegt auf einer Pixelecke,
## weil die Bildmitte bei 640 x 360 zwischen zwei Pixeln liegt.
static func _build_cross(img: Image) -> void:
	var half := int(CROSS_RECT.size.x) / 2.0
	var limit := sin(deg_to_rad(CROSS_ARC_DEG))
	var r_out := float(CROSS_RADIUS) + 0.5
	var r_in := r_out - 2.2
	for y in int(CROSS_RECT.size.y):
		for x in int(CROSS_RECT.size.x):
			var d := Vector2(x + 0.5 - half, y + 0.5 - half)
			var dist := d.length()
			if dist < r_in or dist >= r_out:
				continue
			if absf(d.x) <= dist * limit or absf(d.y) <= dist * limit:
				img.set_pixel(x, y, Color.WHITE)


static func _build_lamp(img: Image) -> void:
	var half := LAMP_RING_RECT.size.x / 2.0
	for y in int(LAMP_RING_RECT.size.y):
		for x in int(LAMP_RING_RECT.size.x):
			var dist := Vector2(x + 0.5 - half, y + 0.5 - half).length()
			if dist >= float(LAMP_RADIUS) - 2.4 and dist < float(LAMP_RADIUS) - 0.4:
				img.set_pixel(int(LAMP_RING_RECT.position.x) + x, y, Color.WHITE)
			if dist < float(LAMP_RADIUS) - 4.4:
				img.set_pixel(int(LAMP_CORE_RECT.position.x) + x, y, Color.WHITE)


## Siebensegment-Ziffer mit 3 Pixel starken, an den Enden angeschrägten Balken.
static func _build_digit(img: Image, digit: int) -> void:
	var o := Vector2i(DIGIT_ORIGIN.x + digit * (DIGIT_SIZE.x + 1), DIGIT_ORIGIN.y)
	var bits: int = SEGMENTS[digit]
	var w := DIGIT_SIZE.x
	if bits & 0x01:
		_seg_h(img, o + Vector2i(2, 0), w - 4)
	if bits & 0x02:
		_seg_v(img, o + Vector2i(w - 3, 2), 6)
	if bits & 0x04:
		_seg_v(img, o + Vector2i(w - 3, 9), 6)
	if bits & 0x08:
		_seg_h(img, o + Vector2i(2, 14), w - 4)
	if bits & 0x10:
		_seg_v(img, o + Vector2i(0, 9), 6)
	if bits & 0x20:
		_seg_v(img, o + Vector2i(0, 2), 6)
	if bits & 0x40:
		_seg_h(img, o + Vector2i(2, 7), w - 4)


static func _seg_h(img: Image, at: Vector2i, length: int) -> void:
	for i in length:
		img.set_pixel(at.x + i, at.y + 1, Color.WHITE)
		if i > 0 and i < length - 1:
			img.set_pixel(at.x + i, at.y, Color.WHITE)
			img.set_pixel(at.x + i, at.y + 2, Color.WHITE)


static func _seg_v(img: Image, at: Vector2i, length: int) -> void:
	for i in length:
		img.set_pixel(at.x + 1, at.y + i, Color.WHITE)
		if i > 0 and i < length - 1:
			img.set_pixel(at.x, at.y + i, Color.WHITE)
			img.set_pixel(at.x + 2, at.y + i, Color.WHITE)
