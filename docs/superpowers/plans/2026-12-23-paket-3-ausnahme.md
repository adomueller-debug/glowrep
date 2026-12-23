# Paket 3: „Alltag anders?“ – Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Für einen Zeitraum gilt ein eigenes Programm (Körpergewicht, Reha, Sportart oder Ruhe), danach läuft der Plan unverändert weiter.

**Architecture:** Eine Ausnahme schreibt für jeden ihrer Tage dieselben Bausteine wie „Heute was anderes trainieren“: `S.profile.ovr[tag]` und eine Session mit `s.today`. So zeigen Home, Fitness, Plan, Widget und Uhr sie ohne Sonderwege. `window.GW_PHASE` ist die einzige Schnittstelle, ein SwiftUI-Blatt die einzige Eingabe.

**Tech Stack:** Vanilla JS in `index.html`, SwiftUI, Playwright.

**Spec:** `docs/superpowers/specs/2026-12-23-alle-seiten-alltag-design.md`

## Global Constraints

- UI nur in der iOS-App, Texte Deutsch, Alltagssprache, keine fremden App-Namen in der Oberfläche.
- iOS 17+; iOS-27-APIs in `#if compiler(>=6.4)` und `#available(iOS 27, *)`. Lange `body`-Ketten in eigene `ViewModifier`.
- Kein Text mit „…“, keine Umbrüche in Werten, Tippflächen ≥ 44 pt, jedes Blatt mit Eingaben braucht `ToastView`.
- Alte Komponenten beim Umbau löschen. Helfer, die `GlowrepCoach`/`CoachHistory` nutzen, sind `@MainActor`.
- Swift ist hier nicht baubar: JS wird mit Node/Playwright getestet, Swift mit der Prüfliste auf dem iPhone. Kein GitHub-Build, keine KI-Tester-Läufe.
- Neue Swift-Dateien in `ios/App/App.xcodeproj/project.pbxproj` an denselben vier Stellen eintragen wie `GlowrepTodayAlt.swift`, mit unbenutzten IDs.
- Öffentliches Repo: keine persönlichen Angaben oder Gesundheitsdaten.
- Plan (`DAYS`, `S.profile.myPlan`, `WD_MAP`) bleibt unverändert.
- Zeitraum 1 bis 28 Tage, Start heute oder später, höchstens eine laufende oder geplante Ausnahme.
- Anlässe: `urlaub` Urlaub, `reise` Unterwegs, `krank` Krank, `verletzt` Verletzt, `auszeit` Auszeit.

## Review Focus

- Heute schon Sätze geloggt: heutiger Tag bleibt, die Ausnahme beginnt morgen.
- Früher beenden: Trainings mit Sätzen bleiben im Verlauf, künftige Tage zeigen wieder den Plan.
- Training der Ausnahme starten und ohne Satz beenden: Übungen bleiben für einen neuen Start erhalten.
- Vorher verschobenes Training im Zeitraum: nach dem Beenden steht die Verschiebung wieder da.
- Serie über eine Woche, die nur teilweise in der Ausnahme liegt: nur Tage außerhalb zählen als Soll.

---

### Task 1: `GW_PHASE` in index.html

**Files:** Modify `index.html` (nach `window.GW_TODAY`; `FREE_KEYS`-Stelle in `liveEnd`). Test: `tests/ausnahme.test.js`.

**Interfaces:**
- Consumes: `bkOk`, `bkItem`, `bkFit`, `bkStyle`, `dayHash`, `BK_SLOT`, `sess`, `sidFor`, `FREE`, `WARM`, `wg`.
- Produces: `S.profile.phase = { id, kind, from, to, train: 0..7, min: 30|45, reha: bool, sp: string|null, prev: {tag: {ovr, ovm}} }`; Sessions der Ausnahme tragen `s.phase = id`.
- `GW_PHASE.defaults(kind) -> {train, min, reha, sp}`; `GW_PHASE.preview(p) -> {ok, why?, days: [{d, title, reha: bool, sp, n}]}`; `GW_PHASE.start(p) -> bool`; `GW_PHASE.day(date, what: 'train'|'reha'|'rest') -> bool`; `GW_PHASE.end() -> bool`; `GW_PHASE.state() -> {active, planned, kind, label, from, to, left, train, reha, sp} | null`; `phaseOn(date) -> phase | null`; `phaseItems(date, min) -> Item[]`.

- [ ] **Step 1: Tests** (Datum fest auf Montag 2026-12-21, 10 Uhr, wie in `heute-anders.test.js`)

```js
const P = "{kind:'urlaub',from:today(),to:addDays(today(),6),train:2,min:30,reha:true,sp:'ski'}";
test('sieben Tage, zwei Trainings ohne Geräte, Plan unverändert', async p => {
  const r = await p.evaluate(`(() => { const a = JSON.stringify([DAYS.A.items, WD_MAP]); S.profile.reha = true; applyPlan(); const ok = GW_PHASE.start(${P});
    const t = weekDates(0).map(d => [dayKeyFor(d), S.sessions[sidFor(d, FREE)]]).filter(x => x[1] && x[1].today.items.length);
    return { ok, n: t.length, bw: t.every(x => x[1].today.items.every(i => eqOf(i.ex) === 'Körpergewicht')), same: a === JSON.stringify([DAYS.A.items, WD_MAP]) }; })()`);
  assert.deepStrictEqual(r, { ok: true, n: 2, bw: true, same: true });
});
test('jedes Training: Drücken, Beine, Bauch, mindestens 5 Übungen, keine Stange nötig, Tage unterscheiden sich', async p => {
  const L = await p.evaluate(`GW_PHASE.start(${P}); Object.values(S.sessions).filter(x => x.phase && x.today.items.length).map(x => x.today.items.map(i => i.ex))`);
  for (const x of L) {
    assert.ok(x.length >= 5); assert.ok(!x.includes('invrow'));
    for (const g of [['pushup', 'kneepush', 'inclinepush'], ['airsquat', 'lunge', 'splitsquat', 'walklunge', 'fwdlunge'], ['plank', 'crunch', 'revcrunch', 'hollow']]) assert.ok(g.some(e => x.includes(e)), x.join());
  }
  assert.notDeepStrictEqual(L[0], L[1]);
});
test('beenden stellt den Plan wieder her, geloggtes bleibt', async p => {
  const r = await p.evaluate(`(() => { const d = addDays(today(), 2), k0 = dayKeyFor(d); GW_PHASE.start(${P});
    const id = Object.keys(S.sessions).find(i => S.sessions[i].phase && S.sessions[i].today.items.length), s = S.sessions[id];
    s.ex = { [s.today.items[0].ex]: [{ reps: 10, d: 1 }] }; GW_PHASE.end();
    return { kept: !!S.sessions[id], others: Object.values(S.sessions).filter(x => x.phase && x !== s).length, back: s.date === d || dayKeyFor(d) === k0 }; })()`);
  assert.deepStrictEqual(r, { kept: true, others: 0, back: true });
});
test('ausgesetzte Plan-Tage zählen nicht, Trainings der Ausnahme schon', async p => {
  assert.strictEqual(await p.evaluate(`GW_PHASE.start(${P}); weekNeed(monday(today()))`), 2);
});
test('über 28 Tage oder Ende vor Start: nein', async p => {
  assert.deepStrictEqual(await p.evaluate(() => [29, -1].map(n => GW_PHASE.start({ kind: 'urlaub', from: today(), to: addDays(today(), n), train: 0, min: 30, reha: false, sp: null }))), [false, false]);
});
```

- [ ] **Step 2:** `node tests/ausnahme.test.js` → FAIL (`GW_PHASE is not defined`).
- [ ] **Step 3:** Implementieren. Übungen: `phaseItems(date, min)` mit `Object.assign(GW_BK.get(), {place:'homebw', eq:['bw'], min})` und festen Plätzen `hpush, squat, core, lunge, hinge, glute, core`; `bkToday(['full'])` allein liefert ohne Geräte nur 4 Übungen, darunter Rudern an der Stange. `invrow` zählt für `homebw` künftig zu `BK_BAR`. Der Tag bestimmt, welcher Kandidat je Platz drankommt (gleicher Tag, gleiches Training). `train` = Trainings pro Kalenderwoche, zuerst auf Plan-Tage im Zeitraum, sonst mit größtem Abstand, angebrochene Woche anteilig aufgerundet und nie mehr als freie Tage. Trainingstag: `ovr = FREE`, `s.today = {title:'Ganzkörper ohne Geräte', from, items}`. Reha: `s.wadd` aus den Reha-Einträgen in `WARM`; ist Reha gewählt, bekommt jeder Trainingstag und jeder ausgesetzte Plan-Tag sie, Letzterer als Tag „Reha“ mit `items: []`. Übrige Tage `ovr = 'R'`. Sportart: je Tag eine Aktivität in `S.profile.acts` mit `ph: id`. Vorbelegung: Urlaub 2/30, Unterwegs 2/30, Auszeit 0, Krank 0 ohne Reha, Verletzt 0 mit Reha; Reha sonst wie `rehaOn()`.
- [ ] **Step 4:** `weekNeed`: Plan-Tage in der Ausnahme abziehen, `s.today.items.length > 0` je Ausnahme-Tag addieren; reine Reha-Tage zählen nicht. `liveEnd` verwirft bei `s.phase` weder `today`/`wadd` noch `ovr`. Nach Ablauf (`to < today()`) wandert die Ausnahme beim Start der App nach `S.profile.phases` (letzte 20).
- [ ] **Step 5:** Tests → PASS, `tests/heute-anders.test.js` → 17/17. Commit.

### Task 2: Alte Pause ablösen

**Files:** Modify `index.html` (`pauseStart`, `pauseEnd`), `GlowrepHome.swift` (`PauseMenu`), `GlowrepCoach.swift` (`CoachPause`).

- [ ] **Step 1:** Test: `pauseStart('krank')` legt eine Ausnahme `krank` über 3 Tage ohne Training an und kein `S.profile.pause`; bestehende `S.profile.pause` wird beim Laden zu einer Ausnahme (gleicher Grund, Ende heute + 3 Tage), `S.profile.pauses` zählt weiter für die Serie.
- [ ] **Step 2:** Implementieren. `CoachPause` gilt nur für `krank`, `verletzt` und `auszeit`; bei `urlaub` und `reise` bleibt das Belastungsziel aktiv. `PauseMenu` durch Knopf ersetzen, der das Blatt mit „Krank“ öffnet. Commit.

### Task 3: Blatt „Alltag anders?“

**Files:** Create `ios/App/App/GlowrepPhase.swift`.

**Interfaces:**
- Produces: `PhaseSheet(kind: String? = nil)`, `PhaseState` (Parser für `GW_PHASE.state()`, `static func load(_ engine: GlowrepEngine) async -> PhaseState?`), `PhaseCard(state: PhaseState)`.

- [ ] **Step 1:** Eine Seite, kein Assistent: „Was ist los?“ (5 Kacheln), „Bis wann?“ (Von/Bis, vorbelegt 7 Tage, Krank 3), „Was machst du trotzdem?“ mit drei Zeilen: „Training ohne Geräte“ Schalter + 1–4-mal pro Woche + 30/45 min, „Reha“ Schalter, „Sportart“ Auswahl aus `SPORTS`. Wahl des Anlasses setzt `defaults(kind)`.
- [ ] **Step 2:** Darunter live die Tage aus `preview` als kompakte Liste. Tipp auf einen Tag wechselt Training → Reha → Ruhe. Hauptknopf „Übernehmen“, Fußzeile „Dein Plan bleibt, wie er ist, und läuft danach weiter.“ Commit.

### Task 4: Einstieg und Anzeige auf den Seiten

**Files:** Modify `GlowrepSettings.swift` (`PlanBoard` nach `goalCard`), `GlowrepNow.swift` (`NowAdjustSheet`, `pick`), `GlowrepNativeViews.swift` (`restCard`, `dayHero`), `GlowrepAsk.swift`, `index.html` (Text für entfernte Tage).

- [ ] **Step 1: Plan:** ohne Ausnahme eine schlanke Zeile „Alltag anders? Urlaub, krank, unterwegs“; mit Ausnahme `PhaseCard` „Urlaub bis Sonntag“ mit „Ändern“ und „Beenden“.
- [ ] **Step 2: Home:** `NowAdjustSheet` bekommt „Mehrere Tage anders“. Anlass steht als Label des Moments („Urlaub, noch 4 Tage“). Trainingstag: „Heute 30 Minuten ohne Geräte.“; Reha-Tag: „Heute nur deine Reha.“; Sport: „Heute Ski.“; sonst „Heute ist frei.“ Studio-Frage und „wartet noch“ entfallen während der Ausnahme.
- [ ] **Step 3: Fitness:** Ruhetag der Ausnahme sagt „Frei, Urlaub bis …“ statt „Training entfernt“. „Freies Training starten“ bleibt.
- [ ] **Step 4: Frag celado:** Sätze mit Urlaub/krank/verreist/pausieren öffnen `PhaseSheet` mit passendem Anlass, nichts wird ohne „Übernehmen“ gespeichert. Commit.

### Task 5: Wieder einsteigen

**Files:** Modify `index.html` (`GW_PHASE.back()`), `GlowrepNow.swift`. Test: `tests/ausnahme.test.js`.

- [ ] **Step 1:** Test: `GW_PHASE.back() -> {days, easy} | null` liefert am ersten Plan-Trainingstag nach einer Ausnahme `easy: true`, wenn mindestens 7 Tage kein Krafttraining geloggt wurde oder der Anlass `krank` war; sonst `null`.
- [ ] **Step 2:** Home-Moment „Willkommen zurück.“ mit „Leichter anfangen“ (`setDayAdj(0)`) und „Wie geplant“. Nichts wird von selbst gesenkt. Commit.

### Task 6: Abschluss

- [ ] Alle Dateien in `tests/` grün, CLAUDE.md um `GW_PHASE` ergänzen, PR, mergen.
- [ ] Prüfliste: Urlaub 7 Tage mit Training, Reha und Ski anlegen; Home, Fitness, Plan, Widget und Uhr ansehen; einen Tag ändern; vorzeitig beenden; „Krank“ über Befinden starten.
