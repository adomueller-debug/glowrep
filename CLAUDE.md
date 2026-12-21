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
- `npm run ios:sync`: nur nötig nach neuen Capacitor-Plugins
- KI-Tester: siehe `TESTER.md`

## Regeln für die Oberfläche

- Kein Text mit „…“ und kein Umbruch mitten in Wörtern oder Werten: für 390 pt Breite, iPhone SE und große Schrift rechnen; Einheit fest bei der Zahl.
- `lineLimit(1)` nicht bei Titeln und Knöpfen in schmalen Zeilen; besser umbrechen oder `ViewThatFits`.
- Leere Zustände immer mitbauen: Kurve erst ab 2 Messungen, sonst Hinweis und Knopf; fehlt der heutige Wert, den letzten zeigen.
- Jedes antippbare Element öffnet genau sein Ziel. Satz und Zahl dürfen sich nicht widersprechen.
- Nichts unter der Tab-, Pausen- oder Live-Leiste verstecken; Hintergrund reicht bis unter Status- und Tab-Leiste.
- Immer die `TabView`-Leiste des Systems, keine eigene Glas-Leiste.
- Bedeutung nie nur über Farbe zeigen. Keine fremden Marken oder App-Namen.
- Beim Umbau die alte Komponente ganz entfernen.

## Regeln für Swift

- Helfer, die `CoachHistory`, `GlowrepCoach`, `engine` und Ähnliches nutzen, mit `@MainActor` markieren.
- Lange Ausdrücke in Schritte mit festen Typen zerlegen, sonst „unable to type-check“.
- Vor einem neuen Typ nach dem Namen suchen (doppelte Typen brechen den Build).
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
