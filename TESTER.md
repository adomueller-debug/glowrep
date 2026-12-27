# KI-Tester für Celado

Jeder Tester ist ein Claude-Code-Agent mit eigenem iPhone-Simulator auf einem Mac von GitHub
Actions. Er spielt eine Persona (Anfängerin, Profi, Seniorin mit riesiger Schrift, Farbschwäche,
kleines iPhone, Schweizer Zahlenformat ...), benutzt die App wie ein neuer Nutzer und schreibt
einen Bericht auf Deutsch mit nummerierten Screenshots.

Grundlage: [mobile-agent-testers](https://github.com/pierridotite/mobile-agent-testers)
von Pierre Raffalli (MIT, Stand bc8bc2f vom 10.12.2026), nur der iOS-Teil, angepasst an Celado.
Lizenz: `scripts/LICENSE-mobile-agent-testers.txt`.

## Was wo liegt
| Datei | Wofür |
|---|---|
| `.github/workflows/agent-testers.yml` | der Lauf: App bauen, Simulatoren starten, Agenten, verschlüsselte Ergebnisse |
| `personas.json` | 20 Personas, alle iPhone, iOS 26 |
| `AGENT_BRIEF.md` | Auftrag für alle Tester (was Celado ist, was geprüft wird) |
| `briefs/` | andere Aufträge: `live-training.md`, `improve.md` (Verbesserungsbericht), `reproduce.md` (Fehler nachstellen) |
| `scripts/` | Werkzeuge der Agenten (Screenshot, Tippen, Wischen) und `collect.sh` zum Entschlüsseln |
| `.claude/skills/celado-tester/` | damit Claude Code auf deinem Mac Läufe startet und Berichte auswertet |

## Einmal einrichten (auf deinem Mac, Terminal, ca. 10 Minuten)
1. GitHub-CLI und Claude Code: `brew install gh && gh auth login`, `npm install -g @anthropic-ai/claude-code`.
2. Im Repo-Ordner: `cd ~/Developer/glowrep && git pull`
3. `./setup.sh` ausführen und Option **1** wählen (dein Claude-Abo). Vorher in einem zweiten
   Terminal `claude setup-token` ausführen und das Token einfügen, wenn setup.sh fragt.
   Das Skript legt einen Schlüssel in `~/.mobile-agent-testers/` an (bleibt nur auf deinem Mac),
   speichert zwei Secrets im Repo und committet `results_public.pem` (öffentlicher Schlüssel, unbedenklich).
4. Testkonto (empfohlen): In der App ein eigenes Konto nur für die Tester anlegen, nicht dein
   echtes. Dann `gh secret set TESTER_EMAIL` und `gh secret set TESTER_PASSWORD`. Ohne diese
   Secrets registrieren sich die Tester selbst neu.

## Einen Lauf starten
Am einfachsten auf github.com: Repo > Actions > Agent testers > Run workflow. Oder im Terminal:
```bash
gh workflow run agent-testers.yml                                   # lena + marco, ca. 25 Min.
gh workflow run agent-testers.yml -f ios_personas=all               # alle 20 (5 gleichzeitig)
gh workflow run agent-testers.yml -f ios_personas=marco,tim -f brief=briefs/live-training.md
gh workflow run agent-testers.yml --ref claude/irgendein-branch     # einen PR-Branch testen
gh workflow run agent-testers.yml -f bug_report="Nach Relaunch fehlt der letzte Satz"   # Fehler nachstellen
```
Dann `gh run watch`, und wenn er fertig ist:
```bash
bash scripts/collect.sh <run id>    # lädt und entschlüsselt nach runs/<id>/, schreibt SUMMARY.md
bash scripts/build_log.sh <run id>  # nur wenn der Build rot ist: zeigt die Fehler aus dem Build-Log
```
Oder sag Claude Code im Repo-Ordner einfach „Starte die Celado-Tester“ oder „Werte den letzten Testlauf aus“.

## Kosten und Grenzen
- Die Macs von GitHub kosten nichts, weil das Repo öffentlich ist. Das Modell läuft über dein
  Claude-Abo: etwa 0,15 bis 0,55 $ pro Persona laut Projekt. 8 Personas auf einmal können ein
  5-Stunden-Fenster schnell aufbrauchen: lieber 2 bis 4 pro Lauf.
- Logs eines öffentlichen Repos sind öffentlich. Darum sind App, Build-Log, Screenshots und
  Berichte verschlüsselt; nur dein Mac kann sie lesen. Keinen Schritt einbauen, der sie ausgibt.
- Die Tester sprechen mit dem echten Supabase-Backend. Deshalb ein eigenes Testkonto und nie
  „Konto löschen“ oder „Alles zurücksetzen“ (steht so im Auftrag).
- Kein Apple Health, keine Watch im Simulator. Watch-Funktionen testest du weiter selbst.
- Agenten lesen Screenshots manchmal falsch: vor jedem Fix den Screenshot zum Befund ansehen.

## Auf dem eigenen Mac (ohne GitHub)

Wenn GitHub keine macOS-Rechner frei hat: `bash scripts/local/run.sh lena,marco` (oder `all`).
Baut die App mit dem Xcode des Macs, testet eine Persona nach der anderen mit dem angemeldeten
`claude` und legt die Ergebnisse unverschlüsselt in `runs/local-<Zeit>/` samt `SUMMARY.md`.
Der Mac bleibt dabei wach (caffeinate). Beim Claude-Limit wartet das Skript je 30 Minuten und startet
dieselbe Persona neu; `RUN_ID=<alter Lauf> bash scripts/local/run.sh all` setzt einen abgebrochenen Lauf fort.
Vor Nachtläufen das Netzteil anschließen. Pro Persona etwa 20 bis 40 Minuten, gleiches Claude-Limit wie auf GitHub.

**Live zusehen:** `python3 scripts/local/dashboard.py`, dann `http://localhost:8787` öffnen. Zeigt, wer gerade
testet, das aktuelle Bild mit der Tippstelle, alle Aktionen, Funde und die Warteschlange. Liest nur mit und ist
nur auf diesem Mac erreichbar. Erwartet die Tester-Kopie unter `~/Developer/glowrep-tester` (sonst `--repo`).
