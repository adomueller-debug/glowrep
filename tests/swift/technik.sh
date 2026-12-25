#!/bin/bash
# Rechenteil vom Bewegungscheck prüfen (braucht nur swiftc, kein Xcode-Projekt)
set -e
cd "$(dirname "$0")/../.."
T=$(mktemp -d)
cp ios/App/App/GlowrepTechMath.swift "$T/math.swift"
cp tests/swift/technik.swift "$T/main.swift"
swiftc -o "$T/run" "$T/math.swift" "$T/main.swift"
"$T/run"
