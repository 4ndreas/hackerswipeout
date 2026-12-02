extends Node
## Rangliste (Autoload "Scores"). Liegt in user://highscores.json.
## Die Startwerte sind die Einträge, die im Film auf der Tafel stehen, plus Füller darunter.

const PATH := "user://highscores.json"
const MAX_ENTRIES := 8
const NAME_MAX_LENGTH := 6

const DEFAULTS := [
	{"name": "KATE", "score": 1012800},
	{"name": "KATE", "score": 1010200},
	{"name": "KATE", "score": 1009500},
	{"name": "NIKON", "score": 846300},
	{"name": "CEREAL", "score": 702900},
	{"name": "PHREAK", "score": 561400},
	{"name": "JOEY", "score": 318700},
	{"name": "PLAGUE", "score": 100},
]

var entries: Array = []


func _ready() -> void:
	load_scores()


func load_scores() -> void:
	entries = []
	if FileAccess.file_exists(PATH):
		var text := FileAccess.get_file_as_string(PATH)
		var parsed: Variant = JSON.parse_string(text)
		if parsed is Array:
			for item: Variant in parsed:
				if item is Dictionary and item.has("name") and item.has("score"):
					entries.append({"name": str(item.name), "score": int(item.score)})
	if entries.is_empty():
		entries = DEFAULTS.duplicate(true)
	_sort()


func save_scores() -> void:
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(entries, "  "))


func reset_to_defaults() -> void:
	entries = DEFAULTS.duplicate(true)
	save_scores()


## Platz, den dieser Punktestand bekäme (0 = Erster). -1, wenn er nicht in die Liste kommt.
func rank_for(score: int) -> int:
	for i in entries.size():
		if score > int(entries[i].score):
			return i
	if entries.size() < MAX_ENTRIES:
		return entries.size()
	return -1


## Trägt ein und speichert. Gibt den Platz zurück (0 = Erster) oder -1.
func submit(pilot: String, score: int) -> int:
	var rank := rank_for(score)
	if rank < 0:
		return -1
	entries.insert(rank, {"name": clean_name(pilot), "score": score})
	while entries.size() > MAX_ENTRIES:
		entries.pop_back()
	save_scores()
	return rank


static func clean_name(pilot: String) -> String:
	var out := ""
	for ch in pilot.to_upper():
		if (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9"):
			out += ch
	if out.is_empty():
		out = "DADE"
	return out.substr(0, NAME_MAX_LENGTH)


func _sort() -> void:
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.score) > int(b.score))
	while entries.size() > MAX_ENTRIES:
		entries.pop_back()
