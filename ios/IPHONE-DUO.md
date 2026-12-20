# Celado auf dem iPhone Duo („Made for iPhone Duo“)

Stand: 20.12.2026. Quellen: developer.apple.com/iphone-duo/prepare und Apple-News vom 22.10.2026.

## Was Apple verlangt

1. **Mit Xcode 27.1 (iOS 27.1 SDK) bauen.** Ältere SDKs: die App läuft aufgeklappt nur in einem kleineren, mittigen Fenster
   (iOS 26 SDK) oder lässt rechts Platz für die Statusleiste (iOS 27 SDK). Erst mit 27.1 füllt sie das ganze Display,
   Tab-Leisten stehen dann senkrecht unter der Statusleiste.
2. **Layout nach verfügbarer Größe, nicht nach Gerätetyp/Ausrichtung.** Kein `UIScreen.main.bounds`, kein
   `userInterfaceIdiom`, keine festen iPhone-Höhen. (Celado: geprüft, nichts davon im Code.)
3. **Badge im App Store:** kommt, sobald in App Store Connect **iPhone-Duo-Screenshots** hochgeladen sind.
   Größen: innen 2007 × 2853 (oder quer 2853 × 2007), außen 1398 × 2034 (oder 2034 × 1398).
   Ab April 2027 sind Duo-Screenshots für neue Einreichungen Pflicht.

## Was im Code dafür gemacht ist

- Inhalt höchstens ~720 pt breit und mittig (`readableWidth()`), jetzt auch auf allen Trends-Detailseiten.
- Waagrechte Leisten (Muskel-Ringe, Kategorien, Trainingskarten, Reha-Bereiche) erben diese Ränder nicht.
- Pausen-/Live-Leiste sitzt als Einschub unten im Tab-Inhalt statt mit festen 92 pt über einer unten liegenden Tab-Leiste.
- Drehen: normale iPhones bleiben Hochformat; ab 560 pt kürzerer Fensterseite (Duo innen) jede Lage außer kopfüber
  (`WideScreen` in `GlowrepNative.swift`, Info.plist listet dafür Quer links/rechts).

## Schritte auf dem Mac

1. Xcode 27.1 installieren (braucht macOS Tahoe 26.6 oder neuer).
2. In GitHub Desktop pullen, `ios/App/App.xcworkspace` öffnen, im Simulator **iPhone Duo** starten.
3. Auf- und zuklappen, drehen, jede Seite ansehen (Home, Fitness mit laufendem Training, Trends + Details, Plan,
   Einstellungen). Fehler mit Screenshot melden.
4. Screenshots im Duo-Simulator machen (innen und außen), Build-Nummer erhöhen, Archive, hochladen.
5. In App Store Connect bei der Version unter „iPhone Duo“ die Screenshots hochladen und einreichen.

## Zwei Spalten aufgeklappt (Entwurf A „Liste und Detail“, Jonas 2026-12-20)

Ab 800 pt Fensterbreite (Duo innen quer) teilt `WideSplit` (GlowrepNativeViews.swift) die Seite: links ca. 46 % die
gewohnte Seite, rechts das Detail in einem eigenen Navigationsstapel (`WidePane`). Schmaler ändert sich nichts.

- Home: rechts Schlaf/Erholung/Belastung (anfangs Erholung). Pillen, Kacheln und „Dein Tag“ nutzen `CoachLink`,
  das aufgeklappt rechts öffnet statt eine neue Seite zu schieben. Kalender-Tag ebenso.
- Trends: Kachel antippen öffnet die Detailseite rechts (anfangs Training).
- Fitness: läuft ein Training, steht der Trainings-Dialog rechts statt als Blatt; die Live-Leiste entfällt dort.
  Live-Leiste in einem anderen Tab antippen wechselt zu Fitness.
- Plan: noch eine Spalte (die Unterseiten kommen aus der Web-Engine).
