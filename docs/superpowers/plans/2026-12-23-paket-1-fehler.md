# Paket 1: Nacht nachtragen, eine Live-Ansicht – Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Die Nacht-Frage geht nicht mehr verloren und jede Übung im Live-Training läuft in derselben Ansicht.

**Architecture:** `CoachManual` trennt „Morgenfrage“ von „Nacht fehlt“; Home zeigt für Letzteres eine ruhige Zeile. `LiveWorkout` bekommt eine einzige Karte `stage` für alle Phasen, `GlowrepStage` merkt sich, welche Ansicht die Figur zuletzt hatte.

**Tech Stack:** SwiftUI, HealthKit, WKWebView, Vanilla JS, Playwright.

**Spec:** `docs/superpowers/specs/2026-12-23-alle-seiten-alltag-design.md`

## Global Constraints

- UI nur in der iOS-App, Texte Deutsch, Alltagssprache, keine fremden App-Namen in der Oberfläche.
- iOS 17+; iOS-27-APIs in `#if compiler(>=6.4)` und `#available(iOS 27, *)`. Lange `body`-Ketten in eigene `ViewModifier`.
- Kein Text mit „…“, keine Umbrüche in Werten, Tippflächen ≥ 44 pt, jedes Blatt mit Eingaben braucht `ToastView`.
- Alte Komponenten beim Umbau löschen. Helfer, die `GlowrepCoach`/`CoachHistory` nutzen, sind `@MainActor`.
- Swift ist hier nicht baubar: JS wird mit Node/Playwright getestet, Swift mit der Prüfliste auf dem iPhone. Kein GitHub-Build, keine KI-Tester-Läufe.
- Neue Swift-Dateien in `ios/App/App.xcodeproj/project.pbxproj` an denselben vier Stellen eintragen wie `GlowrepTodayAlt.swift`, mit unbenutzten IDs.
- Öffentliches Repo: keine persönlichen Angaben oder Gesundheitsdaten.

## Review Focus

- Nacht mittags geöffnet, abends noch einmal: Zeile ist beide Male da; nach echten Schlafdaten verschwindet sie von selbst.
- Uhr zwei Wochen nicht getragen: Die Frage bleibt möglich (bisher brauchte sie 3 gemessene Nächte in 14 Tagen).
- „Aufwärmsätze“ (`warmsets`) hat keine eigene Figur: Karte zeigt die erste Übung des Tages.
- Anleitung öffnen, schließen, dreimal hintereinander: Figur läuft jedes Mal weiter.
- Training läuft, während eine Pause eingetragen ist: Home führt ins laufende Training.

---

### Task 1: Fehlende Nacht bis Mitternacht nachtragbar

**Files:** Modify `GlowrepSleepManual.swift`, `GlowrepCoach.swift` (`CoachToday`, `recompute`), `GlowrepHome.swift` (~264), `GlowrepNow.swift` (~338, ~660), `GlowrepHealthDetail.swift` (~1178), alle in `ios/App/App/`.

**Interfaces:**
- Produces: `CoachManual.missing(base: CoachRaw, day: String, now: Date = Date()) -> Bool`; `CoachManual.later(_ day: String)`, `isLater(_ day: String) -> Bool` (Key `glowrep.sleep.manual.later`, höchstens 30 Tage); `CoachToday.nightMissing: Bool`; View `NightMissingRow(day: String)`.

- [ ] **Step 1:** `missing` = keine gemessene Nacht, keine Angabe, nicht `skipped`, Uhr-Puls 0–6 Uhr unter 30 Minuten, mindestens 3 gemessene Nächte in den letzten **30** Tagen. Heute gilt sie ab 5 Uhr, für vergangene Tage bis 7 Tage zurück. Keine Obergrenze um 12 Uhr.
- [ ] **Step 2:** `shouldAsk` = `missing(heute)` und 5–12 Uhr und nicht `isLater`. `recompute()` setzt `askNight` und `nightMissing`.
- [ ] **Step 3:** Link der Morgenfrage heißt „Später“ statt „Heute ohne Werte“ und ruft `later`. „Heute ohne Werte“ wandert als zweiter Knopf in `NightAskSheet` (ruft `skip`, schließt).
- [ ] **Step 4:** `NightMissingRow` im Stil von `NightEstimatedRow`: Mond-Symbol, „Schlaf von heute Nacht fehlt“, Knopf „Eintragen“ → `NightAskSheet`. Home zeigt sie, wenn `nightMissing`, `carryDay == nil` und der sichtbare Moment nicht `.sleepAsk` ist (`top` um `kind` ergänzen). `FeelCard` nur ausblenden, solange `.sleepAsk` sichtbar ist.
- [ ] **Step 5:** `ScoreDetail` Schlaf und Erholung: für Tage mit `missing` Knopf „Nacht nachtragen“ an der Stelle, an der sonst „Ändern“ steht.
- [ ] **Step 6:** Prüfen: `grep -n "h < 12" ios/App/App/GlowrepSleepManual.swift` trifft nur noch `shouldAsk`. Commit `fix: fehlende Nacht bleibt bis Mitternacht nachtragbar`.

### Task 2: Eine Karte für Aufwärmen, Training und Reha

**Files:** Modify `index.html` (`GW.warmItem`, `renderSheet` Zweig `SH.warm`), `ios/App/App/GlowrepWorkout.swift` (`nowCard`, `prepCard`, `stage`), `ios/App/App/GlowrepNativeViews.swift` (`ExerciseLog.logger` ~4712). Test: `tests/live-ansicht.test.js` (Aufbau wie `tests/heute-anders.test.js`).

**Interfaces:**
- Produces: `GW.model()`-Einträge vom Typ `warm` tragen `fig: string` (Übungs-ID der Figur, aus `warmEx(s, w)`); `LWItem.fig: String`, bei `ex` gleich `ex`.

- [ ] **Step 1: Test schreiben**

```js
test('Aufwärmen und Reha haben eine Figur-ID', async p => {
  const items = await p.evaluate(() => { S.profile.reha = true; applyPlan(); liveStart();
    return GW.model().blocks.filter(b => b.g !== 't').flatMap(b => b.items).filter(x => x.kind === 'warm').map(x => x.fig); });
  assert.ok(items.length > 0);
  for (const fig of items) assert.ok(fig && fig !== 'warmsets', String(fig));
});
test('Anleitung im laufenden Training enthält keine zweite Figur', async p => {
  const n = await p.evaluate(() => { window.GLOWREP_SWIFTUI = true; liveStart(); GW.open('warm', 0); return document.querySelectorAll('#sheetIn .stage').length; });
  assert.strictEqual(n, 0);
});
```

- [ ] **Step 2:** `node tests/live-ansicht.test.js` → beide FAIL.
- [ ] **Step 3:** `fig` in `GW.warmItem` ergänzen; in `renderSheet` die `.stage` weglassen, wenn `SH.guide` gilt. Tests → PASS.
- [ ] **Step 4:** `nowCard` ruft immer `stage`. Aufbau für alle: Figur 190 pt mit „Anleitung“, Name, …-Menü, darunter der Arbeitsteil. Arbeitsteil bei `kind == "warm"`: Dosis groß (`it.sub`) und Zeit seit `it.at`, keine Satz-Kacheln. Menü dort: Anleitung, Tauschen, Für heute entfernen. „Restliches Aufwärmen überspringen“ bleibt als Knopf darunter. Hauptknopf bleibt „Erledigt“ bzw. „Satz fertig“.
- [ ] **Step 5:** `prepCard` löschen, `ExerciseLog.logger` zeigt `ExerciseStage` nur ohne `guide`. `grep -n prepCard ios/App/App/*.swift` → leer.
- [ ] **Step 6:** `node tests/heute-anders.test.js` → 17/17. Commit `feat: eine Live-Ansicht für alle Übungen`.

### Task 3: Figur kehrt nach jedem Blatt zurück

**Files:** Modify `ios/App/App/GlowrepNative.swift` (`GlowrepStage`, `StageView`, `StageContainer`).

**Interfaces:**
- Produces: `GlowrepStage.claim(_ host: StageContainer, exercise: String)`, `GlowrepStage.release(_ host: StageContainer)`.

- [ ] **Step 1:** `GlowrepStage` führt eine Liste schwacher Verweise (Host, Übung). `claim` legt den Host nach oben und hängt die Webansicht um. `release` entfernt ihn; war er oben, bekommt der nächste Host mit `window != nil` die Webansicht und seine Übung zurück.
- [ ] **Step 2:** `StageView.updateUIView` ruft `claim` nur, wenn der Host neu ist oder sich die Übung ändert, damit ein verdeckter Host die Figur nicht wegnimmt. `static func dismantleUIView` und `willMove(toWindow: nil)` rufen `release`.
- [ ] **Step 3:** Commit `fix: 3D-Figur kehrt nach Blättern zurück`.

### Task 4: Kleine Regeln auf Home und Trends

**Files:** Modify `GlowrepNow.swift` (`pick` ~269), `GlowrepTrendsDetail.swift` (~525, ~793, ~1312).

- [ ] **Step 1:** In `NowEngine.pick` den Block `if running` vor `if let p = t?.pause` setzen; Vorrang-Tabelle in `docs/superpowers/specs/2026-12-15-home-jetzt-dran-design.md` angleichen.
- [ ] **Step 2:** Zeitraum-Namen aus `TrendsSpan.all` statt eigener Kürzel. `grep -n '"7 T"\|"12 M"' ios/App/App/*.swift` → leer. Commit.

### Task 5: Abschluss

- [ ] CLAUDE.md „UI-Fallen“: „Im Live-Training gibt es nur `stage()`; die Figur-Webansicht ist geteilt, neue Nutzer über `claim`/`release`.“ Beide Testdateien laufen lassen, PR, mergen.
- [ ] Prüfliste für das iPhone in den PR: Morgenfrage auf „Später“, App nachmittags öffnen, Nacht eintragen; Training mit Aufwärmen, Übung, Reha durchlaufen; Anleitung dreimal öffnen und schließen; Verlauf aus der Anleitung öffnen und zurück.
