# Hackers Wipeout

Arbeitstitel. Ein Cockpit-Shooter auf einem WipEout-artigen Track, angelehnt an die Spielsequenz aus dem Film "Hackers" (1995). Einzelspieler, kein Rennen: Das Schiff fliegt von selbst vorwärts, man steuert, schießt Zieltafeln und Geschütztürme ab, weicht Barrieren und Geschossen aus und sammelt Punkte. Am Ende kommt die Highscore-Tafel mit den herabfallenden 3D-Buchstaben.

Stand: Version 0.3 (höheres Tempo, Boost als Vorrat, Zieltor am Levelende, Schlusspunkte aus Zeit und Schild). Nur für den internen Gebrauch.

<img width="2560" height="1440" alt="hackers_wipeout_v0 3_zieltor" src="https://github.com/user-attachments/assets/8bef47d8-2a6b-46e8-be23-e3b12b47a5b0" />

## Starten

1. Godot 4.7.2 oder neuer installieren (Standard-Version, kein .NET nötig).
2. In Godot `game/project.godot` importieren und öffnen. Der erste Import der Modelle und Töne dauert einen Moment.
3. F5 drücken.

## Steuerung

| Aktion | Tastatur | Gamepad |
| --- | --- | --- |
| Steuern | WASD oder Pfeiltasten | linker Stick oder Steuerkreuz |
| Laser | Leertaste oder J | A oder RB |
| Rakete (Anzeige `ARM_n`) | Alt oder K | X oder LB |
| Ball, das Special (Anzeige `BALL_n`) | E oder M | Y |
| Boost | Shift oder L | B oder rechter Trigger |
| Bremse | Strg oder I | linker Trigger |
| Start | Enter | Start |
| Pause | Esc oder P | Back |
| Röhrenfilter an/aus | F2 | |
| Raster einer 3 x 3 Videowand an/aus | F3 | |
| Y-Achse umkehren | F4 | |
| Retro-3D (Vertex-Snapping) an/aus | F5 | |
| Auflösung durchschalten (360, 480, 540, 720 Zeilen) | F6 | |
| Rangliste zurücksetzen (nur auf dem Titelbild) | F9 | |
| Vollbild | F11 | |

Die Tastenbelegung steht in `game/scripts/core/input_setup.gd`.

## Was drin ist

- Demo-Level mit 9 km Track: Kurven mit Querneigung, Gefälle, Tunnel, Steilkurve. Flugzeit ohne Boost rund 1 Minute 35.
- Vier Aufgaben mit Toren: drei Zieltafeln, Geschütztürme, ein Spießrutenlauf, sechs Ziele auf einmal.
- Levelziel wie im Film: ein großes Tor, das man abschießen muss. Ziel ist das Emblem oben in der Mitte.
- Boost ist ein Vorrat (Balken unter der Tempo-Skala): Er leert sich beim Benutzen und lädt nur nach, solange die Taste losgelassen ist.
- Schlusspunkte gibt es nur für Zeit und Schild. Die Uhr läuft oben rechts mit.
- Cockpit-Sicht mit grünem HUD nach dem Film: Fadenkreuz, Tempo- und Schildskala, Name, `ARM_n`, Punktezähler.
- Zielhilfe: Liegt ein Ziel nah am Fadenkreuz, wird es aufgeschaltet und die Schüsse fliegen dorthin.
- Schießen kostet Punkte: 100 pro Laserschuss, 1.000 pro Rakete.
- Special: ein Ball pro Spiel. Trifft er das runde Emblem oben an einem gesperrten Tor, springt das Tor auf. Der Ball hat keine Zielhilfe und fliegt genau dorthin, wo das Fadenkreuz beim Abschuss steht.
- Highscore-Szene nach dem Film, Rangliste wird lokal gespeichert, Startwerte wie im Film (KATE 1,012,800 ...).
- Zuschaltbarer Röhrenfilter und Videowand-Raster. Für die echte Videowand beide aus lassen.
- Platzhalter-Modelle aus Blender, Platzhalter-Töne und drei Musikschleifen, alles selbst erzeugt.

## Ordner

```
game/                 Godot-Projekt
  scenes/             main.tscn (Einstieg), hud.tscn, highscore.tscn, dev/
  levels/             demo_level.tscn (im Editor bearbeitbar)
  scripts/core/       Spielzustand, Regeln, Welt, Ton, Einstellungen
  scripts/track/      Track aus Kurve erzeugen
  scripts/ship/       Schiff, Waffen, Geschosse
  scripts/entities/   Zieltafel, Geschütz, Barriere, Kasten, Tor, Zieltor, Aufgabe, Ziellinie, Kulisse
  scripts/ui/         HUD, Titel, Highscore
  scripts/dev/        Level-Generator
  shaders/            Retro-Material, Himmel, Röhrenfilter, Highscore
  assets/             Modelle (.glb), Töne, Schriften, Texturen
blender/              Modell-Generator (Python) und .blend-Quellen
tools/                Texturen, Töne, Testlauf-Skript
docs/                 DESIGN.md (Regeln, Punkte, offene Fragen)
moodboard/            Referenzmaterial aus dem Film
TODO.md               Aufgabenliste mit Stand
```

## Rangliste zurücksetzen

Auf dem Titelbild F9 drücken. Das stellt die Startwerte aus dem Film wieder her.

Von Hand geht es auch: Spiel beenden und die Datei `highscores.json` löschen. Unter Windows liegt sie in `%APPDATA%\Godot\app_userdata\Hackers Wipeout\`. Im selben Ordner liegt `settings.cfg` mit den Einstellungen.

## Level bearbeiten

`game/levels/demo_level.tscn` im Editor öffnen.

- **Track:** Knoten `Track` auswählen, Kurvenpunkte verschieben, Querneigung über den Wert Tilt pro Punkt. Das Mesh baut sich neu, alle Objekte rutschen mit.
- **Objekte:** Jedes Objekt unter `Entities` hat im Inspektor `track_s` (Strecke in Metern), `lateral` (seitlich, 0 = Mitte) und `height`. Werte ändern, das Objekt springt an die Stelle.
- **Aufgabe:** Ein `TaskZone` (Beginn), ein `Gate` (Ende) und beliebig viele Zieltafeln oder Geschütze mit derselben `task_id`.
- **Neues Objekt:** vorhandenes duplizieren und Werte ändern.

Das Demo-Level stammt aus dem Generator `game/scripts/dev/build_demo_level.gd`. Neu erzeugen:

```
godot --headless --path game res://scenes/dev/build_demo_level.tscn
```

Achtung: Das überschreibt Handarbeit an `demo_level.tscn`. Für eigene Level die Szene duplizieren und in `world.gd` den Pfad `level_path` anpassen.

## Modelle, Töne, Texturen neu erzeugen

```
python3 blender/build_models.py        # braucht Blender 5.x oder das Python-Modul bpy
python3 tools/audio/gen_audio.py       # braucht numpy, scipy, ffmpeg
python3 tools/gen_textures.py          # braucht Pillow
```

Modelle von Hand: in Blender bauen, als `.glb` nach `game/assets/models/<name>.glb` exportieren. Die Konventionen (Vertex-Farben, Ausrichtung, Teilenamen) stehen in `blender/README.md`. Die `.blend`-Dateien müssen außerhalb von `game/` bleiben.

Töne von Hand: Datei mit gleichem Namen nach `game/assets/audio/` legen (`.wav`, `.ogg` oder `.mp3`). Die Namen stehen in `tools/audio/README.md`.

## Testlauf ohne Hände

```
godot --path game -- --autoplay --god --start-s=2200
```

Der Autopilot fliegt, weicht aus und schießt. Weitere Schalter stehen oben in `game/scripts/core/main.gd`. `tools/devshots.sh` macht daraus eine Bilderserie (Linux, braucht xvfb).

## Bekannte Grenzen

- Das Bild wird in 960 x 540 gerechnet (F6 schaltet um, 640 x 360 ist die grobe Urfassung). Auf einem Full-HD-Schirm ist das genau Faktor 2.
- Geprüft wurde mit Autopilot und Bildschirmfotos auf einem Software-Renderer. Von Hand gespielt hat es noch niemand: Steuergefühl, Schwierigkeit und Punktebalance sind ungetestet.
- Die Töne sind synthetisch erzeugt und nur gemessen, nicht gehört.
- Die Regel für verfehlte Aufgaben ist vorläufig (siehe `docs/DESIGN.md`).
- Nicht für eine Veröffentlichung geeignet: Titel und die Namen in der Rangliste stammen aus dem Film.

## Lizenzen

- Schriften: Anton und Share Tech Mono, beide SIL Open Font License 1.1 (Lizenztexte in `game/assets/fonts/`).
- Modelle, Texturen, Töne, Musik und Code: für dieses Projekt erzeugt, keine fremden Vorlagen übernommen.
