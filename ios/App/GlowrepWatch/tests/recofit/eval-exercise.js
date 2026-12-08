// Prüft den JS-Spiegel der Übungserkennung (exercise.js + exercise-model.json) auf RecoFit:
// sollte nahe an der Trainingsgenauigkeit liegen (die ehrliche Zahl für neue Personen liefert train.py).
const fs = require('fs'), path = require('path');
const { features, classify } = require('../exercise.js');
const D = path.join(__dirname, 'data', 'fused');
const FAM = Object.fromEntries(fs.readFileSync(path.join(__dirname, 'train.py'), 'utf8').match(/'[^']+':'\w+'/g).map(x => x.split("':'").map(y => y.replace(/'/g, ''))));
let n = 0, ok = 0;
for (const f of fs.readdirSync(D).filter(f => f.endsWith('.json'))) {
  const m = JSON.parse(fs.readFileSync(path.join(D, f))), b = fs.readFileSync(path.join(D, f.replace('.json', '.bin'))), a = new Float32Array(b.buffer, b.byteOffset, b.length / 4);
  for (const l of m.labels) {
    const fam = FAM[(l.name || '').replace(/ \((label spans both arms|right arm|left arm)\)/, '')]; if (!fam || l.start == null) continue;
    const S = []; for (let i = 0; i < a.length / 10; i++) { const o = i * 10, t = a[o]; if (t < l.start || t > l.end) continue; S.push({ ax: -a[o + 1], ay: -a[o + 2], az: -a[o + 3], rx: a[o + 4], ry: a[o + 5], rz: a[o + 6], gx: -a[o + 7], gy: -a[o + 8], gz: -a[o + 9] }); }
    const fe = features(S); if (!fe) continue; const p = classify(fe); const top = Object.keys(p).reduce((x, y) => p[x] > p[y] ? x : y);
    n++; ok += top === fam;
  }
}
console.log('Sätze', n, 'richtig erkannt (Trainingsdaten):', (ok / n * 100).toFixed(1) + ' %');
