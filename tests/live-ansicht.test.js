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
test('Countdown nur beim echten Start, Jubel nur direkt nach dem Abschließen', async p => {
  const r = await p.evaluate(() => {
    const got = []; GW.post = (type, more) => got.push([type, (more || {}).count]);
    window.GLOWREP_SWIFTUI = true; liveStart(); liveStart();
    const sid = sidFor(today(), dayKeyFor(today())), s = S.sessions[sid];
    s.finished = Date.now(); openSummary(sid); s.finished = Date.now() - 60000; openSummary(sid);
    return got.filter(x => ['overview', 'party'].includes(x[0]));
  });
  assert.deepStrictEqual(r, [['overview', true], ['overview', false], ['party', undefined]]);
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
const rows = p => p.evaluate(() => { const c = +GW.model().cur.split(':')[1]; return GW.model().blocks.flatMap(b => b.items).find(x => x.kind === 'ex' && x.i === c).rows.map(r => [r.v[1], r.d ? 1 : 0, r.w ? 1 : 0]); });
test('Satz gelöscht: „Rückgängig“ setzt genau ihn wieder ein, später Abgehaktes bleibt', async p => {
  await p.evaluate(() => { S.profile.warm = 'none'; }); await start(p);
  await p.evaluate(() => { const L = GW.live(); L.s.noWarm = 1; L.s.warm = {}; PW(L.s).forEach((w, i) => { if (w.ph !== 'r') skipWarm(i, true); }); GW.touch(L);
    const i = GW.model().blocks.flatMap(b => b.items).find(x => x.kind === 'ex').i; GW.focus('ex', i); GW.val(i, 0, 0, '20'); GW.val(i, 0, 1, '11'); GW.tick(i, 0); GW.val(i, 1, 1, '7'); });
  const cur = await p.evaluate(() => +GW.model().cur.split(':')[1]), before = await rows(p);
  await p.evaluate(i => { GW.del(i, 0); window.undo = document.querySelector('#toast button'); }, cur);
  const gone = await rows(p); assert.strictEqual(gone.length, before.length - 1);
  assert.ok((await p.textContent('#toast')).includes('Satz 1 gelöscht'));
  await p.evaluate(i => { GW.val(i, 0, 0, '20'); GW.tick(i, 0); undo.click(); }, cur);
  const back = await rows(p); assert.strictEqual(back.length, before.length);
  assert.deepStrictEqual(back.slice(0, 2).map(r => [String(r[0]), r[1]]), [['11', 1], ['7', 1]]);
});
test('Satz löschen neben einem leichten Satz: eine Zeile weniger, nie null Arbeitssätze', async p => {
  await start(p);
  const r = await p.evaluate(() => {
    const L = GW.live(), i = GW.model().blocks.flatMap(b => b.items).find(x => x.kind === 'ex').i, ex = itemFor(L.key, i, L.d).ex;
    L.s.ex = { [ex]: [{ w: 1, d: 0, kg: 10, reps: 8 }] }; GW.touch(L);
    const n = () => GW.model().blocks.flatMap(b => b.items).find(x => x.kind === 'ex' && x.i === i).rows.length;
    const a = [n()]; GW.del(i, 1); a.push(n()); document.querySelector('#toast button').click(); a.push(n());
    for (let k = 0; k < 9; k++) GW.del(i, 1); a.push(n(), S.sessions[L.sid].ex[ex][0].w); return a;
  });
  assert.deepStrictEqual(r, [r[0], r[0] - 1, r[0], 2, 1]);
});
test('Übungsseite: Satz löschen neben einem leichten Satz, „Rückgängig“ stellt ihn wieder her', async p => {
  await start(p);
  const r = await p.evaluate(() => {
    const L = GW.live(), i = GW.model().blocks.flatMap(b => b.items).find(x => x.kind === 'ex').i, ex = itemFor(L.key, i, L.d).ex;
    L.s.ex = { [ex]: [{ w: 1, d: 0, kg: 10, reps: 8 }] }; openEx(L.key, i);
    const n = () => setN(itemFor(L.key, i, L.d), S.sessions[L.sid].ex[ex]), a = [n()];
    delSet(1); a.push(n()); document.querySelector('#toast button').click(); a.push(n()); return a;
  });
  assert.deepStrictEqual(r, [r[0], r[0] - 1, r[0]]);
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
