#!/bin/bash
# Bewertungsfrage: vier Regeln prüfen (braucht nur swiftc, kein Xcode-Projekt)
set -e
cd "$(dirname "$0")/../.."
T=$(mktemp -d)
sed '/^#if canImport(UIKit)/,$d' ios/App/App/GlowrepReview.swift > "$T/rule.swift"
cp tests/swift/bewertung.swift "$T/main.swift"
swiftc -o "$T/run" "$T/rule.swift" "$T/main.swift"
"$T/run"
