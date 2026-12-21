# Heute spontan anderes Training (Design)

Stand 2026-12-21, abgestimmt mit Jonas im Projekt-Thread. Entwurfsbild: Projektdateien `celado/heute-anders/heute-anders.png` (Variante A).

## Worum es geht und warum

Laut Plan steht heute ein bestimmtes Training an (z. B. Ganzkörper). Jonas will spontan etwas anderes trainieren, z. B. Brust, Rücken, Beine und Arme. Die App soll dem Tag folgen, ohne dass er dafür den Plan umbauen muss. Das Ersatz-Training gilt **nur für heute**, der Plan bleibt unverändert.

Zwei Wege führen zum selben Ergebnis:
1. **Knopf auf der Fitness-Seite** „Heute was anderes trainieren“ → Muskelgruppen antippen + Zeit wählen → Vorschlag → übernehmen.
2. **Frag celado** in eigenen Worten („nur Brust, Rücken, Beine und Arme, so 45 Minuten“) → Vorschlag im Gespräch → übernehmen.

## Ziele

- Ersatz-Training für heute in unter 30 Sekunden, ohne den Plan anzufassen.
- Das ersetzte Plan-Training **fällt diese Woche einfach weg** (Jonas). Kein Verschieben, kein Nachholen-Angebot.
- Größe: Zeitwahl 30 / 45 / 60 / 75+ Minuten, **vorbelegt mit der üblichen Zeit** aus dem Baukasten (`S.profile.bk.min`, sonst 60). celado füllt die Zeit mit Übungen und Sätzen über die gewählten Muskelgruppen (Jonas: Variante C).
- Beide Wege liefern dasselbe Training (gleiche Auswahl-Logik), passend zu Lieblingsgeräten, Ort, Erfahrung und Beschwerden.
- Rückweg: „Doch das geplante Training machen“, solange heute noch kein Satz geloggt ist.
- Live-Training, Uhr, Verlauf, letzte Gewichte, Fortschritt laufen wie bei jedem Training.

## Nicht-Ziele

- Kein dauerhaftes Ändern des Plans, kein Verschieben des ersetzten Trainings.
- Keine Ersatz-Trainings für andere Tage als heute (Zukunft/Vergangenheit).
- Kein neuer Weg für Ruhetage (dort gibt es schon „Training auf heute holen“ / „Zusätzlich trainieren“).
- Web-App wird nicht erweitert (seit 2026-12-09 eingefroren).
- Kein Server-KI-Modell; nur Apple-KI auf dem Gerät wie bisher.

## Woran es scheitern würde (Anti-Ziele)

- Der Plan, die Woche-X-Zählung oder andere Tage verändern sich.
- Knopf und Frag celado liefern unterschiedliche Trainings für dieselbe Anfrage.
- Die KI erfindet Übungen, die es im Katalog nicht gibt, oder schreibt ohne Bestätigung ins Training.
- Abgeschnittene Texte, Umbrüche, alte Reste (siehe `celado-ui-regeln` im Projektgedächtnis).

## Ansätze (abgewogen, Wahl getroffen)

**Speichern**
- **Gewählt: als freies Training, das celado schon füllt.** `profile.ovr[heute] = FREE` löst den Tag schon heute vom Plan, das Plan-Training fällt damit für diese Woche automatisch weg. Live, Uhr, Verlauf funktionieren dafür bereits. Neu: Titel und Herkunft („statt Ganzkörper“) und die Übungen mit Sätzen/Wdh/Pause/Supersatz.
- Verworfen: eigene neue Tagesart „nur heute“. Müsste in jedem Leser von Plan-Tagen (Fitness, Plan, Home, Uhr, Trends, Widget) neu eingebaut werden, viel Fehlerpotenzial für dasselbe Ergebnis.

**Frag celado**
- **Gewählt: celado versteht nur die Worte** (Muskelgruppen + Minuten) und ruft denselben Baukasten auf wie der Knopf.
- Verworfen: Apple-KI wählt Übungen selbst. Flexibler, aber das kleine Modell liegt bei Übungsnamen und Satzzahlen öfter daneben, und beide Wege würden auseinanderlaufen.

**Auswahl-Bildschirm**: Kacheln (Variante A, Jonas). Körper-Figur (B) verworfen: kleine Tippziele.

## Wie es aussieht (aus dem Entwurf, Variante A)

1. **Fitness heute**: im Tageskopf (dayhero) unter der Übungsliste eine leise Zeile mit Symbol „Heute was anderes trainieren“. Nur sichtbar, wenn heute ein Plan-Training ansteht und noch kein Satz geloggt ist, und nur für den heutigen Tag.
2. **Blatt „Was willst du heute trainieren?“**: Untertitel „Nur für heute. Dein Plan bleibt, wie er ist.“ Kacheln (Mehrfachauswahl): Brust, Rücken, Schultern, Arme (Bizeps, Trizeps), Beine (Oberschenkel, Waden), Po, Bauch, Ganzer Körper. „Ganzer Körper“ schließt die anderen aus. Darunter „Wie viel Zeit hast du?“ als Segment 30/45/60/75+, vorbelegt, Hinweis „Vorbelegt mit deiner üblichen Zeit.“ Knopf „Training erstellen“ (aus, solange nichts gewählt ist).
3. **Vorschlag „Dein Training für heute“**: Zeile mit Gruppen und Minuten plus „Dein geplantes X-Training fällt diese Woche dafür weg.“ Liste mit Vorschaubild, Sätze × Wdh, „zuletzt N kg“, Gruppen-Etikett. „Übungen tauschen“ (bestehendes Tausch-Blatt) und „Für heute übernehmen“.
4. **Frag celado**: Antwort im Gespräch + Karte „Nur für heute“ mit Titel, Anzahl Übungen, Minuten, den ersten Übungen, „und N weitere“, Knopf „Für heute übernehmen“. Erst der Tipp schreibt.
5. **Fitness danach**: Tageskopf zeigt Titel „Brust, Rücken, Beine, Arme“, Etikett „Nur heute, statt Ganzkörper“, Link „Doch das geplante Training machen“ (nur solange kein Satz geloggt).

Texte Deutsch, Alltagssprache, keine Fachbegriffe, keine fremden App-Namen.

## Auswahl-Logik (für den Builder)

Ein Tag aus dem bestehenden Baukasten (`bkBuild`-Bausteine: `BK_SLOT`, `bkPick`, `bkItem`, `bkMinutes`, Zeitprobe), mit den Antworten aus `S.profile.bk` (Ziel, Erfahrung, Ort, Geräte; Standardwerte wie in `bkBuild`, wenn leer). Beschwerden wie beim Plan berücksichtigen.

Muskelgruppe → Plätze (Vorschlag, Builder darf feinjustieren):
- Brust: hpush, ipush
- Rücken: vpull, hpull
- Schultern: vpush, delt, rdelt
- Arme: bi, tri
- Beine: squat, lunge, quadx/hcurl, calf
- Po: glute, hinge, abd
- Bauch: core
- Ganzer Körper: ein Tag aus `BK_DAYS.full` (der, dessen Übungen diese Woche am wenigsten dran waren, sonst der erste)

Reihenfolge: zuerst je Gruppe der erste (große) Platz in Auswahl-Reihenfolge, dann reihum die weiteren Plätze, bis die Höchstzahl Übungen erreicht ist (wie `bkBuild`: 6 bzw. 7, +1 bei 75+). Dann dieselbe Zeitprobe wie im Baukasten (Supersätze für Ergänzungen, hinten kürzen, Sätze anpassen). Bei nur einer Gruppe und viel Zeit sind 2–3 Übungen pro Gruppe normal; Mindestens 3 Übungen. Übungen, die gestern trainiert wurden, möglichst meiden ist schön, aber kein Muss.

Ergebnis ist deterministisch für gleiche Eingaben (gleiche Anfrage = gleiches Training), damit Knopf und celado übereinstimmen.

## Speichern (meine Entscheidung, Builder klärt Details)

- `S.profile.ovr[heute] = FREE`, `S.profile.ovt`/Uhrzeit unverändert.
- Neues Feld am heutigen Session-Datensatz, z. B. `s.today = { title, from: '<geplanter Tagesschlüssel>', groups: [...], min, items: [bkItem…] }`. Freie Trainings tragen heute nur Übungs-IDs (`s.add` → `addItem` mit Katalog-Standardwerten); damit Sätze/Wdh/Pause/Supersatz aus dem Baukasten erhalten bleiben, liest `dayItems` für einen freien Tag mit `s.today` dessen Items. Übungen, die Jonas im Training noch hinzufügt, laufen weiter über `s.add`.
- Titel des Tages = `s.today.title` statt „Freies Training“ (Fitness, Home, Live-Aktivität, Uhr, Verlauf).
- „Doch das geplante Training machen“: `ovr[heute]` und `s.today` entfernen, Ansicht neu laden. Nur ohne geloggte Sätze.
- Beim Beenden ohne Sätze darf der freie Tag wie bisher aufgeräumt werden; Rückgängig muss `s.today` wiederherstellen.
- Bestehende Sonderfälle respektieren: verschobene Tage (`ovm`), entfernte Tage (`'R'`), Plan-Wechsel (`loggedDay`).

Schnittstelle für die native Seite, z. B. `window.GW_TODAY = { preview(groups, min), apply(groups, min, swaps?), undo(), state() }`.

## Frag celado

- Neues Werkzeug in `GlowrepAsk.swift` (z. B. `AskTodayTool`): Argumente `groups` (Aufzählung der 8 Gruppen) und `minutes` (optional). Ruft `GW_TODAY.preview` und gibt eine kurze Zusammenfassung zurück. Das Werkzeug schreibt nichts.
- Der Chat zeigt bei einem Vorschlag die Karte aus Punkt 4; erst „Für heute übernehmen“ ruft `GW_TODAY.apply`.
- Ohne Apple-KI (Gerät/Region): Wort-Erkennung wie im Plan-Gespräch (`GlowrepPlanChat.swift`), Gruppen- und Minuten-Wörter.
- Wenn heute kein Plan-Training ansteht oder schon Sätze geloggt sind: celado sagt das freundlich und baut nichts.

## Offen für den Builder

- Genaue Platzierung/Abstände im Tageskopf, Zustand während Live-Training.
- Wie die Uhr den neuen Titel bekommt (vorhandener Weg für Tagesnamen).
- Tests: Auswahl-Logik (Gruppen → Übungen, Zeitprobe, Determinismus) und Speichern/Rückgängig als JS-Tests im bestehenden Testaufbau, falls vorhanden; Swift baut Jonas selbst in Xcode.
