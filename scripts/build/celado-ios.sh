#!/usr/bin/env bash
# Celado: baut die iOS-App fürs Simulator (arm64, ad-hoc signiert wie "Sign to Run Locally",
# damit die Entitlements (Health, Schlüsselbund) im Simulator gelten wie auf Jonas' Mac), ohne Node und ohne `cap sync`.
# Die Build-Phase "Web-App aktualisieren" im Xcode-Projekt kopiert index.html usw. selbst
# aus dem Repo-Hauptordner in die App, genau wie beim Run auf Jonas' Mac.
# Aufruf (vom Repo-Hauptordner): bash scripts/build/celado-ios.sh
# Langsame Ausdrücke (> 300 ms) erscheinen als Warnung im Build-Log (scripts/build_log.sh zeigt sie),
# damit man sie aufteilen kann, bevor sie den Build mit "unable to type-check" abbrechen.
# Ergebnis: build-sim/App.app (die Workflow-Eingabe ios_app_path zeigt darauf)
set -euo pipefail
DD="${RUNNER_TEMP:-/tmp}/dd"
# Kein -sdk iphonesimulator: das würde auch die eingebettete Watch-App gegen das iPhone-SDK
# bauen ("AppIcon did not have any applicable content"). Das Ziel reicht, Xcode nimmt dann
# für die Watch-App automatisch den watchOS-Simulator.
xcodebuild -project ios/App/App.xcodeproj -scheme App \
  -configuration "${IOS_CONFIGURATION:-Release}" \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath "$DD" \
  EXCLUDED_ARCHS=x86_64 ONLY_ACTIVE_ARCH=YES \
  CODE_SIGNING_ALLOWED=YES CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= \
  OTHER_SWIFT_FLAGS='$(inherited) -Xfrontend -warn-long-expression-type-checking=300' build
APP=$(find "$DD/Build/Products" -maxdepth 2 -path '*iphonesimulator/App.app' | head -1)
[ -n "$APP" ] || { echo "App.app nicht gefunden"; exit 1; }
rm -rf build-sim && mkdir build-sim && cp -R "$APP" build-sim/
echo "Simulator-App: build-sim/App.app"
