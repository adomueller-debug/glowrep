# Apple-KI: fünf Funktionen (Jonas 2026-12-15)

**Absicht.** Apples Modell auf dem iPhone (FoundationModels, ab iOS 26, Apple Intelligence) versteht Sprache. Die App rechnet, entscheidet und speichert selbst. Ohne Apple Intelligence läuft eine einfache Wort-Erkennung (außer bei 2).

**Grundsatz.** Das Modell füllt nur feste Felder (`@Generable`) oder ruft Werkzeuge, die echte Daten liefern. Alles wird gegen den eigenen Katalog geprüft. Antworten mit Zahlen, die nicht in den Daten stehen, werden verworfen.

| # | Funktion | Einstieg | Ohne Apple Intelligence |
|---|---|---|---|
| 1 | Training per Sprache und Siri | Mikrofon neben „Satz fertig“, Siri „Trag in celado ein“ | voiceParse (Regeln) |
| 2 | Fragen an deine Daten | Zeile „Frag celado“ unten auf Home | ausgeblendet |
| 3 | Beschwerden in eigenen Worten | Training-Menü „Etwas tut weh“, Einstellungen > Beschwerden & Reha | painRules |
| 4 | Übungssuche in Alltagssprache | Suchfeld „Übung hinzufügen/tauschen“ | smartRules |
| 5 | Persönliche Mitteilungen | Training heute, Bald ins Bett (Einstellungen > Training) | Regel-Texte |

## Ansätze
1. **Modell als Sprach-Schicht über festen Regeln (gewählt).** Kleines Modell, verlässliche Zahlen, ältere iPhones bekommen Regeln.
2. Modell entscheidet frei (z. B. Plan ändern). Verworfen: rechnet unzuverlässig, nicht prüfbar.
3. Cloud-Modell für alle. Verworfen für Gratis-Stufe (Kosten, Gesundheitsdaten); kommt als Pro-Coach später.

## Entscheidungen (wie empfohlen, Jonas' Bestätigung offen)
- 1: Vor dem Speichern zeigt die App, was sie verstanden hat. Übung nicht im Plan → wie bei der Uhr hinzufügen.
- 2: Zeile auf Home, Antwort als Blatt mit Satz und Grafik.
- 3: Nur Vorschläge (Reha-Bereich, Tausch für heute), übernommen nach Tipp. Warnzeichen zuerst.
- 5: Bestehende Mitteilungen bleiben; neu Training heute + Bald ins Bett (nächste 3 Tage, nur mit vorhandener Erlaubnis).

## Dateien
`GlowrepAI.swift` (CeladoAI), `GlowrepVoice.swift`, `GlowrepPain.swift`, `GlowrepAsk.swift`, `NowNotes` in `GlowrepNow.swift`; Web-App `index.html`: smartPick, voiceParse/voiceResolve/voiceMatch, glowrepNative.voiceLog, painResolve/painAddArea/painSwap, askEx/askBw/askStats/askRecords.
