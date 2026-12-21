// Testet die Satz-Erkennung (Spiegel von SetDetector.swift) mit künstlichen Bewegungsdaten: node run.js
const { SetDetector } = require('./set-detector.js');
let seed = 7; const rnd = () => { seed = (seed * 16807) % 2147483647; return seed / 2147483647; };
const g = () => (rnd() + rnd() + rnd() - 1.5) * 0.6; // ~N(0,0.3)
function gen(segs) {
  const out = []; let t = 0;
  for (const sg of segs) {
    const n = Math.round(sg.dur * 50);
    for (let i = 0; i < n; i++, t += 0.02) {
      const s = { t, ax: 0.01 * g(), ay: 0.01 * g(), az: 0.01 * g(), rx: 0.03 * g(), ry: 0.03 * g(), rz: 0.03 * g(), gx: 0, gy: -0.2, gz: -0.98 };
      const ph = sg.jit ? sg.ph(i / 50) : 2 * Math.PI * (i / 50) / (sg.period || 1);
      if (sg.kind === 'curl') { // Unterarm dreht sich: Schwerkraft wandert zwischen Achsen
        const ang = (1 - Math.cos(ph)) / 2 * 2.2; s.gy = -Math.cos(ang); s.gz = -Math.sin(ang); s.rx += 1.4 * Math.sin(ph); s.ax += 0.12 * Math.sin(ph) + 0.03 * g(); s.ay += 0.08 * Math.cos(ph);
      } else if (sg.kind === 'press') { // Hand bewegt sich auf und ab, Lage fast gleich
        s.az += 0.18 * Math.sin(ph) + 0.03 * g(); s.ay += 0.04 * g(); s.rx += 0.4 * Math.sin(ph + 1); s.gy += 0.04 * Math.sin(ph); // Drehung wie in echten Daten (≥ 0,2 rad/s)
      } else if (sg.kind === 'walk') { // Armschwung 1,1 s, Schritt-Stöße 0,55 s
        const sw = 2 * Math.PI * (i / 50) / 1.1, st = 2 * Math.PI * (i / 50) / 0.55;
        s.gy = -Math.cos(0.5 * Math.sin(sw)); s.gx = Math.sin(0.5 * Math.sin(sw)); s.ax += 0.15 * Math.sin(sw); s.az += 0.3 * Math.max(0, Math.sin(st)) ** 4 + 0.05 * g(); s.rz += 1.5 * Math.cos(sw);
      } else if (sg.kind === 'fidget') { // einzelne Bewegungen: Handtuch, Trinken, Handy
        const k = Math.floor((i / 50) / 3); const local = (i / 50) % 3; if (local < 1.0 && (k * 7 + 3) % 5 < 3) { s.ax += 0.25 * Math.sin(Math.PI * local) * (k % 2 ? 1 : -1); s.rx += 2 * Math.sin(Math.PI * local); s.gy = -Math.cos(local); s.gz = -Math.sin(local); }
      }
      out.push(s);
    }
  }
  return out;
}
const jitter = (P, amt) => { const ts = [0]; let tt = 0; while (tt < 300) { tt += P * (1 + (rnd() - 0.5) * 2 * amt); ts.push(tt); } return t => { let k = 0; while (ts[k + 1] < t) k++; return 2 * Math.PI * (k + (t - ts[k]) / (ts[k + 1] - ts[k])); }; };
const cases = [
  ['Ungleichmäßiges Tempo 10x ±25 %', [{ kind: 'rest', dur: 15 }, { kind: 'curl', jit: 1, ph: jitter(2.5, 0.25), dur: 25 }, { kind: 'rest', dur: 15 }], 1, 10],
  ['Schwer 5x à 3,5 s', [{ kind: 'rest', dur: 15 }, { kind: 'press', period: 3.5, dur: 17.5 }, { kind: 'rest', dur: 15 }], 1, 5],
  ['Satz, dann direkt weggehen', [{ kind: 'rest', dur: 15 }, { kind: 'curl', period: 2.5, dur: 25 }, { kind: 'walk', dur: 20 }, { kind: 'rest', dur: 15 }], 1, 10],
  ['Hingehen, dann direkt Satz', [{ kind: 'rest', dur: 15 }, { kind: 'walk', dur: 15 }, { kind: 'press', period: 3, dur: 24 }, { kind: 'rest', dur: 15 }], 1, 8],
  ['Curls 10x à 2,5 s', [{ kind: 'rest', dur: 20 }, { kind: 'curl', period: 2.5, dur: 25 }, { kind: 'rest', dur: 20 }], 1, 10],
  ['Bankdrücken 8x à 3 s', [{ kind: 'rest', dur: 20 }, { kind: 'press', period: 3, dur: 24 }, { kind: 'rest', dur: 20 }], 1, 8],
  ['Schnelle Sätze 12x à 1,6 s', [{ kind: 'rest', dur: 15 }, { kind: 'curl', period: 1.6, dur: 19.2 }, { kind: 'rest', dur: 15 }], 1, 12],
  ['Gehen 40 s', [{ kind: 'rest', dur: 15 }, { kind: 'walk', dur: 40 }, { kind: 'rest', dur: 15 }], 0, 0],
  ['Herumhantieren 30 s', [{ kind: 'rest', dur: 15 }, { kind: 'fidget', dur: 30 }, { kind: 'rest', dur: 15 }], 0, 0],
  ['Satz kurz unterbrochen (3 s), gleiches Tempo', [{ kind: 'rest', dur: 15 }, { kind: 'curl', period: 2.5, dur: 20 }, { kind: 'rest', dur: 3 }, { kind: 'curl', period: 2.5, dur: 15 }, { kind: 'rest', dur: 15 }], 1, 14],
  ['Rudergerät 3 min (Cardio, kein Satz)', [{ kind: 'rest', dur: 15 }, { kind: 'curl', period: 2.2, dur: 180 }, { kind: 'rest', dur: 25 }], 0, 0],
  ['Langer Satz 15x à 3 s (45 s)', [{ kind: 'rest', dur: 20 }, { kind: 'press', period: 3, dur: 45 }, { kind: 'rest', dur: 20 }], 1, 15],
  ['Langsamer langer Satz 20x à 3 s (60 s)', [{ kind: 'rest', dur: 20 }, { kind: 'press', period: 3, dur: 60 }, { kind: 'rest', dur: 20 }], 1, 20],
  ['Langsamer langer Satz 23x à 3 s (70 s)', [{ kind: 'rest', dur: 20 }, { kind: 'press', period: 3, dur: 70 }, { kind: 'rest', dur: 20 }], 1, 23],
  ['2 Sätze mit Pause + Gehen', [{ kind: 'rest', dur: 10 }, { kind: 'curl', period: 2.5, dur: 25 }, { kind: 'rest', dur: 30 }, { kind: 'walk', dur: 20 }, { kind: 'rest', dur: 20 }, { kind: 'press', period: 3, dur: 30 }, { kind: 'rest', dur: 10 }], 2, null],
];
let ok = 0;
for (const [name, segs, wantSets, wantReps] of cases) {
  const d = new SetDetector(), evs = [], rej = [];
  for (const s of gen(segs)) { const e = d.push(s); if (e && e.reps) { if (e.merged) evs.pop(); evs.push(e); } else if (e) rej.push(e.cardio ? 'cardio' : e.rejected); }
  const pass = evs.length === wantSets && (wantReps == null || !evs.length || Math.abs(evs[0].reps - wantReps) <= 1);
  ok += pass;
  console.log((pass ? 'OK  ' : 'FAIL') + ' ' + name + ': ' + evs.map(e => `Satz ${e.start.toFixed(1)}–${e.end.toFixed(1)} s, ${e.reps} Wdh (Periode ${e.period.toFixed(1)} s, r ${e.r.toFixed(2)}, gehen ${e.walk.toFixed(2)})`).join(' | ') + (rej.length ? ' · verworfen: ' + rej.map(a => a === true ? 'kein Satz' : a === 'cardio' ? 'Cardio' : a ? `r ${a.r.toFixed(2)} p ${a.period.toFixed(1)} gehen ${a.walk.toFixed(2)} schnell ${a.fast.toFixed(2)} wdh ${a.reps} dauer ${a.dur.toFixed(0)}` : 'zu kurz').join(', ') : ''));
}
console.log(ok + '/' + cases.length);
