# Kraftplan passt sich an Touren an (Design, Teil A)

Stand 2026-12-24, wartet auf Freigabe. Entwurfsbild: Projektdateien `celado/touren/touren.png`.

## Worum es geht und warum

Wer neben dem Studio viel Rad fährt, läuft oder wandert, hat seine Daten in mehreren Apps und muss selbst zusammenrechnen, was heute sinnvoll ist. celado soll diese Einheiten sehen, in die Muskel-Erholung einrechnen und das Krafttraining danach ausrichten. Heute zählt eine Tour zwar in die Belastung, aber nicht in die Muskel-Erholung: Nach drei Stunden Rad gelten die Beine als „bereit“.

## Ziele

- Ausdauereinheiten aus Apple Health zählen in die Muskel-Erholung, egal welche App oder Uhr sie eingetragen hat.
- **Weg 1:** Passt das heutige Training nicht zu müden Muskeln, schlägt Home einen Tausch oder ein leichteres Training vor. Ein Tipp genügt.
- **Weg 2:** „Plan anpassen lassen“ zeigt den Grund. Bestätigt der Nutzer ihn, ordnet celado die nächsten 7 Tage selbst, zeigt die Änderungen und bietet „Rückgängig“.
- Die Seite einer Einheit zeigt, was die Muskeln davon noch spüren.
- Eine Hilfeseite erklärt, wie man andere Apps mit Apple Health verbindet.

## Nicht-Ziele

- Keine Radeinheiten planen und keine üblichen Tourentage lernen (beides Teil B).
- Keine direkte Anbindung an Anbieter-Schnittstellen, keine Karten oder Routen.
- Einheiten einlesen und anzeigen (Detailseite, Fitness, Trends, Home-Moment nach der Einheit) und der Urlaub gehören zum Paket „Sport“ und „Ausnahme“ im Branch `claude/project-thread-t39v1f`.
- Kein Ändern des festen Wochenplans. Alles gilt nur für die nächsten 7 Tage.
- Keine Web-Oberfläche.

## Woran es scheitern würde

- Der Plan ändert sich, ohne dass jemand getippt oder bestätigt hat.
- Eine lockere Runde löst ständig Vorschläge aus.
- Dieselbe Tour zählt doppelt, weil zwei Apps sie eingetragen haben.
- Gesundheitsdaten landen auf dem Server.

## Ansätze

**Datenweg**
- **Gewählt: Apple Health.** Ein Weg für alle Anbieter, die Daten bleiben auf dem iPhone. Grenze: Manche Anbieter schreiben keine HRV, teils auch keinen Trainingspuls.
- Verworfen: direkte Schnittstellen. Strava verbietet KI-Nutzung und das Kombinieren mit anderen Daten, Whoop begrenzt ungeprüfte Apps auf 10 Nutzer.

**Anpassung** (Wahl von Jonas)
- **Gewählt: Vorschlag zum Antippen, zusätzlich Anpassen per Knopf nach bestätigtem Grund.**
- Verworfen: Automatik ohne Rückfrage. Verspätete oder falsche Daten würden den Plan ungewollt ändern.
- In Teil B verschoben: Woche nach üblichen Tourentagen vorausplanen.

**Wer entscheidet beim Anpassen**
- **Gewählt: feste Regeln wählen die Änderungen, Apple-KI formuliert nur den Satz.** Funktioniert auf jedem iPhone und ist prüfbar.
- Verworfen: Das Sprachmodell ordnet die Woche. Es irrt sich bei Tagen und Zahlen zu oft.

## Wie es aussieht

1. **Home, Moment „Training“:** „Deine Beine sind noch müde. Gestern 3 Stunden Rad. Heute lieber Oberkörper, Beine am Samstag.“ Knöpfe: „Mit Samstag tauschen“ (Hauptknopf), „Beine leichter“, „Wie geplant“. Darunter „Plan anpassen lassen“. Ohne passenden Tausch ist „Beine leichter“ der Hauptknopf.
2. **Blatt „Ist das der Grund?“:** die Einheit mit Dauer, Strecke, Puls und ein Satz zur Wirkung. „Stimmt, Plan anpassen“ oder „War locker, Plan so lassen“. Bei mehreren Einheiten stehen alle in der Liste, jede einzeln abwählbar.
3. **Ergebnis:** Liste der betroffenen Tage mit „getauscht“ oder „leichter“, dazu „Rückgängig“. Ändert sich nichts, sagt celado das mit Begründung.
4. **Abschnitt auf der Einheiten-Detailseite** aus dem Paket „Sport“: Wirkung je Muskelgruppe und „War locker, weniger zählen“. Die Werte darüber (Strecke, Puls, Energie) kommen aus jenem Paket.
5. **Einstellungen, Apple Health: „Andere Apps verbinden“:** kurze Schritte je Anbieter (Strava, Whoop, Garmin, Coros, Oura, Polar, Fitbit). Ausnahme von der Regel „keine fremden Namen in der App“: nur hier, als reiner Text ohne Logos.

„Wie geplant“ blendet den Vorschlag für heute aus. „Pause“ aus der Tagesempfehlung geht immer vor. Bis 3 Stunden nach einer Einheit zeigt Home zuerst deren eigenen Moment. Während einer Ausnahme (Urlaub, krank, `phaseOn(date)`) gibt es keinen Vorschlag und kein Anpassen.

## Regeln

**Einheiten:** Rad, Laufen, Wandern, Gehen ab 60 Minuten, Schwimmen, Rudern, Ski und Langlauf ab 20 Minuten, letzte 4 Tage. Krafttraining aus Health zählt nicht, das kennt celado selbst. Doppelte Aufzeichnungen bereinigt `SportStore.dedupe`.

**Härte:** Trainingsimpuls (TRIMP) aus dem Minutenpuls, wie bei der Belastung. Deckt der Puls weniger als die Hälfte der Zeit ab, gilt Minuten × Faktor: Rad 0,8, Laufen 1,3, Schwimmen 0,9, Rudern 1,1, Langlauf 1,2, Wandern 0,6, Ski 0,5, Gehen 0,2. „War locker“ halbiert.

**Wirkung:** Härte ÷ 30 = so viele Sätze-Äquivalente, höchstens 10, mal Muskelanteil. Sie klingen wie Kraftsätze ab (72 h, kleine Muskeln 48 h).

| | Anteile |
|---|---|
| Rad | Oberschenkel vorn 1, Po 0,8, Beinbeuger 0,5, Waden 0,5 |
| Laufen | Waden 1, Oberschenkel vorn 0,8, Beinbeuger 0,7, Po 0,6 |
| Wandern, Gehen | Oberschenkel vorn 0,7, Po 0,6, Waden 0,6 |
| Ski, Langlauf | Oberschenkel vorn 1, Po 0,7, Beinbeuger 0,4, Waden 0,3 |
| Schwimmen | Latissimus 1, Schultern 0,7, oberer Rücken 0,6, Trizeps 0,4 |
| Rudern | Latissimus 0,8, oberer Rücken 0,8, Oberschenkel vorn 0,8, Po 0,6 |

Das sind Startwerte, keine Studienwerte. Eine lockere Stunde Rad darf am nächsten Morgen keinen Vorschlag auslösen, drei Stunden mit mittlerem Puls müssen es.

**Vorschlag heute**, wenn alles zutrifft: Plan-Training offen und ohne Satz, eine Hauptmuskelgruppe des Trainings ist zur Trainingszeit „frisch trainiert“ (über 0,5), und ohne die Ausdauereinheit wäre sie das nicht.

- **Tausch**, wenn mindestens die Hälfte der Sätze die müden Muskeln trifft und in den nächsten 6 Tagen ein Training liegt, das sie zu höchstens 30 % trifft. Am Zieltag müssen sie erholt sein. Der früheste passende Tag gewinnt.
- **Leichter** sonst: nur Übungen, deren Hauptmuskel müde ist, bekommen einen Satz weniger (mindestens 2) und etwa 10 % weniger Startgewicht.

**Plan anpassen lassen:** dieselben Regeln der Reihe nach für jeden Tag der nächsten 7 Tage. Jeder Tag wird höchstens einmal getauscht. Vergangene Tage, geloggte Trainings, freie Ersatz-Trainings und von Hand verschobene Tage bleiben unberührt. Ein Rückgängig nimmt alles zusammen zurück.

## Technik

- Quelle der Einheiten ist allein `SportStore.shared.recent` (`GlowrepSport.swift`, Paket „Sport“, Task 1). Wer zuerst baut, legt die Datei genau nach jener Schnittstelle an. Die Härte berechnet `GlowrepCoach` aus dem Minutenpuls im Zeitraum der Einheit.
- Swift übergibt die Einheiten nur in den Speicher der Web-Ebene (`window.GW_ENDUR.set([...])`), nie in `S.profile`, weil das auf den Server geht. `recContrib()` rechnet sie mit ein, damit Muskel-Erholung, Ruhetag-Satz und Vorschlag dieselbe Quelle haben. „War locker“ liegt in UserDefaults.
- `GW_ENDUR` liefert außerdem Vorschlag, Anpassen und Rückgängig. Tausch über `GW_PLAN.move`.
- Neues Feld `S.profile.legAdj = { Datum: { day, m: [Muskeln] } }` für „leichter“ an mehreren Tagen, ohne Grund. `dayAdj` bleibt unverändert und geht vor.
- Der Hinweis bei fehlender HRV nennt künftig „deine Uhr oder dein Band“ statt nur die Apple Watch.
- Tests: Node und Playwright wie `tests/heute-anders.test.js` für Härte ohne Puls, lockere und harte Tour, Tausch, leichter, 7 Tage, Rückgängig und „nichts im Profil“. Swift baut Jonas in Xcode.

## Offen für den Bau

- Feinwerte der Muskelanteile innerhalb der beiden Beispiel-Grenzen.
- Abstände, Dynamic Type und Verhalten auf dem iPhone Duo.
- Aktuelle Menüwege der Anbieter-Apps vor dem Schreiben der Hilfeseite prüfen.
