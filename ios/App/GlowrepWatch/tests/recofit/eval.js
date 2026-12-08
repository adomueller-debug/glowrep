// Bewertet die Satz-Erkennung auf dem Microsoft-Datensatz (RecoFit, CDLA-Permissive-2.0), siehe README.md.
// node eval.js            -> Kennzahlen (DIR=data/ema für die Tiefpass-Variante)
// EX=1 / FP=1 / REP=1      -> je Übung gefunden / Fehlalarme nach Tätigkeit / Wiederholungen je Übung
// OVR='{"rMin":0.5}'       -> Konstanten zum Ausprobieren überschreiben
const fs = require('fs'), path = require('path');
const DET = process.env.DET || path.join(__dirname, '..', 'set-detector.js');
const DIR = process.env.DIR ? path.resolve(process.env.DIR) : path.join(__dirname, 'data', 'fused');
const { SetDetector, C } = require(DET);
if (process.env.OVR) Object.assign(C, JSON.parse(process.env.OVR));
const NEG = /Non-Exercise|^Rest$|^Walk$|Running|Elliptical|Rowing|Stretch|stretch|Plank|Wall Squat|^Tap|Note|Invalid|Device on Table|Arm Band|Initial|Arm straight|Unlisted|Punches|Jump Rope/;
const files = fs.readdirSync(DIR).filter(f => f.endsWith('.json')).sort();
const limit = +(process.env.N || files.length);
let frag = 0, fpBy = {}, tp = 0, fp = 0, fpWalk = 0, gt = 0, found = 0, repErr = [], perEx = {};
for (const f of files.slice(0, limit)) {
  const meta = JSON.parse(fs.readFileSync(path.join(DIR, f))), buf = fs.readFileSync(path.join(DIR, f.replace('.json', '.bin')));
  const a = new Float32Array(buf.buffer, buf.byteOffset, buf.length / 4), n = a.length / 10;
  const d = new SetDetector(), evs = [];
  for (let i = 0; i < n; i++) {
    const o = i * 10, s = { t: a[o], ax: a[o + 1], ay: a[o + 2], az: a[o + 3], rx: a[o + 4], ry: a[o + 5], rz: a[o + 6], gx: a[o + 7], gy: a[o + 8], gz: a[o + 9] };
    const e = d.push(s); if (e && e.reps) { if (e.merged && !process.env.NOMERGE) evs.pop(); evs.push(e); }
  }
  const labs = meta.labels.filter(l => l.start != null && l.end != null && l.end > l.start);
  const targets = labs.filter(l => !NEG.test(l.name) && l.end - l.start >= 6);
  gt += targets.length;
  const hit = new Set(), nev = new Map(), sum = new Map();
  for (const e of evs) {
    let best = null, bo = 0;
    for (const l of labs) { const ov = Math.min(e.end, l.end) - Math.max(e.start, l.start); if (ov > bo) { bo = ov; best = l; } }
    if (best && !NEG.test(best.name)) {
      tp++; nev.set(best, (nev.get(best) || 0) + 1); sum.set(best, (sum.get(best) || 0) + e.reps);
      if (!hit.has(best)) { hit.add(best); if (best.reps > 0) repErr.push({ ex: best.name, det: e.reps, gt: best.reps, ev: e, lab: best, f, all: evs.filter(x => x.end > best.start && x.start < best.end).map(x => [(x.start - best.start).toFixed(0), (x.end - best.start).toFixed(0), x.reps, x.merged ? "M" : ""]) }); }
    } else { fp++; const nm = best ? best.name.replace(/ \(.*/, '') : '(none)'; fpBy[nm] = (fpBy[nm] || 0) + 1; if (best && /Walk|Running|Elliptical|Rowing|Jump Rope/.test(best.name)) fpWalk++; }
  }
  // Wiederholungen: alle Meldungen zu einem Satz zusammen (Personen haben oft mitten im beschrifteten Satz pausiert)
  for (const r of repErr) if (r.f === f) r.det = sum.get(r.lab);
  for (const l of targets) { const k = l.name; perEx[k] = perEx[k] || [0, 0]; perEx[k][1]++; if (hit.has(l)) perEx[k][0]++; }
  frag += targets.filter(l => (nev.get(l) || 0) > 1).length; found += targets.filter(l => hit.has(l)).length;
}
const mae = repErr.reduce((s, r) => s + Math.abs(r.det - r.gt), 0) / Math.max(1, repErr.length);
const BAD = n => (n.includes('both arms') && !n.includes('not alternating')) || n.includes('Russian') || /unge/.test(n);
const cl = repErr.filter(r => !BAD(r.ex)), within1c = cl.filter(r => Math.abs(r.det - r.gt) <= 1).length / Math.max(1, cl.length);
const within1 = repErr.filter(r => Math.abs(r.det - r.gt) <= 1).length / Math.max(1, repErr.length);
console.log((process.env.OVR||'base') + ' ' + JSON.stringify({ sessions: Math.min(limit, files.length), gtSets: gt, found, recall: +(found / gt).toFixed(3), events: tp + fp, precision: +(tp / Math.max(1, tp + fp)).toFixed(3), falseAlarms: fp, falseFromCardio: fpWalk, repMAE: +mae.toFixed(2), repWithin1: +within1.toFixed(3), repWithin1Clean: +within1c.toFixed(3), fragmented: frag }));
if (process.env.FP) console.log(Object.entries(fpBy).sort((a,b)=>b[1]-a[1]).slice(0,12));
if (process.env.EX) Object.entries(perEx).sort((a, b) => b[1][1] - a[1][1]).forEach(([k, v]) => console.log(`${(v[0] / v[1] * 100).toFixed(0).padStart(4)} %  ${v[0]}/${v[1]}  ${k}`));

if (process.env.REP) { const by = {}; for (const r of repErr) { const k = r.ex.replace(/ \(.*/, ''); (by[k] = by[k] || []).push(r); }
  Object.entries(by).sort((a,b)=>b[1].length-a[1].length).slice(0,25).forEach(([k,v]) => { const mae = v.reduce((s,r)=>s+Math.abs(r.det-r.gt),0)/v.length; const ratio = v.map(r=>r.det/r.gt).sort((a,b)=>a-b)[v.length>>1]; const cov = v.map(r=>(r.ev.end-r.ev.start)/(r.lab.end-r.lab.start)).sort((a,b)=>a-b)[v.length>>1]; console.log(mae.toFixed(1).padStart(5), 'ratio', ratio.toFixed(2), 'cover', cov.toFixed(2), 'gt', v.map(r=>r.gt).sort((a,b)=>a-b)[v.length>>1], v.length, k); }); }
if (process.env.ERR) { const h = {}; for (const r of cl) { const e = Math.max(-6, Math.min(6, r.det - r.gt)); h[e] = (h[e] || 0) + 1; } console.log(h);
  const st = cl.map(r => [r.ev.start - r.lab.start, r.ev.end - r.lab.end, r.det - r.gt]); const big = st.filter(x => Math.abs(x[2]) > 1);
  const q = (a, p) => a.slice().sort((x, y) => x - y)[Math.floor(p * (a.length - 1))];
  console.log('bad: start diff', [.1, .5, .9].map(p => q(big.map(x => x[0]), p).toFixed(1)), 'end diff', [.1, .5, .9].map(p => q(big.map(x => x[1]), p).toFixed(1)));
  console.log('ok : start diff', [.1, .5, .9].map(p => q(st.map(x => x[0]), p).toFixed(1)), 'end diff', [.1, .5, .9].map(p => q(st.map(x => x[1]), p).toFixed(1))); }
if (process.env.BIG) cl.filter(r => r.det - r.gt <= -5).slice(0, 25).forEach(r => console.log(r.ex.slice(0, 28).padEnd(28), 'ev', (r.ev.end - r.ev.start).toFixed(0), 'lab', (r.lab.end - r.lab.start).toFixed(0), 'Δs', (r.ev.start - r.lab.start).toFixed(0), 'Δe', (r.ev.end - r.lab.end).toFixed(0), 'det', r.det, 'gt', r.gt, 'p', r.ev.period.toFixed(1), r.ev.merged ? 'M' : '', r.f, JSON.stringify(r.all)));
