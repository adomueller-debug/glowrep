# Kraftplan passt sich an Touren an – Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ausdauereinheiten aus Apple Health zählen in die Muskel-Erholung; celado schlägt Tausch oder leichteres Training vor und passt auf Wunsch die nächsten 7 Tage an.

**Architecture:** `SportStore` liest Einheiten, `TourBridge` übergibt sie nur in den Speicher von `index.html`. `window.GW_ENDUR` rechnet und entscheidet, SwiftUI zeigt Vorschlag und Blatt.

**Tech Stack:** Vanilla JS in `index.html`, SwiftUI, HealthKit, Playwright.

**Spec:** `docs/superpowers/specs/2026-12-24-touren-kraftplan-design.md`

## Global Constraints

- Zahlen (Faktoren, Anteile, Grenzen) genau wie in der Spec. „Erholt“ am Zieltag heißt höchstens 0,3.
- Einheiten nie in `S.profile`, `S.sessions` oder `localStorage`.
- Fester Plan (`DAYS`, `S.profile.myPlan`, `WD_MAP`) bleibt unverändert.
- Texte Deutsch, Alltagssprache. Fremde App-Namen nur auf der Seite „Andere Apps verbinden“.
- iOS 17+, Swift baut Jonas in Xcode. Kein GitHub-Build.

## Review Focus

- Zwei Trainings hintereinander treffen dieselben Muskeln: Tausch legt sie nicht direkt nebeneinander.
- Oberkörper gestern trainiert: kein Tausch, der heute wieder müde Muskeln trifft.
- Training läuft schon oder hat Sätze: kein Vorschlag.
- Rückgängig nach einer weiteren Planänderung: überschreibt sie nicht.
- Tag mit „Passt heute nicht?“ schon angepasst: kein zweiter Vorschlag, kein doppelter Abzug.

### Task 1: Rechnen und Vorschlagen (`index.html`)

**Files:** Modify `index.html` (`recContrib`, `itemFor`, `prefill`-Stelle mit `dayAdj`, `moveDay`, nach `window.GW_TODAY`). Test: `tests/touren.test.js`.

**Produces:** `GW_ENDUR.set([{id, sp, end /* ms */, min, load|null, easy}])`, `.today() -> {mode:'swap'|'ease', lead, rest, btn, ease, until, ids}|null`, `.swap()`, `.ease()`, `.skip()`, `.adjust() -> {changes:[{d, wd, title, from, kind:'swap'|'ease'}], days:[…]}`, `.canUndo()`, `.undo()`, `.effect(id) -> [{n, f, hrs}]`, `S.profile.legAdj`.

- [ ] Tests für Härte ohne Puls, lockere und harte Tour, Tausch, leichter, 7 Tage, Rückgängig, Review Focus und „nichts im Profil“ schreiben, rot sehen, bauen, grün, Commit.

### Task 2: Einheiten lesen (`GlowrepSport.swift`)

**Files:** Create nach Schnittstelle aus Paket „Sport“, Task 1. Modify `GlowrepCoach.swift` (`readTypes`, `workoutName`, `load`), `Info.plist`, `project.pbxproj`.

**Produces:** `SportSession`, `SportStore.shared`, `CoachMath.sessionLoad(raw:start:end:) -> Double?` (nil bei Puls in weniger als der Hälfte der Minuten).

### Task 3: Home und Blatt (`GlowrepTour.swift`)

**Files:** Create `GlowrepTour.swift`. Modify `GlowrepHome.swift` (`HomeTraining.tour`), `GlowrepNow.swift` (`NowKind.tour`, `pick`, Knöpfe, `NowPhrase.problem`: fremde Wochentage verwerfen), `GlowrepMuscleRecovery.swift` (`load`).

**Produces:** `TourBridge.push(engine)`, `TourHint`, `TourPlanSheet`, `SportMuscleEffect(session:)`.

### Task 4: Hilfeseite und Texte

**Files:** Modify `GlowrepSettings.swift` (`HealthSetup` → `ConnectAppsPage` in `GlowrepTour.swift`), `GlowrepCoach.swift` (HRV-Hinweise), `CLAUDE.md`.

- [ ] Alle Dateien in `tests/` grün, PR, mergen.
