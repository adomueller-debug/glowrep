# Celado (glowrep)

iOS-App (SwiftUI, Capacitor-Projekt unter `ios/`) mit Supabase-Backend (`supabase/`). Antworten und UI-Texte auf Deutsch.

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

- Hinweise (`toast()` in index.html) zeigt `ToastView`. Blätter (Sheets) liegen darüber: `SheetScreen` und `LiveWorkout` haben deshalb ein eigenes `ToastView`-Overlay. Neue Blätter mit Eingaben brauchen das auch, sonst sind Fehlerhinweise unsichtbar.

## Sport und Touren

- `SportStore` (GlowrepSport.swift) ist die einzige Quelle für Einheiten aus Apple Health. `TourBridge.push` gibt sie an `window.GW_ENDUR` (index.html) weiter, nur in den Speicher: `S.profile` und `S.sessions` gehen auf den Server, Gesundheitsdaten dürfen dort nicht hinein.
- Muskel-Erholung, Tausch-Vorschlag und „Plan anpassen lassen“ rechnen alle über `recContrib()`. Tests: `node tests/touren.test.js`.
