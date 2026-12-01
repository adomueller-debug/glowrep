# Glowrep als iPhone-App (Xcode auf dem Mac)

Die iOS-App und die Web-App nutzen **dieselben Dateien**. Die App holt sich bei jedem
Build in Xcode automatisch die aktuelle Web-App (`index.html` usw. aus dem Hauptordner
dieses Repos). Ändert Claude die Web-App, holst du dir die Änderung mit einem Klick
und drückst in Xcode auf ▶.

## Einmalig einrichten (ca. 30 Minuten, das meiste ist Download)

1. **Xcode** aus dem Mac App Store installieren und einmal öffnen. Wenn Xcode fragt,
   welche Plattformen du willst: **iOS** anhaken.
2. **GitHub Desktop** installieren (https://desktop.github.com), mit deinem GitHub-Konto
   anmelden, dann *File → Clone Repository → adomueller-debug/glowrep*.
   Merk dir den Ordner (z. B. `Dokumente/GitHub/glowrep`).
3. Im Finder in diesen Ordner gehen und **`ios/App/App.xcodeproj`** doppelklicken.
   Xcode lädt beim ersten Öffnen das Capacitor-Paket herunter (unten links siehst du
   den Fortschritt, 1–2 Minuten).
4. **Apple-ID in Xcode:** *Xcode → Settings → Accounts → +* → Apple ID. Dafür reicht
   deine normale Apple-ID, **die 99 $ brauchst du erst für TestFlight und den App Store.**
5. Links im Projekt auf **App** (blaues Symbol ganz oben) → Reiter
   **Signing & Capabilities** → bei *Team* deine Apple-ID („Personal Team“) wählen.
   Falls Xcode meldet, dass der *Bundle Identifier* schon vergeben ist, hänge etwas an,
   z. B. `com.adomueller.glowrep.jonas`.

**Dein Team wird lokal gemerkt:** Beim ersten ▶ nach dem Auswählen speichert Xcode dein Team in
`ios/App/Team.xcconfig`. Die Datei liegt nur auf deinem Mac und nicht im Repo. Danach in GitHub Desktop
die Änderung an `project.pbxproj` verwerfen (Rechtsklick → *Discard Changes*). Das Team bleibt trotzdem
gewählt, und künftige Pulls laufen ohne Fehler. Meldet Xcode „Update to recommended settings“,
einfach auf *Don't Show Again* klicken, die Einstellungen sind schon im Projekt.

## Auf dein iPhone spielen

1. iPhone per Kabel an den Mac, entsperren, „Diesem Computer vertrauen“ bestätigen.
2. Auf dem iPhone **Einstellungen → Datenschutz & Sicherheit → Entwicklermodus** einschalten
   (iPhone startet neu).
3. In Xcode oben in der Mitte dein iPhone als Ziel auswählen und **▶ (Run)** drücken.
4. Beim allerersten Mal: auf dem iPhone **Einstellungen → Allgemein → VPN & Geräteverwaltung**
   → deine Apple-ID → **Vertrauen**. Dann nochmal ▶.

Ohne iPhone geht es auch im **Simulator**: oben statt deinem iPhone z. B. „iPhone 17“ wählen.

> Mit der kostenlosen Apple-ID läuft die App **7 Tage**, danach einfach wieder ▶ drücken.
> Mit dem bezahlten Developer-Account (99 $/Jahr) fällt das weg, und es kommen TestFlight
> und der App Store dazu.

## Updates holen (der normale Ablauf)

1. **GitHub Desktop** öffnen → oben **Fetch origin**, dann **Pull origin**.
2. In Xcode **▶** drücken. Fertig, die App hat jetzt denselben Stand wie die Web-App.

Im Build-Protokoll steht dabei „Glowrep Web-App kopiert: …“.

## Was du in Xcode änderst und was hier im Projekt

| Was | Wo |
| --- | --- |
| Aussehen, Übungen, Pläne, Animationen, alles in der App selbst | **Web-App** (sag es Claude), kommt automatisch in beide |
| App-Name unter dem Icon, Icon, Startbildschirm, Version | Xcode |
| Native Funktionen (Apple Health, Mitteilungen, Widget) | Xcode / Swift, nur iPhone-App |

**Wichtig:** Den Ordner `ios/App/App/public` nicht von Hand bearbeiten. Er wird bei jedem
Build mit der Web-App überschrieben.

Eigene Änderungen in Xcode speicherst du über GitHub Desktop: unten links eine kurze
Beschreibung eintragen → **Commit** → **Push origin**. Sie betreffen nur den Ordner `ios/`
und ändern an der Web-App nichts.

## Neue Ansicht: die ganze App in SwiftUI

Seit diesem Update zeichnet iOS die **komplette App selbst**: echte Tab-Leiste, große Titel, Listen wie in der
Einstellungen-App, Sheets zum Wegwischen, Schalter, Auswahlmenüs, Wischen zum Tauschen/Entfernen und ab iOS 26
Buttons aus Liquid Glass. Die Web-App läuft unsichtbar dahinter weiter und liefert Inhalt und Logik
(`GlowrepNative.swift`, `GlowrepNativeViews.swift`). Änderungen an der Web-App landen also weiterhin automatisch
in der iPhone-App.

- **Umschalten:** In der App ganz unten unter *Ziele → Bisherige Ansicht verwenden*, zurück über
  **Einstellungen (iPhone) → Glowrep → Neue Ansicht**.
- Einführung, Apple-Health-Frage und die 3D-Vollbildansicht zeigen kurz die Web-Ansicht.
- Die App braucht jetzt **iOS 17 oder neuer**.
- Fehler beim Bauen in Xcode? Screenshot der roten Meldung an Claude schicken.

## Was in der iPhone-App nativ ist

- **Tab-Leiste** (Training, Fortschritt, Ziele): echte iOS-Leiste aus `ios/App/App/GlowrepTabs.swift`.
  Mit **Xcode 26** und **iOS 26** bekommt sie automatisch Apples Liquid-Glass-Look. Die Web-App
  blendet ihre eigene Leiste in der iPhone-App aus, im Browser bleibt sie wie gehabt.
- **Vibration (Haptik)** bei Tipps läuft in der App über den echten Taptic-Motor.
- **Buttons unten in der Übungs-Ansicht** („Nächste Übung“, „Fertig“, Zurück-Pfeil) sind echte
  iOS-Buttons (`GlowrepButtons.swift`), ab iOS 26 aus Liquid Glass.
- **Rückfragen beim Löschen** (Training entfernen, Sportart entfernen, alle Daten zurücksetzen)
  kommen als natives iOS-Menü von unten.
- **Apple Health** (`GlowrepHealth.swift`): nach dem Einrichten bzw. beim ersten Start fragt die App
  einmal, ob sie sich verbinden soll. Danach: jedes beendete Training wird als Workout
  (Krafttraining) gespeichert, dein eingetragenes Gewicht landet in Health, und Gewichte aus
  Health (z. B. von deiner Waage) übernimmt Glowrep. Später ein- oder ausschalten: *Ziele → Apple Health*,
  Freigaben ändern: Health-App → Profilbild → Apps → Glowrep.

### Apple Health in Xcode

Die Berechtigung (HealthKit) ist im Projekt schon eingetragen. Nach dem Pull einmal prüfen:
*App → Signing & Capabilities*: dort steht **HealthKit**, und bei *Team* ist deine Apple-ID gewählt.
Meldet Xcode, dass dein „Personal Team“ HealthKit nicht unterstützt, entferne HealthKit dort
vorerst mit dem Papierkorb-Symbol. Die App läuft dann ohne Health weiter, und mit dem
bezahlten Developer-Account fügst du es wieder hinzu (*+ Capability → HealthKit*).

### Supplement-Mitteilungen

Zu jeder Uhrzeit, die du in *Ziele → Supplements* einträgst, schickt das iPhone eine echte
Mitteilung, auch wenn Glowrep geschlossen ist (`GlowrepExtras.swift`). Beim ersten Mal fragt iOS,
ob Glowrep Mitteilungen senden darf. In der Mitteilung (lange drücken oder nach unten ziehen)
tippst du **Genommen** oder **In 15 Minuten erinnern**. Abgehakt wird beim nächsten Öffnen der App
übernommen. Ein- und ausschalten: *Ziele → Supplements → Mitteilungen*. Geplant wird für die
nächsten bis zu 14 Tage, das frischt die App bei jedem Öffnen auf.

### Puls aus Apple Health

Glowrep liest Puls, aktive Kalorien und Ruhepuls (beim nächsten Start fragt iOS einmal nach den
neuen Freigaben). Den Puls im Training misst praktisch nur die **Apple Watch**: starte auf der Uhr
das Workout **Krafttraining** und hake in Glowrep wie gewohnt die Sätze ab. Glowrep ordnet jedem
Satz den höchsten Puls zu und misst, wie stark er in der Minute danach fällt (Erholung). Zu sehen:
in der Übung („Puls bei dieser Übung“), in der Zusammenfassung nach dem Training und im
Fortschritt. Hat die Uhr das Training schon als Workout gespeichert, legt Glowrep kein zweites an.

**Erholung:** Glowrep liest außerdem Schlaf, Herzfrequenzvariabilität (HRV) und Schritte. Auf der
Training-Seite steht jeden Tag ein kurzer Hinweis (gut, normal oder wenig erholt), berechnet aus dem
Schlaf der letzten Nacht und deiner HRV und deinem Ruhepuls im Vergleich zu den letzten 30 Tagen.
Im Fortschritt siehst du unter „Puls & Erholung“ die Wochenwerte.

## Widgets (Home- und Sperrbildschirm)

Drei Widgets: **Heutiges Training**, **Wochenfortschritt** und **Supplements** (zum Abhaken direkt
im Widget). Sie stecken im Ziel `GlowrepWidgetExtension` (Ordner `ios/App/GlowrepWidget`).

Damit App und Widget Daten teilen, gibt es zwei Wege. Die Einstellung steht in der Datei
**widgets.xcconfig** (in Xcode links ganz oben, unter dem blauen Projekt „App“):

- `GLOWREP_WIDGETS = 0`: aus. Die App läuft, die Widgets zeigen nur einen Hinweis.
- `GLOWREP_WIDGETS = 2`: **gemeinsamer Schlüsselbund**. Das ist der Weg fürs kostenlose Apple-Konto.
- `GLOWREP_WIDGETS = 1`: App Group. Das geht erst mit dem bezahlten Konto (99 $). Mit dem
  kostenlosen Konto meldet Xcode „Entitlement com.apple.security.application-groups not found“.

Eingestellt ist **2** (Schlüsselbund), das klappt mit dem kostenlosen Konto. Mit dem bezahlten
Konto kannst du auf 1 wechseln, nötig ist das aber nicht.

Widget hinzufügen: Home-Bildschirm lange drücken, oben links **Bearbeiten → Widget hinzufügen**,
nach „Glowrep“ suchen. Öffne Glowrep einmal, dann erscheinen deine Daten im Widget.

Symbole der Tabs ändern: in `GlowrepTabs.swift` oben bei `tabs` den Namen eines SF Symbols
eintragen (kostenlose App „SF Symbols“ von Apple zeigt alle Namen).

## Für später (optional, braucht Node.js)

Nur wenn Capacitor-Plugins dazukommen (z. B. für Apple Health): Node.js installieren
(https://nodejs.org), im Terminal im Repo-Ordner `npm install` und `npm run ios:sync`.
