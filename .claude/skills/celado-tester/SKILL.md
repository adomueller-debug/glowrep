---
name: celado-tester
description: KI-Tester für die Celado-iOS-App starten und auswerten (ein Claude-Code-Agent pro iPhone-Simulator auf GitHub Actions, mit Personas). Nutzen bei "teste die App", "starte die Tester", "werte den Testlauf aus", "stell diesen Fehler nach".
---

# Celado-Tester

Anleitung für Jonas: `TESTER.md`. Workflow: `.github/workflows/agent-testers.yml`,
Personas: `personas.json`, Aufträge: `AGENT_BRIEF.md` und `briefs/`.
Antworte Jonas auf Deutsch, kurz und ohne Fachjargon.

## Regeln
- Nie Zugangsdaten lesen, ausgeben oder speichern. Nie Dateien unter `~/.mobile-agent-testers/`
  öffnen. Fügt Jonas ein Token in den Chat ein: nicht benutzen, er soll es widerrufen und neu
  im Terminal eingeben.
- Logs sind öffentlich (öffentliches Repo). Keinen Schritt in den Workflow einbauen, der App,
  Screenshots, Berichte oder Secrets ausgibt.
- Läufe kosten Claude-Nutzung von Jonas' Abo: höchstens 4 Personas pro Lauf, außer er will mehr.

## Einrichtung prüfen
`results_public.pem` im Repo und `gh secret list` zeigt `ARTIFACT_PASSPHRASE` und
`CLAUDE_CODE_OAUTH_TOKEN` (oder `ANTHROPIC_API_KEY`). Fehlt etwas: Jonas führt `./setup.sh`
selbst im Terminal aus (es fragt nach dem Token). Testkonto: `TESTER_EMAIL`, `TESTER_PASSWORD`.

## Lauf starten
Personas passend zur Frage wählen (siehe personas.json):
- neue Funktion / allgemeiner Check: `lena,marco` (+ `renate` für große Schrift, `tim` für Randfälle)
- Live-Training: `-f brief=briefs/live-training.md -f ios_personas=marco,tim`
- Darstellung: `renate,tim,paul` · Farben/Tagesform: `aylin` · Zahlen/Datum: `nora,ben`
- Verbesserungsideen: `-f brief=briefs/improve.md`
- Fehler nachstellen: `-f bug_report="<Schritte>"` (wird öffentlich: keine persönlichen Daten)
- Branch testen: `--ref <branch>` (der Branch braucht den Workflow, also nach diesem PR abgezweigt)

```bash
gh workflow run agent-testers.yml -f ios_personas=lena,marco
gh run list --workflow agent-testers.yml -L 1
```
Nicht in einer Schleife auf den Lauf warten: Jonas Bescheid geben, dass er ca. 20 bis 40 Minuten
dauert, und `gh run watch <id>` nennen.

## Auswerten
```bash
bash scripts/collect.sh <run id>     # nach runs/<id>/, schreibt runs/<id>/SUMMARY.md
```
1. `runs/<id>/SUMMARY.md` lesen; warnt collect.sh vor einem Nutzungslimit, das sagen.
2. Für jeden wichtigen Befund den Screenshot öffnen (`runs/<id>/<persona>/results/<persona>/NN.png`),
   bevor du ihm glaubst: Agenten lesen Screens manchmal falsch.
3. Bestätigte Befunde nach Schwere sortieren, pro Befund: welche Personas, App-Bereich,
   Screenshot, Vorschlag zur Behebung (Datei in `ios/` oder `index.html`).
4. Keine Fixes ohne Jonas' OK; als Liste anbieten. `runs/` nie committen (steht in .gitignore).

## Personas pflegen
Neue Persona = neuer Eintrag in personas.json mit `platform: "ios"`, `locale`, `goal` und
`device` (`simulator` = Name eines iOS-26-Simulators, `ios: 26`, `text_size`, `theme`, optional
`increase_contrast`, `reduce_motion`, `color_filter`: protanopia|deuteranopia|tritanopia).
Die App ist nur iPhone: keine iPads.
