# Ton: Effekte und Musik

Alle Klänge des Spiels entstehen rein synthetisch aus `gen_audio.py` (Python, numpy, scipy).
Es gibt keine Samples und keine fremden Vorlagen, alles gehört dem Team.

## Erzeugen

    python3 tools/audio/gen_audio.py                 # alles erzeugen und prüfen
    python3 tools/audio/gen_audio.py --only laser    # nur einen Klang (Schalter mehrfach möglich)
    python3 tools/audio/gen_audio.py --check         # nur vorhandene Dateien messen
    python3 tools/audio/gen_audio.py --out /tmp/x    # in ein anderes Verzeichnis schreiben

Voraussetzungen: Python 3 mit numpy und scipy, dazu ffmpeg mit libvorbis für die Musik.
Ziel ist `game/assets/audio/`. Der Lauf dauert etwa 20 Sekunden und ist deterministisch:
gleicher Code ergibt bitgleiche Dateien.

Am Ende steht eine Messtabelle (Dauer, Spitze, RMS, Gleichanteil, Clipping, Anteil über 9 kHz,
bei Schleifen die Naht). Liegt etwas außerhalb der Sollwerte, endet das Skript mit Fehlercode 1.

## Klänge

Dateiname ohne Endung = Name im Aufruf `Audio.play(name)`, `Audio.loop(name)`, `Audio.music(name)`.

Effekte, 16 Bit mono, 32 kHz, WAV:

| Name | Inhalt |
|---|---|
| `laser` | Bordkanone, kurzer Zapp |
| `rocket` | Raketenstart mit Schub und Wumms |
| `empty` | trockenes Klicken, keine Raketen mehr |
| `lock` | Doppelton der Zielerfassung |
| `hit` | Treffer auf Panzerung |
| `explosion` | Ziel oder Geschütz explodiert |
| `explosion_big` | eigenes Schiff zerstört |
| `enemy_shot` | Geschütz feuert |
| `player_hit` | Treffer auf den Schild |
| `wall_hit` | Streifen der Streckenwand |
| `crash` | Aufprall auf eine Sperre |
| `alarm` | Zweiton-Warnung vor verschlossenem Tor |
| `task_start`, `task_done` | Aufgabe angekündigt, Aufgabe erfüllt |
| `gate_open` | Energiefeld fährt herunter, Riegel fällt |
| `respawn` | Schiff erscheint neu |
| `level_done`, `game_over` | Jingles |
| `ui_move`, `ui_ok` | Menü |
| `score_fall`, `score_slam`, `letters_scatter` | Steinschrift der Bestenliste |
| `engine` | Antrieb, nahtlose Schleife von 2,0 s |

Musik, stereo, 44,1 kHz, OGG Vorbis (Qualität 5, Titelmusik 8 wegen der Schleifennaht),
jeweils eine ganze Zahl von Takten:

| Name | Inhalt |
|---|---|
| `music_game` | 140 BPM, 40 Takte, a-Moll, fünf Abschnitte zu je 8 Takten |
| `music_title` | 90 BPM, 16 Takte, Flächen und gedämpfter Puls |
| `music_highscore` | 105 BPM, 16 Takte, entspannt und siegreich |

## Schleifen

- `engine.wav` enthält einen `smpl`-Block mit einer Schleife über die ganze Datei. Godot liest
  ihn beim Import (Loop Mode "Detect from WAV"). Das ist nötig, weil Godot WAV standardmäßig
  als QOA komprimiert importiert und `audio.gd` das Schleifenende dann aus der komprimierten
  Datengröße falsch berechnen würde.
- Die Musik wird über das Taktende hinaus gerendert, der Ausklang (Echo, Hall) wird auf den
  Anfang zurückgefaltet. Deshalb schließt die Schleife ohne Naht.

## Einen Klang durch eine handgemachte Datei ersetzen

1. Datei unter demselben Namen nach `game/assets/audio/` legen, als `.wav`, `.ogg` oder `.mp3`.
   Gesucht wird in dieser Reihenfolge, die erste gefundene Endung gewinnt. Wer also `laser.ogg`
   liefert, muss `laser.wav` löschen.
2. Den Namen im Skript aus `EFFECTS` bzw. `MUSIC` (und aus `SPEC`) entfernen, sonst überschreibt
   der nächste Gesamtlauf die Datei wieder. Alternativ nur noch mit `--only` arbeiten.
3. Pegel an die Nachbarn anpassen: laute Effekte etwa -3 dBFS Spitze, Menütöne etwa -14 bis
   -16 dBFS, Musik etwa -3 dBFS. `--check` misst nur Namen, die das Skript noch kennt.
4. Schleifen: Ende muss klickfrei in den Anfang übergehen. Bei WAV entweder einen `smpl`-Block
   mitgeben oder in Godot im Import-Reiter "Loop Mode: Forward" setzen. Musik braucht eine
   ganze Zahl von Takten.
