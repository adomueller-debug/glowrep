// JS-Spiegel von SetDetector.swift (gleiche Logik und Konstanten). Bei Änderungen beide anpassen.
// Eingestellt mit dem öffentlichen Microsoft-Datensatz (RecoFit, 94 Personen, 126 Trainings), siehe tests/recofit/README.md.
const C = {
  rate: 50, ds: 5,              // 50 Hz rein, 10 Hz für die Auswertung
  win: 10, hop: 1,              // alle 1 s die letzten 10 s prüfen
  startRun: 2, endMiss: 4,      // 2 rhythmische Fenster = Satz beginnt, 4 s ohne Rhythmus = Satz vorbei
  pTol: 0.35, mergeGap: 10,     // gleiches Tempo (±35 %) nach < 10 s Unterbrechung = derselbe Satz
  minDur: 6, minReps: 4, maxDur: 90,  // länger als 90 s am Stück ist kein Kraftsatz (Cardio)
  cardioMin: 60, cardioFrac: 0.8, cardioQuiet: 20, cardioPeriod: 2.6, // nur Takt < 2,6 s ist Cardio. Jonas' Aufnahmen 12/2026: Aufwärmen am Gerät lief als „Latzug 79 Wdh“
  eMin: 0.04, wMin: 0.2,        // Mindestbewegung (g, rad/s)
  rMin: 0.55, walkMax: 0.65, fastMax: 0.5, pMin: 1.2, pMax: 7.0,
  pWalk: 1.6, gWalk: 0.25,      // Gehen: Armschwung schneller als 1,6 s und kaum Drehung des Unterarms
};
function mean(a) { return a.reduce((s, x) => s + x, 0) / Math.max(1, a.length); }
function std(a) { const m = mean(a); return Math.sqrt(mean(a.map(x => (x - m) ** 2))); }
function autocorr(x, lag) { const m = mean(x); let n = 0, d = 0; for (let i = 0; i < x.length; i++) { d += (x[i] - m) ** 2; if (i + lag < x.length) n += (x[i] - m) * (x[i + lag] - m); } return d > 0 ? n / d : 0; }
// Analyse eines Abschnitts (Samples à 50 Hz): Periode, Rhythmus, Gehen, Wiederholungen
function analyse(S) {
  const hz = C.rate / C.ds, ch = Array.from({ length: 7 }, () => []);
  for (let i = 0; i + C.ds <= S.length; i += C.ds) {
    const b = S.slice(i, i + C.ds);
    ['gx', 'gy', 'gz', 'ax', 'ay', 'az'].forEach((k, j) => ch[j].push(mean(b.map(s => s[k]))));
    ch[6].push(mean(b.map(s => Math.hypot(s.ax, s.ay, s.az))));
  }
  const n = ch[0].length; if (n < hz * 3) return null;
  // Kanal mit der größten Schwankung: erst Lage (Schwerkraft), sonst Beschleunigung
  let best = 0, bs = 0;
  for (let j = 0; j < 3; j++) { const s = std(ch[j]); if (s > bs) { bs = s; best = j; } }
  const gstd = bs;
  if (bs < 0.08) { bs = 0; for (let j = 3; j < 6; j++) { const s = std(ch[j]); if (s > bs) { bs = s; best = j; } } }
  const x = ch[best].map((_, i, a) => (a[Math.max(0, i - 1)] + a[i] + a[Math.min(a.length - 1, i + 1)]) / 3);
  let period = 0, r = 0;
  const lo = Math.round(C.pMin * hz), hi = Math.min(Math.round(C.pMax * hz), Math.floor(n / 2));
  for (let lag = lo; lag <= hi; lag++) { const v = autocorr(x, lag); if (v > r) { r = v; period = lag; } }
  let walk = 0; for (let lag = 4; lag <= 7; lag++) walk = Math.max(walk, autocorr(ch[6], lag));
  // Schneller Rhythmus (unter 1,2 s) im gewählten Kanal
  let fast = 0; for (let lag = 6; lag < lo; lag++) fast = Math.max(fast, autocorr(x, lag));
  // Wiederholungen: Gipfel im Abstand von mindestens 0,6 Perioden
  let reps = 0;
  if (period > 0) {
    const m = mean(x), sd = std(x), w = Math.max(1, Math.round(period * 0.35));
    let last = -1e9;
    for (let i = 0; i < n; i++) {
      if (x[i] - m < 0.3 * sd) continue;
      let peak = true; for (let k = Math.max(0, i - w); k <= Math.min(n - 1, i + w); k++) if (x[k] > x[i]) { peak = false; break; }
      if (peak && i - last >= period * 0.6) { reps++; last = i; }
    }
  }
  return { period: period / hz, r, walk, fast, reps, dur: n / hz, gstd };
}
// Gleichmäßiger Rhythmus, kein Gehen, Gipfel passen zur Dauer (slack: Fenster 0,6–1,4, Satz 0,65–1,35)
function rhythmic(a, slack = 0.35) {
  if (!a || a.r < C.rMin || a.period < C.pMin || a.walk >= C.walkMax || a.fast >= C.fastMax) return false;
  if (a.period < C.pWalk && a.gstd < C.gWalk) return false;
  const exp = a.dur / a.period; return a.reps >= exp * (1 - slack) && a.reps <= exp * (1 + slack) + 1;
}

class SetDetector {
  constructor() { this.reset(); }
  reset() { this.buf = []; this.state = 'idle'; this.run = 0; this.runP = 0; this.runStart = 0; this.k = 0; this.miss = 0; this.start = 0; this.lastGood = 0; this.prev = null; this.hist = []; this.cardio = false; this.quiet = 0; }
  // Cardio (Rudergerät, Crosstrainer, Rad): gleichmäßig über lange Zeit. Kein Satz, bis 20 s ohne Rhythmus vergangen sind.
  toCardio() { this.state = 'idle'; this.run = 0; this.miss = 0; this.prev = null; this.cardio = true; this.quiet = 0; return { rejected: true, cardio: true }; }
  get isMoving() { return this.state === 'set'; }
  // Ganzer Abschnitt ein Satz? Sonst vorne/hinten in 2-s-Schritten abschneiden
  bestSet(seg) {
    const good = a => rhythmic(a) && a.dur >= C.minDur && a.reps >= C.minReps;
    const ev = (p, a) => ({ start: p[0].t, end: p[p.length - 1].t, reps: countReps(p).reps || a.reps, period: a.period, r: a.r, walk: a.walk, merged: false });
    let a = analyse(seg); if (good(a)) return ev(seg, a);
      const step = C.rate * 2, min = C.rate * C.minDur;
    for (let n = seg.length - step; n >= min; n -= step) { const p = seg.slice(0, n); a = analyse(p); if (good(a)) return ev(p, a); }
    for (let k = step; seg.length - k >= min; k += step) { const p = seg.slice(k); a = analyse(p); if (good(a)) return ev(p, a); }
    return null;
  }
  finish() {
    const seg = this.buf.filter(x => x.t >= this.start && x.t <= this.lastGood);
    const ev = seg.length ? this.bestSet(seg) : null;
    const st = this.start, pv = this.prev, cut = this.lastGood;
    this.state = 'idle'; this.run = 0; this.miss = 0;
    this.buf = this.buf.filter(x => x.t > cut - C.win);
    if (!ev) return { rejected: true };
    // Kurz unterbrochen, gleiches Tempo: gehört zum letzten Satz
    if (pv && st - pv.end < C.mergeGap && Math.abs(ev.period - pv.period) <= C.pTol * pv.period) {
      const m = { start: pv.start, end: ev.end, reps: pv.reps + ev.reps, period: ev.period, r: ev.r, walk: ev.walk, merged: true };
      this.prev = m; return m;
    }
    this.prev = ev; return ev;
  }
  push(s) { // s: {t, ax..gz}; gibt einen Satz zurück (merged: verlängert den letzten), {rejected} oder null
    this.buf.push(s);
    const cap = C.rate * (this.state === 'set' ? C.maxDur + C.win + 5 : C.win + 2);
    if (this.buf.length > cap + C.rate * 5) this.buf.splice(0, this.buf.length - cap); // in Blöcken kürzen (wie Swift)
    if (++this.k < C.rate * C.hop || this.buf.length < C.rate * C.win) return null;
    this.k = 0;
    const w = this.buf.slice(-C.rate * C.win), a = analyse(w);
    const em = mean(w.map(x => Math.hypot(x.ax, x.ay, x.az))), wm = mean(w.map(x => Math.hypot(x.rx, x.ry, x.rz)));
    const good = em > C.eMin && wm > C.wMin && rhythmic(a, 0.4);
    this.hist.push(good); if (this.hist.length > 60) this.hist.shift();
    if (this.cardio) { this.quiet = good ? 0 : this.quiet + 1; if (this.quiet < C.cardioQuiet) return null; this.cardio = false; this.run = 0; }
    if (this.state === 'idle') {
      if (!good) { this.run = 0; return null; }
      if (this.run > 0 && Math.abs(a.period - this.runP) <= C.pTol * this.runP) this.run++;
      else { this.run = 1; this.runStart = w[0].t; }
      this.runP = a.period;
      if (this.run >= C.startRun) { this.state = 'set'; this.start = this.runStart; this.lastGood = s.t; this.miss = 0; }
      return null;
    }
    if (good) { this.lastGood = s.t; this.miss = 0; } else this.miss++;
    if (s.t - this.start > C.maxDur) return this.toCardio();
    if (s.t - this.start >= C.cardioMin && a && a.period < C.cardioPeriod && this.hist.length >= 60 && this.hist.filter(Boolean).length >= C.cardioFrac * 60) return this.toCardio();
    if (this.miss >= C.endMiss) return this.finish();
    return null;
  }
}
module.exports = { SetDetector, analyse, C };

// ---------- Phase 3: Wiederholungen zählen ----------
// Hauptrichtung der Bewegung (Lage der Uhr, bei wenig Drehung zusätzlich Beschleunigung) per
// Hauptkomponente, Takt per Autokorrelation, dann jede volle Schwingung zählen (mit Hysterese).
const RC = { gMin: 0.05, pMin: 1.0, pMax: 8.0, smooth: 0.4, highpass: 1.3, hyst: 0.3 };
function smoothArr(x, w) { if (w < 2) return x.slice(); const h = Math.floor(w / 2), out = new Array(x.length); for (let i = 0; i < x.length; i++) { let s = 0; for (let k = i - h; k < i - h + w; k++) s += x[Math.min(x.length - 1, Math.max(0, k))]; out[i] = s / w; } return out; }
function mainAxis(cols) { // erste Hauptkomponente per Potenzmethode
  const d = cols.length, n = cols[0].length, m = cols.map(mean), C = Array.from({ length: d }, () => new Array(d).fill(0));
  for (let i = 0; i < n; i++) for (let a = 0; a < d; a++) for (let b = a; b < d; b++) C[a][b] += (cols[a][i] - m[a]) * (cols[b][i] - m[b]);
  for (let a = 0; a < d; a++) for (let b = 0; b < a; b++) C[a][b] = C[b][a];
  let v = new Array(d).fill(1 / Math.sqrt(d));
  for (let it = 0; it < 50; it++) { const w = C.map(r => r.reduce((s, c, j) => s + c * v[j], 0)); const l = Math.hypot(...w) || 1; v = w.map(x => x / l); }
  return Array.from({ length: n }, (_, i) => cols.reduce((s, c, a) => s + (c[i] - m[a]) * v[a], 0));
}
function repSignal(S) { // 10-Hz-Signal entlang der Hauptrichtung
  const ds = C.ds, cols = Array.from({ length: 6 }, () => []);
  for (let i = 0; i + ds <= S.length; i += ds) {
    const b = S.slice(i, i + ds);
    ['gx', 'gy', 'gz', 'ax', 'ay', 'az'].forEach((k, j) => cols[j].push(mean(b.map(s => s[k]))));
  }
  if (cols[0].length < 20) return null;
  const g = cols.slice(0, 3), tilt = Math.hypot(...g.map(std));
  const use = tilt >= RC.gMin ? g : g.concat(cols.slice(3).map(c => smoothArr(c, 3)));
  return smoothArr(mainAxis(use), 3);
}
function countReps(S) {
  const x = repSignal(S); if (!x) return { reps: 0, period: 0 };
  const hz = C.rate / C.ds, lo = Math.round(RC.pMin * hz), hi = Math.min(Math.round(RC.pMax * hz), Math.floor(x.length / 2));
  let L = 0, best = -2; for (let lag = lo; lag <= hi; lag++) { const v = autocorr(x, lag); if (v > best) { best = v; L = lag; } }
  if (!L) return { reps: 0, period: 0 };
  let y = smoothArr(x, Math.max(1, Math.floor(L * RC.smooth)));
  if (y.length > L * 2) { const base = smoothArr(y, Math.max(3, Math.floor(L * RC.highpass))); y = y.map((v, i) => v - base[i]); }
  else { const m = mean(y); y = y.map(v => v - m); }
  const th = RC.hyst * std(y); let state = 0, c = 0;
  for (const v of y) { if (state <= 0 && v > th) { state = 1; c++; } else if (state >= 0 && v < -th) state = -1; }
  return { reps: c, period: L / hz };
}
module.exports.countReps = countReps; module.exports.RC = RC;
