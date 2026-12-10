#!/usr/bin/env bash
# Auf deinem Mac: lädt das verschlüsselte Build-Log eines Laufs, entschlüsselt es und zeigt die Fehler.
# Aufruf: bash scripts/build_log.sh <run id>   (ohne id: der letzte Lauf)
set -euo pipefail
REPO=$(gh repo view --json nameWithOwner -q .nameWithOwner)
RUN=${1:-$(gh run list --workflow agent-testers.yml -L 1 --json databaseId -q '.[0].databaseId')}
PRIV=$HOME/.mobile-agent-testers/${REPO//\//_}.pem
OUT=runs/$RUN/build; rm -rf "$OUT"; mkdir -p "$OUT"
gh run download "$RUN" -n build-log-ios -D "$OUT"
P=$(openssl pkeyutl -decrypt -inkey "$PRIV" -pkeyopt rsa_padding_mode:oaep -in "$OUT/build-log-ios.key.bin")
openssl enc -d -aes-256-cbc -pbkdf2 -in "$OUT/build-log-ios.tgz.enc" -pass "pass:$P" | tar xz -C "$OUT"
echo "Ganzes Log: $OUT/results/build-ios.log"
grep -iE "error:|fatal|must be installed|unable to" "$OUT/results/build-ios.log" | sort -u | head -30 || echo "Keine Fehlerzeilen gefunden."
echo "--- Langsame Ausdrücke (über 300 ms):"
grep -E "warning: (expression|instance method|getter|closure|global function|static method).*took [0-9]+ms to type-check" "$OUT/results/build-ios.log" | sed 's#.*/ios/App/#ios/App/#' | sort -u | head -30 || echo "keine"
