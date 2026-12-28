// Bericht für die Physio (GW_PHYSIO): nur eingetragene Werte, richtige Zeit, richtige Sätze. Start: node tests/physio.test.js
const assert = require('assert'), path = require('path'), { chromium } = require('playwright');
(async () => {
  const b = await chromium.launch(); let fail = 0;
  const check = async (name, fn) => { const p = await b.newPage(); try {
    await p.clock.setFixedTime(new Date('2026-12-21T10:00:00')); await p.route(/^https?:/, r => r.abort());
    await p.addInitScript(() => { window.GLOWREP_SWIFTUI = true; const h = { postMessage: () => Promise.resolve(null) }; window.webkit = { messageHandlers: new Proxy({}, { get: () => h }) }; });
    await p.goto('file://' + path.resolve(__dirname, '../index.html')); await p.waitForFunction(() => typeof GW_PHYSIO === 'object');
    await p.evaluate(() => { S.syncSettled = true; DB.ready = true; const I = (ex, sets) => ({ ex, sets, reps: '8–10', rest: 90, type: 'w' });
      S.profile = { goals: {}, bw: [], setup: 1, reha: true, rehaAreas: ['knee'], rehaLvl: 2, notes: { legpress: 'Sitz auf 4', dbbench: '' }, myPlan: { start: '2026-11-01', extra: {}, days: { A: { wd: 1, title: 'Beine', items: [I('legpress', 3), I('dbbench', 3)] } } } }; S.sessions = {};
      const add = (d, kg, pain) => { S.sessions['s-' + d + '-A'] = { type: 'session', date: d, day: 'A', finished: 1, pain, warm: {}, ex: { legpress: [0, 1, 2].map(() => ({ kg, reps: 10, d: 1, ts: 1 })), dbbench: [{ kg: 20, reps: 8, d: 1, ts: 1 }] } }; };
      add('2026-10-05', 50, 8); add('2026-11-30', 60, 5); add('2026-12-07', 70, 3); add('2026-12-14', 75, 1); hcClear(); applyPlan(); buildPrep();
      const r = WARM.find(w => wg(w) === 'r'); S.sessions['s-2026-12-07-A'].warm[r.ex] = 1; });
    await fn(p); console.log('ok  ', name); } catch (e) { fail++; console.log('FAIL', name, '\n     ', String(e.stack).split('\n').slice(0, 12).join(' | ')); } await p.close(); };
  await check('Vier Wochen: Verlauf, Reha, Training fürs Knie, Sätze', async p => {
    const r = await p.evaluate(() => GW_PHYSIO.data(28));
    assert.deepStrictEqual(r.pains.map(x => x.v), [5, 3, 1]); assert.strictEqual(r.lead, 'Der Schmerz ging von 5 auf 1 zurück.'); assert.ok(/stieg in der Zeit von 60 auf 75\u00a0kg\.$/.test(r.gain), r.gain);
    assert.strictEqual(r.of, 3); assert.strictEqual(r.reha[0].done, 1); assert.strictEqual(r.load.length, 1); assert.deepStrictEqual([r.load[0].a, r.load[0].b], ['3 Sätze bis 10 × 60\u00a0kg', '3 Sätze bis 10 × 75\u00a0kg']); assert.deepStrictEqual(r.notes.map(x => x.t), ['Sitz auf 4']);
  });
  await check('Drei Monate nehmen ältere Werte dazu, Anstieg wird nicht beschönigt', async p => {
    const r = await p.evaluate(() => { const n = GW_PHYSIO.data(91).pains.length; S.sessions['s-2026-12-14-A'].pain = 7; hcClear(); return [n, GW_PHYSIO.data(28).lead]; });
    assert.deepStrictEqual(r, [4, 'Der Schmerz stieg von 5 auf 7.']);
  });
  await check('Reha aus und nichts eingetragen: leer, kein Fehler', async p => {
    const r = await p.evaluate(() => { S.profile.reha = false; S.sessions = {}; hcClear(); buildPrep(); return GW_PHYSIO.data(28); });
    assert.deepStrictEqual([r.on, r.pains.length, r.reha.length, r.load.length, r.lead, r.gain], [false, 0, 0, 0, '', '']);
  });
  await check('Beschwerden neu eingeschaltet: nur die gewählte Stelle, nicht die Leiste', async p => {
    const r = await p.evaluate(() => { const P = S.profile, on = v => { rehaSwitch(v); buildPrep(); };
      P.reha = false; delete P.rehaAreas; if (rehaPicked().length) return ['Auswahl nicht leer']; on(true); const leer = WARM.filter(w => wg(w) === 'r').length; setRehaAreas(L => L.concat('knee')); const neu = P.rehaAreas.slice();
      delete P.rehaAreas; P.reha = true; on(false); on(true); return [leer, neu, rehaLegacy()]; }); // wer den alten Block hatte, behält ihn
    assert.deepStrictEqual(r, [0, ['knee'], true]);
  });
  await b.close(); process.exit(fail ? 1 : 0);
})();
