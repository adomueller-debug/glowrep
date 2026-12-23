# Paket 2: Lauf, Ski und andere Sportarten im Detail – Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Jede in Apple Health gespeicherte Sporteinheit erscheint auf Home, Fitness und Trends und öffnet eine Detailseite.

**Architecture:** `GlowrepSport.swift` liest und bereinigt Einheiten (`SportStore`), `GlowrepSportDetail.swift` zeigt eine davon. Home, Fitness und Trends nutzen nur `SportStore`. Geplante Sportarten hakt `GW_SPORT.sync` in `index.html` ab.

**Tech Stack:** SwiftUI, HealthKit, MapKit, Swift Charts, Vanilla JS, Playwright.

**Spec:** `docs/superpowers/specs/2026-12-23-alle-seiten-alltag-design.md`

## Global Constraints

- UI nur in der iOS-App, Texte Deutsch, Alltagssprache, keine fremden App-Namen in der Oberfläche.
- iOS 17+; iOS-27-APIs in `#if compiler(>=6.4)` und `#available(iOS 27, *)`. Lange `body`-Ketten in eigene `ViewModifier`.
- Kein Text mit „…“, keine Umbrüche in Werten, Tippflächen ≥ 44 pt, jedes Blatt mit Eingaben braucht `ToastView`.
- Alte Komponenten beim Umbau löschen. Helfer, die `GlowrepCoach`/`CoachHistory` nutzen, sind `@MainActor`.
- Swift ist hier nicht baubar: JS wird mit Node/Playwright getestet, Swift mit der Prüfliste auf dem iPhone. Kein GitHub-Build, keine KI-Tester-Läufe.
- Neue Swift-Dateien in `ios/App/App.xcodeproj/project.pbxproj` an denselben vier Stellen eintragen wie `GlowrepTodayAlt.swift`, mit unbenutzten IDs.
- Öffentliches Repo: keine persönlichen Angaben oder Gesundheitsdaten.
- Quelle ist nur Apple Health. Fehlende Werte werden weggelassen, nie geschätzt.
- Routen bleiben auf dem iPhone und werden nicht gespeichert.

## Review Focus

- Uhr und Sport-App zeichnen denselben Skitag auf: eine Einheit, nicht zwei.
- Einheit ohne Route, Puls oder Strecke: Seite ohne leere Karten.
- Eigene celado-Krafttrainings stehen nicht zusätzlich als „Sport“ da.
- Route kommt Minuten nach der Einheit in Health an: Seite lädt sie nach.
- Einheit über Mitternacht: zählt am Starttag.

---

### Task 1: Einheiten aus Apple Health lesen

**Files:** Create `ios/App/App/GlowrepSport.swift`. Modify `GlowrepCoach.swift` (`readTypes`, `workoutName`, ~483), `Info.plist` (`NSHealthShareUsageDescription` um Strecke und Trainingsrouten ergänzen).

**Interfaces:**
- Produces:
```swift
struct SportSession: Identifiable, Hashable {
    let id: UUID; let start: Date; let end: Date
    let sport: String        // Schlüssel aus SPORTS in index.html: joggen, rad, ski, wandern, spazieren, schwimmen … sonst "andere"
    let name: String; let symbol: String
    var minutes: Double      // HKWorkout.duration (ohne Pausen)
    var meters: Double?; var kcal: Double?; var avgHR: Double?; var maxHR: Double?; var up: Double?; var down: Double?
    var day: String
}
@MainActor final class SportStore: ObservableObject {
    static let shared: SportStore
    @Published private(set) var recent: [SportSession]          // 30 Tage, neueste zuerst
    func load() async
    func sessions(from: Date, to: Date) async -> [SportSession]
    func workout(_ id: UUID) async -> HKWorkout?
    nonisolated static func dedupe(_ s: [SportSession]) -> [SportSession]
}
```

- [ ] **Step 1:** Lesetypen ergänzen: `distanceWalkingRunning`, `distanceCycling`, `distanceSwimming`, `distanceDownhillSnowSports`, `HKSeriesType.workoutRoute()`. Werte je Einheit über `HKWorkout.statistics(for:)`; Höhenmeter aus `HKMetadataKeyElevationAscended`/`…Descended`, beim Ski sonst Summe der `.segment`-Ereignisse.
- [ ] **Step 2:** `workoutName` ergänzen: `downhillSkiing` „Ski“, `snowboarding` „Snowboard“ (beide Schlüssel `ski`), `crossCountrySkiing` „Langlauf“, `rowing`, `climbing`, `socialDance`/`cardioDance`, `martialArts`/`kickboxing`.
- [ ] **Step 3:** Ausgeschlossen sind Einheiten der eigenen App und ihrer Uhr-App (Bundle-ID beginnt mit `com.adomueller.glowrep`). `dedupe`: Überlappung ≥ 80 % der kürzeren Einheit, gleiche Sportart oder eine von beiden `andere` → behalten wird die mit konkreter Sportart, dann die mit Strecke, dann die längere.
- [ ] **Step 4:** Nach Health-Meldungen lädt `GlowrepCoach.load` auch `SportStore`. Commit.

### Task 2: Geplante Sportart selbst abhaken

**Files:** Modify `index.html` (nach `delAct`). Test: `tests/sport.test.js`.

**Interfaces:**
- Produces: `GW_SPORT.sync(list: {id, d, sp, min}[]) -> number` (neu abgehakte). Zugeordnet wird je Einheit höchstens eine offene Aktivität gleicher Sportart am selben Tag. Rückgängig gemachte Haken merkt `S.profile.actNo[id]`, die Einheit hakt dann nie wieder ab.

- [ ] **Step 1: Tests**

```js
const plan = () => { S.profile.acts = [{ id: 'a1', sp: 'joggen', min: 60, int: 1, d: today() }]; };
test('Lauf hakt geplantes Joggen ab, zweites Mal nicht', async p => {
  const r = await p.evaluate(`(${plan})(); [GW_SPORT.sync([{id:'x',d:today(),sp:'joggen',min:58}]), actDone(today(),'a1'), GW_SPORT.sync([{id:'x',d:today(),sp:'joggen',min:58}])]`);
  assert.deepStrictEqual(r, [1, true, 0]);
});
test('Ski hakt Joggen nicht ab und legt nichts an', async p => {
  const r = await p.evaluate(`(${plan})(); [GW_SPORT.sync([{id:'y',d:today(),sp:'ski',min:200}]), actDone(today(),'a1'), S.profile.acts.length]`);
  assert.deepStrictEqual(r, [0, false, 1]);
});
```

- [ ] **Step 2:** `node tests/sport.test.js` → FAIL. **Step 3:** implementieren → PASS. **Step 4:** Aufruf aus `SportStore.load()` für die letzten 7 Tage. Commit.

### Task 3: Detailseite

**Files:** Create `ios/App/App/GlowrepSportDetail.swift`.

**Interfaces:**
- Consumes: `SportStore.workout(_:)`, `ZoneBars` (`GlowrepHealthDetail.swift`).
- Produces: `SportDetailPage(session: SportSession)`; `SportFacts.main(_ s: SportSession) -> [(value: String, label: String)]` (höchstens 3); `SportSplit { index: Int, seconds: Double, meters: Double, down: Double?, topSpeed: Double? }`.

- [ ] **Step 1:** Hauptwerte: Laufen/Gehen/Wandern Strecke, Zeit, Tempo „5:52 /km“; Rad Strecke, Zeit, km/h; Ski Abfahrtsstrecke, Höhenmeter bergab, Abfahrten; Schwimmen Strecke, Zeit, Tempo „/100 m“; sonst Zeit, Ø Puls, kcal. Fehlt ein Wert, rückt der nächste aus Zeit, Ø Puls, kcal nach.
- [ ] **Step 2:** Karte: `HKAnchoredObjectQuery` auf `workoutRoute` mit `updateHandler`, Punkte über `HKWorkoutRouteQuery`, auf höchstens 500 ausgedünnt, `Map` mit `MapPolyline` in `Glow.ink`, ohne eigenen Standort. Ohne Route entfällt die Karte.
- [ ] **Step 3:** Pulskurve mit Ø und Maximum, darunter Zonen. Unter 10 Messwerten entfällt der Block.
- [ ] **Step 4:** Abschnitte: Laufen/Gehen/Rad je Kilometer aus der Route; Ski je `.segment`-Ereignis mit `HKMetadataKeyElevationDescended` und `HKMetadataKeyMaximumSpeed`. Die ersten 5 sichtbar, „Alle anzeigen“ klappt auf.
- [ ] **Step 5:** „Im Vergleich“: ein Satz gegen den Schnitt der letzten 4 Einheiten derselben Sportart (Strecke, sonst Zeit), nur bei ≥ 2 früheren. Commit.
- [ ] **Step 6:** Direkt unter den Hauptwerten bleibt die Stelle für `SportMuscleEffect(session: SportSession)` frei. Diese View liefert die Touren-Arbeit (Branch `claude/project-thread-gammy7`), hier nicht bauen.

### Task 4: Fitness zeigt den ganzen Tag

**Files:** Modify `GlowrepNativeViews.swift` (Kopf des Fitness-Tabs ~675), `GlowrepSport.swift`.

**Interfaces:**
- Produces: `SportDayList(day: String)`, `SportRow(session: SportSession)` (Symbol, Name, Uhrzeit, zwei Hauptwerte, Pfeil).

- [ ] **Step 1:** Unter `DayHero`: `SportDayList` mit Überschrift „Gemacht“, nur wenn der gewählte Tag Einheiten hat. Tage außerhalb `recent` lädt `sessions(from:to:)`. Tipp öffnet `SportDetailPage`.
- [ ] **Step 2:** Eine abgehakte geplante Sportart steht nicht zusätzlich in der Liste „Weitere Sportarten“ (Zeile mit gleicher Sportart und Haken ausblenden). Tage mit Sport bekommen in der Wochenleiste das Sport-Symbol wie bei `actDone`. Commit.

### Task 5: Home erkennt, was es war

**Files:** Modify `GlowrepNow.swift` (`NowKind`, `walk`, `pick`, `day`, `act`).

- [ ] **Step 1:** Neuer Moment `.sport` an der Stelle von `.walk`: Ende vor höchstens 3 h, ≥ 10 min, nicht gesehen. Text „Lauf geschafft.“ + „10,2 km in 1:00 h, Puls im Schnitt 148.“, Knopf „Lauf ansehen“ → Detailseite, danach gesehen. Die Rückfrage „Was war es?“ bleibt nur bei `walking`.
- [ ] **Step 2:** „Dein Tag“ enthält jede Einheit von heute mit Startzeit und Haken; geplante Sportart und passende Einheit sind eine Zeile. Commit.

### Task 6: Trends

**Files:** Modify `GlowrepTrendsPage.swift`, `GlowrepTrendsDetail.swift` (`TrendRoute.sport`), `GlowrepSportDetail.swift` (`SportTrendPage`).

- [ ] **Step 1:** Zeile „Sport“ unter „Regelmäßigkeit“: „3 Läufe, 2 Skitage“ und Gesamtzeit im Zeitraum. `SportTrendPage`: Summen je Sportart, darunter alle Einheiten nach Datum.
- [ ] **Step 2:** Leerzustand nur bei < 2 Krafttrainings **und** 0 Sporteinheiten; sonst Liste zeigen, die Kraft-Karten weglassen. Commit.

### Task 7: Abschluss

- [ ] Alle Dateien in `tests/` grün, CLAUDE.md um eine Zeile „Sport“ (`SportStore` = einzige Quelle) ergänzen, PR, mergen.
- [ ] Prüfliste: Health-Freigabe für Strecke und Route bestätigen; je ein Lauf und ein Skitag auf Home, Fitness, Trends; Einheit ohne Route öffnen; Dunkelmodus und große Schrift.
