// Satz-Erkennung über eigene Aufnahmen der Uhr laufen lassen (Dateien-App: celado > Bewegungsdaten, .csv)
// node eigene.js <aufnahme.csv> [...]   -> erkannte Sätze (Sekunden ab Beginn, Wdh, M = verlängert)
// OVR='{"mergeGap":12}' zum Ausprobieren. Aufnahmen gehören nicht ins Repo (persönliche Daten).
const fs = require('fs'), path = require('path');
const det = require(path.join(__dirname, 'set-detector.js'));
if (process.env.OVR) Object.assign(det.C, JSON.parse(process.env.OVR));
for (const file of process.argv.slice(2)) {
  const lines = fs.readFileSync(file, 'utf8').split('\n').slice(1).filter(Boolean);
  const d = new det.SetDetector(); let t0 = null, cardio = 0; const out = [];
  for (const l of lines) {
    const v = l.split(',').map(Number); if (t0 == null) t0 = v[0];
    const e = d.push({ t: v[0], ax: v[1], ay: v[2], az: v[3], rx: v[4], ry: v[5], rz: v[6], gx: v[7], gy: v[8], gz: v[9] });
    if (e && e.cardio) cardio++;
    else if (e && !e.rejected) out.push(`${Math.round(e.start - t0)}–${Math.round(e.end - t0)} s: ${e.reps} Wdh${e.merged ? ' (M)' : ''}`);
  }
  console.log(`== ${path.basename(file)}: ${out.length} Meldungen, ${cardio}× Cardio erkannt\n` + out.join('\n'));
}
