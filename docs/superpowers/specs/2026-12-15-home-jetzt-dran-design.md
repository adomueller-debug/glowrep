# Home „Jetzt dran“ (Schritt 1)

**Absicht.** Home zeigt immer nur die eine Sache, die jetzt dran ist, als Satz eines Coaches, mit einem Knopf und darunter dem Weg zum Ziel. Kein Dashboard, keine Energie-Prozente (Jonas, 2026-12-14).

**Ziele.** Ein Blick, ein Satz, ein Knopf. Animation beim Öffnen. Belohnung nach dem Training und nach einer geschafften Woche. Erkennt Studio (Ort) und Spaziergang/Rad (Apple Watch über Health).
**Nicht-Ziele.** Pro-Abo, Claude-Coach, Server, Punkte-System (später, eigener Thread). Woche als Takt (vorerst nicht).
**Anti-Ziele.** KI erfindet Zahlen; bunte Kachelwand; fremde Marken in der Oberfläche.

## Ansätze
1. **Eigene Ansicht über der alten Home (gewählt).** `GlowrepNow.swift` mit reiner Auswahl-Logik `NowEngine.pick`, Ansicht `NowHome` füllt den ersten Bildschirm; darunter bleiben nur noch Befinden, Sonntags-Check, Wochenrückblick, Supplemente. Klein, rückbaubar.
2. Alte TodayCard umbauen. Verworfen: Logik und Darstellung sind verwoben, Ergebnis bliebe eine Karte im Stapel.
3. Server-seitige Sätze. Verworfen für Schritt 1 (Kosten, Einwilligung).

## Momente (Vorrang von oben nach unten)
Pause > Training läuft > Im Studio > Bestwert/Training geschafft (Belohnung) > Woche geschafft > Bewegung erkannt > Abend/Nacht > Supplemente fällig > Training heute (oder „noch offen“) > Sportart heute > Ruhetag/Weg.

## Sätze
Feste Regeln liefern `lead` (kurz, schwarz) + `rest` (grau). Auf Geräten mit Apple Intelligence formuliert Apples Modell auf dem Gerät (FoundationModels, ab iOS 26) neu; die Antwort wird verworfen, wenn sie zu lang ist oder Zahlen enthält, die in den Fakten nicht vorkommen. Sonst bleibt der Regel-Satz.

## Erkennung
- Studio: „Studio hier merken“ während eines laufenden Trainings, danach Geofence (100 m, CoreLocation). Beim Betreten Mitteilung, wenn heute Training geplant und noch nicht gestartet ist.
- Bewegung: Gehen/Wandern/Rad/Laufen aus Apple Health der letzten 3 Stunden, mindestens 10 min. Auswahl „Spaziergang / Mit Hund / Rad“. Nur in der App, keine Hintergrund-Abfrage.

## Dem Bauenden überlassen
Kurvenform, Timing der Animationen (respektiert „Bewegung reduzieren“), Texte im Detail.
