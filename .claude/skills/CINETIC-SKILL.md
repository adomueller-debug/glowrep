Cinetic Studio: https://github.com/Leonxlnx/cinetic @ 07e41b2 (Version 3.1, 2026-12-26), MIT (cinetic-studio/LICENSE.txt).
Übernommen: `cinetic-studio`, ohne agents/openai.yaml (nur für Codex).
Nicht übernommen: `cinetic` (alter Remotion-Baukasten der Version 2, nur für bestehende Projekte, mit Logos fremder Marken).

Der Skill macht fertige Filme (MP4), keine Oberfläche in SwiftUI. Für celado gilt:
- Nutzen für Vorschau im App Store, Kurzfilm für Neuigkeiten, Einführung und Filme zum Teilen. Bewegung in der App selbst prüfen weiter `apple-motion` und `improve-animations`, Zeiten kommen aus `GlowMotion`.
- Vorschau im App Store: 15 bis 30 Sekunden, 886 x 1920, höchstens 30 Bilder pro Sekunde (der Skill nimmt sonst 1920 x 1080 mit 60), nur echte Aufnahmen aus der App, einfache Übergänge wie Blenden, ohne Ton verständlich. Freie Effekte nur in Filmen außerhalb des App Stores.
- Aufnahmen nur mit erfundenen Beispielwerten, nie mit echten Gesundheitsdaten oder einem echten Konto.
- Filme, Musik und Rohmaterial nicht in dieses Repo legen: Es ist öffentlich, und Musik hat eigene Lizenzen.
- Einrichten in einer eigenen Python-Umgebung: `pip install numpy scipy skia-python uharfbuzz opencv-python-headless`, dazu FFmpeg. In der Cloud zusätzlich `apt-get install libegl1 libgl1 libgles2`, sonst bricht skia mit „libEGL.so.1“ ab.
- Entscheidungen in `docs/wissen/stand.md` gehen vor.
