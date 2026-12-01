#!/bin/bash
# Nur nötig, wenn du Capacitor-Plugins hinzufügst (npm install + npx cap sync ios).
# Für normales Arbeiten reicht: Repo aktualisieren und in Xcode auf Run drücken.
set -e
cd "$(dirname "$0")/.."
rm -rf www && mkdir www
cp index.html manifest.webmanifest apple-touch-icon.png favicon-32.png icon-192.png icon-512.png icon-maskable-512.png www/
