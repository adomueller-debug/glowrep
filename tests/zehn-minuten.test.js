// Nur 10 Minuten (GW_MINI): zwei Übungen im Wechsel, zählt voll, lässt sich zurücknehmen
const assert = require('assert'), path = require('path'), { chromium } = require('playwright');
(async () => {
  const b = await chromium.launch(); let fail = 0;
  const check = async (name, fn) => { const p = await b.newPage(); try {
    await p.clock.setFixedTime(new Date('2026-12-21T10:00:00')); await p.route(/^https?:/, r => r.abort());
    await p.addInitScript(() => { window.GLOWREP_SWIFTUI = true; const h = { postMessage: () => Promise.resolve(null) }; window.webkit = { messageHandlers: new Proxy({}, { get: () => h }) }; });
    await p.goto('file://' + path.resolve(__dirname, '../index.html')); await p.waitForFunction(() => typeof GW_MINI === 'object' && typeof renderToday === 'function');
    await p.evaluate(() => { document.body.classList.remove('gated'); S.syncSettled = true; DB.ready = true; const I = (ex, sets, type) => ({ ex, sets, reps: '8–10', rest: 120, type: type || 'w' });
      S.profile = { goals: {}, bw: [{ d: '2026-12-01', kg: 80 }], setup: 1, myPlan: { start: '2026-11-30', extra: {}, days: { A: { wd: 1, title: 'Push', items: [I('dbbench', 4), I('latraise', 3), I('latpull', 3), I('rdl', 3)] }, B: { wd: 4, title: 'Beine', items: [I('legpress', 3), I('calf', 3)] } } } }; S.sessions = { 's-2026-12-14-A': { type: 'session', date: '2026-12-14', day: 'A', warm: {}, finished: 1, ex: { dbbench: [0, 1, 2, 3].map(() => ({ kg: 30, reps: 8, d: 1, ts: 1 })) } } }; hcClear(); applyPlan(); buildPrep(); });
    await fn(p); console.log('ok  ', name); } catch (e) { fail++; console.log('FAIL', name, '\n     ', String(e.stack).split('\n').slice(0, 14).join(' | ')); } await p.close(); };
  await check('Zwei Übungen für verschiedene Muskeln, leichter Satz zuerst, Gewicht 10 % leichter', async p => {
    const r = await p.evaluate(() => { GW_MINI.on(true, 0); const k = dayKeyFor(today()), s = S.sessions[sidFor(today(), k)]; return { i: GW_MINI.info(), g: ssGroups(k, today(), s).length, min: dayDur(k, today()).total / 60, first: s.ex.dbbench[0] }; });
    assert.strictEqual(r.i.items.length, 2); assert.notStrictEqual(r.i.groups[0], r.i.groups[1]); assert.ok(r.i.items[0].kg >= 26 && r.i.items[0].kg <= 28); assert.ok(r.i.items[0].warm && r.first.w === 1 && r.first.kg < 20);
    assert.ok(r.i.items.every(x => x.sets === 2)); assert.strictEqual(r.g, 1); assert.ok(r.min >= 7 && r.min <= 12.5, 'Dauer ' + r.min); assert.strictEqual(r.i.next, 'Donnerstag');
  });
  await check('Andere Übungen, danach alles wie geplant', async p => {
    const r = await p.evaluate(() => { const k = dayKeyFor(today()), sid = sidFor(today(), k), f = () => ssVis(k, today(), S.sessions[sid]).map(i => itemFor(k, i, today())).map(i => i.ex + i.sets).join(); sess(sid, k, today(), true); const a = f(), d0 = dayDur(k, today()).total; GW_MINI.on(false, 0); const b = f(); GW_MINI.on(false, 1); const c = f(); GW_MINI.off(); const s = S.sessions[sid]; return { a, b, c, e: f(), d: [d0, dayDur(k, today()).total], s: JSON.stringify(s), left: [s.mini, s.ssx, s.ord, s.noWarm, s.short, s.ex.dbbench] }; });
    assert.notStrictEqual(r.b, r.c); assert.strictEqual(r.a, r.e); assert.strictEqual(r.d[0], r.d[1], r.d + r.s); assert.ok(r.left.every(x => x == null), JSON.stringify(r.left));
  });
  await check('Zählt voll für die Woche, „Noch eine Übung“ macht weiter', async p => {
    const r = await p.evaluate(() => { const k = dayKeyFor(today()), sid = sidFor(today(), k); GW_MINI.on(false, 0); S.selDate = today(); liveStart(); const i = ssVis(k, today(), S.sessions[sid])[0]; GW.tick(i, 0); GW.tick(i, 1); const kg = S.sessions[sid].ex.dbbench.map(x => x.kg); const s = S.sessions[sid]; s.finished = Date.now(); hcClear(); const n = weekCount(monday(today())), can = GW_MINI.canMore(sid); GW_MINI.more(sid); return { n, can, kg, vis: ssVis(k, today(), s).length, run: !s.finished && !!s.started, no: GW_MINI.can() }; });
    assert.deepStrictEqual([r.n, r.can, r.vis, r.run, r.no], [1, true, 3, true, false]); assert.ok(r.kg[1] === 30 && r.kg[0] < 20, JSON.stringify(r.kg));
  });
  await b.close(); process.exit(fail ? 1 : 0);
})();
