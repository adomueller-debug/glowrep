#!/usr/bin/env bash
# KI-Tester auf dem eigenen Mac statt auf GitHub (wenn GitHub keine macOS-Rechner frei hat).
# Baut die App, legt pro Persona einen Simulator an und lässt den Agenten mit dem
# angemeldeten `claude` dieses Macs testen. Eine Persona nach der anderen.
# Ergebnisse unverschlüsselt in runs/local-<Zeit>/<persona>/results/ + SUMMARY.md (wie collect.sh).
# Aufruf: bash scripts/local/run.sh lena,marco,renate,tim   (all = alle)
#   MODEL=haiku bash scripts/local/run.sh ...   (Standard sonnet)
set -uo pipefail
# Mac wach halten, solange getestet wird
[ -z "${CELADO_CAFF:-}" ] && CELADO_CAFF=1 exec caffeinate -dimsu bash "$0" "$@"
cd "$(dirname "$0")/../.."
ROOT=$PWD
WANT=${1:?Personas angeben, z. B. lena,marco oder all}
RUN=${RUN_ID:-local-$(date +%Y%m%d-%H%M)}
OUT="$ROOT/runs/$RUN"; mkdir -p "$OUT"
export RUNNER_TEMP="${TMPDIR:-/tmp}/celado-tester"; mkdir -p "$RUNNER_TEMP"
export GITHUB_RUN_ID=$RUN APP_ID=com.adomueller.glowrep BRIEF=${BRIEF:-AGENT_BRIEF.md} MODEL=${MODEL:-sonnet} BLOCK_HOSTS=""

# Die Desktop-App-CLI liegt im Tester-Klon unter runs/bin (auch für Läufe aus einer Warteschlange ohne eigenes PATH)
if [ -x "$ROOT/runs/bin/claude" ]; then export PATH="$ROOT/runs/bin:$PATH"; fi
command -v claude >/dev/null || { echo "claude fehlt: npm install -g @anthropic-ai/claude-code, dann einmal claude starten und anmelden"; exit 1; }

# AXe fest auf v2.2.0 (wie im Workflow), einmalig nach ~/.mobile-agent-testers/axe
AXE_DIR="$HOME/.mobile-agent-testers/axe"
if [ ! -x "$AXE_DIR/axe" ]; then
  AXE_V=v2.2.0; AXE_SHA=66a8696752fe14266a111a231510ac233ce113ba39585aecf945b1e93ee899c1
  curl -fsSL -o "$RUNNER_TEMP/axe.tgz" "https://github.com/cameroncooke/AXe/releases/download/$AXE_V/AXe-macOS-homebrew-$AXE_V.tar.gz" || exit 1
  echo "$AXE_SHA  $RUNNER_TEMP/axe.tgz" | shasum -a 256 -c - || exit 1
  mkdir -p "$AXE_DIR" && tar xzf "$RUNNER_TEMP/axe.tgz" -C "$AXE_DIR"
  codesign --force --sign - --timestamp=none "$AXE_DIR/Frameworks/FBControlCore.framework" "$AXE_DIR/Frameworks/FBSimulatorControl.framework" "$AXE_DIR/axe"
fi
export PATH="$AXE_DIR:$PATH"
python3 -c "import PIL" 2>/dev/null || python3 -m pip install -q --user pillow || python3 -m pip install -q --user --break-system-packages pillow

# App bauen (Simulator, ad hoc)
echo "== App bauen"
bash scripts/build/celado-ios.sh > "$OUT/build.log" 2>&1 || { grep -E "error:" "$OUT/build.log" | sort -u | head -40; echo "Build fehlgeschlagen: $OUT/build.log"; exit 1; }
rm -rf app && mkdir app && cp -R build-sim/App.app app/

# Personas (gleiche Felder wie scripts/matrix.py)
LIST=$(python3 - "$WANT" <<'EOF'
import json, sys
ps = json.load(open("personas.json", encoding="utf-8"))
want = [p["id"] for p in ps] if sys.argv[1] == "all" else sys.argv[1].split(",")
by = {p["id"]: p for p in ps}
for pid in want:
    p = by[pid.strip()]; d = p["device"]
    print("\x1f".join([p["id"], d.get("simulator", "iPhone 17"), str(d.get("ios", 26)), d.get("text_size", "large"),
                     d.get("theme", "light"), "true" if d.get("increase_contrast") else "false",
                     "true" if d.get("reduce_motion") else "false", d.get("color_filter") or "",
                     p.get("locale", "de-DE"), ",".join(str(x) for x in p.get("geo", [52.52, 13.405]))]))
EOF
) || exit 1

defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool false
# Trennzeichen \x1f statt Tab: read verschluckt sonst leere Felder (color_filter) und die Spalten rutschen
# Erreicht ein Tester das Claude-Limit: 30 Minuten warten, dann dieselbe Persona neu (höchstens 12-mal, also 6 Stunden).
# Mit RUN_ID=<alter Lauf> geht ein abgebrochener Lauf weiter: Personas mit findings.json werden übersprungen.
WAITS=0
while IFS=$'\x1f' read -r PERSONA SIM IOSV TEXT_SIZE THEME INCREASE_CONTRAST REDUCE_MOTION COLOR_FILTER LOCALE GEO; do
  export PERSONA TEXT_SIZE THEME INCREASE_CONTRAST REDUCE_MOTION COLOR_FILTER LOCALE GEO
  if [ -s "$OUT/$PERSONA/results/$PERSONA/findings.json" ]; then echo "== $PERSONA schon fertig"; continue; fi
  while :; do
  export GITHUB_RUN_ID="$RUN$([ "$WAITS" -gt 0 ] && echo "-$WAITS")"   # nach einer Wartezeit ein frisches Konto
  echo "== $PERSONA ($SIM) $(date +%H:%M)"
  # Xcode 27 hat oft nur iOS-27-Simulatoren: create_sim.py nimmt dann den neuesten
  python3 scripts/ios/create_sim.py "$SIM" "$IOSV" > "$RUNNER_TEMP/sim.env" || break
  UDID=$(grep '^UDID=' "$RUNNER_TEMP/sim.env" | cut -d= -f2); DEVICE=$(grep '^DEVICE=' "$RUNNER_TEMP/sim.env" | cut -d= -f2-)
  export UDID DEVICE
  xcrun simctl boot "$UDID" && xcrun simctl bootstatus "$UDID" -b >/dev/null
  d() { xcrun simctl spawn "$UDID" defaults write "$@"; }
  d -g AppleLanguages -array "$LOCALE"; d -g AppleLocale -string "${LOCALE/-/_}"
  d -g AppleKeyboards -array "en_US@sw=QWERTY;hw=US"
  d com.apple.Preferences KeyboardLastUsed -string "en_US@sw=QWERTY;hw=US"
  for k in KeyboardAutocapitalization KeyboardAutocorrection KeyboardPrediction KeyboardCheckSpelling; do d com.apple.Preferences $k -bool NO; done
  for k in DidShowContinuousPathIntroduction KeyboardDidShowProductivityTutorial DidShowGestureKeyboardIntroduction; do
    d com.apple.Preferences $k -bool YES; d com.apple.keyboard.preferences $k -bool YES
  done
  xcrun simctl shutdown "$UDID" && xcrun simctl boot "$UDID" && xcrun simctl bootstatus "$UDID" -b >/dev/null
  rm -rf results; mkdir -p results
  # stdin zu, sonst liest claude -p die restliche Personenliste mit und die Schleife endet nach Persona 1
  bash scripts/ios/run_agent.sh < /dev/null 2>&1 | tee "$RUNNER_TEMP/agent.log"
  mkdir -p "$OUT/$PERSONA"; rm -rf "$OUT/$PERSONA/results"; mv results "$OUT/$PERSONA/results"; cp "$RUNNER_TEMP/agent.log" "$OUT/$PERSONA/"
  xcrun simctl shutdown "$UDID" >/dev/null 2>&1; xcrun simctl delete "$UDID" >/dev/null 2>&1
  if grep -q "stopped on a Claude usage limit" "$RUNNER_TEMP/agent.log" && [ ! -s "$OUT/$PERSONA/results/$PERSONA/findings.json" ] && [ "$WAITS" -lt 12 ]; then
    WAITS=$((WAITS + 1)); echo "== Claude-Limit erreicht, $PERSONA startet in 30 Minuten neu ($WAITS von 12)"; sleep 1800; continue
  fi
  break
  done
done <<< "$LIST"

python3 scripts/summarize.py "$OUT" > "$OUT/SUMMARY.md" && echo "Fertig: $OUT/SUMMARY.md"
