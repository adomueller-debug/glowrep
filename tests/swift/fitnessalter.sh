#!/bin/bash
# Rechenteil vom Fitnessalter prüfen (braucht nur swiftc, kein Xcode-Projekt)
set -e
cd "$(dirname "$0")/../.."
T=$(mktemp -d)
cp ios/App/App/GlowrepFitAgeMath.swift "$T/math.swift"
cp tests/swift/fitnessalter.swift "$T/main.swift"
swiftc -o "$T/run" "$T/math.swift" "$T/main.swift"
"$T/run"
