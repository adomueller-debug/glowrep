# celado

Trainings-Tracker als Web-App: https://adomueller-debug.github.io/glowrep/

`index.html` wird direkt in diesem Repo bearbeitet. Regeln und Projektwissen: [CLAUDE.md](CLAUDE.md).

## iOS-App

Der Ordner `ios/` enthält die iPhone-App (Capacitor). Sie nutzt dieselbe `index.html` wie die Web-App: eine Build-Phase in Xcode kopiert die Web-Dateien aus diesem Ordner bei jedem Build in die App. Anleitung: [ios/ANLEITUNG-Mac.md](ios/ANLEITUNG-Mac.md).

Beim Deployen der Web-App bitte `ios/`, `package.json`, `capacitor.config.json` und `.gitignore` nicht löschen.
