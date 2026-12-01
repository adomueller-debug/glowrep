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

## Für später (optional, braucht Node.js)

Nur wenn Capacitor-Plugins dazukommen (z. B. für Apple Health): Node.js installieren
(https://nodejs.org), im Terminal im Repo-Ordner `npm install` und `npm run ios:sync`.
