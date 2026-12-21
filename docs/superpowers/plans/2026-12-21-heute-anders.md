# Heute spontan anderes Training – Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ein Training nur für heute aus Muskelgruppen + Minuten bauen (Knopf auf Fitness oder Frag celado), ohne den Plan zu ändern.

**Architecture:** Logik in `index.html` (Baukasten-Bausteine, freies Training `FREE` + neues Session-Feld `s.today`), Schnittstelle `window.GW_TODAY`. SwiftUI zeigt Knopf im Tageskopf, ein Auswahl-Blatt mit Vorschau und in Frag celado eine Vorschlags-Karte; alles Schreiben geht über `GW_TODAY.apply`.

**Tech Stack:** Vanilla JS in `index.html`, SwiftUI (iOS 17+, Apple FoundationModels ab iOS 26 optional), Playwright für JS-Tests.

**Spec:** `docs/superpowers/specs/2026-12-21-heute-anders-design.md`

## Global Constraints

- Nur heute (`d === today()`), nur wenn heute ein Plan-Training ansteht (`key in DAYS && !isFree(key)`) und noch kein Satz geloggt ist.
- Plan (`DAYS`, `S.profile.myPlan`, `WD_MAP`) bleibt unverändert; ersetztes Training fällt diese Woche weg (kein Verschieben).
- Gruppen-IDs: `chest, back, shoulders, arms, legs, glutes, core, full`; Labels: Brust, Rücken, Schultern, Arme, Beine, Po, Bauch, Ganzer Körper. `full` schließt andere aus.
- Minuten 30/45/60/75, vorbelegt `S.profile.bk.min` (sonst 60).
- Gleiche Eingabe → gleiches Training (deterministisch).
- Texte Deutsch, Alltagssprache, keine Fachbegriffe, keine fremden App-Namen. Copy: „Heute was anderes trainieren“, „Was willst du heute trainieren?“, „Nur für heute. Dein Plan bleibt, wie er ist.“, „Wie viel Zeit hast du?“, „Vorbelegt mit deiner üblichen Zeit.“, „Training erstellen“, „Für heute übernehmen“, „Nur heute, statt X“, „Doch das geplante Training machen“.
- Web-Oberfläche wird nicht erweitert (nur Logik in index.html, die iOS nutzt). Swift baut Jonas selbst.

## Review Focus

- Training mit `s.today` beenden ohne Sätze → freier Tag wird aufgeräumt; Rückgängig muss `s.today` mit zurückbringen.
- Tag nach Mitternacht/vergangener Tag mit `s.today`: Verlauf und Titel bleiben richtig (Titel kommt aus der Session des Datums, nicht aus „heute“).
- Nur eine Gruppe mit wenig Übungen im Slot (z. B. Bauch, 75 Min) → trotzdem mindestens 3 Übungen, keine Endlosschleife.
- Ort „Zuhause ohne Geräte“: Plätze ohne passende Übung fallen über `BK_ALT` aus, Ergebnis nie leer.
- Frag celado: Datenfragen wie „Wie hat sich meine Brust entwickelt?“ dürfen NICHT als Ersatz-Training erkannt werden.

---

### Task 1: Auswahl-Logik `bkToday` + `GW_TODAY.preview`

**Files:**
- Modify: `index.html` (nach `bkPerWeek`, vor `/* BK-END */`; `GW_TODAY` nach `window.GW_GOAL`)
- Test: `tests/heute-anders.test.js` (Node + Playwright, lädt `index.html` per file://)

**Interfaces:**
- Produces: `bkToday(groups: string[], min: number, a?: object) -> { title: string, groups: string[], min: number, items: Item[] }` (Item wie `bkItem`); `window.GW_TODAY.preview(groups, min) -> { ok: bool, why?: string, title, min, from: string /* dayName des Plan-Tags */, ex: [{ id, n /* Name */, sets, reps, g /* Gruppen-Label */, last /* "zuletzt 24 kg" | "" */ }] }`; `GW_TODAY.groups() -> [[id,label,sub]]`; `GW_TODAY.state() -> { can: bool, active: bool, title, from, min /* Vorbelegung */ }`.

- [ ] Step 1: Tests schreiben: `preview(['chest','back','arms','legs'],60)` → ok, 5–7 Übungen, jede Gruppe mindestens einmal, Titel „Brust, Rücken, Arme und Beine“ (Reihenfolge der Kacheln, „und“ vor dem letzten); zweimal aufrufen → identische IDs; `['core'],75` → ≥ 3 Übungen; `['full'],45` → Items eines `BK_DAYS.full`-Tags, Titel „Ganzer Körper“; `bkMinutes(items) <= min - 8 + 5`; Ort `homebw` → nicht leer; leere Gruppen → `ok:false`.
- [ ] Step 2: `node tests/heute-anders.test.js` → FAIL (`bkToday is not defined`).
- [ ] Step 3: Implementieren. Plätze je Gruppe: chest `[hpush, ipush]`, back `[vpull, hpull]`, shoulders `[vpush, delt, rdelt]`, arms `[bi, tri]`, legs `[squat, lunge, hcurl, quadx, calf]`, glutes `[glute, hinge, abd]`, core `[core]`. Reihenfolge: Runde 1 erster Platz jeder Gruppe, dann reihum; Wiederholung derselben Plätze erlaubt (zweite Übung im selben Platz, `bkPick` meidet `day`), bis Höchstzahl wie `bkBuild` (`cap`). Einstellungen `a = GW_BK.get()` + `min`. Dann Zeitprobe wie `bkBuild` (Code der Zeitprobe in eine Funktion `bkFit(items, a, st)` herausziehen und in `bkBuild` wiederverwenden). Mindestens 3 Übungen.
- [ ] Step 4: Tests → PASS.
- [ ] Step 5: Commit.

### Task 2: Speichern, Titel, Rückgängig (`GW_TODAY.apply/undo`, `s.today`)

**Files:** Modify `index.html` (`dayItems`, `dayName`, `headHTML`, `renderToday`, data-ovr-Handler, Beenden-Aufräumen ~5125). Test: `tests/heute-anders.test.js`.

**Interfaces:**
- Consumes: Task 1.
- Produces: `GW_TODAY.apply(groups, min) -> bool` setzt `S.profile.ovr[today] = FREE`, legt Session `sidFor(today, FREE)` mit `s.today = { title, from, groups, min, items }` an, persistiert, `renderToday()`. `GW_TODAY.undo() -> bool` (nur ohne Sätze) löscht `ovr[today]` und die Session. `freeToday(date) -> s.today | null`.
- `dayItems(FREE, date)` liefert `s.today.items` (+ `s.add`). `dayName(FREE)` liefert `s.today.title` für `curDate()`, sonst „Freies Training“. `headHTML`: Tag-Etikett `'Nur heute: ' + title` und Meta wie Trainingstag. renderToday: Button `id="todayAlt"` „Heute was anderes trainieren“ wenn `GW_TODAY.state().can`; bei `s.today` statt „Zurück zum Plan für diesen Tag“ der Button „Doch das geplante Training machen“ (nur ohne Sätze, ruft `GW_TODAY.undo`).

- [ ] Step 1: Tests: nach `apply` → `curDayKey()===FREE`, `dayItems(FREE)` = Vorschau-Items, `dayName(FREE)` = Titel, `myPlan`/`DAYS.A.items` unverändert, `state().active`, `state().can===false`; `undo` → `curDayKey()==='A'`; mit geloggtem Satz → `undo()===false`; `apply` an Tag mit Satz im Plan-Training → false.
- [ ] Step 2: FAIL. Step 3: implementieren. Step 4: PASS. Step 5: Commit.

### Task 3: Fitness-Seite nativ (Knopf + Blatt + Kopf)

**Files:** Modify `ios/App/App/GlowrepNativeViews.swift` (Fitness-Pruning ~430–480, `dayHero`, `DayHero`). Create `ios/App/App/GlowrepTodayAlt.swift` (+ Eintrag in `ios/App/App.xcodeproj/project.pbxproj` wie bei `GlowrepPlanChat.swift`).

**Interfaces:**
- Consumes: `GW_TODAY.groups/state/preview/apply/undo` via `engine.json`.
- Produces: `TodayAltSheet` (View), `TodayPreview` (Parser für preview-JSON, auch von Task 4 genutzt), `TodayPreviewCard` (Liste der Übungen, wiederverwendet in Task 4).

- [ ] Step 1: Pruning: Button „Heute was anderes trainieren“ entfernen und als Akt `["label":…, "sheet":"todayAlt"]` an den Tageskopf; Etikett `Nur heute: X` → `dayHero(title: X, …)` mit `sub: "Nur heute, statt <from>"`; Button „Doch das geplante Training machen“ als Akt im Tageskopf.
- [ ] Step 2: `DayHero`: Akte mit `sheet == "todayAlt"` öffnen `TodayAltSheet` (Symbol `shuffle`), andere wie bisher `engine.tap`. Akte auch bei Trainingstagen anzeigen.
- [ ] Step 3: `TodayAltSheet` nach Entwurf A: 2-spaltiges Kachelraster (Mehrfachauswahl, `full` exklusiv), Segment Minuten (Vorbelegung aus `state().min`), „Training erstellen“ (aus ohne Auswahl) → Vorschau-Schritt mit `TodayPreviewCard`, Zeile über „X fällt diese Woche dafür weg.“, Knöpfe „Für heute übernehmen“ (→ apply, schließen, Erfolgs-Haptik) und „Zurück“. Übungen tauschen geht danach über die bestehende Übungsansicht (keine eigene Tauschliste im Blatt).
- [ ] Step 4: JS-Tests laufen noch (`node tests/heute-anders.test.js`), Swift-Syntax mit `swiftc -parse` prüfen, soweit verfügbar. Commit.

### Task 4: Frag celado

**Files:** Modify `ios/App/App/GlowrepAsk.swift`; in `GlowrepTodayAlt.swift` `TodayWords`.

**Interfaces:**
- Consumes: `TodayPreview`, `TodayPreviewCard`, `GW_TODAY`.
- Produces: `TodayWords.parse(_ s: String) -> (groups: [String], min: Int?)?` (nil = keine Ersatz-Anfrage), `TodayWords.ai(_ s:) async -> (groups, min)?` via `CeladoAI.choose` (feste Listen: Gruppen-Labels, Minuten 30/45/60/75, Absicht „Frage zu meinen Daten“/„Heute ein anderes Training machen“).

- [ ] Step 1: Erkennung: Ersatz-Anfrage nur, wenn mindestens eine Gruppe genannt ist UND ein Absichtswort (`heute`, `lieber`, `statt`, `stattdessen`, `lust`, `will`, `möchte`, `trainieren`, `mach`) vorkommt UND der Text nicht mit Fragewort beginnt (`wie`, `wann`, `was`, `wo`, `welche`, `wieviel`, `wie viel`) und kein „entwickelt/verlauf/bestwert“. Minuten aus „45 min“, „halbe stunde“ (30), „stunde“ (60), nächstgelegener Wert. Mit Apple-KI: `ai` darf Gruppen ergänzen, Absicht entscheidet mit.
- [ ] Step 2: `AskSheet.ask`: vor dem Modell `TodayWords` prüfen; bei Treffer `GW_TODAY.preview`, Turn mit Antwortsatz („Klar. Ich hab dir ein Training nur für heute gebaut. Dein Plan bleibt gleich, X fällt diese Woche weg.“) und Karte (`TodayPreviewCard` + „Für heute übernehmen“); nach Tipp → apply, Satz „Eingetragen. Du findest es bei Fitness.“ Wenn `state().can == false`: „Heute steht kein Plan-Training an, das ich ersetzen kann.“ bzw. „Du hast heute schon Sätze gemacht, deshalb lasse ich dein Training so.“
- [ ] Step 3: Commit.

### Task 5: Prüfen, PR, Merge

- [ ] `node tests/heute-anders.test.js` grün; `celado-ui-regeln` prüfen (Abschneiden, Umbrüche, leere Zustände); PR öffnen, mergen (Projektregel), Jonas informieren (in GitHub Desktop pullen, in Xcode bauen).
