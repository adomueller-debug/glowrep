# Satz-Erkennung mit echten Daten prüfen (Microsoft RecoFit)

Öffentlicher Datensatz von Microsoft Research: 94 Personen mit Sensor am Unterarm (50 Hz,
Beschleunigung + Gyro, wie die Apple Watch), 126 Trainings, 75 Übungen, jeder Satz mit Start,
Ende und Wiederholungen beschriftet. Lizenz CDLA-Permissive-2.0.
Quelle: https://github.com/microsoft/Exercise-Recognition-from-Wearable-Sensors
(Morris et al., „RecoFit“, CHI 2014). Die Daten selbst liegen nicht im Repo (1,5 GB).

```
curl -L -o recofit.mat https://media.githubusercontent.com/media/microsoft/Exercise-Recognition-from-Wearable-Sensors/main/exercise_data.50.0000_multionly.mat
python3 convert.py recofit.mat   # -> data/raw + Beschriftungen (braucht scipy)
node prep.js                      # -> data/fused (wie Apples Sensorfusion) und data/ema
node eval.js                      # Kennzahlen, ca. 1 Minute
```

Gezählt werden alle Sätze ab 6 s (1.346). Gehen, Laufen, Rudern, Crosstrainer, Dehnen, Planke,
„Non-Exercise“ usw. sind keine Sätze; eine Meldung dort ist ein Fehlalarm.

## Ergebnis (2. Dezember 2026)

| | gefunden | Meldungen richtig | Fehlalarme | Wdh. ±1 richtig |
|---|---|---|---|---|
| Erste Version (wartet auf 2,5 s Ruhe) | 11 % | 85 % | 26 | 17 % |
| Jetzt, `data/ema` | 80 % | 89 % | 144 | 52 % |
| Jetzt, `data/fused` | 81 % | 86 % | 183 | 54 % |

Was sich geändert hat:
- Zwischen den Sätzen ist am Handgelenk fast nie Ruhe (Gewichte holen, gehen, Handtuch). Deshalb
  wird jetzt jede Sekunde das letzte 10-s-Fenster auf Rhythmus geprüft, statt auf Ruhe zu warten.
- Gehen: Armschwung ist schneller als 1,6 s pro Zyklus und der Unterarm dreht sich kaum.
  Damit fallen Fehlalarme beim Gehen um ca. 85 %.
- Kurz unterbrochene Sätze (gleiches Tempo, < 8 s Pause) werden zu einem Satz zusammengeführt.

Fehlalarme sind vor allem Rudern und Dehnübungen mit Armkreisen (echte rhythmische
Bewegungen). In der App fragt die Uhr nur nach, wenn gerade eine Kraftübung dran ist.
Wiederholungen sind noch grob (Abweichung im Schnitt ca. 4); das ist Phase 3. Ein Teil davon
liegt am Datensatz: Bei einarmigen Übungen sind beide Arme als ein Satz beschriftet, bei
Russian Twists zählt jede Seite.

## Wiederholungen zählen (Phase 3, 8. Dezember 2026)

`countReps` in `set-detector.js` / `SetDetector.swift`: Hauptrichtung der Bewegung per
Hauptkomponente, Takt per Autokorrelation, jede volle Schwingung zählen (mit Hysterese).

| | genau | ±1 |
|---|---|---|
| Satz exakt abgegrenzt (Beschriftung) | 63 % | 86 % |
| Im echten Ablauf (Satz-Erkennung grenzt ab) | – | 64 % (vorher 52 %) |

Ohne Übungen mit unbrauchbarer Beschriftung (einarmig, aber beide Arme als ein Satz; Russian
Twist und Ausfallschritte zählen jede Seite). Der Rest der Lücke kommt von Satzgrenzen; deshalb
lässt sich die Zahl in der Pause mit − / + korrigieren.

## Übung erkennen (Phase 4)

`python3 train.py`: 26 Merkmale je Satz (Lage des Unterarms, Drehung, Beschleunigung, Takt;
unabhängig davon, wie die Uhr ums Handgelenk gedreht ist), logistische Regression über
25 Bewegungsarten. Schreibt `../exercise-model.json` und `../../ExerciseModel.swift`.
Kreuzvalidierung mit Personen, die nicht im Training waren:

- richtige Bewegungsart: 82 %
- unter den ersten drei: 96 %
- Auswahl aus 6 Übungen eines Plans: 93 %

`node eval-exercise.js` prüft den JS-Spiegel (gleiche Merkmale wie Python, Abweichung < 1e-14).
Auf der Uhr kommen eigene Beispiele dazu (jeder gespeicherte Satz), damit lernt sie die eigene
Ausführung und Übungen, die im Datensatz fehlen.
