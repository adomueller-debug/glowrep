// JS-Spiegel von ExerciseClassifier.swift: Merkmale eines Satzes + Übungs-Familie erkennen.
// Modell: logistische Regression, trainiert mit recofit/train.py (Microsoft RecoFit), Gewichte in exercise-model.json.
// Merkmale hängen nicht davon ab, wie die Uhr ums Handgelenk gedreht ist (nur Richtung Hand = x zählt).
const fs = require('fs'), path = require('path');
const MODEL = JSON.parse(fs.readFileSync(path.join(__dirname, 'exercise-model.json'), 'utf8'));
const mean = a => a.reduce((s, x) => s + x, 0) / Math.max(1, a.length);
const std = a => { const m = mean(a); return Math.sqrt(mean(a.map(x => (x - m) ** 2))); };
function pct(a, p) { const s = a.slice().sort((x, y) => x - y), k = (s.length - 1) * p / 100, f = Math.floor(k), c = Math.min(s.length - 1, f + 1); return s[f] + (s[c] - s[f]) * (k - f); }
function corr(a, b) { const ma = mean(a), mb = mean(b); let n = 0, da = 0, db = 0; for (let i = 0; i < a.length; i++) { n += (a[i] - ma) * (b[i] - mb); da += (a[i] - ma) ** 2; db += (b[i] - mb) ** 2; } return da > 0 && db > 0 ? n / Math.sqrt(da * db) : 0; }
function smooth(x, w) { if (w < 2) return x.slice(); const h = Math.floor(w / 2), out = new Array(x.length); for (let i = 0; i < x.length; i++) { let s = 0; for (let k = i - h; k < i - h + w; k++) s += x[Math.min(x.length - 1, Math.max(0, k))]; out[i] = s / w; } return out; }
function autocorr(x, lag) { const m = mean(x); let n = 0, d = 0; for (let i = 0; i < x.length; i++) { d += (x[i] - m) ** 2; if (i + lag < x.length) n += (x[i] - m) * (x[i + lag] - m); } return d > 0 ? n / d : 0; }
// Eigenwerte/-vektoren einer symmetrischen 3x3-Matrix (Jacobi)
function eig3(A) {
  const a = A.map(r => r.slice()), v = [[1, 0, 0], [0, 1, 0], [0, 0, 1]];
  for (let sweep = 0; sweep < 50; sweep++) {
    let off = 0; for (let p = 0; p < 3; p++) for (let q = p + 1; q < 3; q++) off += a[p][q] ** 2;
    if (off < 1e-18) break;
    for (let p = 0; p < 3; p++) for (let q = p + 1; q < 3; q++) {
      if (Math.abs(a[p][q]) < 1e-30) continue;
      const th = (a[q][q] - a[p][p]) / (2 * a[p][q]), t = Math.sign(th || 1) / (Math.abs(th) + Math.sqrt(th * th + 1)), c = 1 / Math.sqrt(t * t + 1), s = t * c;
      for (let k = 0; k < 3; k++) { const akp = a[k][p], akq = a[k][q]; a[k][p] = c * akp - s * akq; a[k][q] = s * akp + c * akq; }
      for (let k = 0; k < 3; k++) { const apk = a[p][k], aqk = a[q][k]; a[p][k] = c * apk - s * aqk; a[q][k] = s * apk + c * aqk; }
      for (let k = 0; k < 3; k++) { const vkp = v[k][p], vkq = v[k][q]; v[k][p] = c * vkp - s * vkq; v[k][q] = s * vkp + c * vkq; }
    }
  }
  const idx = [0, 1, 2].sort((i, j) => a[j][j] - a[i][i]);
  return { val: idx.map(i => Math.max(0, a[i][i])), vec: idx.map(i => [v[0][i], v[1][i], v[2][i]]) };
}
// S: Samples à 50 Hz {ax..gz} in Apple-Konvention (Schwerkraft zeigt zur Erde). xs: +1, wenn x zur Hand zeigt, sonst -1.
function features(S, xs = 1) {
  const n = Math.floor(S.length / 5); if (n < 20) return null;
  const k = ['ax', 'ay', 'az', 'rx', 'ry', 'rz', 'gx', 'gy', 'gz'], X = Array.from({ length: 9 }, () => new Array(n).fill(0));
  for (let i = 0; i < n; i++) for (let j = 0; j < 5; j++) { const s = S[i * 5 + j]; for (let c = 0; c < 9; c++) X[c][i] += s[k[c]] / 5; }
  const ax = X[0].map(v => v * xs), ay = X[1], az = X[2], rxs = X[3], ry = X[4].map(v => v * xs), rz = X[5].map(v => v * xs), gx = X[6].map(v => v * xs), gy = X[7], gz = X[8];
  const gyz = gy.map((v, i) => Math.hypot(v, gz[i])), ayz = ay.map((v, i) => Math.hypot(v, az[i])), am = ax.map((v, i) => Math.hypot(v, ay[i], az[i]));
  const rx = rxs.map(Math.abs), ryz = ry.map((v, i) => Math.hypot(v, rz[i]));
  // Hauptrichtung der Lageänderung
  const G = [gx, gy, gz], m = G.map(mean), C = [[0, 0, 0], [0, 0, 0], [0, 0, 0]];
  for (let i = 0; i < n; i++) for (let a = 0; a < 3; a++) for (let b = 0; b < 3; b++) C[a][b] += (G[a][i] - m[a]) * (G[b][i] - m[b]);
  const E = eig3(C), v0 = E.vec[0], sv = E.val.map(Math.sqrt);
  const p = smooth(Array.from({ length: n }, (_, i) => G.reduce((s, g, a) => s + (g[i] - m[a]) * v0[a], 0)), 3);
  const lo = 10, hi = Math.min(80, Math.floor(n / 2)); let L = 20, rh = 0;
  if (hi > lo) { let best = -Infinity; for (let lag = lo; lag < hi; lag++) { const r = autocorr(p, lag); if (r > best) { best = r; L = lag; } } rh = best; }
  const av = ax.map((v, i) => v * gx[i] + ay[i] * gy[i] + az[i] * gz[i]);
  const amM = mean(am), rxM = mean(rx), ryzM = mean(ryz);
  const f = [mean(gx), std(gx), pct(gx, 10), pct(gx, 90), mean(gyz), std(gyz),
    mean(ax.map(Math.abs)), std(ax), mean(ayz), std(ayz), amM, std(am), pct(am, 90),
    rxM, ryzM, rxM / (rxM + ryzM + 1e-6), std(rxs),
    Math.abs(v0[0]), sv[0] / (sv[0] + sv[1] + sv[2] + 1e-9), L / 10, rh, std(av), mean(av.map(Math.abs)) / (amM + 1e-6),
    std(gx) > 1e-6 && std(av) > 1e-6 ? corr(gx, av) : 0,
    std(gx) > 1e-6 && std(rx) > 1e-6 ? corr(gx, rx) : 0,
    pct(gx, 90) - pct(gx, 10)];
  return f.map(x => Number.isFinite(x) ? x : 0);
}
// Wahrscheinlichkeit je Übungs-Familie
function classify(f) {
  const z = f.map((x, i) => (x - MODEL.mean[i]) / MODEL.scale[i]);
  const s = MODEL.coef.map((w, c) => MODEL.intercept[c] + w.reduce((t, wi, i) => t + wi * z[i], 0));
  const mx = Math.max(...s), e = s.map(x => Math.exp(x - mx)), sum = e.reduce((a, b) => a + b, 0);
  const out = {}; MODEL.classes.forEach((c, i) => out[c] = e[i] / sum); return out;
}
module.exports = { features, classify, MODEL };
