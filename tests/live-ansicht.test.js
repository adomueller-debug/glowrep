// Tests „Eine Live-Ansicht“ (GW.model, GW.guideNow in index.html). Start: node tests/live-ansicht.test.js
// Lädt index.html im mitgelieferten Chromium (Playwright), ohne Netz und ohne Konto.
const path = require('path');
const { chromium } = require('playwright');
const assert = require('assert');

const T = [];
const test = (name, fn) => T.push([name, fn]);
const start = p => p.evaluate(() => { window.GLOWREP_SWIFTUI = true; S.profile.reha = true; applyPlan(); liveStart(); });

test('Aufwärmen und Reha tragen eine Übung mit Figur', async p => {
  await start(p);
  const items = await p.evaluate(() => GW.model().blocks.filter(b => b.g !== 't').flatMap(b => b.items).filter(x => x.kind === 'warm').map(x => [x.ex, !!EX[x.ex]]));
  assert.ok(items.length > 0);
  for (const [ex, has] of items) assert.ok(has && ex !== 'warmsets', ex);
});
test('Anleitung der laufenden Übung: Figur läuft schon im Training', async p => {
  await start(p);
  const r = await p.evaluate(() => { const [k, i] = GW.model().cur.split(':'); GW.open(k, +i); return [SH.guide, GW.guideNow()]; });
  assert.deepStrictEqual(r, [true, true]);
});
test('Anleitung einer anderen Übung zeigt ihre eigene Figur', async p => {
  await start(p);
  const r = await p.evaluate(() => { const c = GW.model().cur; const x = GW.model().blocks.flatMap(b => b.items).find(x => `${x.kind}:${x.i}` !== c); GW.open(x.kind, x.i); return [SH.guide, GW.guideNow()]; });
  assert.deepStrictEqual(r, [true, false]);
});
test('Aufwärmsätze lassen sich nicht tauschen, kein Blatt geht auf', async p => {
  await p.evaluate(() => { S.profile.warm = 'sets'; });
  await start(p);
  const r = await p.evaluate(() => {
    const L = GW.live(), i = PW(L.s).findIndex(w => w.ex === 'warmsets'), x = GW.model().blocks[0].items.find(x => x.i === i);
    GW.wswap(i); return [i >= 0, x.swap, !!SH.wpick, document.querySelector('#sheet').classList.contains('show')];
  });
  assert.deepStrictEqual(r, [true, false, false, false]);
});
test('Vollbild: Muskelbilder unter der Statusleiste und neben „Schließen“', async p => {
  const box = full => p.evaluate(full => {
    GB_STAGE('gobletsq'); if (full) GB_STAGE_FULL(59, 0, 34, 0); else GB_STAGE_FULL();
    const r = document.querySelector('#stageOnly .mstrip').getBoundingClientRect(); return [r.top, r.left, innerWidth - r.right];
  }, full);
  const [top, left, right] = await box(true);
  assert.ok(top >= 59 + 8, 'oben ' + top); assert.ok(left > 16 + 48, 'links ' + left); assert.strictEqual(right, 16);
  assert.deepStrictEqual((await box(false)).filter((_, i) => i !== 1), [10, 10]);
});
test('ohne Anleitung nie', async p => {
  await start(p);
  assert.strictEqual(await p.evaluate(() => { SH.guide = false; return GW.guideNow(); }), false);
});

(async () => {
  const b = await chromium.launch();
  let fail = 0;
  for (const [name, fn] of T) {
    const p = await b.newPage();
    await p.route(/^https?:/, r => r.abort());
    await p.clock.setFixedTime(new Date('2026-12-21T10:00:00'));
    await p.goto('file://' + path.resolve(__dirname, '../index.html'));
    await p.waitForFunction(() => typeof renderToday === 'function' && typeof curDayKey === 'function');
    // fester Montag (Plan-Tag A) und leerer Speicher
    await p.evaluate(() => { localStorage.clear(); S.sessions = {}; S.profile.ovr = {}; HC && Object.keys(HC).forEach(k => delete HC[k]); });
    try { await fn(p); console.log('ok  ', name); } catch (e) { fail++; console.log('FAIL', name, '\n     ', e.message.split('\n')[0]); }
    await p.close();
  }
  await b.close();
  console.log(`${T.length - fail}/${T.length} bestanden`);
  process.exit(fail ? 1 : 0);
})();
