# Stand der App: Funktionen und Entscheidungen

Vor jeder Aufgabe lesen. Beschreibt, was heute gilt (Stand 2026-12-25), nicht den Weg dorthin. Zahlen in Klammern sind PRs.
Neue, geänderte oder entfernte Funktion: im selben PR hier anpassen. Einen früheren Entwurf nie wiederherstellen.

## Grundsätze

- Die App rechnet selbst. Apple-KI versteht oder formuliert nur und erfindet keine Zahlen (134, 170).
- Gestaltung: erst Entwürfe zur Wahl, dann umsetzen. Ruhig und Apple-artig.
- Skills in `.claude/skills`: `apple-look` prüft das Aussehen gegen Apples HIG. `apple-motion`, `gestures` und `improve-animations` prüfen Bewegung und Gesten, geschrieben fürs Web, Übersetzung nach SwiftUI in `.claude/skills/EMIL-KOWALSKI-SKILLS.md`. `write-swift` hilft beim Swift-Code. `cinetic-studio` macht Filme (App-Store-Vorschau, Neuigkeiten), nicht die Oberfläche; Regeln für celado in `.claude/skills/CINETIC-SKILL.md`.
- Farben: Light Mode Nebelblau `#4A6A8F` (123), Dark Mode Graphit und unverändert. Farbe zeigt die Tagesform, Orange nur Belastung (115). Glas nur bei Schwebendem.
- Tage heißen nach Trainingsart, nie A/B/C (`dayName()`, 126).
- Gewichtskurve: beim Abnehmen nach unten, beim Aufbau nach oben.
- **Home ist das Vorbild für jede Seite und jedes Blatt** (Jonas 2026-12-24, alle Entwürfe freigegeben 2026-12-25). Bausteine in `GlowrepPageKit.swift`, neue Seiten nur damit bauen: `PageSay` (schwarz = Tatsache, grau = was es heißt; auf Blättern ist der Satz die Frage), `TileGrid`/`ValueTile` (Zahl zuerst, Grafik unten), `PictureTile` (Wahl mit Rahmen), `RowCard`/`LineRow`, `NoteTile`, `SmallPrint`, `SpanPicker`, `SheetClose`; aus `GlowrepPlan.swift` dazu `LineCard`, `RowLine`, `OpenRow`, `SwitchRow`, `DayPills`. Seitentitel überall groß (`.largeTitle`, auch auf Schlaf, Erholung und Belastung, Jonas 2026-12-25). Ein Hauptknopf (`NowPrimaryStyle`), darunter höchstens ein Textlink (`PlainLinkStyle`). Einstellungen: nur Titel und graue Strichsymbole. Dafür gibt es `SettingsPage`, `PageRow`, `PickRow` (Menü), `NumberRow`, `TimeRow` und `KeyboardDone`. Farbe nur für den heutigen Wert, Vergleich immer mit dem eigenen Normalbereich (`OwnRange`).
- Übungsfigur in der iPhone-App: Schieferblau auf hellem Grund, im dunklen Modus kühles Grau, aktive Muskeln orange (`LOOKS` in index.html, gilt für Vorschaubilder, `GW.poster` und die Live-Figur). Die Web-Seite behält ihre Farben.
- Dunkle Ansicht (Jonas 2026-12-28): Grund `#0E0F11` statt reinem Schwarz (`Glow.uiBg`, auch hinter der Web-App), Blätter eine Stufe heller. Karten nehmen `HomeTile.face` als Hintergrund: dunkelgrau mit 1 pt heller Oberkante (6 % Weiß). Haben die Zeilen einen eigenen deckenden Grund, kommt `HomeTile.rimLine` darüber. Gezogene Zeilen nehmen `HomeTile.lift`. Zeilen in System-Listen nehmen `ListFace(first:)`. Nur der Hauptknopf ist hell. Zweitknöpfe und runde Schließen-Knöpfe nehmen `HomeTile.button` mit Schrift in `Glow.ink` (das alte, im Dunkeln fast weiße `Glow.soft` gibt es nicht mehr).
- „Bewegung reduzieren“, VoiceOver und große Schrift immer mitbauen (114, 117).
- **Bewegung** (Jonas 2026-12-27): vier gemeinsame Bewegungen in `GlowMotion` (GlowrepTheme.swift): `press`, `swap`, `card`, `party`, „Bewegung reduzieren“ ist eingerechnet. Knöpfe geben überall gleich nach (`GlowPress`). Abläufe mit Schritten nehmen `.glowStep(step)`: Weiter von rechts, Zurück von links. Eigene Zeiten haben nur Diagramme, die sich aufbauen, Home beim Öffnen und der schwebende Fächer. Dazu `zoom` für Diagramme, die den Zeitraum wechseln.
- **Neue Bewegungen** (Jonas 2026-12-30, Teile in `GlowrepMoments.swift`):
  - `GlowMoment.show` legt einen Moment in ein eigenes Fenster über alles, auch über Blätter. Countdown 3, 2, 1 (`CountIn`) beim echten Trainingsstart (`GW.post('overview', { count })`), Jubel (`PartyPage`) bis 15 Sekunden nach dem Abschließen (`GW.post('party')`), solange wartet der Fächer (`engine.party`). Ein Tipp überspringt, mit VoiceOver kommt beides nicht. Test: `node tests/live-ansicht.test.js`.
  - Seitenfarbe (`PageTint`): Schlaf, Erholung und Belastung tragen oben ihre Farbe, die Erholung die des Tageswerts, ohne Wert keine. Grauer Text darauf nimmt `PageTint.text`. Andere Seiten bleiben neutral.
  - Punkte auf dem Normalbereich (`OwnRange`) gleiten aus der Mitte an ihren Platz, sobald sie zu sehen sind.
  - Diagramme zeichnen immer den ganzen Verlauf, der Zeitraum ist nur der Ausschnitt (`zoomPlot()`, `GlowMotion.zoom`). Unter dem Finger endet die Kurve (`CurveEnd`).
  - „Dein Tag“: Der Haken zeichnet sich (`DrawnCheck`). Ist alles erledigt, läuft der Strich bis zum Mond.
  - „Wie hast du geschlafen?“: Das Wasser (`SleepWater`) steigt mit jeder besseren Antwort und schwappt nach. Jonas wollte dort keinen Mond und keine Wolken.
  - „Alltag anders?“: Das Bild der Kachel fliegt in den Kopf und zurück. „Satz erkannt“ schrumpft ab iOS 26 zum Glas-Tropfen (`GlassGroup`, `glassDrop`).
- **Schriftfarben** (Jonas 2026-12-27): Erklärtexte `Glow.sub` (Blaugrau `#5E6672` im Hellen, im Dunkeln Apples Grau), nie `.secondary`. Tagesfarbe als Schrift, Symbol und gewählter Tab: `dayText`, Flächen und Ringe: `day`. Auf Grün, Bernstein und Koralle steht dunkle Schrift (`onColor`), Weiß hätte dort höchstens 3,2 zu 1. Grün und Orange des Systems nie als Schrift. Die Farbtöne selbst bleiben ungleich hell, Jonas wollte sie 2026-12-28 behalten.
- **Status ohne Ampelfarben:** Satz-Art (AW, D, V) sagt das Kürzel, `Glow.ink` heißt erledigt, sonst `Glow.sub`. Eine abgelaufene Pause wird nicht rot. Rot nur für Löschen, Beenden und Fehler.
- **Rundungen** (Jonas 2026-12-27): `HomeTile.radius` 26, `inner` 20, `small` 12, `mini` 8. Liegt eine Fläche in einer Karte, ist ihre Rundung die äußere minus Abstand: `HomeTile.nest(abstand)`. Knöpfe sind Kapseln. Keine Schrift in der App unter 11 pt.
- **Linien** (Jonas 2026-12-28): Rahmen und Trennlinien nur in `Glow.line` (12 % Schwarz, im Dunkeln Weiß), Trennlinie als `RowLine()`. `Divider()` nur noch in Menüs.
- **Symbole** (Jonas 2026-12-28): neben halbfetter Schrift auch halbfett. Wechselt ein Symbol seinen Zustand, dann mit `IconSwap(zustand) { … }` (iPhone und Uhr).
- Seitlich wischbare Reihen bekommen `EdgeFade()`: ein Zehntel der Breite, nur wo es weitergeht.
- **Blätter** (Jonas 2026-12-27): X oben links schließt (`SheetClose`), „Fertig“ steht dort nur, wo es etwas bestätigt. Von „Passt heute nicht?“ und der Tagesform geht es im selben Blatt weiter (`PageStack(pushed:)`, `navigationDestination`), kein zweites Blatt darüber.
- Hinweise (`ToastView`) kommen und gehen am Rand, an dem sie stehen, und lassen sich dorthin wegwischen. VoiceOver liest sie vor, dann bleiben sie 9 Sekunden.

## Navigation

- Tabs Home, Fitness, Trends, Plan in der System-Leiste (198). „Frag celado“ als runder Knopf daneben, ab iOS 27 per Tab-Rolle `.prominent` (211). Er öffnet nur das Blatt, `AskTabGuard` lehnt den Tab-Wechsel ab.
- Seitenkopf entsteht beim Scrollen aus dem Inhalt (`MorphLayer`, 187, 215). Entwurf „Ein Kopf“ (Jonas 2026-12-25): eine Fläche in der Seitenfarbe mit weichem Rand, kein Glas und kein Strich. Fitness, Trends und Plan zeigen Name und Lage in einer Zeile, auf Fitness stehen die Tage direkt darunter und verwandeln sich einzeln (`WeekView(p:)`: gefüllter Kreis = erledigt, Ring = geplant).
- iPhone Duo: volle Breite, ab 800 pt Liste links und Detail rechts (200, 202). Siehe `ios/IPHONE-DUO.md`.

## Home

- Schlaf ohne Uhr: Home fragt nur Uhr-Träger (3 gemessene Nächte in 30), die Schlaf-Detailseite bietet „Nacht nachtragen“ allen (`CoachManual.missing(anyone:)`).
- Aufbau (Jonas 2026-12-24): Datum mit Woche oder Ausnahme, ein Coach-Satz, darunter Kacheln (`GlowrepHomeTiles.swift`): Heute + Tagesform, Schlaf + Erholung + Belastung, Woche + Ziel, dann Zeilen für Supplemente, weitere Einheiten und Schlaf. Ein Moment, ein Knopf; Fragen stehen direkt unter dem Satz, „Training starten“ unter „Heute“.
- Heute-Kachel: Krafttraining zeigt die passende Station (`HomeGear/geraet_<Name>`: Bank, Latzug, Beinpresse, Rack …), Ruhetag eine Skulptur des Bereichs, der sich erholt. Training überwiegend ohne Gewichte zeigt auch die Skulptur (`HomeTraining.gear`), beim ganzen Körper den Liegestütz. Keine farbigen Muskeln. Sport zeigt ein Objekt je Sportart (`HomeSport/sport_<key>`): Schieferblau im hellen Modus, kühles Weiß im dunklen, wie Stationen und Skulpturen. Neue Sportart = neues Bildpaar, sonst Laufschuhe.
- Das Bild der Heute-Kachel zeigt dauernd die passende Bewegung, nicht einfach eine Drehung: Fahrrad mit drehenden Rädern und Kurbel, Bank mit Langhantel auf und ab, Yogamatte rollt sich aus. Bälle springen, Boxhandschuhe schlagen abwechselnd, das Rudergerät zieht. Ganzkörper drückt die Langhantel, „ohne Geräte“ macht Liegestütze, im Urlaub wiegen sich Palme und Welle oder die Tannen, abends wiegt sich der Mond. Nur die Skulpturen drehen sich. Jedes Bild der Kachel hat ein Video (`HomeSpin`, Videos `HomeDreh/<Bildname>_l.mp4` und `_d.mp4`, 480x432, ohne Ton). Neues Video nur in den Ordner legen, er ist als Ganzes im Projekt. Der Grund im Video ist genau `HomeTile.tray`: Ändert sich diese Farbe, müssen die Videos neu gerechnet werden. Ohne Video und bei „Bewegung reduzieren“ steht das Bild still, im Stromsparmodus läuft es weiter (Jonas 2026-12-24).
- Skulpturen: `HomeBody/skulptur_<m|w>_<Bereich>`. Welche passt, rechnet `HomeSculpture.pick` aus den Sätzen je Muskelgruppe. Frauenfigur ohne eigenen Bauch und einzelnes Bein, `image(_:)` nimmt dafür Oberkörper und beide Beine.
- Bewegung läuft beim Öffnen einmal (`HomeEnter`), danach ist Home ruhig; „Bewegung reduzieren“ zeigt sofort das Ende.
- Blätter und Zeilen von Home stehen in `GlowrepHomeSheets.swift`: „Warum?“, „Was passt heute nicht?“, Supplemente, Befinden, Wochenrückblick. „Was passt heute nicht?“ ändert nur heute: weniger Zeit, andere Muskeln, Sport, Schmerzen, platt, verschieben, ausruhen (`GW_PLAN.skip`), länger weg.
- Befinden (`FeelSheet`): vier Stufen und Muskelkater. Home zeigt die Frage nur bei auffälligen Werten (`FeelRow`), der bleibende Weg ist die Zeile unter „Warum?“. Muskelkater (`SoreStore`) bleibt auf dem Gerät und geht über `GW_ENDUR.sore` nur in den Speicher von index.html: Der Muskel gilt sofort als müde, das klingt in 48 Stunden ab.
- **Dein Tag** (Jonas 2026-12-26, Entwurf B): eine Achse unter der Heute-Kachel mit allem von heute, auch dem, was groß in der Kachel steht: geplanter und ungeplanter Sport ab 10 Minuten, Training, Reha, Supplemente, „Jetzt“ und „Ins Bett“ als Ende. Einziger Ort dafür auf Home (`DayStop.list`, `DayAxis` in `GlowrepFlow.swift`, Daten `GW_FLOW.day()`, Zuordnung `FlowMatch`, Reihenfolge `DayOrder`). Offenes hakt man am Kreis rechts ab, zurücknehmen geht nach einem Tipp auf die Zeile. Verpasste Supplemente zeigen „Seit 2 Stunden offen“. Test: `bash tests/swift/heute.sh` (Mac).
- **Tag geschafft** (Jonas 2026-12-25, Entwurf A): Ist alles Geplante erledigt (`GW_FLOW.closed()`), sagt Home „Für heute ist alles geschafft.“ und zeigt in der Heute-Kachel den Ausblick auf morgen (`GW_FLOW.next()`, `NextDay`), vor einem freien Tag „Morgen frei“. Ab dem Abendmoment steht dort der Mond mit „Ins Bett“ (`HomeSport/nacht`). Sind noch Supplemente offen, sagt der Satz „Dein Sport ist für heute geschafft.“ Kein Knopf „Training ansehen“ mehr. Tests: `node tests/reihenfolge.test.js`.
- Nach dem Training („Geschafft“) bleibt Home ganz stehen, ein Rekord bekommt eine eigene Kachel. Drei Sekunden gesehen gilt als gelesen, danach kommt der ruhige Satz.
- Moment und Werte-Pillen (`HomeHeadRow`) erscheinen nur noch als Kopf beim Scrollen, rechts daneben das Profil (Jonas 2026-12-25), immer in einer Zeile. Wird es eng, kürzt sich der Text („Urlaub, 6 Tage“, „Urlaub“), nie Werte oder Profil.
- Tagesform als Wort mit Skala (190), Schlaf ohne Uhr per drei Fragen (199), „Bist du im Studio?“ und Deine Orte (197, 210; Orte bleiben auf dem Gerät).
- **Diese Woche** zählt nur Tage ab dem Planstart, gleiche Regel wie `weekNeed` (`planFrom`). Die Ziel-Kachel zeigt die letzte Messung, der 7-Tage-Schnitt steht unter „Warum?“. Dort gibt es bei schwacher Tagesform „Heute leichter trainieren“.

## Fitness und Live-Training

- Übung tauschen mit schon erledigten Sätzen: Die alte Übung bleibt mit diesen Sätzen, die neue folgt direkt dahinter mit dem Rest (`swapKeepDone`, Test `node tests/tauschen.test.js`).
- Ohne Verlauf schlägt der Satz die untere Wiederholungszahl aus dem Plan vor und ein vorsichtiges Startgewicht aus Körpergewicht, Muskelgruppe, Gerät und Erfahrung (`startKg`, Jonas 2026-12-24; Kurzhantel = pro Hand).
- Tauschen (`SwapBoard`, `GW_SWAP`): vier ähnlichste Übungen mit „gleiche“, „fast gleiche“ oder „ähnliche Muskeln“ (`musLike`), schwere Übungen mit dem eigenen Gewicht für Neue nicht zuerst. Das Gewicht geht vom bisherigen aus (`swapKg`), daneben steht „geschätzt“, bis man es selbst einträgt. Nur heute oder ab jetzt immer. Die ganze Suchliste liegt hinter „Alle Übungen durchsuchen“ (`GW_SWAP.all`). Tests: `node tests/entwurf-details.test.js`.
- Gewicht fürs nächste Mal von Hand (`S.profile.kgNext`, `nextKg`): gilt einmal, danach zählt wieder der Verlauf. „Weniger Zeit“ kürzt auf 20 oder 30 Minuten (`setDayAdj(3, min)`), Aufwärmen eingerechnet, davon bleibt nur der erste Teil.
- **Volumen** (2026-12-28): Übungen mit „kg je Hand“ zählen beide Hanteln (`volKg`, `twoDB`), auch in alten Trainings.
- **Nur 10 Minuten** (Jonas 2026-12-25, `GlowrepMini.swift`, rechnet `GW_MINI` in index.html, Stufe 4 in `dayAdj`): zwei Übungen des Tages im Wechsel, je zwei Sätze, der leichte erste Satz zählt als einer davon (nur hier, sonst kommen Aufwärmsätze dazu; Zähler, Wechsel und Pause rechnen mit `roundSets`, Bestwerte mit `doneSets`), ohne Reha. Bei Knie-Beschwerden keine Kniebeugen. Home schlägt es bei schwacher Tagesform vor, der bleibende Weg ist „Passt heute nicht?“ > „Weniger Zeit“. `s.mini` merkt sich jede Änderung, `GW_MINI.off()` nimmt alles zurück (auch wenn die Vorschau ohne „Starten“ geschlossen wird). Der Tag bleibt Plan-Tag und zählt voll. Danach 20 Minuten lang „Noch eine Übung“ (`GW_MINI.more`). Bei Krankheit und Pause kein Vorschlag. Tests: `node tests/zehn-minuten.test.js`.
- Beim ersten Mal übernehmen offene Sätze auch die Wiederholungen des letzten erledigten Satzes (`carryReps`). Tauschen mitten in der Übung behält Wiederholungsbereich, RIR und Pause (`s.addAs`).
- „Training starten“ auf Home startet das Training sofort und öffnet den Trainings-Dialog. „Training ansehen“ und die Kachel „Heute“ öffnen nur Fitness.
- Tagschlaf (`CoachNight.byDay`, Einschlafen 5–15 Uhr): Home nennt dann keine feste Schlafenszeit, der Rat passt zur Schicht, der Schlafplan verweist auf „Zeiten anpassen“.
- Schlaf-Tipps am Abend (`SleepTips`): Coach-Satz, Mitteilung und „Warum?“ nennen dieselbe Zahl, 16 bis 18 °C. Grundlage: Umweltbundesamt (nicht unter 16 °C, Schimmel), Sleep Foundation (etwa 18 °C, bis 20 °C), PMC10529213 (50 ältere Menschen, bester Schlaf bei 20 bis 25 °C, starke Unterschiede je Person, deshalb „auch 20 °C in Ordnung“), Licht PMC8929548, Bildschirm fpsyt.2025.1548273 (nur Zusammenhang, keine Ursache), warme Dusche PubMed 31102877.
- „Gut zu wissen“ (Jonas 2026-12-24): 46 geprüfte Fakten mit Quelle in `GlowrepFactData.swift` (nur Foundation), Ansicht in `GlowrepFacts.swift`. Auf Home eine Zeile am Tag, der Coach-Satz bleibt kurz. Dazu passende Fakten auf Schlaf, Erholung, Belastung, Training und Ziel & Gewicht. In der Satzpause ein Satz: ab 60 Sekunden, je Übung einmal am Tag, erst ab 840 pt Höhe und nicht bei großer Schrift, weil die Leiste sonst Werte verdeckt.
  - Regeln: Jede Zahl steht so in der Quelle, Zusammenhänge heißen auch so. Apple KI schreibt nie Fakten, sie formuliert nur „Für dich heute“ um (`CeladoAI.rephrase`, gleiche Zahlen). Ein Fakt kommt frühestens nach 28 Tagen wieder, „Interessiert mich nicht“ blendet ihn aus und macht sein Thema seltener. Alles nur auf dem Gerät. Fakten zu einzelnen Übungen (`words`) stehen nicht auf Home. Test: `node tests/fakten.test.js`.
- Trends-Unterseiten: Der Titel oben erscheint erst beim Scrollen (`trendPage`).
- Plan für zuhause (`S.profile.bk.place`): keine Studio-Frage auf Home, beim Tauschen stehen Übungen mit fehlenden Geräten unter „Braucht andere Geräte“.
- „Training abschließen“ fragt nach, solange Übungen offen sind. Nach Ablauf steht neben dem Minus „Pause vorbei“. Antippen des letzten Satzes öffnet alle Sätze zum Ändern.
- „Restliches Aufwärmen überspringen“ zählt offene Aufwärmübungen als nicht gemacht (Jonas 2026-12-24).
- Fitness-Kopf (`FitHead`, Daten aus `GW_FIT` in index.html): Satz zum Tag, dann Trainingsbild und Sätze, gemacht mit Volumen und Vergleich, am Ruhetag das nächste Training. Test: `node tests/fitness-kopf.test.js`.
- **Seite nach dem Training** (Jonas 2026-12-26, schwebender Fächer, `SummaryPage` in `GlowrepSummary.swift`, Daten aus `woPage()` in index.html): Satz, dann `SummaryFan`: bewegtes Gewicht und Vergleich auf Glas, darum bis zu fünf Übungen, Bestleistung und Puls (bei wenigen Übungen dazu Kalorien und Gewicht je Satz). Darunter „Wie schwer war es?“, Dauer/Sätze/Puls, Bestleistungen, Übungen als Bildkarten zum Wischen mit den Wiederholungen je Satz, Muskelfigur neben Belastung, Gewicht oder Kalorien, „Fürs nächste Mal“ und die Woche als Punkte. Ab `.xxxLarge` statt des Fächers das große Trainingsbild. Eine Kachel ohne Wert fehlt ganz. Kalorien je Stunde kommen direkt aus Apple Health (`energyByHour`) und werden nirgends gespeichert. Ältere Trainings zeigen dieselbe Seite ohne Belastung, Erholung und Wochenpunkte. Test: `node tests/trainingsabschluss.test.js`.
- Eine einzige Trainingssicht, Schritt für Schritt (181, 201). Die Pause ist eine eigene große Ansicht mit Ring zum Drehen (`restView`, `RestDial`) und nennt den nächsten Satz, die schwebende Leiste gibt es nicht mehr. „Satz fertig“ steht im Fluss und schwebt erst ab großer Schrift (`.xxLarge`).
- Blätter aus index.html bekommen ihren Satz über `SheetSay`: Titel schwarz, kurzer Text direkt danach grau. Anstrengung nach dem Training sind vier Worte (3, 6, 8, 10), Schmerz wählt man am Körper (`PainBody`), Muskeln in Blautönen (`MuscleBodyMap`). Erledigt heißt Haken in `Glow.ink`, kein Grün.
- Übungen als Stapel: Ist eine Übung vorbei, fliegt ihre Karte weg, zwischen zwei Sätzen blendet sie nur um (Jonas 2026-12-27). Das Gewicht schiebt man auf einem Lineal, Wiederholungen gehen mit Plus und Minus, beides und „Satz fertig“ zeigen das Ergebnis ohne Wartezeit; in der Pause tritt die Figur zurück; eigener Ziffernblock für den aktuellen Satz (235, 250). Im Live-Training zeigt die Figur sonst nichts, Muskelbilder, Hinweise und Zeitlupe stehen im Vollbild.
- **Gesten** (Jonas 2026-12-29, `GlowrepGestures.swift`; „Halten zum Abschließen“ wollte er nicht):
  - `WeightRuler`: Gewicht ziehen oder werfen, rastet im Gewichtsschritt ein (`inc`), Marken „zuletzt“ und „Bestwert“ (`top` aus `GW.before`). Speichert erst beim Loslassen (`GW.val`). Sehr große Schrift und Übungen ohne Gewicht behalten `StepTile`. Wischen zum Löschen gibt es deshalb nur noch auf den anderen Werten.
  - `RestDial`: am Ring drehen stellt die Restzeit in 5-Sekunden-Schritten (`GW.restTo`), danach steht darunter „Für diese Übung merken“. Eine Umdrehung sind 3, 5 oder 10 Minuten, je nach Pause.
  - `WeightOutlook` auf „Ziel & Gewicht“: Finger zeigt gemessene Tage und den Ausblick, die Fahne spielt ein Zieldatum durch und speichert nichts.
  - `SleepDial` im Schlafblatt: Sonne = Aufstehen (die Nacht wandert mit), Mond = Schlafbedarf.
  - Drehen läuft über `RingTurn`: Nur das Band am Rand nimmt den Finger, in der Mitte scrollt die Seite.
- Satz löschen bietet „Rückgängig“ und setzt genau diesen Satz wieder ein, später Eingetragenes bleibt (`GW.del`). Test: `node tests/live-ansicht.test.js`.
- Übungsseite vor dem Start: Satz antippen öffnet die Eingabe, noch einmal antippen oder der Pfeil in der Karte klappt sie ein (`ExerciseLog.close`).
- Sätze mit − / +, löschen per Wischen, Supersatz per Menü (207, 208). Nur der erste Satz kann Aufwärmsatz sein (126).
- Freies Training startet leer (182, 183). Übungen vor dem Start tauschen und entfernen (195).
- „Heute was anderes trainieren“: gilt nur heute, der Plan bleibt unverändert (218, 219).
- Sehr große Schrift und Vorlesen: Auswahl über `SegmentStyle` statt `.segmented`, Menüs über `menuName`, „Abbrechen“ in Rückfragen über `DialogCancel`. `LineRow` stellt Werte dann unter den Text.
- Live-Aktivität ohne Fortschrittsbalken, nur Uhrzeit und Zeichen (`RestMark`).
- Bestwert-Karte mit Konfetti (179), Live-Aktivität im Sperrbildschirm (83).
- **Eigene Übung**: fragt Muskel und Gerät (`newExHTML`), erbt nichts mehr von einer anderen Übung und zeigt eine ruhig stehende Figur. Tests: `node tests/eigene-uebung.test.js`.
- **Zweites Training am Tag**: Unter dem fertigen Training steht „Freies Training starten“, das erste bleibt gespeichert.
- Art einer Übung wechseln gilt für heute; bei Plan-Übungen bietet der Hinweis danach „Immer so“ an. Erledigte Sätze bleiben bei der alten Art, beim Zurückwechseln kommen sie wieder zusammen (2026-12-25).
- Alle 281 Übungen haben eine geprüfte 3D-Bewegung. Gleich aussehen dürfen nur Rad-Ergometer/Fahrrad und die beiden Kabelrudern-Einträge. Maschinenarme zeichnet das Bauteil `lever`, Knieauflage `kneePad`, Treppe `steps` (2026-12-25).

- „Mit celado anpassen“ führt „Mittwoch auf Dienstag legen“ sofort aus (`GW_PLAN.wishDo`, jede Woche oder „nur diese Woche“) und bietet „Rückgängig“. Nur eindeutige Sätze mit genau zwei Wochentagen, alles andere geht in das Gespräch zum neuen Plan.
- Uhrzeiten zeigt der Plan nur, wenn man sie selbst gewählt hat (`ownTime`). Kalender und Erinnerungen rechnen ohne Wahl weiter mit `calTimes()`. Dauer vorher ist überall auf 5 Minuten gerundet (`min5`).
- Erholung ohne HRV: Nach 7 Nächten mit Ruhepuls und Schlaf gibt es einen vorläufigen Wert (`noHRV` in `GlowrepCoach.recovery`), weil manche Bänder keine HRV weitergeben.
- Studio und Standort fragt Home erst nach dem ersten Training. Nach dem Abmelden auf dem iPhone kommt zuerst das Anmelden, nicht „Loslegen“.

## Sportarten

- Eine neu gewählte Sportart bleibt an ihrem Platz und öffnet gleich ihre Tage. Feste Tage können eine Uhrzeit haben (`GW_SPORTS.time`), Ski beginnt mit Dezember bis März. Abhaken geht erst am Tag selbst.
- Frag celado beantwortet Fragen zu Uhren, anderen Apps und zum Einplanen von Sport fest (`askHelp`) und verlinkt die Seite.

- „Deine Sportarten“ in den Einstellungen und bei der ersten Einrichtung („Was machst du außer Fitnessstudio?“): übliche Tage, Dauer, Saison, einplanen, für müde Muskeln zählen. Nicht gewählte Sportarten bekommen keinen Platz auf Home und im Plan, aufgezeichnete Einheiten bleiben sichtbar.
- Die Sportart heißt überall „Ski fahren“, nicht „Ski“ (Jonas 2026-12-27). Der Name steht nur in `SPORTS` (index.html) und `GlowrepCoach.workoutName`, ein Tag heißt „Skitag“, Sätze sagen „fährst du Ski“.
- Seite einer Einheit (`SportDetailPage`): Mit Route steht oben die Karte, bei Ski und Snowboard das Höhenprofil ohne Ski-Bild (Jonas 2026-12-26). Das Bild der Sportart erscheint nur bei anderen Einheiten ohne Route.
- Muskel-Erholung und Trainingsvorschläge zählen Einheiten aus Apple Health und von Hand abgehakten Sport der letzten 4 Tage (`endHand()`, Dauer und Intensität aus dem Eintrag). Steht dieselbe Sportart am selben Tag in Apple Health, zählt nur die Aufzeichnung. Alle Sportarten außer Yoga, Tischtennis und „Andere“ haben Muskeln (`END_MUS`). `actDone` merkt den Zeitpunkt des Hakens (alte Haken: 1). Der Erholungswert in Prozent kommt weiter nur aus Schlaf und Puls.
- Fitness zeigt jede Sportart eines Tages nur einmal: Aufgezeichnet steht sie unter „Gemacht“, der abgehakte Plan-Eintrag dazu fällt unter „Weitere Sportarten“ weg (`SportStore.recorded`). Offene und von Hand abgehakte Einträge bleiben dort als eine Zeile mit Kreis links.
- Taucht eine neue Sportart in Apple Health auf, fragt Home einmal. Nachtragen geht immer unter „Deine Sportarten“.
- „Deine Apps und Uhren“ zeigt, welche Quellen in den letzten 30 Tagen wirklich Daten nach Apple Health geschrieben haben. App-Namen anderer Anbieter stehen nur dort.
- Offen: Der abonnierte Kalender (Supabase-Funktion) beachtet Saison und „nicht einplanen“ noch nicht.

## Trends

- Kraft wird erst ab 7 Tagen seit dem ersten Training verglichen. Wer kürzer dabei ist als der Zeitraum, liest „als am Anfang“. Tage vor dem Planstart (`planFrom()`) sind nirgends „verpasst“, auch nicht auf Fitness (`GW_FIT.before`).
- „Ziel & Gewicht“: Start ist überall `S.profile.bwStart` (Plan, Home, Trends). „pro Woche“ erst ab 3 Messungen über 10 Tage. Knopf „Gewicht eintragen“ direkt auf der Seite. Kraftziele zeigen die Werte aus `goalVals()`, genau wie `goalFrac()` rechnet.
- Aufbau: ein Satz, Kachel Gewicht, dann je zwei Kacheln (Kraft, Trainings, Muskeln, bewegtes Gewicht, Fitnessalter, Sport, Schlaf), „Aufgefallen“, darunter Zeilen zu den Unterseiten. Der Zeitraum gilt für die ganze Seite. Wischkarten, Scheibenstapel und Bestwerte-Liste gibt es nicht mehr.
- Fitnessalter (Jonas 2026-12-26): echtes Alter plus Jahre aus drei Bereichen (Fitness, Bewegung, Schlaf), aus Hazard Ratios großer Studien. Neue Werte nur mit Quelle, siehe `docs/wissen/fitnessalter.md`. Trends rechnet es bei jedem Öffnen neu, der Verlauf hält einen Wert je Woche.
- Muskel-Erholung: Skulpturen je Bereich, müde Muskeln schieferblau, bereite hell (`MuscleArea`, `MuscleTint`; Jonas 2026-12-25). Kein Grün, Gelb, Rot.
- Körperwerte (Körperfett, Muskeln, Bauch, Oberarm) von Hand: `BodyStore` in `GlowrepBody.swift`, nur auf dem Gerät.
- Alter, Größe (`BodyFacts`), BMI und Vergleichsfotos (`BodyPhotos`, Ordner BodyPhotos in Application Support) liegen nur auf dem iPhone. Alter und Größe nie in `S.profile` schreiben. Apple Health geht vor, `healthAge()` ist nur Health, `age()` nimmt sonst den eigenen Wert.
- Wochenrückblick (`WeekReviewSheet`) steht sonntags, montags und sobald die Woche geschafft ist auf Home (`HomeWeek.showReview`) und immer in Trends (`hasReview`). Ansehen blendet ihn nicht aus. Oben der schwebende Fächer (`WeekFan`, Jonas 2026-12-26): die sieben Tage auf Glas (dunkel Training, orange Sport), darum bewegtes Gewicht, Schlafdauer, bis zu zwei Sportarten, Rekord, Gewicht, Fitnessalter der Woche und mittlere Zeit ins Bett (ab 3 Nächten). Darunter die ausführlichen Kacheln. Das Soll der Woche ist `weekNeed` wie auf Home (`HomeWeek.goal`), nicht `perWeek`. „Nächste Woche ansehen“ öffnet den Plan bei der richtigen Woche (`PlanFocus.openWeek`). Teilen gibt nur Trainings weiter, kein Gewicht und keinen Schlaf.
- Hantelscheiben (`GlowrepPlates.swift`): was je Seite auf die Stange kommt, bei Langhantel (20 kg) und SZ-Stange (10 kg, `barOf`). Einstieg auf der Seite der Übung und im Live-Training unter „Mehr“.
- Welche Scheiben das Studio hat, steht in `PlateStore` (nur Gerät); gerechnet wird nur damit.
- **Gewicht pro Woche** rechnen Plan und Trends gemeinsam über `WeightPace` (Trend der letzten 6 Wochen, ab 3 Messungen über 10 Tage).

## Plan

- Training in der Woche ziehen: nach 0,45 s Halten hebt es sich ab und landet direkt auf dem neuen Tag. Nur ohne Ziel oder bei „Abbrechen“ geht es zurück (`PlanWeekBoard`).
- Plan-Baukasten mit 7 Fragen oder im Gespräch (203). Bis 4 Tage Ganzkörper, Fachbegriffe nur aufklappbar (212).
- Trainingsdauer 20, 30, 45, 60 oder 75+ Minuten, auch bei „Heute was anderes“. 20 Minuten baut `bkShort()`: 3 bis 4 Übungen, kurze Pausen, 4 Minuten Aufwärmen ohne Mobilisation.
- Aufbau (`GlowrepPlan.swift`, Jonas 2026-12-25): Satz mit Ziel und Woche, Ziel-Kachel mit Kurve, Woche, „Alltag anders?“, Trainings als Bildkacheln, Zeilen für alles Weitere. Verschieben, Vorlage, Ziel und Training bearbeiten sind Blätter im selben Stil. „Diese Woche ausfallen lassen“ (`GW_PLAN.skip(dt)`) betrifft nur den einen Tag und hat „Rückgängig“.
- Bild je Training aus dem Namen (`TrainingPicture`, Jonas 2026-12-25): „Ganzkörper“ ist eine Skulptur mit Langhantel über dem Kopf (`HomeBody/ganzkoerper_<m|w>`), „ohne Geräte“ ein Liegestütz (`ohnegeraete_<m|w>`), alles andere die Station. Keine Beinpresse und kein Rack für Ganzkörper im Plan. Die Heute-Kachel zeigt an Ganzkörper-Tagen mit Gewichten weiter das bewegte Rack.
- Urlaub hat ein Bild je Jahreszeit (`PhaseKind.image`): November bis März oder mit Ski eine Schneelandschaft (`urlaub_winter`), sonst Palme und Meer (`urlaub_sommer`).
- Woche ist die Hauptsache (129); Training direkt bearbeiten und verschieben (169). Erledigte Tage zeigen das echte Training (213).
- Verschieben empfiehlt nur Tage ohne Training und ohne Sport und meidet den Tag vor einem Sporttag. Sport neben einem Training steht in der Woche als „Dazu …“.
- Import aus Foto, Datei oder Text (87); Text darf Komma-Listen enthalten („Montag: Kniebeuge 3x8, Bankdrücken 3x10“), Test `node tests/import.test.js`.
- Form-Check (Jonas 2026-12-27, ersetzt Bewegungscheck und eingetippte Tests), Einstieg auf Plan, im Live-Training unter „Tauschen, Sätze, Anleitung“ und auf der Übungsseite:
  - Satz prüfen: Frontkamera, Seitenansicht, Video ohne Ton, Wertung je Wiederholung. Geht nur für `FormKind.catalog` (Kniebeuge mit Kurzhantel oder Kettlebell, rumänisches Kreuzheben, Liegestütz). Langhantel auf den Schultern und Schulterdrücken fehlen bewusst: Im Probevideo sah Apples Erkennung dort zu wenig oder zählte falsch. Standort: Seite, Langhantel vor den Beinen schräg (`FormKind.view`). Rechnen in `GlowrepFormMath.swift` (nur Foundation, Test: `bash tests/swift/form.sh`), Kamera, Stimme und Ablauf in `GlowrepFormCamera.swift`, Seiten in `GlowrepForm.swift`.
  - Live zählt `FormCounter` mit geglätteten Bildern. Danach holt `FormCamera.fill` ausgelassene Bilder aus dem Video nach und `FormCounter.all` wertet alles neu, dieses Ergebnis gilt.
  - Es geht los, wenn man 0,8 Sekunden ganz, seitlich und ruhig im Bild steht (`FormGate`). Verdeckt ein Gestell die Füße, hilft „In acht Sekunden starten“.
  - Sätze und behaltene Videos liegen in Application Support/FormCheck (`FormStore`), nie in `S.profile`. Nicht behaltene Videos werden beim Schließen gelöscht, Reste beim nächsten Start.
  - Vier Tests (`GlowrepFormTests.swift`): Liegestütze, Kniebeuge, Einbeinstand, Unterarmstütz, ohne Video. Werte weiter in `S.profile.fc` (`c:1` = mit Kamera, `l`/`r` = Standbein).
  - Fersen, Zehen und runden Rücken kann die Kamera nicht messen, deshalb steht davon nichts als Wertung da.
  - Stimme: `FormVoice` nimmt die beste geladene deutsche Stimme. Zahlen unterbrechen, Hinweise nie.
- Sätze bearbeiten: Gewicht, Schritt beim Steigern und „im Wechsel“ mit der nächsten Übung (`GW_EDIT.set` mit `kg`/`inc`, `GW_EDIT.pair`).
- **Beschwerden und Plan** (Jonas 2026-12-28: „Vorschlagen, ich entscheide“): `PainPlanCard` (Beschwerden-Blatt und Auswahl der Stellen) zeigt, welche Übungen celado im Trainingsplan tauschen würde. `GW_PAINPLAN` list/swap/undo in index.html, geändert wird erst mit dem Tipp, für alle Tage mit dieser Übung. Was sanfter ist, sagt nur `painSoft()`, auch für „nur heute“.
- Beschwerden: 23 Bereiche mit Reha-Übungen (74). Bei Knie oder Patellasehne stehen knielastige Übungen (`kneeHeavy`) beim Tauschen getrennt unten.

## Reihenfolge des Tages (Jonas 2026-12-25, Entwurf 2A)

- Stehen Sport und Training (oder Reha) an einem Tag, sagt Home, was zuerst kommt: groß steht, was jetzt dran ist, darunter „Danach …“ mit „Starten“ oder Kreis zum Abhaken. Rechnen in `GW_FLOW` (index.html), Sätze in `GlowrepFlowSay.swift` (nur Foundation), Ansichten in `GlowrepFlow.swift`.
- Ausnahme: ohne Wahl Sport morgens, Training nachmittags, Reha direkt danach. Beim Einrichten fragt ein dritter Schritt „Was kommt zuerst?“ (ziehen, Tageszeit antippen, „Reihenfolge egal“). Gespeichert in `S.profile.phase.flow`.
- Alltag: die Uhrzeit entscheidet, ohne Uhrzeit das Training. „Ab jetzt immer so“ gilt je Kombination samt Tageszeit einer festen Uhrzeit (`S.profile.flow['padel@a+train']`).
- „Passt heute nicht?“ öffnet in der Ausnahme „Was machst du heute zuerst?“, im Alltag ist das eine Zeile im bisherigen Blatt. Nur heute: `S.profile.flows[Tag]`, auch Weggelassenes, das sich dort zurückholen lässt.
- Reha direkt nach dem Training zählt zum Training (eine Zeile, eine Dauer), sonst ist sie ein eigener Punkt.
- Harter Tag: ab 4 Sätze-Äquivalenten aufgezeichnetem Sport heute (Ski ohne Pulswerte etwa 4 Stunden) schlägt Home in der Ausnahme eine kurze Fassung vor (Oberkörper oder Beine, je nachdem, was müde ist). Nur auf Tipp, abschaltbar. Der Vorschlag kommt aus Health und wird nie gespeichert.
- „Training heute“ meldet sich in der Ausnahme passend zur Tageszeit: 9:00, 15:00 oder 18:30 Uhr (`GW_FLOW.at`).

## Alltag anders? (Urlaub, unterwegs, krank, verletzt, Auszeit)

- „Lieber Sport“ (Home, Fitness) ersetzt das Training dieses Tages (`openAct(null,'day',true)`), der Plan bleibt, „Rückgängig“ stellt beides wieder her. In einer Ausnahme kommt der Sport nur dazu.
- Sport für einen vergangenen Tag ist beim Eintragen gleich abgehakt.
- Blatt mit zwei Schritten: erst der Anlass als Bildkachel, dann Zeitraum und Programm mit jedem Tag zum Antippen. Höchstens 28 Tage, eine Ausnahme zur Zeit. Eine spätere wartet in `S.profile.phaseNext` und läuft danach von selbst an: Krank oder verletzt schiebt sich vor einen Urlaub und kürzt ihn höchstens vorn. Was wirklich wegfällt, sagt die Vorschau (`lost`), was bleibt, `keep`. Einstieg: Plan (unter der Woche), Home „Passt heute nicht?“, Befinden „Krank“, Frag celado.
- Zeitraum im Kalender (`RangeCalendar`): erster Tipp Anfang, zweiter Tipp Ende. „Erinnern, wenn es weitergeht“ kommt am Morgen danach um 9 Uhr (`NowNotes.backKey`).
- Programm ohne Geräte (20, 30 oder 45 Minuten), Reha und eine Sportart je Tag. Der Plan bleibt gespeichert und läuft danach weiter, die Serie reißt nicht, auch wenn Trainings der Ausnahme ausfallen. Übliche Sportkurse ruhen in dieser Zeit.
- Das Belastungsziel ruht nur bei krank sowie bei verletzt und Auszeit ohne Training.
- Danach fragt Home einmal, ob man leichter anfangen will (nach Krankheit oder 7 Tagen ohne Krafttraining). Nichts wird von selbst gesenkt.
- Abonnierter Kalender: Plan-Termine und Kurse fallen an den Tagen der Ausnahme aus (`EXDATE`), ihr Training steht ganztägig da, Reha nie (`calPhase()`). Die Termine erzeugt `buildICS()` in der App, die Supabase-Funktion liefert sie nur aus.

## Einstellungen, Anmelden, Einrichtung

- Jede Einstellung ist eine eigene Seite in `GlowrepSettingsPages.swift` (`SettingsScreen` ist die Übersicht: Training, Alltag, Verbunden, App). `GlowrepSettings.swift` enthält nur noch die Plan-Teile. Bunte Symbol-Kacheln gibt es nicht mehr.
- Aussehen hell, dunkel oder automatisch: `GlowLook`. `SceneDelegate` setzt den Stil am Fenster, damit auch Blätter folgen.
- Vorrat je Supplement: `stock:{n,d,b}` mit `suppStock`, `suppLeft`, `suppMerge` (index.html). `suppMerge` rechnet um, bevor das Protokoll gekürzt wird, sonst springt der Vorrat nach oben.
- „Deine Daten“: Sicherung teilen und einspielen, Trainings als Tabelle (`tableCSV()`), zurücksetzen. Einspielen und Zurücksetzen fragen vorher nach.
- **Mitteilungen** (Jonas 2026-12-30, gebündelt): Nur `NowNotes` (GlowrepNotes.swift) plant, die Daten kommen aus `GW_NOTES.data()` (index.html), Bündeln und Texte aus `NotePlan` (GlowrepNotePlan.swift, nur Foundation).
  - Näher als 90 Minuten wird eine Mitteilung, sonst liegen mindestens 90 dazwischen. Supplemente fallen nie weg (bis 30 Minuten auseinander = eine), die Schlafenszeit kann entfallen, wenn vorher nichts passt.
  - Training 30 Minuten vorher. Ohne selbst gewählte Uhrzeit kommt es zur Vorgabe und nennt keine Uhrzeit. Bei Ankunft im Studio fällt es weg (`arrived`).
  - Titel höchstens 30 Zeichen, Listen mit „und 3 weitere“, nie „…“. Kein KI-Text mehr. Was schon gesagt ist, merkt sich `glowrep.note.planned`.
  - Ein Tipp öffnet das Ziel (`CeladoRoute.open`): Liste, Fitness, Schlafzeiten oder Rückblick; nur die Studio-Mitteilung startet das Training. „Pause vorbei“ kommt nur, wenn Live-Aktivitäten aus sind.
  - Tests: `bash tests/swift/mitteilungen.sh`, `node tests/mitteilungen.test.js`.
- Erinnerungen enthalten den Wochenrückblick am Sonntag um 18 Uhr (`NowNotes.weekKey`).
- Ein Schalter in den Erinnerungen steht nur auf an, wenn das iPhone Mitteilungen erlaubt. Die Schlafenszeit hat genau einen Schalter (`NowNotes.bedKey`), Schlafzeiten und Erinnerungen zeigen denselben.
- Gewichtsmessungen lassen sich ändern und löschen (`GW_BW`); Gelöschtes bringt Apple Health nicht zurück.
- Eine Zielzeit für alles: `GW_QUICK.fit()` leitet `plan.span` aus Zielgewicht und Tempo ab, `pgSpan` kann jede Wochenzahl.
- Ruhezeit (`QuietHours`): Mitteilungen kommen dann ohne Ton an, keine fällt weg. Jede neue Mitteilung ruft `QuietHours.soften` auf; die Satzpause bleibt ausgenommen.
- Geräte im Studio (`GW_STUDIO`, `S.profile.noEq`): Ausgeschaltetes schlägt celado beim Tauschen und in neuen Plänen nicht vor. Die Liste gilt je Studio (`GW_STUDIO.at/list/set(…, studio)`). Für den bestehenden Plan schlägt `PlanSwapCard` Ähnliches vor, geändert wird erst mit einem Tipp.
- **Beschwerden und Bericht für die Physio** (Jonas 2026-12-25, `GlowrepPhysio.swift`, Werte aus `GW_PHYSIO.data(tage)`): Einstellungen > „Beschwerden und Reha“ zeigt mit eingeschalteter Reha Verlauf und Übungen, „Bearbeiten“ öffnet die Auswahl. Der Bericht (auch im Plan erreichbar) ist eine A4-Seite als PDF, entsteht nur auf dem iPhone und wird nach dem Teilen gelöscht. Er nennt nur eingetragene Werte, auch einen Anstieg, und keine Diagnose. Höchstens fünf Zeilen je Tabelle, die Überschrift sagt es dann. Tests: `node tests/physio.test.js`.
- **Plan teilen** (Jonas 2026-12-25, `GlowrepPlanShare.swift`, rechnet `GW_SHARE` in index.html): Datei `.celado` (JSON) plus Klartext, ohne Gewichte, Notizen und Beschwerden. Öffnen läuft über `SceneDelegate` in `PlanInbox`, das Blatt zeigt `PlanInboxHost` erst, wenn die App bereit ist und kein Training läuft. Fremde Dateien prüft `cleanPlan`, gespeichert wird erst mit `GW_SHARE.take()`. Fehlt ein Gerät, steht schon eine ähnliche Übung da. Jeder Ersatz des ganzen Plans ruft vorher `planKeep()`: `S.profile.planOld` hält genau den letzten Plan, Plan > „Vorigen Plan zurückholen“ tauscht beide. Tests: `node tests/plan-teilen.test.js`.
- **Einrichtung** (Jonas 2026-12-26, Entwurf 2a, `GlowrepQuickStart.swift`, rechnet `GW_QUICK` in index.html): vier Fragen (Ziel mit „Beides“, anderer Sport mit Tagen und Spielen, vorgeschlagene Tage mit Minuten und Erfahrung, Ort), dann die ganze Woche mit Training und Sport. „Beides“ ist im Baukasten Muskelaufbau, im Ziel `recomp` mit 0,25 % pro Woche. Zielgewicht und Beschwerden sind Zeilen unter dem Plan. `FirstStartSheet` fragt vor dem ersten Training nur noch, was fehlt (`GW_QUICK.ask`, `quick.xp`). „Etwas ändern“ geht durch dieselben Fragen, Antworten bleiben. Der lange Assistent (`openWizard`) bleibt im Plan. Tests: `node tests/schneller-start.test.js`, `node tests/einrichtung-sport.test.js`.
- **Training um den Sport herum** (Jonas 2026-12-26): `sportLoad()` sammelt die festen Sporttage. Ein Eintrag mit `game` ist ein Spiel: am Tag davor, danach und am Spieltag selbst baut `bkBuild` Oberkörper statt Beine (`bkAround`), mindestens einmal pro Woche bleiben Beine drin. Eine selbst gewählte Aufteilung geht vor. Später eingetragener Sport ändert nie etwas von selbst: `GW_AROUND` schlägt vor (Blatt `AroundSheet`, Entwurf 2b), „So lassen“ merkt sich genau diesen Stand, die Zeile auf der Seite der Sportart bleibt.
- **Home vor dem ersten Training** (Jonas 2026-12-26, Entwurf A, `HomeFirstDays`): das Training groß, darunter was celado noch fehlt (Apple Health, Erinnerung, anderer Sport). Schlaf, Erholung und Belastung erst mit Werten.
- **Hinweise um den Sport** (Jonas 2026-12-26): Tag vor dem Sport mit müden Beinen (`endEve()`: leichter, wie geplant oder Oberkörper), nach dem Sport auf Fitness „Was das heißt“ mit einem Knopf für das nächste Training (`GW_ENDUR.after`, `fix`).
- **Satzpause** (Jonas 2026-12-26, Entwurf B): der Bogen bleibt, darüber „Gleich“ mit Übung und Satz, darunter ein Knopf und ± 15 s.
- Laden, Anmelden, Einrichtung und Health-Frage stehen in `GlowrepStart.swift`. Die Einrichtung kommt als Knoten `picks` (Schlüssel wie „wzg:muscle“ wählen das Bild) und `trainTiles` aus index.html. Tests: `node tests/einrichtung.test.js`.
- **Einführung** (Jonas 2026-12-28, `GlowrepIntro.swift`): vier Szenen, die ineinander übergehen (Satz des Tages, ein Tipp je Satz, Kurve, Plan), in einem `Canvas` gezeichnet (`TourScene`, 390 breit gerechnet). `TourClock` spielt jede Seite einmal und hält dann an; „Bewegung reduzieren“ zeigt gleich das Endbild. Immer dieselben Beispielwerte, nicht der eigene Plan. Figur: Bilderbögen in `HomeDreh/tour` (8 mal 5, m/w, hell/dunkel). `short` zeigt die ersten drei Seiten.
- Apple Health fragt an einer einzigen Stelle: `GlowrepHealth.requestAll()` mit allen Datenarten. Neue Datenart dort in `readTypes` eintragen und `askedKey` hochzählen.
- Fragen zu Tagen („Was steht morgen an?“, „Was habe ich am Mittwoch gemacht?“) beantwortet `askDays()` in index.html fest aus Plan und Tagebuch, ohne Modell.
- Frag celado zeigt die Antwort als Satz: erster Satz schwarz, Rest grau. Getrennt wird nur, wenn danach ein Großbuchstabe oder ein Anführungszeichen kommt, sonst bricht es bei „ca. 5“.

- **Kalender-Link** (2026-12-28): vor dem Erstellen steht, was geteilt wird; „Link zurückziehen“ (`calRevoke`) macht den alten Link auf dem Server leer.
- **Plan-Import** übernimmt Gewichte als Startwert (`kgNext`), danach schließt sich auch die Vorlagenwahl. Studios lassen sich umbenennen.

## Apple-KI, Siri, Kamera

- Eine Stelle für die Modellwahl: `CeladoAI.session` (174). Nichts mit Kosten einschalten.
- Jede KI-Funktion hat einen eigenen Schalter (`AIUse`). Vor einem Aufruf `CeladoAI.on(.ask)` usw. fragen, `CeladoAI.available` sagt nur, ob das iPhone es kann.
- „Wo komme ich gerade nicht voran?“ rechnet `GW_STALL` in index.html, nicht das Modell. Die Frage steht nur da, wenn etwas stillsteht (gleiches Gewicht über 3 Trainings und 3 Wochen).
- Frag celado mit Trainingstagebuch und Wochenplan (172), Sprache und Siri (134, 171), Übung per Foto (156, 180), Kamera-Suche (173).

## Apple Watch und Widgets

- Sätze werden automatisch erkannt und bestätigt (189), Übung in „Satz erkannt“ wählbar (205).
- Widgets und Uhr lesen denselben Stand wie das iPhone (217, 219).

## Optimierungen, die bleiben müssen

- Home rechnet beim Scrollen nicht jedes Bild neu; Datumsformatierer nur einmal anlegen (217).
- Zwischenspeicher für Werte, Tageslast und Kalender; beim Ziehen keine Abfragen pro Bild (217).
- 3D-Bilder aus dem Cache, damit beim Aufklappen nichts flackert (60).
- Apple-KI beim Öffnen vorwärmen, Antworten streamen (170).

## Ohne Konto (Jonas 2026-12-25)

- **Das Konto ist freiwillig.** Die iPhone-App startet mit „Loslegen“, darunter „Konto anlegen oder anmelden“. Ein neues Konto geht danach durch dieselbe Einrichtung. Die Web-App braucht weiter eine Anmeldung.
- **Startbildschirm** (Jonas 2026-12-26): `WelcomeScreen` in `GlowrepWelcome.swift`. Kacheln fächern sich hinter dem heutigen Training auf und schweben (`FanPose` rechnet die Lage, `WelcomeCard` bleibt dabei unverändert). Keine nackten Skulpturen auf Startbildschirm und Anmeldung, dort stehen die Kurzhanteln. Die Formen darauf sind Bilderbögen mit durchsichtigem Grund (`HomeDreh/start`, 8 mal 5 Bilder, `_hell` für dunkle und `_dunkel` für helle Kacheln). Mit „Bewegung reduzieren“ steht alles still.
- **Hauptsatz** (Jonas 2026-12-28): „Dein Plan richtet sich nach dir.“ steht auf dem Startbildschirm und in der Werbung. Nicht versprechen: „alles in einem“ (Ernährung fehlt), „jedes Wearable“ (HRV liefert fast nur die Apple Watch).
- **Bewertungsfrage** (2026-12-28, `GlowrepReview.swift`, Daten aus `woAsk()`): Apples Fenster nach dem Schließen der Seite nach dem Training, frühestens nach dem dritten Training, nie bei Schmerz über 2 oder ausgelassener Übung, höchstens alle 120 Tage. In TestFlight erscheint es nie. Tests: `node tests/trainingsabschluss.test.js`, `bash tests/swift/bewertung.sh` (Mac).
- **Schwebender Fächer** (`GlowrepFan.swift`): gemeinsame Teile für Startbildschirm, Seite nach dem Training und Wochenrückblick, sonst nirgends (Jonas: Home, Fitness, Muskeln und Plan bleiben ruhig). `FanStage` verteilt die Kacheln (`FanPlace.assign`: fehlt eine, bleibt kein Loch), holt eine per Tipp nach vorn und steht, wenn sie weggescrollt ist. Kein Ziehen auf den beiden Seiten, das hielte in der Liste das Scrollen an.
- **Teilen-Bilder** (Jonas 2026-12-28, `GlowrepShareCard.swift`): Fächer als Bild mit 1080 mal 1350 Pixeln, immer hell, gezeichnet mit `ImageRenderer`. Nach dem Training: Übungen, Bestleistung, bewegtes Gewicht (Daten aus `woShareData()`, Übungsbilder hell aus `glowSharePics()`). Wochenrückblick: „Teilen“ öffnet `WeekShareSheet` mit Vorschau; Sport aus Apple Health ist erst nach „Sport mitzeigen“ dabei. Nie dabei: Puls, Kalorien, Körpergewicht, Schlaf, Fitnessalter. Kein Film in der App.
- Speicher: Ohne Konto ist die Kennung `local`, alles liegt in `Application Support/celado/daten.json` (`GlowrepStore.swift`, in index.html `GB.store`), dazu eine Tageskopie `.bak`. localStorage ist nur noch Zwischenspeicher, weil iOS ihn leeren darf.
- `PRV` (index.html) trennt vor jedem Speichern: Puls und Gewicht aus Health in `health-<Kennung>` (nicht im iPhone-Backup, danach neu aus Health gelesen), Beschwerden bei einem Konto in `privat-<Kennung>`. `S` enthält immer alles. Neue Felder mit Health-Werten oder Beschwerden dort eintragen.
- `S.profile.share = { hk, pain }`: neue Konten `hk: 0`, Beschwerden nach Wahl. Fehlt es (alte Konten), geht wie früher alles ins Konto, bis man es unter „Daten und Sicherung“ ausschaltet.
- Umzug ins Konto: `GB.join`, bei zwei Ständen `GB.joinPick` (`mergeStates`: alle Trainings bleiben, der Plan wird gewählt). Die Datei ohne Konto verschwindet erst, wenn alles hochgeladen ist (`movedCheck`). Blatt und Home-Frage nach dem dritten Training: `GlowrepAccount.swift`.
- Eigener Kalender „celado“ per EventKit (`GlowrepCalendarWrite.swift`, Tage aus `GW_CAL.days`): nur Einträge mit `celado://plan` anfassen. Hat jemand den Kalender gelöscht, bleibt er aus. Der Link für andere braucht ein Konto. Reha und Krankheit stehen in keinem Kalender.
- Tests: `node tests/ohne-konto.test.js`.

## App Store und Daten

- Konto löschen entfernt auch Gerätedaten; Datenschutz-Dateien für App, Widget und Uhr (61, 217).
- `datenschutz.html` nennt jede iPhone-Erlaubnis (Standort, Kalender, Kalender-Abo, Mikrofon, Siri, Kamera, Apple Intelligence). Neue Erlaubnis = neuer Punkt in Abschnitt 3a.
- Backup-Export in der App über das iOS-Teilen-Blatt (`shareFile` in GlowrepExtras), der Download-Link wirkt nur im Browser.
- Was für den Start fertig ist und was fehlt: `ios/APP-STORE-VORBEREITUNG.md` (Stand 2026-12-29). Neue Datenart auf dem Server oder neue „Required Reason“-API: `PrivacyInfo.xcprivacy` ergänzen.
