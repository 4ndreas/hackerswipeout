extends Node
## Tonausgabe (Autoload "Audio").
## Sucht Dateien unter res://assets/audio/<name>.wav oder .ogg. Fehlende Dateien werden still übergangen,
## damit das Spiel auch ohne Tonmaterial läuft.

const DIR := "res://assets/audio/"
const VOICES := 16

var _cache: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _next := 0
var _loops: Dictionary = {}
var _music: AudioStreamPlayer


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)
	_music = AudioStreamPlayer.new()
	add_child(_music)
	_apply_volume()
	Settings.changed.connect(_apply_volume)


func _apply_volume() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(clampf(Settings.master_volume, 0.0001, 1.0)))
	if _music:
		_music.volume_db = linear_to_db(clampf(Settings.music_volume, 0.0001, 1.0))


func _stream(sound: String) -> AudioStream:
	if _cache.has(sound):
		return _cache[sound]
	var stream: AudioStream = null
	for ext: String in [".wav", ".ogg", ".mp3"]:
		var path := DIR + sound + ext
		if ResourceLoader.exists(path):
			stream = load(path)
			break
	_cache[sound] = stream
	return stream


## Stellt einen Stream auf nahtlose Wiederholung (WAV und OGG).
func _make_looping(stream: AudioStream) -> void:
	if stream is AudioStreamWAV:
		var wav := stream as AudioStreamWAV
		if wav.loop_mode == AudioStreamWAV.LOOP_DISABLED:
			# Länge über die Spieldauer bestimmen: die Datengröße taugt nicht, weil Godot WAV beim Import komprimiert.
			wav.loop_begin = 0
			wav.loop_end = int(round(wav.get_length() * wav.mix_rate))
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	elif stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	elif stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = true


## Einmaliger Effekt.
func play(sound: String, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	var stream := _stream(sound)
	if stream == null:
		return
	var p := _players[_next]
	_next = (_next + 1) % VOICES
	p.stream = stream
	p.volume_db = volume_db
	p.pitch_scale = maxf(0.05, pitch)
	p.play()


## Dauerton (Antrieb, Alarm). Mehrfacher Aufruf mit gleichem Namen stellt nur Lautstärke und Tonhöhe nach.
func loop(sound: String, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	var p: AudioStreamPlayer = _loops.get(sound)
	if p == null:
		var stream := _stream(sound)
		if stream == null:
			return
		_make_looping(stream)
		p = AudioStreamPlayer.new()
		p.stream = stream
		add_child(p)
		_loops[sound] = p
	p.volume_db = volume_db
	p.pitch_scale = maxf(0.05, pitch)
	if not p.playing:
		p.play()


func stop_loop(sound: String) -> void:
	var p: AudioStreamPlayer = _loops.get(sound)
	if p:
		_loops.erase(sound)
		p.stop()
		p.queue_free()


func stop_all_loops() -> void:
	for sound: String in _loops.keys():
		stop_loop(sound)


func music(track: String) -> void:
	var stream := _stream(track)
	if stream == null:
		_music.stop()
		return
	if _music.stream == stream and _music.playing:
		return
	_make_looping(stream)
	_music.stream = stream
	_music.play()


func stop_music() -> void:
	_music.stop()
