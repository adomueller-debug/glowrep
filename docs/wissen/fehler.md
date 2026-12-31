# Fehler, Ursachen, Lösungen

Vor jeder Aufgabe lesen. Pro Fehlertyp ein Eintrag: was war, warum, was gilt jetzt. Zahlen in Klammern sind PRs.
Neuer Fehlertyp: im selben PR ergänzen. Kein Tagebuch, ähnliche Fehler zusammenfassen.

## Swift-Build

- **Datei wird nicht kompiliert, „cannot find … in scope“** (2026-12-24): Zwei Threads gaben neuen Dateien dieselben IDs im `project.pbxproj` (SportPrefs und SportMath). Vor dem Eintragen einer Datei prüfen, dass die ID noch nirgends steht (`grep -c <ID> project.pbxproj` = 0).
- **Main Actor** (45, 65, 66, 147): Helfer außerhalb von Views lesen `@MainActor`-Objekte. Den Typ mit `@MainActor` markieren; in Gesten-Rückrufen (`DragGesture`, `onMove`, `accessibilityAdjustableAction`) `MainActor.assumeIsolated { … }`.
- **„unable to type-check“** (88, 102, 103, 104): lange Rechnungen, verschachtelte `??` und Ternäre, CGFloat/Double gemischt. In Schritte mit festen Typen teilen oder eigene View machen. Der Tester-Build meldet Ausdrücke über 300 ms.
- **Doppelte Typnamen** (175, 2026-12-25): `ExercisePickSheet` und `MenuRow` gab es zweimal. Vor dem Anlegen suchen. Am selben Tag wieder: `ExercisePicture`. Vor dem Push `node tests/swift-typen.test.js` laufen lassen.
- **Falsche Stelle nach dem Merge** (135): Ein Block landete in `ProfileEditor` statt `PlanBoard`. Nach Konflikten prüfen, in welchem Typ der Code steht.
- **`self` vor `super.init`** (206), **private Extension von außen benutzt** (191), **Modifier am falschen Typ** (98, 214: `annotationTitles` gehört an die `Annotation`).
- **`case -1?`** liest Swift als `-(1?)` (135): `case .some(-1)` schreiben.
- **Lokale Variable heißt wie eine schon gelesene Eigenschaft** (216): umbenennen.
- **Doppelte ID in `project.pbxproj`** (36): Xcode lässt eine Datei still weg („Cannot find … in scope“). Jede ID nur einmal.
- **„inaccessible due to private protection level“** (2026-12-25): Die Syntaxprüfung im Container merkt nicht, wenn eine zweite Datei etwas aus einer `private extension` nutzt. Vor dem Nutzen einer Eigenschaft aus einer anderen Datei nachsehen, ob sie dort `private` ist.
- **Simulator-Build mit Watch-App** (101): kein `-sdk iphonesimulator`, nur `-destination`.
- **Funktion, die `AnyLayout` liefert, direkt mit `{ }` aufgerufen** (2026-12-25): Swift liest das als Closure der Funktion. Erst in eine Konstante legen, dann `lay { … }`.

## Aus dem Test als neuer Nutzer (2026-12-26)

- **celado ändert etwas ohne ein Wort**: Der Plan wechselte beim ersten Start mit der Erfahrung. Ändert die App selbst etwas Sichtbares, sagt sie es in einem Satz.
- **Vorgaben sahen aus wie eine Wahl**: „16:30“ und „Einsteiger“ standen da, obwohl niemand gefragt wurde. Eine Vorgabe nie als Angabe des Nutzers zeigen.
- **Dieselbe Dauer dreimal verschieden** (40, 41, 47 Minuten): Schätzwerte nur über `min5`.
- **Restzeit stieg nach dem Überspringen**: Übersprungenes zählte nicht als begonnen, dadurch sprang die Anzeige auf die volle Dauer zurück.
- **„Weiter trainieren“ unsichtbar**: iOS 26 zeigt Knöpfe mit `role: .cancel` in Rückfragen nicht immer an. Ist der Knopf eine echte Wahl, ohne Rolle anlegen.

- **Wörter mit Trennstrich („Muskel-kater“, „trai-niert“, „Start-wert“):** iOS trennt deutsche Wörter selbst. `WholeWords` (GlowrepPageKit) stellt das ab, nur ganz große Schrift trennt weiter. Ein Blatt übernimmt den Wert nur, wenn er sich dort ändert, deshalb setzt `WholeWords` ihn erst auf `.automatic` zurück: Seiten mit kleinem Titel deshalb immer mit `.inlineBar()` (oder `.calmBar()`) statt `.navigationBarTitleDisplayMode(.inline)`. In der Beschriftung eines `Menu` direkt an den Text (`.modifier(WholeWords())`).
- **Inhalt läuft unter Zurück und Schließen durch:** Eine Seite ohne Titel in der Leiste bekommt von iOS dort keinen Grund. Neue Seiten mit `PageSay` statt Titel brauchen `.calmBar()`.
- **Karte verschwindet nach „Beenden“ oder zeigt den alten Stand:** Zwei `PhaseCard` auf einer Seite luden jede für sich. Beide hängen jetzt an einem gemeinsamen Zähler (`phaseRev`). Dasselbe gilt für jede Karte, die zweimal vorkommt.
- **Satz und Kurve widersprechen sich („Noch 13 Wochen“, Kurve endet im Februar):** Der Satz kam aus dem Plan, die Kurve aus dem Tempo. Der Satz rechnet jetzt aus derselben Kurve (`WeightCurve.arrival`). Ebenso „so viel bewegt wie seit vier Wochen nicht“: nur sagen, wenn die drei Wochen davor Werte haben.
- **Suchfeld auf dem iPhone SE, Treffer unter der Tastatur:** Beim Tippen fällt der Kopf der Seite weg und die Auswahl wird eine Zeile (`engine.searching`).
- **Seite blitzt hinter einer zweiten Vollbildseite auf:** Erst schließen, dann öffnen zeigt kurz Home. Die Einführung läuft deshalb in derselben Vollbildseite wie die Einrichtung (`tour` in GlowrepQuickStart). Beide nie übereinander legen: `accessibilityHidden` wirkt auf einen `NavigationStack` nicht, VoiceOver liest dann beide.
- **Knopf grau ohne Erklärung:** Daneben steht als Satz, was fehlt („In deiner E-Mail fehlt das @.“).

## Gesten, Scrollen, Navigation

- **Scrollen hängt ab iOS 18** (128): SwiftUI-`DragGesture`/`LongPressGesture` an Zeilen blockiert die `ScrollView`. `HSwipe` und `HoldDrag` (UIKit-Erkenner) nutzen.
- **Geste zeigt den neuen Wert erst nach dem Loslassen** (2026-12-29, Schlaf-Zifferblatt): Gespeichert wird erst beim Loslassen, deshalb müssen alle Zahlen neben der Geste den Zwischenwert der Geste lesen, nicht den gespeicherten. Solche Zahlen gehören in dieselbe Ansicht wie die Geste. Beim Prüfen mitten im Ziehen einen Screenshot machen.
- **Ziehen in `List`** (78): `onDrop` kommt auf Zeilen nicht an. Eigene Geste mit Zeilenpositionen.
- **Ein Tipp öffnet alles** (82): mehrere `NavigationLink` in einer Listenzeile. Knöpfe mit `navigationDestination(item:)`.
- **Kachel schmaler als die anderen, Tipp tut nichts** (Jonas 2026-12-25, „Belastung heute“ nach dem Training): `NavigationLink` in einer Listenzeile stellt einen Pfeil daneben, und im Blatt fehlte das `navigationDestination(for:)` dazu. Im Blatt Knopf plus eigenes `navigationDestination(item:)`.
- **Falsches Ziel** (138): Schlaf, Erholung und Belastung öffneten alle Erholung. Jedes Feld einzeln prüfen.
- **Tage-Leiste springt** (148): Band wurde bei jeder Auswahl neu gebaut. Festes Band mit festen IDs, nur Zeichen aktualisieren.
- **Knopf ohne Wirkung in der Mini-Leiste** (145): Rückfragen aus der Tab-Leiste an der Wurzel-Ansicht zeigen.

## Darstellung
- **`animation(value:)` nie mit einem Zeitpunkt aus `Date()`** (2026-12-30): Der Wert ist bei jedem Zeichnen neu, dann läuft die Bewegung dauernd und auch das Ziehen hinkt hinterher. Den Tag als Text nehmen (`GlowrepShared.day`).
- **Abgehende Ansicht verschwindet hinter der Fläche** (2026-12-31): Im Countdown war das Bild zwischen 3 und 2 kurz leer. Wechselt eine Ansicht im `ZStack` per `.id` und `.transition`, sortiert SwiftUI die abgehende unter den Hintergrund. Der wechselnden Ansicht `.zIndex(1)` geben.
- **Achsentexte am Diagramm angeschnitten** (2026-12-31): Der Schleier von `CurveEnd` ragte 8 und 10 pt über die Zeichenfläche, die Texte beginnen nach gut 4 pt. Auflagen auf einem Diagramm höchstens 4 pt überstehen lassen.
- **Reihe mit `fixedSize` schiebt die ganze Seite aus dem Bild** (2026-12-31): Mit größter Schrift waren bei „Wie hast du geschlafen?“ „Mies“ und „Super“ nicht erreichbar. Auswahl-Reihen in `ViewThatFits(in: .horizontal)` mit `HStack` und `VStack` legen.
- **Glückwunsch zum Bestwert im Training unsichtbar** (2026-12-27): `CeleView` lag nur in der Wurzel, also hinter dem Trainingsblatt. Wie bei `ToastView`: Was über allem liegen soll, muss in jedes Blatt, das offen sein kann, und in der Wurzel nur zeigen, wenn dieses Blatt zu ist.
- **„Zurück“ bewegte sich wie „Weiter“, Karte flog zur falschen Zeit weg** (2026-12-27): SwiftUI nimmt für das Entfernen den Übergang vom letzten Zeichnen. Die Richtung deshalb nur beim Erscheinen setzen (`glowStep`) oder schon vorher festlegen (`leaves` in `LiveWorkout`).
- **Seite wächst nicht aus ihrer Kachel** (2026-12-27): `zoomTarget` braucht dieselbe Kennung und denselben Namensraum (`glowZoom`) als Quelle (`zoomSource`, `zoomTile`). Fehlt sie, meldet niemand etwas, iOS schiebt nur normal.
- **Gezogenes Training sprang erst zurück** (2026-12-27): Das Loslassen setzte den Versatz auf null, die neue Woche kam erst nach der Rechnung. Versatz halten und zusammen mit den neuen Daten zurücksetzen.

- **Zahl und Einheit getrennt, „KG“ statt „kg“** (2026-12-29): „6 h 11 / min“ im Home-Satz, „Ziel 70 / kg“ im Hinweis. `CoachMath.hm` und `FitHead`-Minuten haben feste Leerzeichen, Texte aus der Web-App laufen in `TextNode` durch `FactRules.glue`. Wer die Einheit abschneidet, sucht nach `\u{00A0}min`. Beschriftungen aus der Web-App mit `textContent` lesen, `innerText` liefert die Großbuchstaben aus dem CSS.
- **Text mit „…“ oder zerrissen** (38, 116, 136, 138, 142, 143): „Schla/f“, „13. D…“, „erho…“. Breite rechnen, umbrechen lassen, `ViewThatFits`, Listenzeilen nicht stauchen.
- **Letzter Knopf unter der Leiste** (125, 143, 185, 192, 198): Mit der System-`TabView` stimmt der sichere Bereich. Feste Abstände nur für schwebende Zusätze.
- **Seite verschwommen und nicht bedienbar** (118): waagrechte `ScrollView` ohne feste Höhe. `.fixedSize(horizontal: false, vertical: true)`.
- **Seite flackert beim Tipp auf „Frag celado“** (Jonas 2026-12-25): Der Knopf ist ein Tab mit leerem Inhalt. Die Auswahl nur im `selection`-Binding abzufangen reicht nicht, das System zeigt den leeren Tab kurz. Ein Tab, der nur etwas öffnet, wird vorher abgelehnt (`AskTabGuard`, `shouldSelectTab` = false; das alte `shouldSelect` ruft iOS 27 nicht mehr auf). Die Hilfsansicht dafür liegt einmal hinter der ganzen `TabView`: Ein UIKit-Helfer im `.background` einer Tab-Seite macht den Tipp auf den aktiven Tab wirkungslos (kein Hochscrollen, kein Zurück zur ersten Ebene).
- **Bild wechselt ständig hin und her** (Jonas 2026-12-25, Sport-Kachel in Trends, Ski und Yoga gleich oft): `Dictionary(...).max` hat bei Gleichstand keine feste Reihenfolge, jedes Neuzeichnen wählt neu. Das Größte aus einem Dictionary immer mit eindeutiger Regel bei Gleichstand bestimmen; häufigste Sportart nur über `SportSum.of`.
- **Spalt im Kopf beim Scrollen** (Jonas 2026-12-25, Fitness): Titel und Tage-Leiste hatten je eine eigene Glasfläche, an der Naht schien der Inhalt durch. Ein Kopf = eine Fläche: Liegen zwei `MorphLayer` übereinander, zeichnet nur die untere (`surface`).
- **Fitness ruckelt beim Scrollen** (Jonas 2026-12-25, Video): `TabScreen` hielt `MorphHead` mit `@StateObject` und die Unterkante des Titels als `@State`. Beides ändert sich beim Scrollen in jedem Bild, also rechnete die ganze Seite samt Liste und Tage-Leiste jedes Mal neu. Scroll-Werte in ein Objekt, das die Seite nur mit `@State` hält; zuhören darf nur die kleine Ebene (`MorphLayer`). Steht der Kopf fertig oben, nichts mehr melden (`farOffset`, `farY`).
- **Zahl mitten in der Verwandlung unlesbar** (Jonas 2026-12-25, Tage-Leiste): dunkle Zahl, helle Zahl und Kreis halb durchsichtig übereinander gaben graue Flecken. Auch ein wachsender Kreis zerschnitt die Zahl. Jetzt kommt der Kreis in voller Größe auf wenigen Punkten Scrollweg und die Zahl wechselt in einem Schritt. Farbwechsel von Text auf einer Fläche nie langsam überblenden.
- **Titel bekommt nur die halbe Breite** (2026-12-25): `ViewThatFits` neben einem `Spacer` im `HStack` braucht `.layoutPriority(1)`, sonst wählt es zu früh die kurze Fassung.
- **Weiße Balken oben und unten** (184): `.clipped()` auf Listen schnitt den Hintergrund ab.
- **Inhalt springt** (146): Pausenkarte schob die Sätze nach unten. Vorübergehendes schwebt, statt Platz im Fluss zu nehmen.
- **Ersatzbild blitzt vor dem echten Inhalt auf** (Jonas 2026-12-26, Laufschuhe vor der Route): Die Seite hielt „noch nicht geladen“ für „gibt es nicht“, und die Route wartete unnötig auf Puls und Vergleich. Zwei Zustände trennen (`Drawn.done`), bis zur Antwort eine ruhige Fläche in der endgültigen Größe zeigen, unabhängige Abfragen gleichzeitig starten, Fertiges im Speicher halten (`SportDetailModel.seen`).
- **Leeres Balkendiagramm** (82): Zahl auf der x-Achse mit `.ratio`-Breite ergibt 0 px. Kategorie-Achse nutzen. Kam in `TrendCard` (Pausen je Satz) wieder vor, behoben 2026-12-24.
- **Sehr große Schrift** (110, 116, 117): Schrift ist auf AX3 begrenzt (`accessibility3`); Kacheln dann untereinander.
- **Nur Farbe als Unterschied** (110, 124, 143): Symbol oder Form dazu.
- **3D-Figur zugestellt und zu nah** (KI-Tester 2026-12-24): Die Web-Fläche hatte Knöpfe, Hinweise und Muskelbilder für 36 vh, im Live-Training sind es 120–190 pt. Kamera und Beiwerk nach der Flächenhöhe richten (`ST8.small`), auch bei 343 × 120 ansehen.
- **Vollbild der Figur abgeschnitten** (Jonas 2026-12-25): Die Figur reicht bis an den Rand, ihre Web-Knöpfe und Muskelbilder kannten die Statusleiste und den Schließen-Knopf aus Swift nicht. Die Ränder gibt `StageView.insets` per `GB_STAGE_FULL` an die Webseite; „Schließen“ steht links, die Muskelbilder rechts.
- **Knopfleiste ohne Grund** (Jonas 2026-12-25): „Tauschen“ und „Entfernen“ lagen direkt auf der Liste. Feste Knopfleisten bekommen `ButtonGround`.
- **Aufgeklappt ohne Weg zurück** (Jonas 2026-12-25, Satz auf der Übungsseite): Was ein Tipp öffnet, schließt derselbe Tipp wieder, dazu ein sichtbarer Pfeil.
- **Durchscheinender Ziffernblock** (250): Eingabeflächen über Inhalt immer deckend.
- **Neue Karte, alte Scroll-Position** (KI-Tester 2026-12-24): beim Kartenwechsel nach oben scrollen (`ScrollToNow`).
- **Zahlentastatur ohne Ausweg** (2026-12-25): Zahlenfelder haben keine Eingabetaste. Jede Seite damit braucht „Fertig“ über der Tastatur (`KeyboardDone`).
- **Zweitknopf im Dunkeln so hell wie der Hauptknopf** (2026-12-25): Farbe `HomeTile.button` nehmen und jede neue Fläche auch dunkel prüfen.
- **Alte Teile blieben stehen** (157, 181, 201): zwei Trainingssichten, doppelte Karten. Beim Umbau alle Einstiege suchen und das Alte löschen.
- **Nach dem Ansehen verschwunden** (Jonas 2026-12-27, Wochenrückblick): Die Zeile auf Home blendete sich beim Schließen aus, und Trends fragte denselben Schalter ab, also war er überall weg. Ansehen ist kein Erledigen: Was man nur liest, bleibt für seinen Zeitraum stehen.
- **Versprochen und gezeigt passten nicht zusammen** (2026-12-25, schneller Start): „je 60 Minuten“, Home zeigte 38. Zahlen immer aus derselben Rechnung holen (`dayDur`), nie die Eingabe wiederholen. Gewähltes nicht noch einmal fragen („Fitnessstudio“, danach „Trainierst du in einem Studio?“).
- **Geteiltes Bild ist leer oder unvollständig** (2026-12-28): `ImageRenderer` zeichnet kein Glas (`Material`), keine UIKit-Ansicht (`FanSprite`) und nichts, was erst mit `task`/`onAppear` lädt (`ExerciseShot`). Fürs Teilen eigene, fertige Ansicht mit vorher geladenen Bildern (`ShareCard`), feste Schriftgröße und `colorScheme` hell.
- **„Teilen“ verschickt nur Text** (2026-12-28): `ShareLink(item: String)` gibt nur den Satz weiter. Für Bilder `UIActivityViewController` über `ShareShot.present`.
- **„Bild sichern“ fehlt im Teilen-Blatt** (2026-12-28): `NSPhotoLibraryAddUsageDescription` fehlte in `Info.plist`. Ein nacktes `UIImage` zeigt oben nur einen leeren Platzhalter, deshalb `ShareItem` mit `LPLinkMetadata`.
- **Bilderbogen im `Canvas` ruckelt** (2026-12-28): Ausschnitte aus dem rohen webp-Bogen sind langsam. Den Bogen einmal in Zielgröße mit `UIGraphicsImageRenderer` zeichnen (`preferredRange = .standard`, ganze Pixel) und erst dann schneiden (`TourFilm.cells`). 40 Bilder einzeln zu zeichnen dauerte 1,7 Sekunden.

## Kamera und Körpererkennung
- **Bewegungscheck zählt nicht oder von selbst** (Jonas 2026-12-27): Das Maß im Stehen war der größte je gesehene Wert. Wer beim Start noch nah stand und zurückging, kam nie wieder auf „steht“. Ein einziges Fehlbild zählte dagegen als Wiederholung. Regeln: erst messen, wenn jemand ruhig steht; nur Verhältnisse im selben Bild (Hüfte zu Fuß in Schulterbreiten); Punkte über fünf Bilder glätten; nie Maximum oder Minimum einzelner Bilder als Maß.
- **Tiefe der Kniebeuge von vorn falsch** (2026-12-27): Das Knie liegt näher an der Kamera als die Hüfte. Hüfte gegen Knie verschob sich je nach Kamerahöhe um mehr als die halbe Bewegung. Genaue Winkel nur in der Ebene quer zur Kamera messen, sonst grob bleiben. Neue Messungen in `tests/swift/form.swift` mit der räumlichen Figur `shoot()` bei 0,1 bis 1,2 m Kamerahöhe und bis 20 Grad gedreht prüfen.
- **Liegende nicht erkannt** (2026-12-28): Apples Körpererkennung fand im Liegestütz nur 24 von 356 Bildern. Mit gedrehtem Bild (Kopf oben) alle 356 (`FormEye`).
- **Liegestütz doppelt gezählt** (2026-12-28): Eine Hand sprang in der Erkennung zum Kopf, der Ellenbogen wirkte gebeugt. Nicht an einem einzelnen Gelenk messen, sondern an zwei sicheren Punkten (Schulter über der tieferen Hand). Neue Übungen vorher mit einem gerenderten Probevideo durch die echte Erkennung schicken, die Rechenprüfung allein sieht solche Fehler nicht.
- **Falsche Person gewertet** (2026-12-27): Bei mehreren Leuten zählte je Bild die größte, ein Vorbeigehender verfälschte den Satz. Nach dem Start mit `FormPick.choose(near:)` dieselbe Person halten.
- **Kamerabild gedreht** (2026-12-27): `videoRotationAngle = 90` stimmt nicht für die Frontkamera der iPhone-17-Reihe (dort 0). Immer `AVCaptureDevice.RotationCoordinator` nehmen, für Vorschau und Bilder.

## Inhalt und Zahlen
- **Satz neben einem leichten Satz ließ sich nicht löschen** (2026-12-27): `nset` zählt nur Arbeitssätze, leichte Sätze (`w`) kommen in `setN()` dazu. Wer `nset` schreibt, zieht sie vorher ab.

- **Aussagen ohne Grundlage in der ersten Woche** (2026-12-26): „0 Trainings“ trotz Training (gezählt wurde höchstens das Wochensoll, in der Startwoche 0), „So stark wie vor einem Monat“ am ersten Tag, Tage vor dem Plan als verpasst. Neue Sätze und Zahlen immer mit einem Konto prüfen, das einen Tag alt ist.
- **„Sonntag ist frei“ am Spieltag** (2026-12-26): Verschieben sah nur Trainings. Ob ein Tag frei ist, entscheidet `key` und `acts` zusammen.
- **Geplantes als erledigt genannt** (2026-12-26): Das Modell von Apple las einen Eintrag ohne „erledigt“ als gemacht. Tatsachen fest beantworten (`askDays`), dem Modell den Zustand immer ausdrücklich nennen.
- **Leere Sitzungen als Training gezählt** (2026-12-26): Profil und „Daten“ zählten `S.sessions` bzw. `sessionsSorted()` und zeigten „3 Trainings geschafft“ ohne ein einziges. Eine Tagesänderung legt schon eine leere Sitzung an. Gemachte Trainings immer über `trSessions()` zählen.
- **Geplante Ausnahme wie eine laufende behandelt** (2026-12-26): Ein Urlaub nächste Woche blendete heute „Auf einen anderen Tag“ aus. Immer `phase?.active` prüfen, nicht nur ob `phase` da ist.
- **Alte Heute-Ansicht im Plan-Tab** (2026-12-26): Nach dem Verschieben zeichnete `renderToday()` die falsche Seite. Aktionen, die von mehreren Tabs kommen, rufen `rerender()`.
- **Health fragte dreimal** (2026-12-26): drei Stellen mit eigenen Listen. Eine Erlaubnis hat eine Stelle.
- **Fremde Daten im neuen Konto** (1, 110, 118): fester Name, Startplan und Supplements als Rückfall. Nie persönliche Standardwerte, auch nicht vor dem ersten Sync.
- **Ansicht zeigt alten Stand** (110, 124): nach Änderungen `dataChanged` melden und bei `engine.dataRev` neu laden.
- **Beendetes Training auf Home erst nach Neustart abgehakt** (Jonas 2026-12-25): `persist('session')` meldete nichts, Home lud nur beim Schließen eines Blatts (`engine.sheet == nil`). Ein Tab, den man nicht sieht, wird nicht neu berechnet: Geht das Blatt dort auf und wieder zu, ist der Wert am Ende gleich und `onChange` feuert nie. Regel: auf Zähler hören, die nur steigen (`dataRev`), nie auf Zustände, die zurückspringen. `persist` meldet jetzt Start, ersten Satz, Ende und Löschen selbst (`dayMoved`), und Home lädt bei jedem Besuch frisch.
- **Lauf stand auf Home unten statt beim abgehakten Ski** (Jonas 2026-12-26): Nur Geplantes kam in die Zeilen unter der Heute-Kachel, Ungeplantes lief über eine zweite Liste. Erledigtes hat auf Home genau einen Ort (Achse `DayAxis`), egal ob geplant, aufgezeichnet oder von Hand abgehakt.
- **Zeichen dicht am Text bei sehr großer Schrift** (2026-12-26, Achse auf Home): SF-Symbole wachsen mit der Schrift, eine feste Spaltenbreite nicht. Spalten für Zeichen mit `@ScaledMetric` messen.
- **Freies Training statt „Ganzkörper ohne Geräte“, 7 Sätze mit 5 Strichen** (2026-12-25): `GW_FIT` hatte einen eigenen Namen und zählte nur geplante Sätze. Namen immer über `dayName()`, Striche aus denselben Sätzen wie die Zahl.
- **Satz und Zahl widersprechen sich** (120, 138, 159): „1 von 3“ bei 4 Trainingstagen. Beides aus derselben Quelle ableiten.
- **„Keine Daten“ trotz Verlauf** (138): letzten vorhandenen Wert zeigen.
- **Einzahl/Mehrzahl und Fälle** (110, 122, 127): „1 Training“, „noch etwa 2 Tage“.
- **Eingaben** (110, 145): „82,5,5“ abfangen, höchstens 500 kg und 100 Wdh., Anzeige mit Komma.
- **Laufendes Training zählt erst nach dem Beenden** (118).

- **Eingabe still ersetzt** (KI-Tester 2026-12-24): Zielgewicht „66,569,5“ wurde ohne Hinweis durch den Vorschlag ersetzt. Ungültige Werte nie verwerfen, sondern am Feld sagen, was erwartet wird.
- **Download-Link tut in der App nichts** (KI-Tester 2026-12-24): `a.download` funktioniert in der WebView nicht. Dateien über die Brücke ans iOS-Teilen-Blatt geben.
- **Pfeil hoch beim Abnehmen** (KI-Tester 2026-12-24): `TrendDelta` zeigte mit dem Pfeil „gut“ statt der Richtung. Bei Werten, wo weniger gut ist, `dir:` mitgeben: Pfeil = Richtung, Farbe = gut oder schlecht.
- **Zwei Startgewichte** (KI-Tester 2026-12-24): Trends nahm die erste Messung im Zeitraum, Plan `bwStart`. Ein Wert, eine Quelle.

- **Größte Schrift schneidet Zahlen ab** (KI-Tester 2026-12-24: Profilgewicht „6…“, Pausenzeit, Schlafplan): Zeilen mit mehreren Werten ab `.xxxLarge` per `AnyLayout` untereinander stellen.
- **Training fragt Minuten statt kg** (KI-Tester 2026-12-24): Übungen ohne `type` fallen in `fieldsFor` auf Minuten. Jede erzeugte Übung bekommt ihre Art (`bkItem`).
- **Neues Konto „104 Wochen am Stück“** (KI-Tester 2026-12-24): Wochen ohne Soll (vor dem Planstart) zählten als erfüllt. Soll 0 ohne Training beendet die Serie.
- **Verletzungshinweise ohne Beschwerden** (KI-Tester 2026-12-24): Übungshinweise immer über `cuesOf()` zeigen, das Leisten-Hinweise nur bei eingetragener Leiste lässt.

- **Dauer passt nicht zur Anpassung** (KI-Tester 2026-12-24): `dayDur` rechnete mit `dayItems` statt `itemFor` und übersah „Weniger Zeit“. Für Zahlen, die der Nutzer sieht, immer `itemFor` nehmen.
- **Eigene Übung zeigt die Figur der vorigen Übung** (KI-Tester 2026-12-24): Die 3D-Webansicht lädt nur einmal und kannte neue `c_…`-Übungen nicht. `GlowrepStage.draw` gibt die Angaben jetzt mit; eigene Übungen zeigen immer die ruhige Figur (`OWN_MOT`).
- **Art gewechselt, Figur blieb alt** (2026-12-25): Der Handler für die Auswahl „Art“ kannte nur Tage aus dem Plan. Bei Urlaub, „Heute anders“, freiem Training und dazugekommenen Übungen brach er ohne Neuzeichnen ab: Die Auswahl zeigte die neue Art, Figur, Muskeln und Hinweise die alte. Jeder Übungswechsel läuft jetzt über `doSwap()`. Test über alle Arten: `node tests/tauschen.test.js`.
- **Figur einer anderen Übung geliehen** (2026-12-25): Acht Maschinen-Varianten (z. B. Seal Row, Bizeps-Maschine, Klimmzug mit Hilfe) zeigten das Bild ihrer Vorlage. Eine Variante mit anderem Gerät braucht einen eigenen Eintrag in `MOT`, die Vorlage aus `LIB` ist nur der Notnagel.
- **Figur stimmt nicht mit dem Text überein** (2026-12-25): Katze-Kuh hatte vertauschte Beschriftungen, das Rad-Ergometer ließ den Rücken leuchten, auf der Box fehlten in einem Schritt die Fußziele. Neue Bewegungen immer als Bildfolge ansehen: Hände und Füße am Gerät, Text passt zur Richtung, Kopf im Bild. In `seq`-Folgen braucht jeder Schritt eigene Fußziele, sonst gelten die aus dem ersten.
- **Zweite Trainingsansicht nach dem Anlegen** (KI-Tester 2026-12-24): Jeder Weg, der eine Übung im Training ändert, endet mit `if (inLiveDialog()) backToLive()`, nicht mit `renderSheet()`.
- **Weiß auf Weiß im Dunkelmodus** (KI-Tester 2026-12-24): `Glow.soft` ist im Dunkeln fast weiß. Darauf immer `Glow.onSoft`, nie `Glow.ink`.
- **Rat klingt wie Tatsache** (KI-Tester 2026-12-24: „ein Satz weniger“, Plan blieb gleich): Als erledigt nur formulieren, was `dayAdj` wirklich gesetzt hat, sonst Rat plus Knopf.
- **Restzeit zu lang** (KI-Tester 2026-12-24): `dayLeft`/`dayDur` zählten entfernte und getauschte Übungen und das abgeschaltete Aufwärmen mit.
- **Leerer Kreis und Haken in einer Zeile** (2026-12-24, „Ski erledigt“): `nativeUIStart` kannte `.act-r` nicht und machte aus dem Haken-Knopf eine eigene Zeile. Neue Web-Zeilen mit zwei Knöpfen in `node()` als eine `row` mit `check`/`checkAct` übersetzen, nie dem Rückfall überlassen.
- **Beinpresse bei „Ganzkörper“** (Jonas 2026-12-25): `TrainingPicture` fand im Namen „Ganzkörper · Beine“ zuerst „bein“. Bei Zuordnung über Wörter im Namen immer erst die Trainingsart prüfen, dann den Schwerpunkt.
- **Seite springt beim Scrollen zurück, Kacheln mit leerer Fläche** (Jonas 2026-12-25, Plan-Seite): Die ganze Seite war eine einzige Listenzeile mit einem `LazyVGrid` darin. Das meldet seine Höhe erst beim Scrollen, die Zeile wird neu vermessen, die Liste springt, und Kacheln mit `maxHeight: .infinity` füllen den Überschuss. Regel: Kachelseiten in eine `ScrollView` (wie Home, `planPage`), nie ein Lazy-Raster in eine Listenzeile. `TileGrid` rechnet deshalb jetzt mit dem eigenen Layout `TileColumns`.
- **„7 Stunden 5“ ohne Einheit** (2026-12-25): In ganzen Sätzen beide Einheiten ausschreiben („7 Stunden und 5 Minuten“).
- **Zahl vor dem alten Wert** (KI-Tester 2026-12-24: „66,569,5“): Zahlenfelder mit Vorgabe bekommen `.selectsAllOnFocus()`. Fehlerhinweis über das Feld, nicht darunter (Tastatur).
- **Erfundene Zeitangabe im Coach-Satz** (2026-12-24: „Ende der Woche.“ am Ruhetag): Die Apple-KI formuliert um und dichtet dazu. `NowPhrase.problem` verwirft jetzt neue Tage und Zeiträume bei jedem Moment, nicht nur neue Zahlen.
- **„Mach zuerst ohne Geräte“** (Jonas 2026-12-25): Die Apple-KI baute aus dem Satz zum Urlaubsprogramm einen falschen. Sätze mit Reihenfolge oder Programm nie umformulieren lassen (`NowPhrase.mayRephrase`). Im selben Satz stand die Trainingszeit ohne Reha, in der Kachel mit: Dauer auf Home immer aus `train.minutes`.
- **Training zuerst, obwohl Ski vorgeht** (Jonas 2026-12-25): Home zeigte immer das Training groß, sobald eines geplant war. Bei zwei Dingen am Tag die Reihenfolge aus `GW_FLOW` nehmen, nie eine feste Rangfolge.
- **„300 min“ und „–“ als Uhrzeit** (2026-12-24): Dauern über `HomeDuration` ausgeben, fehlende Uhrzeit weglassen.
- **Neuer Wert erst nach Neustart sichtbar** (KI-Tester 2026-12-24, erstes Gewicht): Die Seite lud erst neu, wenn die Health-Freigabe beantwortet war. Erst speichern und anzeigen, Health danach in eigener `Task`. Seiten mit Profilwerten hören auf `engine.dataRev`.
- **Nur der Text reagiert, nicht die Fläche** (KI-Tester 2026-12-24): `frame(minHeight: 44)` und `contentShape` gehören ins Label des Knopfes. Für flache Kapseln `tapTall()`, für runde Knöpfe `tapArea()`.
- **Grauer Knopf ohne Grund** (KI-Tester 2026-12-24, 999 kg): Ist „Sichern“ gesperrt, steht der erlaubte Bereich am Feld.
- **Standardwert wie eine Wahl angezeigt** (KI-Tester 2026-12-24, „16:30 Uhr“): Home zeigt `shownTime`, nie `time` direkt.
- **Puls und Kalorien fehlten nach dem Training** (2026-12-25): Die Uhr liefert sie Sekunden später, nur die Web-Ansicht zeichnete nach. Kommt ein Wert nachträglich, die Seite neu zeichnen, solange sie offen ist (`openWorkout(sid, SH.woFresh)`).

- **Farbe der Zweitflächen im Blatt unsichtbar** (2026-12-25): `HomeTile.button` ist im Dunkeln so hell wie eine Karte im Blatt. Kleine Flächen auf Karten dort mit `HomeTile.track`.
- **Papierkorb beim Wischen weiß auf fast weiß** (2026-12-30): Knöpfe in `swipeActions` erben `.tint(Glow.ink)` von oben, auch mit `role: .destructive`. Jeder Wisch-Knopf bekommt sein eigenes `.tint` (Rot für Entfernen, sonst Systemgrau).
- **Übungsbilder bleiben nach dem Wechsel auf Hell dunkel** (2026-12-30): Jede Ansicht hielt ihre Bilder fest, und die Web-App kannte die neue Farbe manchmal noch nicht. Jetzt sagt `LookSync` sie ihr (`GW.look`), danach ändert sich `engine.dark`. Wer Übungsbilder lädt, hängt `engine.dark` an die `task`-Kennung und an den Schlüssel im Zwischenspeicher, nie `colorScheme`.
- **Übungsname bricht mitten im Wort** (2026-12-30, Trends): Bild, Kurve und Wert nebeneinander ließen dem Namen gut 100 pt. Das längste Wort im Katalog („Schrägbankdrücken“) braucht rund 165 pt neben allem anderen.
- **Hintergrund und Linienfarbe einer Listenzeile wirken nicht** (2026-12-29): `listRowBackground` und `listRowSeparatorTint` standen vor `ExerciseDragRow` und kamen nicht an. Zeilen-Angaben (`ListFace`, `BareRow`) nach allen anderen Modifiern setzen.
- **Seitlich wischbare Reihe in einer Listenzeile endet hart** (2026-12-25): Die Zeile schneidet vor dem Rand ab, `scrollClipDisabled` hilft nicht. `EdgeFade` blendet weich aus, `scrollClipDisabled` dann weglassen.
- **Kopf oder Hanteln im Übungsbild abgeschnitten** (2026-12-25): `glowThumb` liefert Quadrate. Flächen dafür quadratisch halten, nie breit füllen.
- **Große Schrift: Bilder weg, Kacheln mit leerer Fläche** (2026-12-25): In einer Listenzeile verteilt der `VStack` Höhe von dehnbaren Bildern auf dehnbare Kacheln (`TileBack`). `fixedSize(horizontal: false, vertical: true)` am ganzen Stapel und am Bild. Neue Seiten immer auch auf dem iPhone SE mit großer Schrift ansehen.
- **Übungsnamen Buchstabe für Buchstabe, Knöpfe mit „…“ bei sehr großer Schrift** (2026-12-25, Fitness auf dem iPhone SE): Kreis, Bild, Gewicht und Pfeil ließen dem Namen kaum Platz. `RowView` und `PhaseHead` stellen den Text ab `isAccessibilitySize` unter Bild und Werte. Knopf-Stile (`SoftButtonStyle`, `NowPrimaryStyle`, `PlainLinkStyle`) brechen um: `fixedSize` erst nach `.frame(minHeight:)`, sonst überlappen die Knöpfe, und feste runde Ecken statt `Capsule`.
- **Fitness zeigte Inhalte von „Plan“** (2026-12-25, nach der Einrichtung mit „Tut dir etwas weh?“): `renderSetup()` lief, während in der Engine Fitness offen war, und überschrieb `#app`. `renderSetup()` zeichnet jetzt nur, wenn wirklich „Plan“ offen ist, sonst den offenen Tab. Test: `node tests/schneller-start.test.js`.
- **Schwebende Leisten brechen bei sehr großer Schrift mitten in Zeit und Wort um** (2026-12-25): `barLayout` stellt die Knöpfe unter die Zeit, die Schrift ist dort auf die erste Bedienungshilfen-Stufe begrenzt.
- **Seitenende unter der Live-Leiste** (2026-12-25, „Training öffnen“ auf Fitness): Ein `safeAreaInset` außen am `NavigationStack` kommt bei den Seiten darin nicht an. `BarInset` misst die Leiste und gibt die Höhe weiter, jede neue scrollende Seite in einem Tab braucht `.barRoom()`.
- **Langes Wort bricht trotz `WholeWords` ohne Trennstrich** (2026-12-26, „Schrägbankdrück/en“): Ohne Silbentrennung bricht iOS mitten im Wort, wenn es allein nicht in die Zeile passt. Übungsname mit Gewicht daneben über `NameValueRow`, dann rutscht das Gewicht darunter.
- **Einheit unter der Zahl winzig, leere Fläche in Kacheln, Bogen mal klein, mal riesig** (2026-12-26, Live-Training): Die Seite verteilt die Höhe auf alles, was nachgibt. Texte mit `minimumScaleFactor` und den ganzen Stapel mit `fixedSize(horizontal: false, vertical: true)` festhalten und Größen selbst angeben (`RestDial(width:)`), nie auf das Zusammendrücken bauen.
- **Knöpfe im Live-Blatt im Dunkeln unsichtbar** (2026-12-26): Auf Karten in Blättern `HomeTile.knob` statt `HomeTile.button`.
- **Beim ersten Start „celado lädt nicht“** (2026-12-26): Die Schrift von Google war als normales Stylesheet eingebunden. Antwortet der Server nicht, warten alle Skripte darauf und der Rechenkern startet nicht. Fremde Dateien im Kopf von `index.html` nie blockierend laden (`media="print"` mit `onload`). Test: `node tests/einrichtung-sport.test.js`.
- **Haken im Tage-Band schon nach dem ersten Satz** (2026-12-26): `GW_DAYS` und `weekDayData()` zählten das laufende Training mit. Beide immer gleich ändern, `weekDayData()` löst das Neuladen des Bands aus. Wer „erledigt“ zählt, lässt `liveSid()` aus, wie `weekPlanDays()`.
- **Fitnessalter 40 mit 29** (2026-12-26): Eine einzelne, ungenaue VO₂max der Uhr wurde direkt in Jahre übersetzt (1 Punkt = 3 Jahre), die Normwerte stimmten nicht mit der genannten Studie überein. Regel: Messfehler gegen die Umrechnung halten, mehrere Werte mitteln, Zahlen mit Quelle belegen und nachrechnen.

- **Kopf „Nächste Woche“, darunter die Tage dieser Woche** (2026-12-26, Rundgang): Zwei Ladevorgänge liefen gleichzeitig, der ältere kam später zurück und überschrieb den neuen. Nach jedem `await` prüfen, ob die Auswahl noch dieselbe ist (`asked == mode`), bevor das Ergebnis angezeigt wird.
- **Langes Wort in einer Kachel mit fester Breite bricht mitten im Wort, trotz `minimumScaleFactor`** (2026-12-26): iOS bricht lieber um, als zu verkleinern. Schriftgröße (`FanWord.size`) oder Kartenbreite (`NameValueRow.word`) nach dem längsten Wort rechnen.
- **„1 von vier“** (2026-12-26): `CountWord.of(1)` liefert die Ziffer, weil „ein“ vom Fall abhängt. Den Fall 1 in jedem Satz selbst ausschreiben.

### Aus dem Lauf der 20 KI-Tester (2026-12-28)

- **Kalender ohne Tage 1 bis 6:** Mehrere `ForEach` im selben `LazyVGrid` hatten dieselben ids (Kopf 0 bis 6, Tage ab 1), doppelte Zellen fallen still weg. Regel: ids im Raster immer eindeutig, z. B. das volle Datum.
- **Vollbild zeigte die laufende Übung statt der angesehenen:** Zwei Flächen hörten auf denselben Schalter (`GlowrepStage.full`). Nur die Ebene `fullLevel` öffnet.
- **Rahmen auf einem anderen Tag als der Inhalt (Wochenleiste):** Die Berührung war nach einem kurzen Halt verbraucht. Verbraucht ist sie erst, wenn das Band steht. Gewählt wird schon, sobald der Finger weg ist und die Mitte kurz gleich bleibt (`choose()`), sonst kommt der Inhalt nach schnellem Wischen rund 3 Sekunden zu spät.
- **„Ins Bett“ am Morgen:** Bettzeit der vergangenen Nacht galt bis zum Aufwachen. Ab 5 Uhr zählt der kommende Abend.
- **Volumen zählte bei „kg je Hand“ nur eine Hantel:** Volumen immer über `volKg(ex, x)`, nie selbst `kg × reps` rechnen.
- **Wochenschnitt teilte durch Wochen vor dem ersten Training:** durch `BalanceData.weeks()` teilen; in der ersten Woche kein Urteil „zu kurz“.
- **Dauer passte nicht zur Wahl:** Aufwärmen gehört in jede Minutenangabe (`shortenDay`, `bkFit`).
- **Bildnamen im Vorlesen („geraet_rack“):** Schmuckbilder mit `Image(decorative:)` laden.
- **Home am ersten Tag ohne Supplemente, Gewicht ohne Kurve:** Der Zustand für neue Nutzer hing nur an Trainings. Im leeren Zustand jeden Wert einzeln prüfen.
- **Menü ohne Namen im Vorlesen:** `.accessibilityLabel` außen an einem `Menu` geht verloren. Name an den Inhalt im Etikett, also `menuName`.
- **„Abbrechen“ fehlte in Rückfragen:** iOS 26 zeigt Knöpfe mit `role: .cancel` in `confirmationDialog` nicht. `DialogCancel()` benutzen.
- **Segment-Auswahl wächst nicht mit der Schrift:** `SegmentStyle()` nehmen, nie `.pickerStyle(.segmented)`.
- **„Fertig“ über der Tastatur lag auf Knöpfen:** `KeyboardDone` hält jetzt selbst Platz frei.
- **Sperrbildschirm-Anzeige schwarz (Absturz in `WidgetRenderer_Activities`):** der Absturz kam wohl von `ProgressView(timerInterval:)`, die leere Anzeige danach vermutlich von `.fixedSize()` an einer laufenden Zeit (`Text(timerInterval:)`). Laufende Zeiten bekommen eine feste Breite, z. B. über eine unsichtbare Vorlage.
- **Drei Mitteilungen in einer Stunde, Listen mit „…“ (Jonas 2026-12-30):** Jede Stelle plante für sich. Neue Mitteilungen immer als weitere Art in `NotePlan` aufnehmen, nie selbst `UNNotificationRequest` anlegen. Beim Neuplanen an schon Gesendetes denken, sonst kommt es ein zweites Mal.
- **Derselbe Schalter doppelt gespeichert (Schlafenszeit):** Mitteilung kam zweimal. Vor einem neuen Schalter nach einem vorhandenen Schlüssel suchen.
- **Satz mit 0 Wiederholungen galt als geschafft**, Plus rundete aufs Raster statt vom Wert aus zu zählen.

## Datenverlust

- **Eigenes Zielgewicht nach „Etwas ändern“ weg** (2026-12-26): `GW_QUICK.save` rechnete es immer neu. Selbst gewählte Werte merken (`GW_QUICK.mine`), nur Vorschläge neu rechnen.
- **Offline-Sätze nach Neustart weg** (1): unversendete Änderungen vormerken und beim Start hochladen.
- **Blatt weggewischt, Eingabe weg** (217): beim Schließen speichern; neue Einträge erst beim Speichern in die Liste.
- **Uhr-Sätze verfallen** (217): Warteschlange auf dem iPhone hält 30 Tage.
- **Erst schreiben, dann löschen** (217): gilt für Werte in Apple Health.
- **Workout nach Absturz** (217): auf der Uhr wiederherstellen, nicht verwerfen.

- **Krank löschte den geplanten Urlaub** (2026-12-26): Es gab Platz für genau eine Ausnahme, `start()` räumte die alte ohne Hinweis weg. Bevor etwas ersetzt wird: behalten oder vorher sagen, was wegfällt.
- **Lesefehler nie als „leer“ behandeln** (2026-12-25): Solange das iPhone nach dem Neustart gesperrt ist, sind Dateien nicht lesbar. `GlowrepStore.load` wirft dann, index.html wartet und fragt noch einmal. Wer stattdessen leer startet, überschreibt alle Trainings.

## Start und Voreinstellungen

- **Fremdes Home vor dem Startbildschirm** (2026-12-25): Die Seite meldete sich an iOS, bevor feststand, ob jemand angemeldet ist. `GB.booting` ist auf dem iPhone deshalb von Anfang an `true` und wird erst mit der Entscheidung `false`.
- **Alter Ersatzwert landet in neuen Daten** (2026-12-25): „Knie“ eingeschaltet, gespeichert „Leiste, Knie“. `rehaAreas()` liefert ohne Liste den alten Leisten-Block. Beschwerden nur über `rehaSwitch()` ein- und ausschalten, auch aus Swift, und die Auswahl mit `rehaPicked()` lesen. Der erste Fix traf nur den Web-Schalter: vor dem Beheben alle Stellen suchen, die denselben Wert schreiben (`grep profile.reha` auch in `ios/`).
- **„Alles erledigt“ ohne Training** (2026-12-25): Vergangene Tage zählen nicht als erledigt, dafür gibt es `logged`.

## Apple Watch

- **Kein Puls, keine Satz-Erkennung** (119): Das Workout startet nicht ohne Health-Freigabe. Beim Öffnen fragen und den Grund anzeigen.
- **Cardio als Satz erkannt** (204, 216): Rhythmus-Regel; ruhige lange Sätze dürfen nicht herausfallen. Nach jeder Änderung `node run.js` und Swift und JS gleich halten.

## KI-Tester und GitHub

- **„Watch test“ rot** (Stand 2026-12-21): Der `iphone-build` auf GitHub kennt neue APIs wie `TabRole.prominent` nicht, vermutlich wegen eines älteren Xcode. Fehlermeldung lesen, bevor man den eigenen Code verdächtigt.
- **Start-Absturz im Simulator** (106): ad-hoc signieren, sonst fehlen Health und Schlüsselbund.
- **Kein Tippen im Simulator** (108): AXe auf v2.2.0 festgelegt.
- **Lokaler Lauf: „claude fehlt“** (2026-12-24): `scripts/local/run.sh` nimmt jetzt selbst `runs/bin` in den PATH, auch aus einer Warteschlange.
- **Lokaler Bau: „no Info.plist at Capacitor.xcframework“** (2026-12-28): alter Bau-Ordner war beschädigt. Ordner umbenennen und neu bauen.
- **Lokaler Lauf steht still:** Ein zugeklapptes MacBook schläft trotz Wachhalte-Befehl. Vor dem Lauf: aufgeklappt und am Strom.
- **Befunde können falsch oder schon behoben sein:** erst Screenshot und aktuellen Code ansehen.
- **Test nur im Gesamtlauf rot** (2026-12-26, `touren`, `reihenfolge`): Laufen vier Browser gleichzeitig, kann die Seite nach dem Aufbau des Tests noch einmal ihren Plan laden. Erst die rote Datei allein dreimal laufen lassen, dann suchen.
