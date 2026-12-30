#!/bin/bash
# Mitteilungen ordnen und kürzen (GlowrepNotePlan.swift), braucht nur swiftc, kein Xcode-Projekt
set -e
cd "$(dirname "$0")/../.."
T=$(mktemp -d)
cp ios/App/App/GlowrepNotePlan.swift "$T/plan.swift"
cp tests/swift/mitteilungen.swift "$T/main.swift"
"${SWIFTC:-swiftc}" -o "$T/run" "$T/plan.swift" "$T/main.swift"
"$T/run"
