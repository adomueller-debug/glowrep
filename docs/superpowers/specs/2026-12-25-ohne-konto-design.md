# Ohne Konto starten (Paket A)

**Warum:** Ein Pflicht-Login vor dem ersten Nutzen kostet Leute und ist nicht nötig: celado rechnet auf dem iPhone. Jonas 2026-12-25: Konto freiwillig, Entwürfe A1 bis A6 freigegeben.

**Ziele:** Start ohne Anmeldung. Daten sicher auf dem iPhone. Ein Konto bringt sichtbare Vorteile (sofort gesichert, zweites Gerät, Kalender-Link). Werte aus Apple Health gehen bei neuen Konten nie auf den Server.

**Nicht-Ziele:** Web-App ohne Konto, iCloud-Abgleich, automatisches Löschen von Werten in bestehenden Konten.

**Geprüfte Wege**
1. Feste Datei auf dem iPhone, dieselbe Schnittstelle wie der Server (gewählt): kleinster Eingriff, Teil des iPhone-Backups.
2. Nur localStorage: iOS darf es leeren, Datenverlust möglich.
3. iCloud: Apple verbietet dort persönliche Gesundheitsdaten (Regel 5.1.3).

**Regeln**
- Zwei Stände: kein Training geht verloren, die Person wählt den Plan.
- Die Datei ohne Konto wird erst gelöscht, wenn alles im Konto angekommen ist.
- Die Frage nach dem Konto kommt genau einmal (nach dem dritten Training), der bleibende Weg steht in „Daten und Sicherung“.
- Kalender: eigener Kalender „celado“, echte Tage der nächsten acht Wochen, nie Reha oder Krankheit.
