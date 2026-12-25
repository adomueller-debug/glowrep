// Plan teilen (GW_SHARE): nichts Persönliches in der Datei, Fremdes wird geprüft, alter Plan bleibt. Start: node tests/plan-teilen.test.js
const assert = require('assert'), path = require('path'), { chromium } = require('playwright');
(async () => {
  const b = await chromium.launch(); let fail = 0;
  const check = async (name, fn) => { const p = await b.newPage(); try {
    await p.clock.setFixedTime(new Date('2026-12-21T10:00:00')); await p.route(/^https?:/, r => r.abort());
    await p.addInitScript(() => { window.GLOWREP_SWIFTUI = true; const h = { postMessage: () => Promise.resolve(null) }; window.webkit = { messageHandlers: new Proxy({}, { get: () => h }) }; });
    await p.goto('file://' + path.resolve(__dirname, '../index.html')); await p.waitForFunction(() => typeof GW_SHARE === 'object' && typeof renderToday === 'function');
    await p.evaluate(() => { document.body.classList.remove('gated'); S.syncSettled = true; DB.ready = true; const I = (ex, sets, o) => Object.assign({ ex, sets, reps: '8–10', rest: 90, type: 'w' }, o);
      S.profile = { name: 'Lena', goals: { legpress: 99 }, bw: [{ d: '2026-12-01', kg: 71.5 }], setup: 1, reha: true, rehaAreas: ['knee'], notes: { legpress: 'Knie zwickt' }, custom: { c_meins: { n: 'Mein Zug', like: 'latpull', cat: 'Rücken', eq: '', g: '', type: 'w', side: 0 } }, myPlan: { start: '2026-11-30', extra: { 4: 'Y' }, days: { A: { wd: 1, title: 'Beine', items: [I('legpress', 3, { note: 'Knie schonen', inc: 5 }), I('calf', 3)] }, B: { wd: 3, title: 'Pull', items: [I('latpull', 3), I('c_meins', 2)] } } } };
      S.sessions = { 's-2026-12-14-A': { type: 'session', date: '2026-12-14', day: 'A', finished: 1, warm: {}, ex: { legpress: [{ kg: 88, reps: 8, d: 1, ts: 1 }] } } }; hcClear(); regCustoms(); applyPlan(); });
    await fn(p); console.log('ok  ', name); } catch (e) { fail++; console.log('FAIL', name, '\n     ', String(e.stack).split('\n').slice(0, 12).join(' | ')); } await p.close(); };
  await check('Datei und Text ohne Gewichte, Notizen und Beschwerden', async p => {
    const r = await p.evaluate(() => ({ l: GW_SHARE.list(), m: GW_SHARE.make(['A', 'B']), one: JSON.parse(GW_SHARE.make(['A']).json).days.length, no: GW_SHARE.make([]) }));
    assert.deepStrictEqual(r.l.map(x => [x.k, x.wd, x.n]), [['A', 1, 2], ['B', 3, 2]]); assert.ok(!/Knie|99|88|71|note|inc|reha/.test(r.m.json + r.m.text), r.m.json); assert.ok(/Montag, Beine\n.+, 3 × 8–10/.test(r.m.text), r.m.text); assert.ok(r.m.json.includes('Mein Zug')); assert.strictEqual(r.one, 1); assert.strictEqual(r.no, null);
  });
  await check('Bekommen, Tage wählen, übernehmen, vorigen Plan zurückholen', async p => {
    const r = await p.evaluate(() => { const j = GW_SHARE.make(['A', 'B']).json; const old = JSON.stringify(S.profile.myPlan); delete S.profile.custom.c_meins; delete EX.c_meins; S.profile.myPlan = JSON.parse(old); S.profile.myPlan.days = { A: { wd: 5, title: 'Alt', items: S.profile.myPlan.days.A.items } }; applyPlan(); const mine = JSON.stringify(S.profile.myPlan);
      const v = GW_SHARE.read(j), stay = JSON.stringify(S.profile.myPlan) === mine, bad = [GW_SHARE.take([2, 2]), GW_SHARE.take([2]), GW_SHARE.take([2, 9])], t = GW_SHARE.take([2, 4]), P = S.profile.myPlan, now = { d: Object.entries(P.days).map(([k, d]) => [k, d.wd, d.title]), x: P.extra, c: !!EX.c_meins, ses: Object.keys(S.sessions).length, o: GW_SHARE.old() }; const back = GW_SHARE.back(); return { v, stay, bad, t, now, back, same: JSON.stringify(S.profile.myPlan) === mine, o2: GW_SHARE.old().n }; });
    assert.strictEqual(r.v.n, 'Lena'); assert.deepStrictEqual([r.v.all, r.v.ok, r.v.swap.length, r.stay], [4, 4, 0, true]); assert.deepStrictEqual(r.bad, [false, false, false]); assert.ok(r.t);
    assert.deepStrictEqual(r.now.d.map(x => x.slice(1)), [[2, 'Beine'], [4, 'Pull']]); assert.ok(!r.now.d.some(x => x[0] === 'A'), 'Kürzel A gehört zum alten Plan'); assert.deepStrictEqual([r.now.x[4], r.now.c, r.now.ses, r.now.o.n], [undefined, true, 1, 1]); assert.ok(r.back && r.same); assert.strictEqual(r.o2, 2);
  });
  await check('Zuhause mit Kurzhanteln: Ersatz wird vorgeschlagen und lässt sich ändern', async p => {
    const r = await p.evaluate(() => { const j = GW_SHARE.make(['A', 'B']).json; S.profile.bk = { place: 'homedb', eq: ['free'] }; const v = GW_SHARE.read(j), s = v.swap.find(x => x.from); GW_SHARE.put(s.d, s.i, 'gobletsq'); return { v, fit: v.swap.filter(x => x.from).every(x => GW_SHARE.fits(x.ex)), w: GW_SHARE.view().swap.find(x => x.d === s.d && x.i === s.i), from: s.from }; });
    assert.ok(r.v.ok < r.v.all && r.v.ok + r.v.swap.length === r.v.all); assert.ok(r.fit); assert.deepStrictEqual([r.w.ex, r.w.from], ['gobletsq', r.from]);
  });
  await check('Fremde und kaputte Dateien: nichts wird gespeichert', async p => {
    const r = await p.evaluate(() => { const was = JSON.stringify(S.profile), n = Object.keys(EX).length, out = ['', '{', '[]', '{"celado":1}', '{"celado":1,"days":[{"wd":1,"items":[{"ex":"gibtsnicht"}]}]}', '{"celado":1,"days":[null,5,{"wd":1,"items":[null]}],"cust":{"__proto__":{"n":"x"}}}'].map(x => GW_SHARE.read(x));
      const ok = GW_SHARE.read(JSON.stringify({ celado: 1, n: { a: 1 }, days: [{ wd: 1, title: 'x'.repeat(500), items: [{ ex: 'c_fremd', sets: 999, reps: '<img>'.repeat(9) }] }], cust: { c_fremd: { n: 'Fremd', like: 'latpull' }, c_zuviel: { n: 'Nein' } } })); const it = GW_SHARE.inbox.days[0]; GW_SHARE.drop(); return { out, ok, t: it.title.length, s: it.items[0].sets, r: it.items[0].reps.length, same: JSON.stringify(S.profile) === was, n: Object.keys(EX).length === n }; });
    assert.ok(r.out.every(x => x === null)); assert.deepStrictEqual([r.ok.n, r.t, r.s, r.r, r.same, r.n], ['', 40, 10, 12, true, true]);
  });
  await check('Ganz neu, noch kein Plan: Datei statt der drei Fragen', async p => {
    const r = await p.evaluate(() => { const j = GW_SHARE.make(['A']).json; S.sessions = {}; S.profile = { goals: {}, bw: [], isNew: 1 }; applyPlan(); const v = GW_SHARE.read(j), t = GW_SHARE.take([6]); return { has: v.has, t, need: needsSetup(), ask: GW_QUICK.ask('A'), old: GW_SHARE.old(), d: Object.values(S.profile.myPlan.days)[0].wd }; });
    assert.deepStrictEqual(r, { has: false, t: true, need: false, ask: true, old: null, d: 6 });
  });
  await b.close(); process.exit(fail ? 1 : 0);
})();
