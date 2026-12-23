# Alle Seiten + Ausnahmen vom Alltag (Design)

**Absicht.** celado soll in jeder Lebenslage passen: Studio-Alltag, Lauf, Skitag, Reise, Krankheit. Vier Seiten bleiben, jede mit einer Aufgabe. Grundlage ist das Lesen des Codes, nicht ein Test auf dem iPhone.

## Aufgabe je Seite
| Seite | Frage, die sie beantwortet | Was sich ändert |
| --- | --- | --- |
| Home | Was ist jetzt dran? | Fehlende Nacht bleibt bis Mitternacht nachtragbar; erkannter Sport mit Werten; Ausnahme statt „Training offen“ |
| Fitness | Was mache ich an diesem Tag, was habe ich gemacht? | Eine Live-Ansicht; aufgezeichnete Sportarten stehen beim Tag und öffnen eine Detailseite |
| Trends | Komme ich voran? | Zeile „Sport“; Seite nicht mehr leer für alle ohne Krafttraining; gleiche Zeitraum-Namen |
| Plan | Wie sehen meine Wochen aus? | „Alltag anders?“: Zeitraum mit eigenem Programm, danach läuft der Plan weiter |

## Befunde
1. **Nacht-Frage verschwindet.** `CoachManual.shouldAsk` und `NowEngine.pick` lassen sie nur von 5 bis 12 Uhr zu, Studio, laufendes Training und Belohnung verdrängen sie. Einen zweiten Weg gibt es nicht: „Ändern“ erscheint nur, wenn schon geschätzt wurde.
2. **Zwei Live-Ansichten.** Im Trainingsfenster zeichnet `stage()` Kraftübungen mit laufender Figur, `prepCard()` Aufwärmen und Reha mit stehendem 68-pt-Bild; die Figur läuft dort erst nach Tipp auf „Anleitung“ in einem zweiten Blatt.
3. **Figur kann verschwinden (Verdacht, aus dem Code).** Es gibt nur eine Figur-Webansicht. Ein Blatt über dem Training holt sie sich; beim Schließen holt sie niemand sicher zurück.
4. **Pause fast unerreichbar.** `PauseMenu` erscheint nur nach Befinden „Krank“. Sie hat kein Enddatum, Fitness zeigt trotzdem das Plan-Training.
5. **Sport nur als Name und Uhrzeit.** `CoachWorkout` liest weder Strecke, Kalorien, Puls noch Route; Ski heißt nur „Training“. Home fragt sogar bei einem aufgezeichneten Lauf „Was war es?“.
6. **Trends** zeigt unter zwei Krafttrainings den Leerzustand; drei Detailseiten nennen Zeiträume „7 T/30 T/3 M/12 M“ statt Woche/Monat/3 Monate/Jahr.

## Entscheidungen
- **Fitness-Konzept:** kein Umschalter Studio/Sport. Der gewählte Tag zeigt beides: oben was geplant ist, darunter „Gemacht“ mit jeder Aufzeichnung.
- **Sport kommt aus Apple Health**, unabhängig von der Aufzeichnungs-App. celado zeigt nur Werte, die dort stehen; fehlende Felder entfallen, nichts wird geschätzt.
- **Sport-Detailseite:** Kopf mit 3 Hauptwerten, Karte, Puls mit Zonen, Abschnitte (Kilometer beim Laufen, Abfahrten beim Ski), Vergleich mit den letzten vier gleichen Einheiten.
- **Ausnahme** hat Anlass, Zeitraum (höchstens 28 Tage) und Programm: Krafttraining mit dem eigenen Körpergewicht, Reha, Sportart, oder nichts davon. Sie ist für jeden Tag einzeln änderbar und jederzeit beendbar.
- **Plan und Serie:** Der Plan bleibt unverändert und läuft danach weiter. Ausgesetzte Plan-Tage zählen nicht als verpasst, Trainings der Ausnahme zählen.
- **Reihenfolge:** 1 Fehler, 2 Sport, 3 Ausnahme. Jedes Paket ist ein eigener PR.

## Nicht dabei
Anbindung fremder Dienste, eigene GPS-Aufzeichnung, Trainingsplanung für Lauf oder Ski, neue Farben oder ein neues Home-Design.
