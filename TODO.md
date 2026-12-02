# Hackers Wipeout: To-do und Lückenanalyse

Stand: 01.12.2026, nach Version 0.3 (spielbare Fassung mit Demo-Level; zuletzt dazugekommen: höheres Tempo, Boost als Vorrat, Zieltor, Schlusspunkte aus Zeit und Schild). Arbeitstitel "Hackers Wipeout", nur intern.

Einstieg und Bedienung: `README.md`. Regeln, Punkte und vorläufige Festlegungen: `docs/DESIGN.md`.

## 1. Was feststeht

- Einzelspieler, kein Rennen. Man fliegt ein Schiff durch einen Track im WipEout-Stil und erfüllt Aufgaben (Ziele treffen, Geschütztürme zerstören, Geschossen ausweichen).
- Punkte sammeln, bei Spielende (Lebensverlust oder Levelende) kommt die Highscore-Szene aus dem Film.
- Engine: Godot 4 (entwickelt mit 4.7.2, GDScript, Compatibility-Renderer).
- Kamera: Cockpit-Sicht mit grünem Ziel-HUD wie im Film.
- Bewegung: Das Schiff fliegt automatisch vorwärts. Der Spieler steuert seitlich, etwas in der Höhe und das Tempo (Boost/Bremse).
- Intern, nicht für eine Veröffentlichung gedacht.
- Ein Demo-Level. Ein Level-Editor kommt vielleicht später.
- Modelle entstehen in Blender. Die erste Fassung ist per Skript erzeugt.
- Die Videowand-Optik ist ein zuschaltbarer Filter, weil eine echte Videowand vorhanden ist.
- Schießen kostet Punkte.
- Special: ein Ball pro Spiel, mit dem man ein gesperrtes Tor aufschießen kann. Er muss gut gezielt sein. Soll getestet werden.
- Die Auflösung liegt etwas über der ersten, sehr groben Fassung.
- Das Grundtempo liegt 50 Prozent über der ersten Fassung.
- Boost verbraucht sich.
- Levelziel ist ein Tor, das man abschießen muss.
- Schlusspunkte berechnen sich aus Rundenzeit und Schild.

## 2. Was die Vorlage zeigt

Quelle: 7 Filmstandbilder und der 55-Sekunden-Schnitt `hackers_game_sequence.mp4` im Ordner `moodboard`. Zeitangaben beziehen sich auf den Schnitt. Die Bilder sind abgefilmte Monitorwände und entsprechend unscharf, die Deutungen sind also teils unsicher (mit "vermutlich" markiert).

### HUD (grün, Vektor-Look)

- Fadenkreuz in der Bildmitte: vier Kreisbögen (oben, unten, links, rechts) um vier kleine Punkte, dazu kurze Striche nach außen.
- Links und rechts je eine senkrechte Skala mit Teilstrichen und einem kleinen Dreieck als Zeiger. Bedeutung im Film nicht erkennbar, vermutlich Tempo und Höhe oder Schild.
- Oben links der Spielername in fetter Blockschrift (KATE, DADE).
- Oben mittig die Anzeige `ARM_8`, vermutlich Waffe oder Munition.
- Oben rechts ein sechsstelliger Punktezähler in grober Pixel- oder Segmentschrift, in einem Rahmen. Die Ziffern sind unscharf, ungefähr abgelesen: 008400, 02x400, 073800. Die letzten beiden Stellen scheinen immer 00 zu sein, Punkte kommen also vermutlich in Hunderterschritten.
- Unten zwei grüne Kreise links und rechts, darunter ein dunkles Armaturenbrett mit grünen und roten Lämpchen (gut zu sehen bei 0:02 bis 0:03).

### Welt und Track

- Tiefroter Himmel mit dunklen Wolkenschlieren.
- Track als schmale, erhöhte Bahn mit seitlichen Banden. Flächen in Rosa, Magenta und Mauve, harte schwarze Schatten, gelb-schwarze Warnstreifen, cremeweiße Linien.
- Sehr starke Schräglage und Rollen der Kamera bis fast 90 Grad (0:09 bis 0:12, 0:24 bis 0:26). Das Tempo wirkt hoch, mit Bewegungsunschärfe.
- Tunnel oder Röhre mit Lichtstreifen (0:17 bis 0:18), danach weißer Blitz.
- Braun texturierte Kuppel oder Planetenoberfläche neben der Strecke (0:12 bis 0:14).
- Außenansicht (0:07 bis 0:08.5): mehrere Schiffe in Rot und Grün auf der Bahn, Werbetafeln am Rand. Es gibt in der Vorlage also weitere Schiffe.

### Ziele und Hindernisse

- Turm mit zwei schrägen Pylonen, dazwischen eine rote Tafel mit Sternsymbol (0:30 bis 0:34.5). Der Zähler steht hier bei etwa 073800, kurz danach folgt ein Vollbildblitz.
- Sechseckiges Tor oder Tunneleingang mit rundem Emblem in der Mitte, genau im Fadenkreuz (0:05.5 bis 0:06.5, 0:35.5 bis 0:36.5).
- Taumelnder Kasten oder Rahmen mit rot-weißer Tafel über der Bahn (0:10.5 bis 0:12).
- Quer stehende Barriere mit Warnstreifen (0:21.5).
- Weißer Laserstrahl quer durchs Bild und blau-weißer Blitz auf der Bahnmitte (0:28 bis 0:29), vermutlich Geschützfeuer und Treffer.
- Objekt im Fadenkreuz im Dunkeln, danach bildfüllende Explosion (0:37 bis 0:38.5).

### Highscore-Szene (0:39 bis 0:54)

- Eigene 3D-Szene: blauer Himmel mit Wolken, dunkle Säulen, graue Steinsockel.
- Einträge als extrudierte, orange Blockbuchstaben im Format `NAME-1,012,800`. Sichtbar: KATE-1,012,800, KATE-1,010,200, KATE-1,009,500.
- Der neue Eintrag `DADE-1,013,700` kommt hochkant von oben, dreht sich in die Waagerechte und zerschlägt den bisherigen ersten Platz. Die alten Buchstaben fliegen auseinander.
- Achtung: Der Zähler im Spiel ist sechsstellig, die Highscores liegen über einer Million. Das passt im Film nicht zusammen, wir brauchen ein eigenes, stimmiges Punktesystem.

### Rahmen

- Stehautomat mit zweihändigem Steuerknüppel samt Abzug (0:22 bis 0:23.5).
- Videowand aus 3 x 3 Röhrenmonitoren mit sichtbaren Stegen und Zeilenstruktur.
- Die 7 WipEout-Screenshots im Moodboard zeigen das fertige PS1-Spiel (Verfolgerkamera, Rundenzeit, Positionsanzeige). Sie taugen als Referenz für Trackbau und Texturstil, nicht für HUD oder Spielablauf.

## 3. Ergebnis der Recherche

- Die Filmsequenz ist vorgerenderte CGI, kein laufendes Spiel. Sie geht auf einen Konzeptclip von Jim Bowers (Psygnosis) zurück, der intern für das Projekt WipEout werben sollte und für den Film erweitert wurde. Der Artikel nennt den Ursprungsclip eine "dogfighting chase scene". Es existieren also keine Spielregeln, die man nachbauen könnte. Die Regeln müssen wir selbst entwerfen.
- Zu Werkzeugen, Dauer und Details der Produktion habe ich in den gelesenen Quellen nichts gefunden.
- Einen spielbaren Nachbau der Filmversion habe ich bei einer kurzen Suche nicht gefunden. Das war keine erschöpfende Suche.
- Technische Referenz: `phoboslab/wipeout-rewrite` (C, läuft auch im Browser) und die zugehörigen Blogartikel beschreiben Trackaufbau (Vertices, Quads, Track Sections), Vertex-Beleuchtung und affine Texturen des Originals. Der Code hat keine Lizenz, kommerzielle Nutzung ist ausdrücklich untersagt, die Spieldaten sind nicht enthalten. Für uns also nur Lesestoff, kein Code und keine Assets übernehmen.
- Godot: Laut Suchergebnissen ist 4.7.x die aktuelle stabile Reihe, 4.8 ist in der Beta. Das habe ich nur aus Überschriften, bitte beim Download prüfen.

Quellen: [Time Extension, The Making of WipEout](https://timeextension.com/features/the-making-of-wipeout-the-trailblazer-of-generation-playstation), [Wikipedia, Wipeout (video game)](https://en.wikipedia.org/wiki/Wipeout_(video_game)), [MobyGames Trivia](https://www.mobygames.com/game/dos/wipeout/trivia), [phoboslab, Rewriting wipEout](https://phoboslab.org/log/2023/08/rewriting-wipeout), [phoboslab, Reverse Engineering WipEout](https://phoboslab.org/log/2015/04/reverse-engineering-wipeout-psx), [wipeout-rewrite auf GitHub](https://github.com/phoboslab/wipeout-rewrite).

## 4. To-do

Abgehakt heißt: in Version 0.1 vorhanden und per Autopilot-Testlauf mit Bildschirmfotos geprüft. Von Hand gespielt und angehört hat es noch niemand.

### Als Nächstes (Reihenfolge nach Wirkung)

- [ ] Von Hand spielen, mit Tastatur und Gamepad: Steuergefühl, Tempo, Bahnbreite, Zielhilfe, Schwierigkeit notieren.
- [ ] Töne und Musik anhören, Lautstärken nachstimmen, Störendes ersetzen.
- [ ] Den Ball testen: Ist das Emblem als Ziel zu schwer oder zu leicht (`BALL_HIT_TOLERANCE` in `rules.gd`)? Reicht einer pro Spiel?
- [ ] Schusskosten testen: 100 pro Laserschuss, 1.000 pro Rakete. Fühlt sich das fair an?
- [ ] Tempo und Boost testen: 87 m/s normal, 130 mit Boost. Reicht der Vorrat (3,6 Sekunden, lädt in 14 Sekunden nach)?
- [ ] Zieltor testen: 24 Treffer aufs Emblem, Anflug 800 m. Zu leicht, zu schwer?
- [ ] Auflösung beurteilen: Standard ist jetzt 960 x 540, mit F6 lassen sich 360, 480, 540 und 720 Zeilen vergleichen.
- [ ] Regel für verfehlte Aufgaben bestätigen (vorläufig: Tor bleibt zu, Leben weg, Neustart vor der Aufgabe, Ausweg ist der Ball).
- [ ] Auf der echten Videowand testen: Auflösung, Seitenverhältnis, Lesbarkeit des HUD.
- [ ] Git-Repository anlegen (`.gitignore` und `.gitattributes` liegen bereit, `git init` ist noch nicht gemacht).

### Phase 0: Grundlagen

- [x] Godot-Version festgelegt: 4.7.2, GDScript.
- [x] Ordnerstruktur: `game/`, `blender/`, `tools/`, `docs/`, `moodboard/`.
- [x] Interne Auflösung 960 x 540 (16:9), grob vergrößert, per F6 umschaltbar. Die erste Fassung hatte 640 x 360.
- [x] Eingabe für Tastatur und Gamepad.
- [x] Spielregeln als Design-Dokument (`docs/DESIGN.md`).
- [x] Veröffentlichungsziel geklärt: intern.
- [ ] Git-Repository anlegen, großes Video per Git LFS oder außerhalb halten.
- [ ] Seitenverhältnis an die echte Videowand anpassen, falls sie nicht 16:9 ist.
- [ ] Flightstick wie im Film anschließen und Achsen prüfen.

### Phase 1: Flug

- [x] Track aus Kurve (`Path3D`) mit Querneigung, Mesh mit Bahn, Banden, Tunnel und Stützen, im Editor bearbeitbar.
- [x] Schiff im Track-Raum, automatischer Vorwärtsflug, Boost und Bremse.
- [x] Boost als Vorrat mit Anzeige im HUD.
- [x] Cockpit-Kamera mit Rollen in Kurven, Sichtfeld abhängig vom Tempo, Wackeln bei Treffern.
- [x] Bandenkollision mit Abprallen, Tempoverlust und Schaden.
- [x] Demo-Strecke mit Geraden, Kurven, Gefälle, Tunnel, Steilkurve und langem Schlussanflug (9 km).
- [ ] Spieltest: Fühlt sich das Fliegen gut an? Danach Werte in `ship.gd` nachstellen.
- [ ] Schraube oder Looping ausprobieren (Film: Rollen bis fast 90 Grad, bisher bis 46 Grad Querneigung).

### Phase 2: Schießen und Gegner

- [x] Laser mit festem Fadenkreuz und Zielhilfe (Aufschaltung).
- [x] Raketen mit Zielverfolgung, Anzeige `ARM_n`.
- [x] Schießen kostet Punkte.
- [x] Special: ein Ball pro Spiel ohne Zielhilfe, schießt ein gesperrtes Tor auf, wenn er das Emblem trifft.
- [x] Zieltafel mit Stern auf Pylon-Turm.
- [x] Geschützturm mit sichtbaren Geschossen und Vorhalt.
- [x] Barrieren (links, rechts, mittig, niedrig, hoch) und taumelnde Kästen.
- [x] Schild, drei Leben, Neustart am Kontrollpunkt.
- [ ] Fremde Schiffe auf der Bahn als bewegliche Ziele (Film 0:07). Ein Schiffsmodell liegt bereit.
- [ ] Auffüller für Schild oder Raketen auf der Strecke.

### Phase 3: Aufgaben und Level

- [x] Aufgabensystem mit Startlinie, Zielen, Tor, Erfolg und Fehlschlag.
- [x] Zwei Aufgabenarten: alles zerstören, durchkommen.
- [x] Demo-Level mit vier Aufgaben als bearbeitbare Szene, erzeugt aus einem Generator-Skript.
- [x] Punktetabelle in `rules.gd`.
- [ ] Regel für Fehlschlag endgültig festlegen, nachdem der Ball getestet ist.
- [ ] Weitere Aufgabenarten: Zeitlimit, bestimmte Reihenfolge, nur mit Raketen, bewegliches Ziel.
- [x] Zieltor am Levelende, das abgeschossen werden muss.
- [x] Schlusspunkte aus Zeit und Schild, Uhr im HUD.
- [ ] Punktebalance nach Spieltests (Autopilot ohne Boost: 974.900 bei 1:33,7 und 60 Prozent Schild, KATE steht bei 1.012.800).
- [ ] Level-Editor oder mindestens ein bequemerer Weg, Objekte entlang der Strecke zu setzen.

### Phase 4: HUD

- [x] Fadenkreuz, zwei Seitenskalen, Name, `ARM_n`, Punktezähler, zwei Lampen nach dem Film.
- [x] Bedeutung festgelegt: links Tempo, rechts Schild, Lampen für Aufschaltung und Warnung.
- [x] Aufgabenanzeige, Meldungen, Punkte-Einblendungen, Trefferblitz.
- [x] Anzeige `BALL_n` und Marke auf dem Emblem des gesperrten Tors.
- [x] Cockpit-Armaturen als Modell.
- [ ] Zähler: Lücke bei der Ziffer 1 schließen.
- [ ] Lesbarkeit von Orange auf rotem Himmel verbessern.
- [ ] HUD mit scharfen Einzelbildern aus dem Film abgleichen.

### Phase 5: Look

- [x] Palette aus den Standbildern.
- [x] Low-Res-Rendering, Retro-Material mit Vertex-Snapping und Distanznebel.
- [x] Roter Himmel mit Wolkenschlieren.
- [x] Modelle aus Blender: Cockpit, Zielturm, Geschütz, Tor, Kasten, Werbetafel, Kuppel, Turm, Bogen, Schiff.
- [x] Effekte: Laser, Explosion mit Trümmern, Vollbildblitz.
- [x] Zuschaltbarer Röhrenfilter und Videowand-Raster.
- [ ] Modelle von Hand in Blender überarbeiten (die Skriptfassung liefert einfache Grundformen).
- [ ] Texturen für den Track von Hand malen (bisher erzeugte Platzhalter).
- [ ] Geschwindigkeitslinien im Tunnel, Antriebsflammen, Funken an der Bande.
- [ ] Affine Texturen als Option prüfen (im Shader vorbereitet, abgeschaltet).

### Phase 6: Highscore

- [x] Namenseingabe auf dem Titelbild (bis 6 Zeichen).
- [x] 3D-Szene mit Himmel, Säulen, Steinstufen.
- [x] Extrudierte Einträge im Format `NAME-1,013,700`.
- [x] Neuer Eintrag fällt hochkant herab, kippt, zerschlägt den verdrängten Eintrag.
- [x] Rangliste lokal gespeichert, Startwerte wie im Film. Zurücksetzen mit F9 auf dem Titelbild.
- [x] Fall "nicht in der Liste".
- [ ] Auf einer Grafikkarte bei voller Bildrate ansehen (bisher nur langsam auf Software-Renderer gesehen).
- [ ] Timing auf die Töne abstimmen.

### Phase 7: Ton

- [x] 24 Effekte und 3 Musikschleifen, vollständig selbst erzeugt.
- [ ] Anhören und nachstimmen (bisher nur gemessen).
- [ ] Musik von einem Menschen komponieren oder frei lizenzierte Stücke wählen.

### Phase 8: Rahmen

- [x] Titelbild mit Autopilot-Flug im Hintergrund, Pause, Game Over, Rückkehr zum Titel.
- [ ] Export für Windows einrichten und testen.
- [ ] Einstellungsmenü (Lautstärke, Tasten) statt nur Funktionstasten.
- [ ] Spielhallen-Betrieb: automatischer Neustart ohne Tastatur.

## 5. Was fehlt

### Geprüft und ungeprüft

- Geprüft: Das Spiel startet, der Autopilot fliegt das ganze Level, alle vier Aufgaben, Tor-Crash, Game Over, Highscore mit und ohne Platzierung, Rückkehr zum Titel. Der Ball schießt ein Tor auf, ein verschossener Ball lässt es zu. Das Zieltor wird zerstört, danach folgt die Schlussabrechnung. Keine Skriptfehler in der Ausgabe.
- Ungeprüft: alles, was Hände und Ohren braucht. Steuergefühl, Schwierigkeit, Gamepad, Ton, Bildrate auf echter Hardware, Windows.

### Spielregeln

- Verfehlte Aufgabe: vorläufige Regel mit dem Ball als Ausweg, Entscheidung nach dem Test.
- Ball und Schusskosten: Werte sind erste Vorschläge.
- Rolle der anderen Schiffe: noch nicht umgesetzt.
- Schwierigkeitskurve und Länge: ein Level mit rund 1 Minute 35 Flugzeit ohne Boost. Durch das höhere Tempo ist es kürzer geworden, bei Bedarf Strecke verlängern.

### Referenzmaterial

- Der Schnitt umfasst 55 Sekunden. Im Shotcut-Projekt liegt die Szene bei 14:46 bis 17:54 im Film. Lohnt sich, die gesamte Szene Bild für Bild auf weitere Spielmomente durchzugehen.
- Scharfe Einzelbilder vom HUD und von der Highscore-Schrift.
- Ton der Szene als Referenz für Effekte.

### Rechte (keine Rechtsberatung)

- Für den internen Gebrauch unkritisch. Titel, die Namen in der Rangliste und die Nähe zur Filmszene machen eine Veröffentlichung in dieser Form ungeeignet.
- Aus `wipeout-rewrite` und dem Originalspiel wurde nichts übernommen. Logos auf den Werbetafeln und das Schiff sind eigene Entwürfe.

## 6. Offene Fragen

1. Passt der Ball so (Ziel ist das Emblem, einer pro Spiel, keine Punkte)? Bleibt es sonst bei der Regel für verfehlte Aufgaben?
2. Welches Seitenverhältnis und welche Auflösung hat die Videowand?
3. Welches Eingabegerät soll am Ende benutzt werden (Flightstick wie im Film)?
4. Wer überarbeitet die Modelle in Blender, wer kümmert sich um den Ton?
