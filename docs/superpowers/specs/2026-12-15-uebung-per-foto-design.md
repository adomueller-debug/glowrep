# Übung per Foto (2026-12-15)

**Wozu:** Jonas steht im Studio vor einem Gerät und will die passende Übung schnell ins heutige Training holen, ohne den Namen zu kennen oder zu tippen.

**Ablauf (von Jonas freigegeben, Entwurf `celado/foto-uebung/ablauf.png`):** Kamera-Knopf oben rechts in „Übung hinzufügen“ → Foto aufnehmen oder aus Fotos wählen (auch Screenshots) → „Dein iPhone erkennt das Gerät“ → bester Treffer vorausgewählt plus bis zu 3 ähnliche → ein Tipp fügt hinzu. „Nicht dabei? Selbst suchen“ führt zurück zur Suche.

**Ansätze:**
- A (gewählt): Apples Modell auf dem Gerät sieht das Bild (iOS 27, `Attachment`) und Vision liest das Schild. Beides wird gegen den eigenen Katalog abgeglichen.
- B: nur Schild-Texterkennung. Läuft auf allen iPhones, versagt aber bei Geräten ohne Schild. Bleibt als Rückfall in A enthalten.
- C: eigenes Bildmodell trainieren. Zu aufwendig, kein Trainingsmaterial.

**Regeln:** Vorschläge nur aus dem eigenen Katalog, nichts ohne Tippen hinzufügen, Foto bleibt auf dem iPhone und wird nicht gespeichert, keine fremden Marken in der Oberfläche, Texte brechen um statt abgeschnitten zu werden.

**Technik:** `GlowrepPhotoExercise.swift` (Sheet, Kamera), `CeladoAI.see` (GlowrepAI.swift), `photoMatch`/`photoAdd`/`addExToday` in index.html (englische Gerätenamen wie „Leg Press“ werden auf Katalog-Wörter abgebildet).
