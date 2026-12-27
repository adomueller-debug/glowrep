#!/bin/bash
# Rechenteil vom Form-Check prüfen (braucht nur swiftc, kein Xcode-Projekt)
set -e
cd "$(dirname "$0")/../.."
T=$(mktemp -d)
cp ios/App/App/GlowrepFormMath.swift "$T/math.swift"
cp tests/swift/form.swift "$T/main.swift"
swiftc -o "$T/run" "$T/math.swift" "$T/main.swift"
"$T/run"
