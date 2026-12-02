# Blender-Modelle

Alle Modelle entstehen aus einem einzigen Skript. Die `.blend`-Dateien hier sind erzeugte Quellen
zum Ansehen und Nachbearbeiten, das Spiel lädt nur die `.glb`-Dateien aus `game/assets/models/`.

## Bauen

```
python3 blender/build_models.py                  # alle Modelle bauen und prüfen
python3 blender/build_models.py --only gate      # nur eines (mehrere mit Komma: gate,arch)
python3 blender/build_models.py --check          # nichts bauen, nur die vorhandenen glb prüfen
blender --background --python blender/build_models.py -- --only gate
```

Voraussetzung: Blender 5.x oder das Python-Modul `bpy` (getestet mit bpy 5.3) und `numpy`.
Am Ende druckt das Skript eine Tabelle (Dreiecke, Bounding-Box, Drehpunkte, Freiräume) und endet
mit Fehlercode 1, wenn eine Prüfung scheitert.

## Konventionen

- **Koordinaten im Skript sind Godot-Koordinaten** in Metern: x seitlich, y oben, z zum Betrachter.
  Vorderseite zeigt nach +z (Blender: -Y), der Spieler fliegt nach -z. Die Umrechnung nach Blender
  (Z oben) macht `to_blender()`, der glTF-Export läuft mit +Y oben.
- Ursprung auf Fahrbahnhöhe in der Bahnmitte, außer wo unten anders angegeben.
- **Farben nur als Vertex-Farben** (COLOR_0), keine Texturen, keine Bilder. Im Skript stehen
  sRGB-Hexwerte (`col("#rrggbb")`).
- **Farbraum:** Der Compatibility-Renderer gibt Vertex-Farben mit dem Retro-Shader unverändert aus
  (gemessen: gespeicherter Wert = Pixelwert). Deshalb stehen die sRGB-Zahlen direkt in COLOR_0.
  Schalter im Skript: `LINEAR_COLORS` (nur umstellen, wenn der Renderer gewechselt wird).
- **Glow:** Objekte mit `_glow` im Namen rendert das Spiel ohne Schattierung mit emission 1.4,
  also Farbe mal 2.4. Glow-Farben (`glow("#rrggbb")`) werden deshalb vorab durch `GLOW_GAIN = 2.4`
  geteilt, damit im Spiel genau der Hexwert erscheint. Ändert sich die Emission in `kit.gd`,
  muss `GLOW_GAIN` mitziehen.
- Flächen sind flach schattiert, Normalen zeigen nach außen. Helfer wie `box`, `prism`, `beam`,
  `cyl`, `frustum` richten die Flächen selbst aus; bei `poly` gibt man die Blickrichtung an.
- Keine deckungsgleichen Flächen in verschiedenen Farben. Aufgesetzte Details liegen mindestens
  0.25 m vor der Fläche oder sind lückenlos gekachelt (`stripes`, `ring_fill`), sonst flimmert es
  auf große Entfernung.
- Transformationen sind angewendet. Ausnahme sind Teile mit Drehpunkt (`Part(name, pivot=...)`),
  die als eigene Knoten mit Verschiebung im glb stehen.
- Das Spiel findet Teile über den Namensanfang (ohne Groß/Kleinschreibung), siehe `Kit.find_node`.

## Modelle und benannte Teile

| Modell | Teile (Drehpunkt in Godot-Koordinaten) | Hinweise |
| --- | --- | --- |
| `cockpit` | `Dash`, `Lamps_green_glow`, `Lamps_red_glow`, `Lamps_amber_glow` | Kamera im Ursprung, Blick nach -z. Entworfen im Tangens-Raum (`rim_xy`), siehe Kommentar im Skript |
| `target_tower` | `Tower`, darin `Tower_lamps_glow`; `Panel` (0, 8.5, 0), darin `Panel_star_glow` | Masten bei x = +-12.65 bis 15.45, Querträger auf 12.5 m, Tafel 4.6 m |
| `turret` | `Base`; `Head` (0, 2, 0), darin `Head_sensor_glow` | Rohre zeigen im Kopf-Koordinatensystem nach -z (für look-at) |
| `gate` | `Gate`, `Emblem_glow` | Umriss in `gate_outline()`. Energiefeld und Signallampen kommen aus dem Spielcode |
| `crate` | `Crate` | Ursprung in der Mitte, 2.6 m |
| `billboard` | `Board`, `Art_glow` | Tafel 16 x 8 m, Unterkante 7 m, Pfosten bis 12 m unter den Ursprung. Grafik ist frei erfunden |
| `dome` | `Dome` | Radius 60 m, Ursprung in der Mitte des Grundkreises |
| `tower` | `Skyscraper`, `Strips_glow`, `Beacon_glow` | 20 x 20 m, 130 m hoch, Ursprung am Boden |
| `arch` | `Arch`, `Lamp_L_glow`, `Lamp_R_glow` | Umriss in `arch_outline()` |
| `ship` | `Ship`, `Exhaust_L_glow`, `Exhaust_R_glow` | Bug zeigt nach -z, Ursprung in der Mitte, eigener Entwurf |

## Neues Modell hinzufügen

1. Funktion `build_<name>()` schreiben, die eine Liste von `Part`-Objekten zurückgibt.
2. In `MODELS` eintragen.
3. Bei Bedarf Prüfungen in `checks()` ergänzen (Drehpunkte, Freiräume, Maße).

## Bekannte Punkte

- Godot erzeugt beim Import automatisch LOD-Stufen. Auf mehrere hundert Meter verschwinden dadurch
  einzelne Kleinteile (Lampen, Ringe im Emblem). Wer das nicht will, setzt in Godot `lod_bias` an
  den Instanzen hoch oder schaltet "Generate LODs" in den Importvorgaben ab.
- Im Cockpit hängt die Bildabdeckung vom FOV ab: bei 74 Grad etwa 17 % in der Mitte und 25 % am
  Rand, bei 94 Grad etwa 27 % und 35 %.
