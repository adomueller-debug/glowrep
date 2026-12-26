# Fitnessalter: Rechnung und Quellen

Stand 2026-12-26. Code: `ios/App/App/GlowrepFitAgeMath.swift` (nur Rechnen), `FitAgeModel` in `GlowrepHealthIdeas.swift` (Daten holen). Test: `bash tests/swift/fitnessalter.sh`.

## Prinzip

Effektives Alter: Das Sterberisiko steigt je Lebensjahr um rund 10 %. Ein Hazard Ratio wird so zu Jahren: `10 · ln(HR)` ([Spiegelhalter 2016](https://pmc.ncbi.nlm.nih.gov/articles/PMC4974726)). Alle Jahre werden zum echten Alter addiert. Denselben Weg beschreibt [Whoop im White Paper 2025](https://assets.ctfassets.net/rbzqg6pelgqa/3ONehqJslbqxI7CQlwGjfT/36429d6f66940e1fd866a772ed5bfc93/WHOOP_2025_White_Paper_Healthspan__6_.pdf) (Name nie in der App zeigen).

## Bereiche

| Bereich | Wert | Null bei | Wirkung | Quelle |
|---|---|---|---|---|
| Fitness | VO₂max | Laborschnitt für Alter und Geschlecht | HR 0,87 je MET | [Kodama 2009](https://read.qxmd.com/read/19454641/cardiorespiratory-fitness-as-a-quantitative-predictor-of-all-cause-mortality-and-cardiovascular-events-in-healthy-men-and-women-a-meta-analysis), Normwerte [FRIEND, Kaminsky 2015](https://pmc.ncbi.nlm.nih.gov/articles/PMC4919021) |
| Bewegung | Schritte, 28 Tage | 6.822 (zwischen den mittleren Vierteln) | HR 1 / 0,60 / 0,55 / 0,47 bei 3.553 / 5.801 / 7.842 / 10.901 | [Paluch 2022](https://discovery.ucl.ac.uk/10170017/1/1-s2.0-S2468266721003029-main.pdf) |
| Bewegung | Krafttraining, 28 Tage | keines | RR 0,85 ab 40 Minuten pro Woche | [Momma 2022](https://observateperu.ins.gob.pe/sites/default/files/2025-02/755.full_.pdf) |
| Schlaf | Dauer, 30 Nächte | ab 7 Stunden | RR 1,06 je Stunde weniger | [Yin 2017](https://pmc.ncbi.nlm.nih.gov/articles/PMC5634263) |
| Schlaf | Regelmäßigkeit (SRI) | 81, mittleres Fünftel | HR 1 / 0,83 / 0,78 / 0,75 / 0,74 je Fünftel, um die Dauer bereinigt | [Windred 2024](https://pmc.ncbi.nlm.nih.gov/articles/PMC10782501) |

VO₂max ist das Mittel aus zwei Schätzungen, gewichtet mit 1/Fehler²: Uhr über 90 Tage (±5,6, [Apple](https://www.apple.com/health/pdf/Using_Apple_Watch_and_iPhone_to_estimate_Cardio_Fitness_with_VO2_max.pdf)) und Formel aus Alter, Geschlecht, BMI, Ruhepuls und Bewegung (±1,45 MET, [Jurca 2005](https://www.unm.edu/~lkravitz/Sports%20Physiology/Jurca.pdf)).

## Eigene Festlegungen (stehen so in keiner Studie)

- Die Mitte jedes SRI-Fünftels (67, 75, 81, 85, 90) ist aus den veröffentlichten Grenzen geschätzt.
- Unter 40 Minuten Krafttraining steigt die Wirkung gerade an. Darüber bleibt sie gleich, obwohl die Studie ab etwa 140 Minuten keinen Vorteil mehr sicher zeigt.
- Schlaf über 7 Stunden zählt nicht als Nachteil: Langer Schlaf ist oft Folge von Krankheit.
- Schritte und VO₂max überschneiden sich, das ist nicht herausgerechnet. Der Ruhepuls zählt deshalb nur in der Formel, nicht noch einmal allein.

## Verworfen

- **Alter, dessen VO₂max-Schnitt man hat** (alte Rechnung, HUNT): 1 Punkt VO₂max macht 2 bis 3 Jahre aus, die Uhr irrt sich aber um 5 bis 6 Punkte. Eine [Studie mit 30 Personen](https://pubmed.ncbi.nlm.nih.gov/40373042/) fand im Schnitt 6 Punkte zu wenig, Apple selbst fast keine Abweichung. Deshalb wird nicht korrigiert.
- **HUNT-Formel mit Bauchumfang** (Nes 2011): Für die Bewegungspunkte gibt es zwei verschiedene Skalen, die richtige ließ sich nicht belegen.
- **Körperfett**: braucht eine genaue Waage, die wenigsten haben Werte.
