class_name Rules
extends RefCounted
## Spielregeln und Punktwerte an einer Stelle. Punkte sind immer Vielfache von 100, wie im Film.
## Abgestimmt auf das Demo-Level: ein fast perfekter Lauf landet knapp über KATEs 1,012,800.

const START_LIVES := 3
const START_ROCKETS := 8
const MAX_ROCKETS := 8
const MAX_SHIELD := 100.0

## Tempo in m/s: mit Bremse, normal, mit Boost
const SPEED_MIN := 55.0
const SPEED_BASE := 87.0
const SPEED_MAX := 130.0

## Boost ist ein Vorrat: leert sich beim Benutzen und lädt nur nach, solange die Taste losgelassen ist.
const BOOST_MAX := 100.0
const BOOST_DRAIN := 28.0             ## pro Sekunde Boost (voller Vorrat reicht rund 3,6 Sekunden)
const BOOST_REGEN := 7.0              ## pro Sekunde ohne Boost (leer bis voll rund 14 Sekunden)
const BOOST_MIN_START := 15.0         ## darunter zündet der Boost nicht
const TASK_REWARD_BOOST := 35.0       ## Nachschub für eine erfüllte Aufgabe

const PTS_TARGET := 15000
const PTS_TURRET := 25000
const PTS_CRATE := 5000
const PTS_TASK := 60000
const PTS_TASK_TIME_MAX := 30000      ## Zeitbonus, wenn die Aufgabe früh erledigt ist
const PTS_TASK_NO_DAMAGE := 25000
const PTS_FINAL_GATE := 60000         ## Zieltor am Levelende zerstört

## Schlussabrechnung: nur Zeit und Schild zählen.
## Zeit: pro Sekunde unter TIME_BONUS_ZERO gibt es PTS_TIME_PER_SECOND. Wer länger braucht, bekommt nichts.
const TIME_BONUS_ZERO := 150.0
const PTS_TIME_PER_SECOND := 2000
## Schild: pro Prozent am Ziel. Jedes verlorene Leben kürzt den Schildbonus um ein Drittel,
## sonst würde sich ein absichtlicher Absturz lohnen (danach ist der Schild wieder voll).
const PTS_SHIELD_BONUS := 800

## Schießen kostet Punkte: jeder Schuss wird vom Punktestand abgezogen (nie unter 0).
const PTS_SHOT_COST := 100            ## pro Laserschuss
const PTS_ROCKET_COST := 1000         ## pro Rakete

## Special: ein Ball pro Spiel. Trifft er das Emblem eines gesperrten Tors, springt das Tor auf.
## Keine Zielhilfe: er fliegt genau dorthin, wo das Fadenkreuz beim Abschuss hinzeigt.
const BALLS_PER_GAME := 1
const BALL_SPEED := 170.0             ## m/s zusätzlich zum Tempo des Schiffs
const BALL_RADIUS := 1.1
const BALL_HIT_TOLERANCE := 0.6       ## Meter Zugabe um das Emblem. Größer = leichter zu treffen
const BALL_LIFE := 4.5                ## Sekunden Flugzeit
const PTS_BREACH := 0                 ## Punkte für ein aufgeschossenes Tor (die Aufgabe selbst gibt dann nichts)

## Belohnung für eine erfüllte Aufgabe
const TASK_REWARD_ROCKETS := 2
const TASK_REWARD_SHIELD := 20.0
