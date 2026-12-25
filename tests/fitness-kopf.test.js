// Tests Fitness-Kopf: GW_FIT (index.html) liefert Satz und Kacheln für jeden Tag, die Zeilen den Plan in Worten.
// Start: node tests/fitness-kopf.test.js
const path = require('path');
const { chromium } = require('playwright');
const assert = require('assert');
const T = [];
const test = (name, fn) => T.push([name, fn]);
const fit = (p, d) => p.evaluate(x => GW_FIT(x || today()), d);

test('Trainingstag: Übungen, Sätze, Dauer, Bild', async p => {
  const o = await fit(p);
  assert.ok(o && o.key && o.title && !o.fin && !o.live, JSON.stringify(o));
  assert.strictEqual(o.n, o.groups.length);
  assert.ok(o.groups.every(g => g.d === 0 && g.n > 0) && o.min > 10 && o.gear && Object.keys(o.mus).length > 2);
  assert.strictEqual(o.time, null, 'Standard-Uhrzeit wird nicht gezeigt');
});
test('fertiges Training: Volumen, Dauer, Verlauf und Rest vom letzten Mal', async p => {
  const o = await p.evaluate(() => {
    const k = dayKeyFor(today()), prev = addDays(today(), -7);
    const mk = (d, kg) => { const it = itemFor(k, 0, d), t = parseISO(d).getTime(); return { date: d, day: k, started: t, finished: t + 40 * 60000, ex: { [it.ex]: [1, 2, 3].map(i => ({ d: 1, kg, reps: 10, ts: t + i * 60000 })) } }; };
    S.sessions = { [sidFor(prev, k)]: mk(prev, 50), [sidFor(today(), k)]: mk(today(), 60) }; hcClear();
    return GW_FIT(today());
  });
  assert.ok(o.fin); assert.strictEqual(o.took, 40); assert.strictEqual(o.last, 1500); assert.strictEqual(o.vol, 1800);
  assert.deepStrictEqual(o.hist, [1500, 1800]); assert.strictEqual(o.bests, 1);
});
test('Ruhetag nennt das Training davor und das nächste', async p => {
  const o = await p.evaluate(() => {
    let d = today(); const k = dayKeyFor(d), it = itemFor(k, 0, d);
    S.sessions = { [sidFor(d, k)]: { date: d, day: k, ex: { [it.ex]: [{ d: 1, kg: 50, reps: 10 }] } } }; hcClear();
    const r = addDays(d, 1), f = dayKeyFor; window.dayKeyFor = dayKeyFor = x => x === r ? 'R' : f(x);
    return GW_FIT(r);
  });
  assert.ok(!o.key && o.prev && o.next, JSON.stringify(o)); assert.ok(o.next.date > o.date && Object.keys(o.prev.mus).length);
});
test('Zeile: Plan in Worten und Gewicht', async p => {
  const o = await p.evaluate(() => { renderToday(); const e = document.querySelector('button[data-ex][data-plan]');
    return [e.dataset.plan, rowPlan({ type: 'iso', sets: 1, reps: '30–45', side: 1 }), rowKg({ type: 'bw', ex: 'pushup' }, null, '')]; });
  assert.match(o[0], /^\d Sätze?, .+/); assert.strictEqual(o[1], '1 Satz, 30–45 s je Seite'); assert.strictEqual(o[2], '');
});
test('alle Tage der nächsten Wochen liefern etwas', async p => {
  const bad = await p.evaluate(() => Array.from({ length: 40 }, (_, i) => addDays(today(), i - 20)).filter(d => !GW_FIT(d)));
  assert.deepStrictEqual(bad, []);
});
test('Live: letztes Mal je Satz, letzter Satz, Anstrengung und Pause', async p => {
  const o = await p.evaluate(() => {
    const k = dayKeyFor(today()), prev = addDays(today(), -7), sid = sidFor(today(), k), it = itemFor(k, 0, today());
    TRACK[it.ex] = Object.assign({}, TRACK[it.ex], { type: 'w' });
    const st = (kg, reps, m) => ({ d: 1, kg, reps, ts: Date.now() - m * 60000 });
    S.sessions = { [sidFor(prev, k)]: { date: prev, day: k, started: 1, finished: 2, ex: { [it.ex]: [st(26, 8, 9), st(26, 7, 8)] } },
      [sid]: { date: today(), day: k, started: Date.now() - 600000, ex: { [it.ex]: [st(28, 8, 1)] } } }; hcClear();
    const m = GW.model(), x = m.blocks.find(b => b.g === 't').items.find(y => y.i === 0);
    GW.effort(m.lastSet.i, m.lastSet.j, 1);
    TM.end = Date.now() + 90000; TM.total = 90; GW.restBy(30); const a = TM.total; GW.restBy(-30); clearInterval(TM.id);
    return { x, l: m.lastSet, r: S.sessions[sid].ex[it.ex][0].rir, a, b: TM.total };
  });
  assert.strictEqual(o.x.last, '7 mal 26 kg'); assert.ok(o.x.lastV.includes('26'));
  assert.strictEqual(o.l.say, '8 mal 28 kg'); assert.ok(o.l.up && o.l.ask); assert.strictEqual(o.r, 1);
  assert.deepStrictEqual([o.a, o.b], [120, 90]);
});

(async () => {
  const b = await chromium.launch(); let fail = 0;
  for (const [name, fn] of T) {
    const p = await b.newPage();
    await p.route(/^https?:/, r => r.abort());
    await p.clock.setFixedTime(new Date('2026-12-21T10:00:00'));
    await p.goto('file://' + path.resolve(__dirname, '../index.html'));
    await p.waitForFunction(() => typeof renderToday === 'function' && window.GW_ENDUR);
    await p.evaluate(() => { localStorage.clear(); S.sessions = {}; S.profile.ovr = {}; hcClear(); });
    try { await fn(p); console.log('ok  ', name); } catch (e) { fail++; console.log('FAIL', name, '\n     ', e.message.split('\n').slice(0, 4).join(' | ')); }
    await p.close();
  }
  await b.close(); console.log(`${T.length - fail}/${T.length} bestanden`); process.exit(fail ? 1 : 0);
})();
