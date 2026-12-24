// Tests „Aufgezeichneter Sport hakt Geplantes ab“ (GW_SPORT in index.html). Start: node tests/sport.test.js
const path = require('path');
const { chromium } = require('playwright');
const assert = require('assert');
const T = [];
const test = (name, fn) => T.push([name, fn]);

const setup = () => {
  S.profile.acts = [{ id: 'a1', sp: 'joggen', min: 60, int: 1, d: today() }];
  window.run = o => Object.assign({ id: 'GEHEIM', d: today(), sp: 'joggen', min: 58 }, o);
};

test('Lauf hakt geplantes Joggen ab, zweites Mal ist nichts neu', async p => {
  const r = await p.evaluate(() => [GW_SPORT.sync([run()]), actDone(today(), 'a1'), GW_SPORT.sync([run()])]);
  assert.deepStrictEqual(r, [1, true, 0]);
});
test('Ski hakt Joggen nicht ab und legt nichts an', async p => {
  const r = await p.evaluate(() => [GW_SPORT.sync([run({ sp: 'ski', min: 200 })]), actDone(today(), 'a1'), S.profile.acts.length]);
  assert.deepStrictEqual(r, [0, false, 1]);
});
test('ein Lauf hakt nur eine von zwei Einheiten ab, zwei Läufe beide', async p => {
  const r = await p.evaluate(() => {
    S.profile.acts.push({ id: 'a2', sp: 'joggen', min: 30, int: 1, d: today() });
    const one = GW_SPORT.sync([run()]), n = ['a1', 'a2'].filter(i => actDone(today(), i)).length;
    return [one, n, GW_SPORT.sync([run(), run({ id: 'z' })]), actDone(today(), 'a2')];
  });
  assert.deepStrictEqual(r, [1, 1, 1, true]);
});
test('schon von Hand abgehakt: nichts Neues', async p => {
  const r = await p.evaluate(() => { S.profile.actDone = { [today()]: { a1: 1 } }; return GW_SPORT.sync([run()]); });
  assert.strictEqual(r, 0);
});
test('Haken weggenommen: bleibt weg, von Hand geht er wieder', async p => {
  const r = await p.evaluate(() => {
    GW_SPORT.sync([run()]); const tap = () => { actToggle(today(), 'a1'); return actDone(today(), 'a1'); };
    return [tap(), GW_SPORT.sync([run()]), actDone(today(), 'a1'), tap()];
  });
  assert.deepStrictEqual(r, [false, 0, false, true]);
});
test('Tag gilt als erledigt (Wochenleiste)', async p => {
  const r = await p.evaluate(() => { const f = () => GW_DAYS(today(), 1)[0].logged; const a = !!f(); GW_SPORT.sync([run()]); return [a, !!f()]; });
  assert.deepStrictEqual(r, [false, true]);
});
test('nichts davon im Profil oder in den Trainings (die gehen auf den Server)', async p => {
  const r = await p.evaluate(() => { const b = JSON.stringify([S.profile, S.sessions]); GW_SPORT.sync([run()]); return [b === JSON.stringify([S.profile, S.sessions]), JSON.stringify(Object.assign({}, localStorage)).includes('GEHEIM')]; });
  assert.deepStrictEqual(r, [true, false]);
});
test('unbekannter Sport hakt eine eigene Sportart nicht ab', async p => {
  const r = await p.evaluate(() => { S.profile.acts = [{ id: 'a3', sp: 'andere', n: 'Surfen', min: 60, int: 1, d: today() }]; return [GW_SPORT.sync([run({ sp: 'andere' })]), actDone(today(), 'a3')]; });
  assert.deepStrictEqual(r, [0, false]);
});
test('Zeiten der eigenen Trainings: Start bis Ende, sonst erster bis letzter Satz, ohne Sätze nichts', async p => {
  const r = await p.evaluate(() => {
    const T = Date.now(), H = 36e5, s = (d, o) => Object.assign(sess(sidFor(d, 'A'), 'A', d, true), o), one = ts => ({ gobletsq: ts.map(t => ({ kg: 20, reps: 8, d: 1, ts: t })) });
    s(today(), { started: T - 2 * H, finished: T - H, ex: one([T - 1.9 * H]) });
    s(addDays(today(), -1), { ex: one([T - 26 * H, T - 25 * H]) });
    s(addDays(today(), -2), { started: T - 50 * H });
    s(addDays(today(), -3), { started: T - 74 * H, finished: T - 10 * H, ex: one([T - 74 * H, T - 73 * H]) });
    return GW_SPORT.own().map(x => x.map(t => Math.round((T - t) / H))).sort((a, b) => a[0] - b[0]);
  });
  assert.deepStrictEqual(r, [[2, 1], [26, 25], [74, 73]]);
});
test('kaputter Speicher stört nicht', async p => {
  const r = await p.evaluate(() => { localStorage.setItem('glowrep.sport.auto', '{x'); return [actDone(today(), 'a1'), GW_SPORT.sync([run()]), GW_SPORT.sync(null)]; });
  assert.deepStrictEqual(r, [false, 1, 0]);
});

// Zeilen, die die iPhone-App aus „Weitere Sportarten“ baut
const rows = p => p.evaluate(() => {
  document.body.classList.remove('gated'); S.tab = 'today'; S.selDate = today(); renderToday(); let st = null;
  const N = nativeUIStart(m => { if (m.type === 'ui') st = m; }); N.now();
  const out = []; const walk = l => (l || []).forEach(n => { if (n.t !== 'week') out.push(n); walk(n.items); }); walk(st.app.nodes);
  window.NUI_T = N; return out.filter(n => /Joggen/.test((n.title || '') + (n.label || '')));
});
test('iPhone: geplante Sportart ist eine Zeile mit einem Kreis, kein zweiter Knopf „erledigt“', async p => {
  const a = await rows(p);
  assert.strictEqual(a.length, 1, JSON.stringify(a));
  assert.deepStrictEqual([a[0].t, a[0].title, a[0].sp, a[0].check, !!a[0].act, a[0].checkAct !== a[0].act], ['row', 'Joggen', 'joggen', false, true, true]);
  await p.evaluate(x => NUI_T.tap(x), a[0].checkAct);
  assert.strictEqual(await p.evaluate(() => actDone(today(), 'a1')), true);
  assert.strictEqual((await rows(p))[0].check, true);
});

(async () => {
  const b = await chromium.launch(); let fail = 0;
  for (const [name, fn] of T) {
    const p = await b.newPage();
    await p.route(/^https?:/, r => r.abort());
    await p.clock.setFixedTime(new Date('2026-12-21T20:00:00'));
    await p.goto('file://' + path.resolve(__dirname, '../index.html'));
    await p.waitForFunction(() => typeof renderToday === 'function' && window.GW_ENDUR);
    await p.evaluate(() => { localStorage.clear(); S.sessions = {}; S.profile.ovr = {}; delete S.profile.actDone; hcClear(); });
    await p.evaluate(setup);
    try { await fn(p); console.log('ok  ', name); } catch (e) { fail++; console.log('FAIL', name, '\n     ', e.message.split('\n').slice(0, 4).join(' | ')); }
    await p.close();
  }
  await b.close(); console.log(`${T.length - fail}/${T.length} bestanden`); process.exit(fail ? 1 : 0);
})();
