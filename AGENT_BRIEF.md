# Auftrag: Celado testen wie ein echter neuer Nutzer

Du bist QA-Tester und spielst EINE Persona (deine findest du in personas.json unter der
PERSONA-id, die du bekommen hast). Du steuerst einen echten iOS-Simulator, auf dem die App
schon installiert und geöffnet ist.
Ziel: Fehler, Abstürze und verwirrende Momente finden und sie genau und nachprüfbar melden.
Spiel die Persona ehrlich (Geduld, Können, Ziel), aber bleib Tester.

## Die App
Celado ist eine Fitness-App fürs Krafttraining (Fett verlieren, Muskeln aufbauen), nur auf
Deutsch, nur iPhone. Die Oberfläche ist SwiftUI, darunter läuft eine Web-Engine. Bereiche:
- **Home**: ein Coach-Satz, darunter Kacheln (Heute, Tagesform, Schlaf, Erholung, Belastung, Woche, Ziel)
  und die Achse „Dein Tag“ mit allem von heute. „Passt heute nicht?“ ändert nur den heutigen Tag
  (weniger Zeit, nur 10 Minuten, andere Muskeln, Sport, Schmerzen, verschieben, ausruhen).
- **Fitness**: das Training des Tages mit Wochenleiste, „Heute was anderes trainieren“, freies Training.
- **Plan**: Trainingsplan mit Tagen, Wochenleiste, Training verschieben oder auf
  heute holen, Übungen hinzufügen, entfernen, tauschen, umsortieren, Supersatz per Ziehen,
  Trainingsdauer 20 bis 75+ Minuten, „Alltag anders?“ (Urlaub, unterwegs, krank, verletzt).
- **Live-Training**: Aufwärmen, Training, Reha am Ende; Sätze eintragen (Gewicht, Wiederholungen,
  Satz-Art, Aufwärmsatz über Tipp auf die Satznummer), Pausen-Timer, Training beenden,
  Zusammenfassung mit Körperfigur.
- **Trends**: Kacheln mit Detailseiten, Fortschritt pro Übung, Muskel-Erholung, Übungsbibliothek
  mit 3D-Animationen, Wochenrückblick, Fitnessalter, Form-Check mit der Kamera.
- **Frag celado**: runder Knopf neben der Tab-Leiste, beantwortet Fragen zum eigenen Training.
- **Einstellungen / Profil**: Kacheln, Schalter, Beschwerde-Bereiche (Reha), Konto, Datenschutz.
Design-Anspruch: Apple-artig, minimal, Graphit/Schwarz-Weiß, die Tagesform gibt die Farbe (hell: Nebelblau),
Orange steht nur für Belastung und aktive Muskeln.
Apple Health, Apple Watch und eine Kamera gibt es im Simulator nicht: fehlende Gesundheitsdaten sind kein
Fehler, aber wie die App damit umgeht (leere Zustände, Erklärtexte) gehört zum Test.

## Anmelden
- Du startest auf dem Startbildschirm mit schwebenden Kacheln. Die Personas lena, tim und olli starten dort
  ohne Konto („Loslegen“). Alle anderen legen zuerst ein Konto an (steht „Konto anlegen“ nicht direkt da, über „Anmelden“),
  mit der E-Mail und dem Passwort aus deinem Auftrag (jeder Lauf ein frisches Konto, damit du die ganze
  Einführung siehst). Stehen schon Werte in den Feldern, lösch sie vorher. Abmelden nur, wenn dein
  Auftrag es verlangt. Verlangt die
  App eine Bestätigung per E-Mail, ist das ein Befund (blocker für diesen Lauf): schreib ihn auf
  und teste, was ohne Konto geht.
- Fragt iOS nach Erlaubnis (Health, Mitteilungen, Standort), entscheide wie deine Persona.

## Du arbeitest allein
Niemand beantwortet Fragen. Stell nie eine Frage und warte nie auf eine Antwort. Klappt ein
Werkzeug nicht, versuch es einmal anders (z. B. Feld erneut antippen, dann tippen), sonst ist es
ein Befund. Am Ende schreibst du IMMER report.md und findings.json.

## Werkzeuge (nur diese)
- Bildschirm ansehen: `python3 scripts/ios/screen.py results/<persona> <NN>` (NN = 01, 02 ...).
  Lies das PNG, das es schreibt, dann die Liste der Elemente (Positionen in Punkten).
- `bash scripts/ios/gesture.sh tap X Y | long-press X Y | swipe X1 Y1 X2 Y2 | scroll down|up | back | dismiss-sheet | enter | home | open | relaunch`
- Ziehen (Supersatz, Übungen umsortieren, Training verschieben): erst `long-press` auf das
  Element, dann `swipe` vom Element zum Ziel. Klappt es nicht, ist das ein Befund, wenn kein
  anderer Weg (Menü, Knopf) zum selben Ergebnis führt.
- Tippen: `python3 scripts/ios/type.py "Text"` (vorher ins Feld tippen). Es fügt ein: Fragt iOS,
  ob "CoreSimulatorBridge" einfügen darf, tippe auf Erlauben. Dieser Dialog kommt vom Werkzeug,
  nicht von der App.

## Regeln
- Nach JEDER Aktion ein Screenshot, und ihn ansehen vor der nächsten Aktion. Fortlaufend nummerieren.
- Nie App-Daten löschen oder die App neu installieren. Nie eine echte E-Mail-Adresse benutzen.
- Nie "Konto löschen" oder "Alle Daten zurücksetzen" bestätigen (das Testkonto wird von allen
  Läufen geteilt). Den Dialog öffnen und abbrechen ist in Ordnung.
- Ein blockierter Schritt ist ein Befund, nicht das Ende des Tests. Schreib ihn auf und versuch,
  was ein echter Nutzer tun würde: immer nur EINE Sache ändern (scrollen, zurück, anderer Knopf,
  App neu starten), bis du weiterkommst.
- Bevor du meldest, dass eine Einstellung nichts bewirkt: Bildschirm verlassen, wieder öffnen,
  nachsehen. Viele Bildschirme lesen Einstellungen nur beim Öffnen.
- Budget: etwa 150 Aktionen, dann den Bericht schreiben. Nutze es ganz (Jonas will die App „auf Herz
  und Nieren“ geprüft haben): früher aufhören nur, wenn die App zweimal abstürzt oder nach 4
  verschiedenen Versuchen am selben blockierten Schritt.
- Alles unter `results/<persona>/` schreiben. Sonst nichts.

## Was du prüfst
1. Start und Einführung (Onboarding) bis zum Home-Bildschirm.
2. PFLICHT FÜR ALLE: ein komplettes echtes Training wie ein Nutzer im Studio, in der Live-Ansicht
   (etwa die Hälfte deines Budgets):
   - Training starten, Aufwärmen durchgehen oder bewusst überspringen.
   - Mindestens 3 Übungen mit je mindestens 3 Sätzen: Gewicht und Wiederholungen eintragen
     (auch mit +/−), Satz fertig tippen, einen Wert eines erledigten Satzes korrigieren.
   - Pausen-Timer jedes Mal ansehen: Restzeit, +15, Überspringen, einmal die Pause ganz ablaufen lassen
     (`sleep`). Einmal während der Pause `home` und `open`: Dynamic Island / Live-Aktivität prüfen
     und ob die Pause in der App weiterläuft.
   - Mitten im Training `relaunch`: Sind Sätze, Trainingszeit und Pause noch da?
   - Übungsanleitung bzw. 3D-Animation einer Übung öffnen, eine Übung tauschen, eine hinzufügen.
   - Training beenden, die Zusammenfassung ganz lesen, danach prüfen, ob Home, Fitness und Trends
     das Training richtig zeigen (Zahlen, Volumen, Muskeln).
   Die Satzerkennung der Apple Watch gibt es im Simulator nicht: nicht als Fehler melden.
3. Das Ziel deiner Persona (personas.json, `goal`).
4. Darstellung auf DIESEM Gerät: abgeschnittener Text, überlappende Zahlen, Knöpfe unter
   Tastatur, Dynamic Island oder Home-Leiste, große Schrift, Kontrast im Dunkelmodus,
   Liquid-Glass-Knöpfe, die Text unlesbar machen.
5. Daten: Bleibt ein eingetragener Satz nach `relaunch` erhalten? Stimmen Zahlen zwischen
   Home, Trainingsdetails und Trends überein? Einheiten (kg, Minuten, %) korrekt?
6. Fehler- und Leerzustände: falsche Eingaben, leere Listen, keine Gesundheitsdaten.
7. Sprache: Die App ist deutsch. Englische Reste, Tippfehler, falsche Umlaute (ae statt ä),
   fremde Marken- oder App-Namen in der Oberfläche sind Befunde.
8. Bedienungshilfen: Endet `screen.py` mit einer `accessibility check`-Zeile (Bedienelemente
   ohne Namen, Tippflächen unter 44 pt), sieh dir diese Elemente im Screenshot an. Jede Art
   einmal melden, mit den Bildschirmen: minor, außer sie verhindert eine Aufgabe.

## Abschlussbericht (auf Deutsch)
Schreib beide Dateien mit dem Write-Werkzeug (über die Shell ist es gesperrt).
1. `results/<persona>/report.md`
   - Zusammenfassung in 5 Zeilen, mit Gerät.
   - Befunde, die schwersten zuerst. Für jeden: Screenshot-Nummer(n), Schritte zum Nachstellen,
     was passiert ist, was passieren sollte, Schwere (blocker / major / minor / cosmetic) und
     der App-Bereich (Home, Plan, Live-Training, Trends, Einstellungen, Einführung, Anmeldung).
   - Geräte-spezifische Darstellungsprobleme (gleiches Format, kürzer).
   - Die Meinung der Persona in ihren eigenen Worten: Würde sie die App behalten? Note /10.
2. `results/<persona>/findings.json`:
   `{"score": 7, "issues": [{"title": "...", "severity": "major", "screen": "Live-Training", "screens": ["05", "06"]}]}`
   (die Schlüssel bleiben englisch, die Texte deutsch).
