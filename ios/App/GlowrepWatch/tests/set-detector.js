// JS-Spiegel von SetDetector.swift (gleiche Logik und Konstanten). Bei Änderungen beide anpassen.
const C = { rate: 50, on: 0.07, off: 0.035, quiet: 2.5, minDur: 6, minReps: 4, maxDur: 150, ds: 5, rMin: 0.55, walkMax: 0.5, fastMax: 0.5, pMin: 1.2, pMax: 7.0 };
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
  if (bs < 0.08) { bs = 0; for (let j = 3; j < 6; j++) { const s = std(ch[j]); if (s > bs) { bs = s; best = j; } } }
  const x = ch[best].map((_, i, a) => (a[Math.max(0, i - 1)] + a[i] + a[Math.min(a.length - 1, i + 1)]) / 3);
  let period = 0, r = 0;
  const lo = Math.round(C.pMin * hz), hi = Math.min(Math.round(C.pMax * hz), Math.floor(n / 2));
  for (let lag = lo; lag <= hi; lag++) { const v = autocorr(x, lag); if (v > r) { r = v; period = lag; } }
  let walk = 0; for (let lag = 4; lag <= 7; lag++) walk = Math.max(walk, autocorr(ch[6], lag));
  // Schneller Rhythmus (unter 1,2 s, z. B. Armschwung beim Gehen) im gewählten Kanal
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
  return { period: period / hz, r, walk, fast, reps, dur: n / hz };
}
function rhythmic(a) {
  if (!a || a.r < C.rMin || a.period < C.pMin || a.walk >= C.walkMax || a.fast >= C.fastMax) return false;
  const exp = a.dur / a.period; return a.reps >= exp * 0.65 && a.reps <= exp * 1.35 + 1; // Gipfel passen zur Dauer
}

class SetDetector {
  constructor() { this.reset(); }
  reset() { this.state = 'idle'; this.buf = []; this.energy = 0; this.quietSince = null; this.start = 0; this.lastActive = 0; this.count = 0; }
  // Ganzer Abschnitt ein Satz? Sonst Gehen davor oder danach abschneiden (2-s-Schritte)
  bestSet(seg) {
    const good = a => a && rhythmic(a) && a.dur >= C.minDur && a.reps >= C.minReps;
    const ev = (part, a) => ({ start: part[0].t, end: part[part.length - 1].t, reps: a.reps, period: a.period, r: a.r, walk: a.walk });
    let a = analyse(seg); if (good(a)) return ev(seg, a);
    this.lastRejected = a;
    const step = C.rate * 2, min = C.rate * C.minDur;
    for (let n = seg.length - step; n >= min; n -= step) { const p = seg.slice(0, n); a = analyse(p); if (good(a)) return ev(p, a); }
    for (let k = step; seg.length - k >= min; k += step) { const p = seg.slice(k); a = analyse(p); if (good(a)) return ev(p, a); }
    return null;
  }
  push(s) { // s: {t, ax..gz}
    const e = Math.hypot(s.ax, s.ay, s.az) + 0.1 * Math.hypot(s.rx, s.ry, s.rz);
    this.energy += (e - this.energy) / (C.rate * 0.75);
    this.buf.push(s); if (this.buf.length > C.rate * (C.maxDur + 5)) this.buf.shift();
    if (this.state === 'idle') {
      if (this.buf.length > C.rate * 10) this.buf.splice(0, this.buf.length - C.rate * 10);
      if (this.energy > C.on) { this.state = 'moving'; this.start = s.t - 1.0; this.lastActive = s.t; this.quietSince = null; }
      return null;
    }
    if (this.energy > C.off) { this.lastActive = s.t; this.quietSince = null; } else if (this.quietSince == null) this.quietSince = s.t;
    if (s.t - this.start > C.maxDur) { this.reset(); return null; }
    if (this.quietSince != null && s.t - this.quietSince >= C.quiet) {
      const ev = this.bestSet(this.buf.filter(x => x.t >= this.start && x.t <= this.lastActive));
      const keep = this.buf.slice(-C.rate * 2); this.reset(); this.buf = keep;
      return ev ? ev : { rejected: this.lastRejected };
    }
    return null;
  }
}
module.exports = { SetDetector, analyse, C };
