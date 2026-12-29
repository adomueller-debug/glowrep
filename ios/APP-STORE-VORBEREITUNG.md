# celado: Vorbereitung für den App Store

Stand 2026-12-29. Oben steht, was fertig ist, darunter, was noch fehlt. Einreichen macht Jonas selbst.
Quelle für Apples Regeln: App Store Connect Help und „Upcoming Requirements“ (developer.apple.com), gelesen am 2026-12-29.

## Fertig

- **App:** Version 1.0, nur iPhone (mit Apple Watch und Widget), Symbole 1024 × 1024 ohne Transparenz, Begründung für jede Erlaubnis, `ITSAppUsesNonExemptEncryption` = nein.
- **Datenschutz-Dateien** (`PrivacyInfo.xcprivacy`) für App, Widget und Uhr, passend zu den Angaben unten.
- **Server (Supabase, geprüft 2026-12-29):** „Konto löschen“, Anmeldung ohne Einladungscode und Zugriff nur auf eigene Daten sind eingerichtet. Region Irland (eu-west-1).
- **Datenschutzerklärung:** https://adomueller-debug.github.io/glowrep/datenschutz.html (gehört in „Datenschutzrichtlinie-URL“).
- **Texte** für Name, Untertitel, Suchbegriffe, Werbetext, Beschreibung und Prüfhinweis liegen im Projekt „Gym“ („Texte zum Start von celado“). Alle Längen passen. „Neu in dieser Version“ gibt es bei der ersten Version noch nicht.

## Fehlt noch, Entscheidung oder Angabe von Jonas

1. **Apple Developer Program** (99 US-Dollar im Jahr), falls noch nicht aktiv. Danach in App Store Connect die App mit der Bundle-ID `com.adomueller.glowrep` anlegen. Die Bundle-ID lässt sich nach dem ersten Upload nicht mehr ändern.
2. **Händlerstatus (EU, Digital Services Act):** Ohne Angabe keine App in der EU. Apple zeigt bei Händlern Adresse, Telefonnummer und E-Mail öffentlich. Einschätzung: eher „Händler“, weil Pro geplant ist und celado beworben wird. Einzelpersonen dürfen bei Apple ein Postfach angeben, für ein deutsches Impressum genügt es nicht. Bereitlegen: Adressnachweis und eine Nummer, die Codes empfängt. Entscheidet Jonas.
3. **Medizinprodukt, ja oder nein:** Pflichtangabe für „Gesundheit und Fitness“ (App Store Connect → App Compliance). Mit den heutigen Reha-Übungen (Dosis, Stufen, Krankheitsnamen, Schmerz-Ampel) ist „Nein“ riskant: Die EU-Leitlinie MDCG 2019-11 Rev. 1 nennt persönliche Reha-Übungen gegen Schmerzen als Beispiel für ein Medizinprodukt, und ein Hinweis „ersetzt keine Beratung“ ändert das laut BfArM nicht. Vor dem Einreichen entscheidet Jonas, ob Reha zum Start ausgeblendet oder fachlich geprüft wird.
4. **Altersfreigabe:** Fragebogen ausfüllen. Die Datenschutzerklärung nennt 16 Jahre.
5. **Support-Seite mit Kontakt:** Pflicht. Sie muss eine echte Kontaktmöglichkeit zeigen. Entwürfe für „Hilfe und Kontakt“ und „Impressum“ liegen im Projekt „Gym“, es fehlen Domain und Kontaktdaten. Danach auch die E-Mail in `datenschutz.html` ersetzen.
6. **E-Mail-Versand:** Neue Konten werden sofort bestätigt, eine Bestätigungs-Mail gibt es nicht (geprüft 2026-12-29). „Passwort vergessen“ braucht aber einen eigenen Versand: Der eingebaute schickt nur an Mitglieder der eigenen Organisation. Nachsehen und eintragen unter Authentication → Email → SMTP Settings, danach mit fremder Adresse testen und den Dienst in `datenschutz.html` nennen. „Confirm email“ erst einschalten, wenn die KI-Tester echte Adressen haben.
7. **Supabase Pro** (kostet monatlich): Das Projekt läuft im kostenlosen Tarif. Der pausiert bei längerer Nichtnutzung und hat keine automatischen Backups.

## Fehlt noch, macht der nächste Durchgang

- **Echte Bildschirmaufnahmen**, sobald das Aussehen feststeht, nur mit Beispielwerten, ohne Transparenz:

| Gerät | Größe in Pixeln (hochkant) | Pflicht |
| --- | --- | --- |
| iPhone 6,3 Zoll (z. B. iPhone 18 Pro) | 1206 × 2622 oder 1179 × 2556 | ja |
| iPhone 6,9 Zoll (z. B. iPhone 18 Pro Max) | 1320 × 2868, 1290 × 2796 oder 1260 × 2736 | empfohlen |
| iPhone Duo, außen und innen | 1398 × 2034 und 2007 × 2853 | ab April 2027 mit iOS-27.1-SDK oder neuer |
| Apple Watch (eine Größe für alle) | z. B. 416 × 496 (Series 12) | ja, wegen der Watch-App |

  Der Start ist am 13.04.2027 geplant. Die Duo-Bilder gehören deshalb dazu, siehe `ios/IPHONE-DUO.md`.
- **TestFlight:** Archive in Xcode, hochladen, zuerst intern testen, dann die Testgruppe.
- **Vor dem Einreichen:** Build-Nummer erhöhen, jeden Satz der Beschreibung einmal in der App nachprüfen.

## Datenschutz-Angaben in App Store Connect („App-Datenschutz“)

Gesammelt (nur mit Konto) und mit dem Nutzer verknüpft, nur für „App-Funktionalität“, kein Tracking:

- Kontaktinformationen: E-Mail-Adresse
- Gesundheit und Fitness: Gesundheit, Fitness
- Nutzerinhalte: andere Nutzerinhalte (Notizen)
- Kennungen: Nutzer-ID

Ändert sich hier etwas, auch `ios/App/App/PrivacyInfo.xcprivacy` und `datenschutz.html` anpassen.

## Für die Prüfung durch Apple

- celado läuft ohne Konto. Ein Testkonto zeigt nur den Abgleich: neues Konto mit eigenem Passwort anlegen, ein, zwei Trainings eintragen, Zugang in „App-Prüfungsinformationen“ eintragen (nie ins Repo) und während der Prüfung nicht löschen.
- Konto löschen: iPhone-App → Initialen-Knopf oben rechts → Profil → ganz unten „Konto löschen“ (nur sichtbar, wenn man angemeldet ist).
