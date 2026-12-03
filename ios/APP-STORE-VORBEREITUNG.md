# Glowrep: Vorbereitung für den App Store

Diese Schritte machst du einmal selbst. Alles andere ist im Code erledigt.

## 1. Supabase (im Browser, supabase.com → dein Projekt)

1. **SQL Editor** öffnen und nacheinander ausführen (Inhalt der Datei reinkopieren, dann "Run"):
   - `supabase/konto-loeschen.sql`: damit funktioniert "Konto löschen" in App und Web.
   - `supabase/offen-fuer-alle.sql`: damit braucht niemand mehr einen Einladungscode.
2. **Region nachsehen**: Project Settings → General. Die Region (z. B. "Central EU (Frankfurt)") gehört in die Datenschutzerklärung.
3. **Upgrade auf Pro** (25 $ im Monat, Organization → Billing): Sehr zu empfehlen. Sonst wird das Projekt nach einer Woche ohne Nutzung pausiert, und es gibt keine automatischen Backups.
4. **Eigener E-Mail-Versand** (Authentication → Emails → SMTP Settings): Ist nötig, damit fremde Nutzer Bestätigungs- und Passwort-Mails bekommen. Zum Beispiel mit Resend oder Brevo (beide für den Anfang kostenlos). Claude richtet das gern mit dir ein.

## 2. Datenschutzerklärung fertig machen

In `datenschutz.html` sind die gelb markierten Stellen noch Platzhalter: Name, Adresse, Kontakt-E-Mail und die Supabase-Region. Nach dem Ausfüllen ist sie erreichbar unter
https://adomueller-debug.github.io/glowrep/datenschutz.html

Diese Adresse trägst du in App Store Connect bei "Datenschutzrichtlinie-URL" ein.

## 3. Test-Konto für den Apple-Prüfer

1. In der App ein neues Konto anlegen, zum Beispiel `review.glowrep@…` mit einem eigenen Passwort.
2. Ein, zwei Trainings eintragen, damit der Prüfer etwas sieht.
3. In App Store Connect bei der Version unter "App-Prüfungsinformationen" → "Anmeldung erforderlich" E-Mail und Passwort eintragen.
4. Dieses Konto nicht löschen, solange die Prüfung läuft.

## 4. Datenschutz-Angaben in App Store Connect ("App-Datenschutz")

Gesammelt und mit dem Nutzer verknüpft, nur für "App-Funktionalität", kein Tracking:

- Kontaktinformationen: E-Mail-Adresse
- Gesundheit und Fitness: Gesundheit, Fitness
- Nutzerinhalte: andere Nutzerinhalte (Notizen)
- Kennungen: Nutzer-ID

## 5. Wo "Konto löschen" zu finden ist (falls Apple fragt)

- iPhone-App: Einstellungen (Initialen-Button oben rechts) → Konto → Konto löschen
- Web-App: Plan → Daten & Backup → Konto löschen
