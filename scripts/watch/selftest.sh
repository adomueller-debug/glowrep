#!/usr/bin/env bash
# Celado Watch-Selbsttest im watchOS-Simulator (Workflow .github/workflows/watch-test.yml).
# Baut die Watch-App, startet sie mit -celadoSelfTest (WatchSelfTest.swift), macht bei jeder
# "CELADO-SNAP"-Zeile ein Bildschirmfoto und versucht bei der Apple-Health-Abfrage "Erlauben" zu tippen.
# Ergebnis: watch-test/log.txt, watch-test/*.png. Exit 1 bei FAIL oder wenn der Test nicht fertig wird.
# Aufruf vom Repo-Hauptordner (auch auf dem Mac möglich): bash scripts/watch/selftest.sh
set -uo pipefail
OUT=watch-test
rm -rf "$OUT" && mkdir -p "$OUT"
BUNDLE=com.adomueller.glowrep.watchkitapp

echo "== Bauen (watchOS-Simulator, ad-hoc signiert wie 'Sign to Run Locally')"
xcodebuild -project ios/App/App.xcodeproj -target GlowrepWatch -sdk watchsimulator -configuration Debug \
  SYMROOT="$PWD/build-watch" ARCHS=arm64 ONLY_ACTIVE_ARCH=YES \
  CODE_SIGNING_ALLOWED=YES CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= \
  build > "$OUT/build.log" 2>&1
rc=$?
grep -E "error:|warning: .*GlowrepWatch/" "$OUT/build.log" | head -40
[ $rc -eq 0 ] || { echo "::error::Watch-App baut nicht"; tail -40 "$OUT/build.log"; exit 1; }
APP=$(find build-watch -maxdepth 2 -name 'GlowrepWatch.app' -path '*watchsimulator*' | head -1)
[ -n "$APP" ] || { echo "::error::GlowrepWatch.app nicht gefunden"; exit 1; }
echo "App: $APP"

echo "== Simulator"
UDID=$(python3 - <<'EOF'
import json, subprocess, sys
d = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "-j"]))
rts = [r for r in d["runtimes"] if r.get("platform") == "watchOS" and r.get("isAvailable")]
if not rts: sys.exit("kein watchOS-Simulator installiert")
rt = sorted(rts, key=lambda r: [int(x) for x in r["version"].split(".")])[-1]
types = [t for t in d["devicetypes"] if "Watch" in t["name"]]
names = [t["name"] for t in types]
want = next((n for pref in ["Series 11 (46mm)", "Series 11", "Series 10 (46mm)", "Ultra"] for n in names if pref in n), names[-1])
tid = next(t["identifier"] for t in types if t["name"] == want)
print(subprocess.check_output(["xcrun", "simctl", "create", "Celado Watch Test", tid, rt["identifier"]]).decode().strip())
print(f"{want} / watchOS {rt['version']}", file=sys.stderr)
EOF
)
[ -n "$UDID" ] || { echo "::error::Kein Watch-Simulator"; exit 1; }
xcrun simctl boot "$UDID" && xcrun simctl bootstatus "$UDID" -b >/dev/null
xcrun simctl install "$UDID" "$APP" || { echo "::error::Installieren fehlgeschlagen"; exit 1; }
# Apple Health vorab freigeben, falls simctl das kann (sonst tippt der Test unten)
xcrun simctl privacy "$UDID" grant all "$BUNDLE" 2>/dev/null || true

# Health-Abfrage: Knöpfe über AXe suchen und tippen (falls AXe da ist und Watch-Simulatoren kann)
tap_allow() {
  command -v axe >/dev/null || { echo "(AXe fehlt, Health-Abfrage nicht getippt)"; return; }
  toggled=""
  for round in $(seq 1 16); do
    axe describe-ui --udid "$UDID" > "$OUT/ui-$round.json" 2>"$OUT/ui-$round.err" || { echo "AXe describe-ui: $(head -c 300 "$OUT/ui-$round.err")"; return; }
    pt=$(python3 - "$OUT/ui-$round.json" "$round" "$toggled" <<'EOF2'
import json, re, sys
try: tree = json.load(open(sys.argv[1]))
except Exception: sys.exit()
want = re.compile(r"^(Turn On All|Alle aktivieren|Allow|Erlauben|Next|Weiter|Review|Überprüfen|Done|Fertig|Continue|Fortfahren)$", re.I)
def walk(n):
    if isinstance(n, list):
        for x in n: yield from walk(x)
    elif isinstance(n, dict):
        yield n
        for k in ("children", "AXChildren"): yield from walk(n.get(k) or [])
nodes = list(walk(tree))
labels = [str(n.get("AXLabel") or n.get("title") or "").strip() for n in nodes]
print("UI " + sys.argv[2] + ": " + " | ".join(l for l in labels if l)[:600], file=sys.stderr)
page = "write" if "Write Access" in labels else "read" if "Read Access" in labels else ""
# Erst auf jeder Seite (Schreiben, Lesen) "Alle angefragten Daten" einschalten, dann Weiter/Fertig
for n, lab in zip(nodes, labels):
    f = n.get("frame") or {}
    if page and page not in sys.argv[3] and re.match(r"^(All Requested Data Below|Alle angefragten Daten unten|Turn On All|Alle aktivieren)$", lab, re.I) and f:
        print(f"{f['x'] + f['width'] / 2:.0f} {f['y'] + f['height'] / 2:.0f} {lab} {page}"); sys.exit()
for n, lab in zip(nodes, labels):
    f = n.get("frame") or {}
    if want.match(lab) and f and (not page or page in sys.argv[3]):
        print(f"{f['x'] + f['width'] / 2:.0f} {f['y'] + f['height'] / 2:.0f} {lab}"); break
EOF2
)
    if [ -z "$pt" ]; then
      # Knopf vielleicht weiter unten: nach oben wischen
      axe swipe --start-x 100 --start-y 180 --end-x 100 --end-y 40 --udid "$UDID" >/dev/null 2>&1 || true
      sleep 1; continue
    fi
    echo "Tippe: $pt"
    case "$pt" in *"Data Below write"*|*"Daten unten write"*) toggled="$toggled write" ;; *"Data Below read"*|*"Daten unten read"*) toggled="$toggled read" ;; esac
    axe tap -x "$(echo "$pt" | cut -d' ' -f1)" -y "$(echo "$pt" | cut -d' ' -f2)" --udid "$UDID" || true
    sleep 1.5
    case "$pt" in *Allow*|*Erlauben*|*Done*|*Fertig*) return ;; esac
  done
}

echo "== Selbsttest"
xcrun simctl launch --console-pty --terminate-running-process "$UDID" "$BUNDLE" -celadoSelfTest > "$OUT/console.txt" 2>&1 &
LPID=$!
deadline=$((SECONDS + 420)); seen=0; done_line=""
while [ $SECONDS -lt $deadline ]; do
  lines=$(grep -a "CELADO-" "$OUT/console.txt" | tr -d '\r')
  n=$(printf '%s\n' "$lines" | grep -c . || true)
  if [ "$n" -gt "$seen" ]; then
    printf '%s\n' "$lines" | tail -n +$((seen + 1)) | while IFS= read -r l; do
      echo "$l"
      case "$l" in
        CELADO-SNAP*) name=${l#CELADO-SNAP }; xcrun simctl io "$UDID" screenshot "$OUT/$name.png" >/dev/null 2>&1
                      [ "$name" = "health-freigabe" ] && tap_allow ;;
      esac
    done
    seen=$n
  fi
  done_line=$(printf '%s\n' "$lines" | grep "CELADO-TEST DONE" || true)
  [ -n "$done_line" ] && break
  sleep 0.5
done
kill $LPID 2>/dev/null
grep -a "CELADO-" "$OUT/console.txt" | tr -d '\r' > "$OUT/log.txt"
# Absturz? Berichte des Simulators mitnehmen
find ~/Library/Logs/DiagnosticReports -name 'GlowrepWatch*' -newer "$OUT/build.log" -exec cp {} "$OUT/" \; 2>/dev/null
xcrun simctl shutdown "$UDID" >/dev/null 2>&1; xcrun simctl delete "$UDID" >/dev/null 2>&1

{
  echo "## Watch-Selbsttest"
  echo '```'
  cat "$OUT/log.txt"
  echo '```'
} >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
[ -n "$done_line" ] || { echo "::error::Selbsttest nicht fertig geworden (Absturz oder hängt)"; tail -60 "$OUT/console.txt"; exit 1; }
if grep -q "CELADO-TEST FAIL" "$OUT/log.txt"; then echo "::error::Watch-Selbsttest: $(grep -c 'CELADO-TEST FAIL' "$OUT/log.txt") Fehler"; exit 1; fi
echo "Alles OK: $done_line"
