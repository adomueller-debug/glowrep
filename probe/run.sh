#!/bin/bash
# Aufruf im getrennten Klon vom Repo-Ordner aus: bash probe/run.sh  (legt Bilder in probe/out ab)
set -u
mkdir -p probe/out probe/t
python3 - <<'P'
s=open('ios/App/App/GlowrepFormCamera.swift').read()
a=s.index('enum FormVision {'); b=s.index('struct FormClip')
open('probe/t/vision.swift','w').write('import Vision\nimport AVFoundation\n'+s[a:b])
P
cp probe/cli.swift probe/t/main.swift
swiftc -O -o probe/t/cli ios/App/App/GlowrepFormMath.swift probe/t/vision.swift probe/t/main.swift && {
 while read f k v; do echo "== $f $k $v"; probe/t/cli probe/$f.mp4 $k probe/t/$f.json $v; done <<'L'
f1 squat side
f2 push lying
f3 hinge slant
f4 squat slant
f5 hinge side
f6 press side
f7 press slant
f8 squat slant
L
} 2>&1 | tee probe/out/cli.txt
bash tests/swift/form.sh 2>&1 | tail -3 | tee -a probe/out/cli.txt
# App mit eingebauter Probeseite bauen (nur in diesem Klon)
grep -q ProbeRoot ios/App/App/GlowrepForm.swift || {
 cat probe/demo.swift >> ios/App/App/GlowrepForm.swift
 python3 - <<'P'
p='ios/App/App/GlowrepNative.swift';s=open(p).read()
s=s.replace("""        embed(host)
""","""        embed(host)
        if let g = ProcessInfo.processInfo.environment["CELADO_PAGE"] {
            let c = UIHostingController(rootView: ProbeRoot(page: g).environmentObject(engine))
            c.view.backgroundColor = Glow.uiBg
            embed(c)
        }
""",1)
open(p,'w').write(s)
P
}
IOS_CONFIGURATION=Release bash scripts/build/celado-ios.sh > probe/out/build.log 2>&1; echo "build exit $?" | tee probe/out/build.txt
grep -E "error:|warning:.*Form|GlowrepForm.*warning|BUILD" probe/out/build.log | sort -u | head -40 | tee -a probe/out/build.txt
[ -d build-sim/App.app ] || exit 1
shoot() { # Name, Gerät
 U=$(xcrun simctl list devices available | grep -m1 -E "^ *$2 \(" | grep -oE "[0-9A-F-]{36}"); [ -n "$U" ] || { echo "kein $2"; return; }
 xcrun simctl boot "$U" 2>/dev/null; xcrun simctl bootstatus "$U" >/dev/null; xcrun simctl install "$U" build-sim/App.app
 for p in ${PAGES:-result compare page intro tests}; do
  xcrun simctl terminate "$U" $B 2>/dev/null
  SIMCTL_CHILD_CELADO_PAGE=$p SIMCTL_CHILD_CELADO_PROBE="$PWD/probe/f1.mp4" SIMCTL_CHILD_CELADO_TRACK="$PWD/probe/t/f1.json" xcrun simctl launch "$U" $B >/dev/null; sleep ${WAIT:-25}
  xcrun simctl io "$U" screenshot "probe/out/$1-$p.png" >/dev/null 2>&1
 done
}
B=$(defaults read "$PWD/build-sim/App.app/Info" CFBundleIdentifier)
shoot gross "${GROSS:-iPhone 17}"
shoot klein "${KLEIN:-iPhone SE \(3rd generation\)}"
ls probe/out
