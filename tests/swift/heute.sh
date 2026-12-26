#!/bin/bash
# Achse „Dein Tag“ auf Home: Zuordnung der Aufzeichnungen und Reihenfolge prüfen (braucht nur swiftc, kein Xcode-Projekt)
set -e
cd "$(dirname "$0")/../.."
T=$(mktemp -d)
{ cat ios/App/App/GlowrepFlowSay.swift; echo 'enum HomeDuration { static func short(_ m: Int) -> String { "\(m) min" }; static func text(_ m: Int) -> String { "\(m) Minuten" } }'; } > "$T/say.swift"
cp tests/swift/heute.swift "$T/main.swift"
swiftc -o "$T/run" "$T/say.swift" "$T/main.swift"
"$T/run"
