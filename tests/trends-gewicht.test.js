// Tests „Bewegtes Gewicht“ (JS in GlowrepTrendsPage.swift) und Ziffernblock (GW.val + GW.tick). Start: node tests/trends-gewicht.test.js
// Das JS wird direkt aus der Swift-Datei gelesen, damit der Test nie eine alte Kopie prüft.
const fs = require('fs'), path = require('path'), assert = require('assert');
const { chromium } = require('playwright');
const swift = fs.readFileSync(path.resolve(__dirname, '../ios/App/App/GlowrepTrendsPage.swift'), 'utf8');
const js = swift.match(/let js = """\n([\s\S]*?)\n\s*"""/)[1].replace('\\(jsString(String(days)))', '"30"').replace(/\\\\/g, '\\');

const T = [];
const test = (name, fn) => T.push([name, fn]);
const load = async p => JSON.parse(await p.evaluate(js));
const add = (p, date, kg, reps, n = 1) => p.evaluate(([date, kg, reps, n]) => {
  const ex = Object.keys(TRACK).find(k => TRACK[k].type === 'w' && EX[k]);
  S.sessions['t' + date] = { date, day: 'A', ex: { [ex]: Array.from({ length: n }, () => ({ kg, reps, d: 1, ts: Date.parse(date + 'T10:00:00') })) } };
}, [date, kg, reps, n]);

test('vier Wochen ab Montag, laufende zuletzt', async p => {
  await add(p, '2026-12-21', 50, 10, 2); await add(p, '2026-12-14', 40, 10); await add(p, '2026-11-30', 30, 10); await add(p, '2026-11-29', 99, 10);
  assert.deepStrictEqual((await load(p)).vw, [['2026-11-30', 300], ['2026-12-07', 0], ['2026-12-14', 400], ['2026-12-21', 1000]]);
});
test('Vorwoche zählt nur bis zum selben Wochentag', async p => {
  await add(p, '2026-12-16', 40, 10); await add(p, '2026-12-18', 100, 10);
  const o = await load(p); // heute ist Mittwoch, der 23.12.
  assert.strictEqual(o.vb, 400); assert.strictEqual(o.vw[2][1], 1400);
});
test('ohne Training lauter Nullen', async p => {
  const o = await load(p); assert.deepStrictEqual(o.vw.map(x => x[1]), [0, 0, 0, 0]); assert.strictEqual(o.vb, 0);
});
test('Ziffernblock: Werte mit Komma übernehmen und Satz abhaken', async p => {
  const r = await p.evaluate(() => {
    window.GLOWREP_SWIFTUI = true; S.profile.ovr = { [today()]: 'A' }; applyPlan(); liveStart(); GW.endWarm();
    const it = GW.model().blocks.flatMap(b => b.items).find(x => x.kind === 'ex' && x.fields.join() === 'kg,Wdh');
    GW.val(it.i, 0, 0, '42,5'); GW.val(it.i, 0, 1, '9'); const ok = GW.tick(it.i, 0);
    const row = GW.model().blocks.flatMap(b => b.items).find(x => x.kind === 'ex' && x.i === it.i).rows[0];
    return [ok, row.d, row.v];
  });
  assert.deepStrictEqual(r, [true, true, ['42,5', '9']]);
});

(async () => {
  const b = await chromium.launch();
  let fail = 0;
  for (const [name, fn] of T) {
    const p = await b.newPage();
    await p.route(/^https?:/, r => r.abort());
    await p.clock.setFixedTime(new Date('2026-12-23T10:00:00'));
    await p.goto('file://' + path.resolve(__dirname, '../index.html'));
    await p.waitForFunction(() => typeof renderToday === 'function' && typeof curDayKey === 'function');
    await p.evaluate(() => { localStorage.clear(); S.sessions = {}; S.profile.ovr = {}; });
    try { await fn(p); console.log('ok  ', name); } catch (e) { fail++; console.log('FAIL', name, '\n     ', e.message.split('\n').slice(0, 12).join('\n      ')); }
    await p.close();
  }
  await b.close();
  console.log(`${T.length - fail}/${T.length} bestanden`);
  process.exit(fail ? 1 : 0);
})();
