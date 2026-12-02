# Design: Stand Version 0.3

Dieses Dokument hält fest, wie das Spiel im Moment funktioniert und was davon vorläufig ist. Die Filmsequenz ist vorgerenderte CGI ohne Regelwerk, alle Regeln hier sind also eigene Festlegungen.

## Entscheidungen

| Thema | Entscheidung | Von wem |
| --- | --- | --- |
| Engine | Godot 4 (entwickelt mit 4.7.2, Compatibility-Renderer, GDScript) | Andreas / Umsetzung |
| Kamera | Cockpit wie im Film | Andreas |
| Bewegung | automatisch vorwärts, frei auf der Bahn | Andreas |
| Zweck | intern, nicht zur Veröffentlichung | Andreas |
| Umfang | ein Demo-Level, Level-Editor vielleicht später | Andreas |
| Modelle | in Blender, erste Fassung per Skript erzeugt | Andreas / Umsetzung |
| Videowand | echte Wand vorhanden, Filter nur zuschaltbar | Andreas |
| Verfehlte Aufgabe | Tor bleibt zu (vorläufig). Ausweg: der Ball, siehe unten | Andreas / offen |
| Schießen | kostet Punkte | Andreas |
| Special | ein Ball pro Spiel, schießt ein Tor auf, muss gut gezielt sein. Soll getestet werden | Andreas |
| Auflösung | etwas höher als die erste Fassung: 960 x 540 statt 640 x 360 | Andreas / Umsetzung |
| Tempo | Grundtempo 50 Prozent höher als in der ersten Fassung | Andreas |
| Boost | verbraucht sich | Andreas |
| Levelziel | ein Tor, das man abschießen muss, wie im Vorbild | Andreas |
| Schlusspunkte | aus Rundenzeit und Schild, als Anreiz schnell zu fliegen und nicht getroffen zu werden | Andreas |

## Flug

- Das Schiff bewegt sich im Track-Raum: Strecke s läuft von selbst, der Spieler steuert die Nase (bis 24 Grad seitlich, 13 Grad hoch und runter). Daraus ergeben sich seitlicher Versatz und Höhe (1,1 bis 6 m über der Bahn, im Tunnel niedriger).
- Tempo: 87 m/s normal, 130 mit Boost, 55 mit Bremse. Das Grundtempo liegt damit 50 Prozent über der ersten Fassung (58), Boost und Bremse habe ich im gleichen Verhältnis mitgezogen.
- Boost ist ein Vorrat (0 bis 100). Er leert sich mit 28 pro Sekunde, ein voller Vorrat reicht also rund 3,6 Sekunden. Nachgeladen wird mit 7 pro Sekunde, aber nur solange die Boost-Taste losgelassen ist. Unter 15 zündet er nicht. Jede erfüllte Aufgabe gibt 35 zurück. Die Werte stehen in `rules.gd` und sind erste Vorschläge.
- In Kurven drückt die Fliehkraft nach außen. Bandenkontakt kostet Tempo und 5 Schild.
- Das Fadenkreuz sitzt fest in der Bildmitte. Zielen heißt das Schiff ausrichten. Die Zielhilfe schaltet Ziele auf, die näher als etwa 5 Grad am Fadenkreuz liegen (Reichweite 420 m).

## Waffen

- Laser: unbegrenzt, 9 Schuss pro Sekunde, 1 Schaden. Jeder Schuss kostet 100 Punkte.
- Raketen: 8 Stück (Anzeige `ARM_8`), verfolgen das aufgeschaltete Ziel, 8 Schaden mit Flächenwirkung. Jede erfüllte Aufgabe gibt 2 zurück. Jede Rakete kostet 1.000 Punkte.
- Der Punktestand fällt durch Schusskosten nie unter 0.

### Schusskosten

Dauerfeuer über das ganze Level (rund 130 Sekunden) kostet etwa 117.000 Punkte, also mehr als der Abstand zwischen einem sehr guten Lauf und KATE. Gezieltes Schießen kostet fast nichts: eine Zieltafel braucht 2 Treffer (200 Punkte) und bringt 15.000. Die Werte stehen in `rules.gd` (`PTS_SHOT_COST`, `PTS_ROCKET_COST`) und sind Vorschläge von mir, keine Vorgabe.

### Special: der Ball

- Ein Ball pro Spiel (Anzeige `BALL_1` unter `ARM_n`, Taste E oder Gamepad Y). Er wird nach einem Lebensverlust nicht aufgefüllt.
- Er fliegt geradeaus genau dorthin, wo das Fadenkreuz beim Abschuss steht. Keine Zielhilfe, keine Lenkung. Tempo 170 m/s plus das Tempo des Schiffs, Flugzeit höchstens 4,5 Sekunden.
- Trifft er das runde Emblem oben in der Mitte eines gesperrten Tors, springt das Tor auf. Das Emblem pulsiert, solange das Tor gesperrt ist, und das HUD markiert es mit einer Raute und dem Wort BALL, solange der Ball noch da ist.
- Trefferzone: Emblemradius 1,85 m plus Ballradius 1,1 m plus 0,6 m Zugabe. Aus 200 m Entfernung sind das am Bildschirm nur wenige Pixel um die Mitte des Emblems. Die Zugabe (`BALL_HIT_TOLERANCE`) ist die Stellschraube für die Schwierigkeit.
- Ein aufgeschossenes Tor gibt keine Punkte und keinen Aufgabenbonus. Wer danach doch noch alle Ziele der Aufgabe erwischt, bekommt den Bonus trotzdem.
- Daneben geschossen heißt: Ball weg, Tor bleibt zu.
- Alles andere, was der Ball streift (Zieltafel, Geschütz, Kasten), geht kaputt und bringt die normalen Punkte.
- Tore von Durchkomm-Aufgaben öffnen von selbst und werden nicht als Ballziel markiert.

Offen und zu testen: ob ein Ball pro Spiel passt, ob das Emblem die richtige Größe hat, und ob der Ball Punkte kosten oder bringen soll.

## Objekte

| Objekt | Verhalten | Treffer | Punkte |
| --- | --- | --- | --- |
| Zieltafel (Stern auf Pylon-Turm) | steht, man fliegt darunter durch | 2 | 15.000 |
| Geschützturm | feuert sichtbare Geschosse mit Vorhalt, 20 Schaden | 4 | 25.000 |
| Kasten | taumelt über der Bahn, Rammen kostet 15 Schild | 1 | 5.000 |
| Barriere | nicht zerstörbar: links, rechts, mittig, niedrig (drüber) oder hoch (drunter), Rammen kostet 35 Schild | | |
| Tor | gesperrt, bis die Aufgabe erfüllt ist | | |

## Aufgaben

Eine Aufgabe beginnt an einer Startlinie und endet an einem Tor.

- **destroy:** Alle Ziele der Aufgabe zerstören, dann öffnet das Tor.
- **survive:** Das Tor öffnet kurz vor der Ankunft von selbst. Es geht darum, ohne Treffer durchzukommen.

Belohnung: 60.000 Punkte, bis 30.000 Zeitbonus (je früher erledigt, desto mehr), 25.000 extra ohne Schaden, dazu 2 Raketen, 20 Schild und 35 Boost.

### Verfehlte Aufgabe (vorläufig)

Das Tor bleibt zu. Wer hineinfliegt, verliert ein Leben und startet 70 m vor der Aufgabe neu. Die Ziele der Aufgabe sind dann wieder da. Mit der Bremse gewinnt man Zeit. Einmal pro Spiel kann man sich mit dem Ball retten (siehe oben).

Andreas hat diese Frage zunächst offen gelassen und dann den Ball als Ausweg vorgeschlagen. Die Grundregel ist die einfachste, die mit dem automatischen Vorwärtsflug funktioniert. Alternativen: Abschnitt als Schleife wiederholen, Strafroute, oder nur Punktabzug bei offenem Tor. Die Logik sitzt in `world.gd` (`_update_tasks`, `_after_death`).

## Levelziel: das Zieltor

- Am Ende des Levels steht ein großes Tor mit orangefarbenem Feld. Es muss abgeschossen werden, bevor man es erreicht.
- Ziel ist das Emblem oben in der Mitte. Die Zielhilfe greift, das Tor hält 24 Lasertreffer aus (eine Rakete zählt 8). Der Ball zerstört es mit einem Treffer.
- Die Aufgabe beginnt 800 m vor dem Tor. Bei 87 m/s sind das gut 9 Sekunden, mit der Bremse mehr. Zwei Geschütze bewachen den Anflug.
- Zerstört: Kette von Explosionen, Level geschafft, Schlussabrechnung, Highscore.
- Nicht geschafft: Wer das Tor erreicht, verliert ein Leben und fliegt den Anflug noch einmal. Das Tor ist dann wieder ganz.
- Vorbild ist die Filmszene bei 0:35 bis 0:38 im Schnitt: Tor mit Emblem im Fadenkreuz, danach die bildfüllende Explosion.

## Schild und Leben

- Schild 100, drei Leben. Schild auf 0 heißt Leben weg und Neustart am letzten Kontrollpunkt (hinter dem letzten Tor oder vor der laufenden Aufgabe), danach 2,5 Sekunden unverwundbar.
- Kein Leben mehr: Game Over, weiter zur Highscore-Tafel.

## Punkte

Alle Werte sind Vielfache von 100 und stehen in `game/scripts/core/rules.gd`.

Im Film zeigt der Zähler im Spiel sechs Stellen, die Highscores liegen über einer Million. Hier gibt es einen durchgehenden Zähler mit sieben Stellen.

### Schlussabrechnung

Am Ziel zählen nur Zeit und Schild:

- **Zeit:** 2.000 Punkte pro Sekunde unter 2:30. Wer 1:30 braucht, bekommt 120.000, wer länger als 2:30 braucht, nichts. Die Uhr läuft ab dem Start durch, auch während der Explosion nach einem Absturz.
- **Schild:** 800 Punkte pro Prozent Schild am Ziel, also höchstens 80.000.
- **Meine Ergänzung:** Jedes verlorene Leben kürzt den Schildbonus um ein Drittel. Ohne das würde sich ein absichtlicher Absturz kurz vor dem Ziel lohnen, weil der Schild danach wieder voll ist.

Einen festen Zielbonus und Punkte pro übrigem Leben gibt es nicht mehr. Das zerstörte Zieltor bringt 60.000 wie ein Abschuss.

### Abstimmung

Gemessen mit dem Autopiloten im Demo-Level, ein Lauf: 974.900 Punkte bei 1:33,7 und 60 Prozent Schild, drei Leben, alle vier Aufgaben, alle 37 Ziele. Der Autopilot benutzt keinen Boost und kassierte fünf Treffer.

Das heißt: Wer so fliegt wie der Autopilot, bleibt knapp unter KATE (1.012.800). Um sie zu schlagen, muss man schneller sein (Boost) oder weniger Treffer kassieren. Jede Sekunde ist 2.000 wert, jeder Treffer eines Geschützes 16.000 Schildbonus. Das rechnerische Maximum habe ich nicht neu bestimmt, weil die erreichbare Bestzeit vom Boost abhängt und noch niemand von Hand geflogen ist.

## HUD

| Element | Bedeutung |
| --- | --- |
| Fadenkreuz Mitte | Schussrichtung, wird bei Aufschaltung gelbgrün |
| Skala links (SPD) | Tempo zwischen Bremse und Boost |
| Balken darunter (BOOST) | Boost-Vorrat, blinkt wenn er zum Zünden nicht reicht |
| TIME unter dem Zähler | Laufzeit, bestimmt den Zeitbonus |
| Skala rechts (SHD) | Schild, blinkt unter 30 |
| Name oben links | Pilot, darunter die Leben |
| `ARM_n` oben Mitte | Raketen |
| `BALL_n` darunter | Special: Ball noch da (1) oder verbraucht (0) |
| Raute mit BALL am Tor | Emblem des nächsten gesperrten Tors, Ziel für den Ball |
| Zähler oben rechts | Punkte |
| Lampe unten links (LOCK) | Ziel aufgeschaltet |
| Lampe unten rechts (WARN) | feindliche Geschosse im Anflug |

Die Bedeutung der Skalen und der Lampen ist im Film nicht erkennbar und hier frei gewählt.

## Bild

- Das Bild wird in 960 x 540 gerechnet und grob vergrößert (F6 schaltet zwischen 360, 480, 540 und 720 Zeilen). Das HUD-Layout bleibt immer 640 x 360 und wird gestreckt, bei 540 Zeilen also um den Faktor 1,5.
- Material: unbeleuchtet, harte Zweiton-Schattierung aus der Flächennormale, Nebel in Himmelsfarbe, Vertex-Snapping (F5).
- Farben aus den Filmstandbildern: roter Himmel, Rosa, Magenta, Mauve, Schwarz, Warnstreifen-Gelb, HUD-Grün.

## Offene Punkte für die nächste Runde

1. Spieltest von Hand: Steuergefühl, Tempo, Bahnbreite, Schwierigkeit.
2. Ball testen: Trefferzone, Anzahl, Tempo. Regel für verfehlte Aufgaben danach bestätigen oder ersetzen.
3. Töne anhören und nachstimmen.
4. Modelle in Blender überarbeiten (das Skript liefert nur einfache Grundformen).
5. Eingabe über einen Flightstick wie im Film prüfen.
