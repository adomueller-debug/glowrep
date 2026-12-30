# Celado (glowrep)

Trainings-App für iPhone, Apple Watch und Web, Backend Supabase. Antworten und UI-Texte auf Deutsch.

## Projektwissen (immer nutzen)

- **Vor jeder Aufgabe lesen:** `docs/wissen/stand.md` (Funktionen, Entscheidungen) und `docs/wissen/fehler.md` (Fehler, Ursache, Lösung).
- **Vor dem Merge ergänzen, im selben PR:** neuer Fehlertyp in `fehler.md`; neue, geänderte oder entfernte Funktion, Optimierung oder Entscheidung in `stand.md`. Veraltetes ersetzen statt anhängen.
- Gilt etwas für fast jede Aufgabe, kommt es als eine Zeile hierher. Diese Datei bleibt unter 100 Zeilen.
- Das Repo ist öffentlich: keine persönlichen Angaben, Gesundheitsdaten oder Zugangsdaten hineinschreiben.

## Architektur

- `index.html`: Web-App und zugleich Motor der iPhone-App (rechnet, speichert, synchronisiert). Nur direkt hier bearbeiten, es gibt keine andere Quelle.
- `ios/App/App/*.swift`: SwiftUI-Oberfläche; die Web-App läuft unsichtbar dahinter (Brücke: `GlowrepNative.swift`).
- `ios/App/GlowrepWatch/`, `ios/App/GlowrepWidget/`: Watch-App und Widget.
- `ios/App/App/public` nie bearbeiten: Eine Xcode-Build-Phase kopiert `index.html`, Manifest und Icons bei jedem Build hinein.
- Neue Funktionen nur in der iPhone-App; die Web-Oberfläche ist seit 2026-12-09 eingefroren. Logik darf weiter in `index.html`.

## Befehle

- iPhone-App bauen (Mac): `bash scripts/build/celado-ios.sh`
- Watch-App testen (Mac): `bash scripts/watch/selftest.sh`
- Watch-Satzerkennung: `cd ios/App/GlowrepWatch/tests && node run.js`
- Tests „Heute anders“: `node tests/heute-anders.test.js` (braucht Node und Playwright)
- Tests Home-Kacheln: `node tests/home-kacheln.test.js`; Mitteilungen: `node tests/mitteilungen.test.js`, `bash tests/swift/mitteilungen.sh`
- Tests ohne Konto, Umzug, Kalender: `node tests/ohne-konto.test.js`
- `npm run ios:sync`: nur nötig nach neuen Capacitor-Plugins
- Tests Tauschen, Startgewicht, Studio, Stillstand: `node tests/entwurf-details.test.js`
- Tests Seite nach dem Training: `node tests/trainingsabschluss.test.js`
- Tests erste Woche, krank vor Urlaub, „Lieber Sport“, Frag celado zu Tagen: `node tests/neuer-nutzer.test.js`
- KI-Tester: siehe `TESTER.md`, Tests ihrer Befunde: `node tests/nachtlauf.test.js`

## Regeln für die Oberfläche

- Kein Text mit „…“ und kein Umbruch mitten in Wörtern oder Werten: für 390 pt Breite, iPhone SE und große Schrift rechnen; Einheit fest bei der Zahl.
- `lineLimit(1)` nicht bei Titeln und Knöpfen in schmalen Zeilen; besser umbrechen oder `ViewThatFits`.
- Leere Zustände immer mitbauen: Kurve erst ab 2 Messungen, sonst Hinweis und Knopf; fehlt der heutige Wert, den letzten zeigen.
- Jedes antippbare Element öffnet genau sein Ziel. Satz und Zahl dürfen sich nicht widersprechen.
- Nichts unter der Tab-, Pausen- oder Live-Leiste verstecken; Hintergrund reicht bis unter Status- und Tab-Leiste.
- Immer die `TabView`-Leiste des Systems, keine eigene Glas-Leiste.
- Bedeutung nie nur über Farbe zeigen. Keine fremden Marken oder App-Namen. Gemeinsame Werte statt eigener: Bewegung `GlowMotion`, Erklärtext `Glow.sub` (nie `.secondary`), Rundung `HomeTile.radius/inner/small/mini`.
- Beim Umbau die alte Komponente ganz entfernen.

## Regeln für Swift

- Helfer, die `CoachHistory`, `GlowrepCoach`, `engine` und Ähnliches nutzen, mit `@MainActor` markieren.
- Lange Ausdrücke in Schritte mit festen Typen zerlegen, sonst „unable to type-check“.
- Doppelte Typen brechen den Build: vor jedem Push mit neuem Swift `node tests/swift-typen.test.js`.
- Wurde Swift nicht kompiliert, das im PR und in der Antwort offen sagen.

## Achtung

- `main` ist sofort live (GitHub Pages).
- `supabase/*.sql` wirkt erst, wenn es im Supabase SQL Editor ausgeführt wird.
- Die KI-Tester nutzen das echte Supabase-Backend: eigenes Testkonto, nie „Konto löschen“ oder „Alles zurücksetzen“.
- Die CI-Logs sind öffentlich: Build-Log, Screenshots und Berichte nie unverschlüsselt ausgeben. Details in `TESTER.md`.

## Agent skills

### Issue tracker

Issues und Specs liegen als GitHub Issues in `adomueller-debug/glowrep`. See `docs/agents/issue-tracker.md`.

### Triage labels

Standard-Vokabular: `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: ein `GLOSSARY.md` und `docs/adr/` im Repo-Root (werden bei Bedarf angelegt). See `docs/agents/domain.md`.

## Build

Die KI-Tester (`.github/workflows/agent-testers.yml`) bauen auf GitHub mit Xcode 26, Jonas mit Xcode 27. Neue APIs aus dem iOS-27-SDK deshalb zusätzlich zu `#available(iOS 27, *)` in `#if compiler(>=6.4)` einschließen, sonst bricht der Tester-Build. Xcode 26 gibt bei langen Modifier-Ketten früher „unable to type-check“ auf: lange `body`-Ketten in eigene `ViewModifier` auslagern.

## UI-Fallen

- Hinweise (`toast()` in index.html) zeigt `ToastView`. Blätter (Sheets) liegen darüber: `SheetScreen` und `LiveWorkout` haben deshalb ein eigenes `ToastView`-Overlay (`CeleView` im Training ebenso). Neue Blätter mit Eingaben brauchen das auch, sonst sind Fehlerhinweise unsichtbar.
- Im Live-Training gibt es nur eine Karte für „jetzt dran“: `stage()` in `LiveWorkout`, für Übungen, Aufwärmen und Reha. Keine zweite Ansicht daneben bauen.
- `nowCard()` stapelt `stage()`: Karten über `ForEach` und `LWModel.card` (zIndex), nicht über `.id`, sonst liegt die wegfliegende Karte unter der neuen. Zahlen im aktuellen Satz gibt man im eigenen Ziffernblock ein (`SetPad`, schreibt erst beim Schließen per `GW.val`), nur die Satz-Tabelle nutzt die Tastatur. Der Block braucht eine deckende Fläche. Alles bis „Wiederholungen“ muss auf dem iPhone SE über „Satz fertig“ passen (`stageHeight`).
- Die 3D-Figur ist eine einzige, geteilte Webansicht (`GlowrepStage`). Flächen holen und geben sie nur über `StageContainer.sync()` (`claim`/`release`, oberste Ebene `level` gewinnt), sonst bleibt sie nach einem Blatt leer. Die abgebende Fläche behält ein Standbild (`freeze`/`thaw`). Kleine Flächen bis 260 pt (`g3small` in index.html) zeigen nur Figur und Vollbild-Knopf, Muskelbilder, Hinweise und Zeitlupe gibt es im Vollbild. Das Blatt-Feld `now` (`GW.guideNow()`) blendet sie in der Anleitung der laufenden Übung aus.
- `CoachToday.askNight` = große Morgenfrage (5–12 Uhr), `nightMissing` = Zeile zum Nachtragen (bis Mitternacht). Eine Frage auf Home braucht immer einen zweiten, bleibenden Weg.
- Zeiträume heißen überall wie in `TrendsSpan.all`.

## Sport und Touren

- `SportStore` (GlowrepSport.swift) ist die einzige Quelle für Einheiten aus Apple Health. `TourBridge.push` gibt sie an `window.GW_ENDUR` (index.html) weiter, nur in den Speicher: `S.profile` und `S.sessions` gehen auf den Server, Gesundheitsdaten dürfen dort nicht hinein.
- Muskel-Erholung, Tausch-Vorschlag und „Plan anpassen lassen“ rechnen alle über `recContrib()`. Tests: `node tests/touren.test.js`.
- Eine Einheit ansehen: `openSport` (Umgebung, `SportPages` am Tab) öffnet `SportDetailPage`. Rechnen und Namen stehen in `GlowrepSportMath.swift` (nur Foundation, deshalb einzeln testbar), Abfahrten kommen aus Health-Abschnitten oder dem Höhenverlauf der Route. Fehlende Werte weglassen, nie schätzen. Doppelt aufgezeichnetes Krafttraining fällt gegen celados eigene Zeiten weg (`SportStore.own`).
- Haken an geplanten Sportarten: `actDone`/`actAny`/`actToggle` benutzen, nie `S.profile.actDone` direkt lesen. Von selbst gesetzte Haken (`GW_SPORT.sync`) stehen nur im localStorage, weil sie aus Health kommen. Tests: `node tests/sport.test.js`.
- „Deine Sportarten“ (`GW_SPORTS`, `S.profile.sports`, Swift `SportPrefs`): Jede Ansicht zu einer Sportart fragt vorher `GW_SPORTS.on(key)` bzw. `SportPrefs.shared.on(key)`. Nie gewählt heißt alles an. Feste Wochentage stehen weiter in `S.profile.acts`, Saison und „nicht einplanen“ filtert `actsFor()`. Tests: `node tests/sportarten.test.js`.
- Wochenvergleiche in Trends rechnen die Vorwoche nur bis zum selben Wochentag (`vb` in `TrendsPageData`), sonst steht montags immer „weniger“. Test: `node tests/trends-gewicht.test.js`.

## Alltag anders? (Ausnahmen)

- `GW_PHASE` (index.html, Swift `GlowrepPhase.swift`) ist die einzige Schnittstelle für Urlaub, unterwegs, krank, verletzt und Auszeit. Der Plan bleibt unberührt: Jeder Tag bekommt `ovr` und eine Session mit `s.today`, `s.wadd` und `s.phase`. Eine eigene „Pause“ daneben gibt es nicht mehr.
- Reihenfolge eines Tages (erst Ski, dann Training) kommt nur aus `GW_FLOW`, Sätze dazu aus `FlowSay`. Weggelassene Sportarten filtert `actsFor()`. Tests: `node tests/reihenfolge.test.js`.
- Ob ein Tag als Training oder Pause zählt, sagen nur `dayTrains(dt)` und `dayPauses(dt)`, nie `dayKeyFor(dt) in DAYS` allein. Tage einer Ausnahme verschiebt niemand (`phaseLock`). Reha für einen Tag prüft `rehaIn(s)`, nicht `rehaOn()`. Tests: `node tests/ausnahme.test.js`.
